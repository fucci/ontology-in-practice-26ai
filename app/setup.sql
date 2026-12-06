-- MCA | Ontology demo app: database objects
-- Run as your schema (MCA_DEMO in the docs) after the Part 4 kit (project-review.sql sections 1 to 11) and ai-ops-setup.sql.
-- Creates two views over the inferred knowledge graph, two small tables for
-- meaning search, and the package the AI pages call. Re-runnable: drop the
-- tables first (see the end of this file) if you want a clean start.

-- 1. Everything the reasoner concluded, one row per thing and conclusion.
DECLARE
    view_sql VARCHAR2(32767) := q'~
        CREATE OR REPLACE VIEW mca_ontology_facts AS
        SELECT CASE
                   WHEN g.thing LIKE '%/project/%'   THEN 'Project'
                   WHEN g.thing LIKE '%/milestone/%' THEN 'Milestone'
                   ELSE 'Task'
               END AS thing_kind,
               TO_NUMBER(g.thing_key DEFAULT NULL ON CONVERSION ERROR) AS thing_id,
               g.thing_name,
               g.class_name,
               g.class_meaning,
               CASE
                   WHEN g.thing LIKE '%/project/%'
                       THEN TO_NUMBER(g.thing_key DEFAULT NULL ON CONVERSION ERROR)
                   ELSE TO_NUMBER(g.project_key DEFAULT NULL ON CONVERSION ERROR)
               END AS project_id
        FROM TABLE(sem_match(
            'PREFIX proj: <https://example.org/mca/projects#>
             PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
             SELECT ?thing ?thing_key ?thing_name ?class_name ?class_meaning
                    ?project_key WHERE {
                 ?thing a ?class ;
                        proj:sourceID ?thing_key ;
                        rdfs:label ?thing_name .
                 FILTER (?class IN (proj:ActiveProject, proj:CompletedProject,
                     proj:ProjectAtRisk, proj:DeliveredLate, proj:StatusConflict,
                     proj:MilestoneAtRisk, proj:LateTask, proj:OverdueTask,
                     proj:OpenTask, proj:DoneTask))
                 ?class rdfs:label ?class_name .
                 OPTIONAL { ?class rdfs:comment ?class_meaning }
                 OPTIONAL { ?thing proj:partOf ?p1 . ?p1 proj:sourceID ?project_key }
                 OPTIONAL { ?thing proj:belongsTo ?p2 . ?p2 proj:sourceID ?project_key }
             }',
            sem_models('MCA_PLAN_KB'),
            sem_rulebases('OWL2RL'),
            NULL, NULL, NULL, NULL, NULL, NULL,
            __OWNER__, 'MCA_PLAN_NET'
        )) g
    ~';
BEGIN
    EXECUTE IMMEDIATE REPLACE(view_sql, '__OWNER__', dbms_assert.enquote_literal(USER));
END;
/

-- 2. The ontology's own vocabulary: each named class, what it means, and how
-- many things the reasoner placed in it.
DECLARE
    view_sql VARCHAR2(32767) := q'~
        CREATE OR REPLACE VIEW mca_ontology_classes AS
        SELECT g.class_name, g.class_meaning, g.parent_name,
               (SELECT COUNT(*) FROM mca_ontology_facts f
                WHERE f.class_name = g.class_name) AS members
        FROM TABLE(sem_match(
            'PREFIX proj: <https://example.org/mca/projects#>
             PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
             PREFIX owl: <http://www.w3.org/2002/07/owl#>
             SELECT ?class_name ?class_meaning ?parent_name WHERE {
                 ?class a owl:Class ; rdfs:label ?class_name .
                 FILTER (STRSTARTS(STR(?class), "https://example.org/mca/projects#"))
                 OPTIONAL { ?class rdfs:comment ?class_meaning }
                 OPTIONAL { ?class rdfs:subClassOf ?parent .
                            ?parent rdfs:label ?parent_name .
                            FILTER (STRSTARTS(STR(?parent), "https://example.org/mca/projects#")) }
             }',
            sem_models('MCA_PLAN_KB'),
            NULL, NULL, NULL, NULL, NULL, NULL, NULL,
            __OWNER__, 'MCA_PLAN_NET'
        )) g
    ~';
BEGIN
    EXECUTE IMMEDIATE REPLACE(view_sql, '__OWNER__', dbms_assert.enquote_literal(USER));
END;
/

-- 3. Meaning search: short texts and their embeddings.
CREATE TABLE mca_meaning_index (
    id          NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    kind        VARCHAR2(30)   NOT NULL,
    project_id  NUMBER,
    title       VARCHAR2(400)  NOT NULL,
    body        VARCHAR2(4000) NOT NULL,
    embedding   VECTOR
);

CREATE TABLE mca_meaning_search (
    apex_session NUMBER PRIMARY KEY,
    query_text   VARCHAR2(4000),
    embedding    VECTOR,
    searched_at  TIMESTAMP DEFAULT SYSTIMESTAMP
);

-- 4. The package the AI pages call. APEX_AI uses the workspace's Generative
-- AI and vector services, so these run inside an APEX session.
CREATE OR REPLACE PACKAGE mca_ontology_demo AS
    c_embed_service CONSTANT VARCHAR2(100) := 'mca-embed';

    -- The grounding sent with every question: the ontology's definitions and
    -- the reasoner's conclusions, never raw guesses.
    FUNCTION grounding RETURN CLOB;

    FUNCTION ask(p_question IN VARCHAR2, p_service IN VARCHAR2) RETURN CLOB;

    -- Rebuild the meaning-search index. Returns the number of rows embedded.
    FUNCTION build_index RETURN NUMBER;

    -- Store the embedding of a search for the current APEX session.
    PROCEDURE search(p_query IN VARCHAR2);
END mca_ontology_demo;
/

CREATE OR REPLACE PACKAGE BODY mca_ontology_demo AS

    PROCEDURE add_line(p_text IN OUT NOCOPY CLOB, p_line IN VARCHAR2) IS
    BEGIN
        dbms_lob.append(p_text, p_line || CHR(10));
    END add_line;

    FUNCTION grounding RETURN CLOB IS
        l_text CLOB;
    BEGIN
        dbms_lob.createtemporary(l_text, TRUE);
        add_line(l_text, 'REVIEW DATE: ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD'));
        add_line(l_text, '');
        add_line(l_text, 'DEFINITIONS (from the ontology projects.ttl):');
        FOR c IN (SELECT DISTINCT class_name, class_meaning FROM mca_ontology_classes
                  WHERE class_meaning IS NOT NULL ORDER BY class_name) LOOP
            add_line(l_text, '- ' || c.class_name || ': ' || c.class_meaning);
        END LOOP;
        add_line(l_text, '- Milestone at risk: a milestone with a late task or an overdue task.');
        add_line(l_text, '');
        add_line(l_text, 'PROJECT STANDINGS (inferred by the database reasoner):');
        FOR p IN (SELECT p.name, s.description AS status, p.project_lead,
                         (SELECT LISTAGG(DISTINCT f.class_name, '; ')
                                 WITHIN GROUP (ORDER BY f.class_name)
                          FROM mca_ontology_facts f
                          WHERE f.thing_kind = 'Project' AND f.thing_id = p.id
                            AND f.class_name IN ('Project at risk', 'Delivered late',
                                                 'Status needs review')) AS standing
                  FROM eba_projects p
                  LEFT JOIN eba_project_status s ON s.id = p.status_id
                  ORDER BY p.name) LOOP
            add_line(l_text, '- ' || p.name || ' | status: ' || p.status
                || ' | lead: ' || p.project_lead
                || ' | conclusions: ' || NVL(p.standing, 'none'));
        END LOOP;
        add_line(l_text, '');
        add_line(l_text, 'LATE AND OVERDUE TASKS (inferred):');
        FOR t IN (SELECT f.class_name, f.thing_name AS task, p.name AS project,
                         m.name AS milestone, TO_CHAR(m.due_date, 'YYYY-MM-DD') AS due,
                         TO_CHAR(k.end_date, 'YYYY-MM-DD') AS task_end, k.assignee,
                         CASE WHEN NVL(k.is_complete_yn, 'N') = 'Y' THEN 'done' ELSE 'open' END AS progress
                  FROM mca_ontology_facts f
                  JOIN eba_project_tasks k ON k.id = f.thing_id
                  JOIN eba_projects p ON p.id = k.project_id
                  LEFT JOIN eba_project_milestones m ON m.id = k.milestone_id
                  WHERE f.thing_kind = 'Task' AND f.class_name IN ('Late task', 'Overdue task')
                  ORDER BY p.name, f.class_name) LOOP
            add_line(l_text, '- ' || t.class_name || ': "' || t.task || '" in ' || t.project
                || ' | assignee: ' || t.assignee || ' | ' || t.progress
                || ' | ends ' || t.task_end
                || CASE WHEN t.milestone IS NOT NULL
                        THEN ' | milestone "' || t.milestone || '" due ' || t.due END);
        END LOOP;
        add_line(l_text, '');
        add_line(l_text, 'OPEN TASKS ON PROJECTS MARKED COMPLETED:');
        FOR t IN (SELECT p.name AS project, k.name AS task, k.assignee,
                         TO_CHAR(k.end_date, 'YYYY-MM-DD') AS task_end
                  FROM eba_project_tasks k
                  JOIN eba_projects p ON p.id = k.project_id
                  JOIN eba_project_status s ON s.id = p.status_id
                  WHERE s.code = 'COMPLETED' AND NVL(k.is_complete_yn, 'N') <> 'Y'
                  ORDER BY 1, 2) LOOP
            add_line(l_text, '- "' || t.task || '" in ' || t.project || ' | assignee: '
                || t.assignee || ' | was due to end ' || t.task_end);
        END LOOP;
        RETURN l_text;
    END grounding;

    FUNCTION ask(p_question IN VARCHAR2, p_service IN VARCHAR2) RETURN CLOB IS
        l_system CLOB;
        l_facts  CLOB;
        l_answer CLOB;
        l_start  NUMBER := dbms_utility.get_time;
    BEGIN
        mca_ai_log.start_request(4, 'ASK', p_service);
        l_facts := grounding;
        mca_ai_log.log_db('RDF', 'GROUNDING', l_start);
        l_system :=
               'You answer questions about a project portfolio for a project review. '
            || 'Use ONLY the definitions and facts below. They come from an ontology and '
            || 'from a database reasoner, so treat them as the agreed meaning of each term. '
            || '"Late" can mean several things: say which one you mean, using the defined '
            || 'terms (Late task, Overdue task, Project at risk, Delivered late, Status needs '
            || 'review). Name the projects, milestones, tasks and people involved. If the '
            || 'facts do not answer the question, say so. Keep the answer short: a sentence '
            || 'or two, then a short list if needed. Plain text only: no markdown, no asterisks; '
            || 'start list lines with a hyphen.'
            || CHR(10) || CHR(10) || l_facts;
        l_answer := mca_ai_log.generate(
            p_step        => 'ANSWER',
            p_prompt      => p_question,
            p_system      => l_system,
            p_service     => p_service,
            p_temperature => 0.1);
        mca_ai_log.finish_request('DONE');
        RETURN l_answer;
    EXCEPTION
        WHEN OTHERS THEN
            mca_ai_log.finish_request('FAILED');
            RAISE;
    END ask;

    FUNCTION build_index RETURN NUMBER IS
        l_count NUMBER := 0;
        l_vec   VECTOR;
    BEGIN
        mca_ai_log.start_request(5, 'INDEX', c_embed_service);
        DELETE FROM mca_meaning_index;
        -- What each term means.
        INSERT INTO mca_meaning_index (kind, title, body)
        SELECT DISTINCT 'Definition', class_name, class_name || ': ' || class_meaning
        FROM mca_ontology_classes WHERE class_meaning IS NOT NULL;
        -- What the reasoner concluded about each project.
        INSERT INTO mca_meaning_index (kind, project_id, title, body)
        SELECT 'Conclusion', f.project_id, f.thing_name || ': ' || f.class_name,
               f.thing_kind || ' "' || f.thing_name || '" is a ' || f.class_name
               || '. ' || f.class_meaning
        FROM mca_ontology_facts f
        WHERE f.class_name IN ('Project at risk', 'Delivered late', 'Status needs review',
                               'Late task', 'Overdue task');
        -- What people wrote about the projects.
        INSERT INTO mca_meaning_index (kind, project_id, title, body)
        SELECT 'Comment', c.project_id, p.name, SUBSTR(c.comment_text, 1, 4000)
        FROM eba_project_comments c JOIN eba_projects p ON p.id = c.project_id;
        -- Every task, with its description.
        INSERT INTO mca_meaning_index (kind, project_id, title, body)
        SELECT 'Task', t.project_id, t.name,
               SUBSTR(t.name || ' (' || p.name || ', ' || t.assignee || ')'
                      || NVL2(t.description, ': ' || t.description, ''), 1, 4000)
        FROM eba_project_tasks t JOIN eba_projects p ON p.id = t.project_id;

        FOR r IN (SELECT id, body FROM mca_meaning_index) LOOP
            l_vec := mca_ai_log.embed('EMBED_INDEX', r.body, c_embed_service);
            UPDATE mca_meaning_index SET embedding = l_vec WHERE id = r.id;
            l_count := l_count + 1;
        END LOOP;
        mca_ai_log.finish_request('DONE');
        RETURN l_count;
    EXCEPTION
        WHEN OTHERS THEN
            mca_ai_log.finish_request('FAILED');
            RAISE;
    END build_index;

    PROCEDURE search(p_query IN VARCHAR2) IS
        l_vec VECTOR;
    BEGIN
        mca_ai_log.start_request(5, 'SEARCH', c_embed_service);
        l_vec := mca_ai_log.embed('EMBED_QUERY', p_query, c_embed_service);
        MERGE INTO mca_meaning_search s
        USING (SELECT v('APP_SESSION') AS sid FROM dual) x
        ON (s.apex_session = x.sid)
        WHEN MATCHED THEN UPDATE SET query_text = p_query, embedding = l_vec,
                                     searched_at = SYSTIMESTAMP
        WHEN NOT MATCHED THEN INSERT (apex_session, query_text, embedding)
                              VALUES (x.sid, p_query, l_vec);
        mca_ai_log.finish_request('DONE');
    EXCEPTION
        WHEN OTHERS THEN
            mca_ai_log.finish_request('FAILED');
            RAISE;
    END search;

END mca_ontology_demo;
/

-- Clean up (run only what you need):
-- DROP PACKAGE mca_ontology_demo;
-- DROP TABLE mca_meaning_search PURGE;
-- DROP TABLE mca_meaning_index PURGE;
-- DROP VIEW mca_ontology_classes;
-- DROP VIEW mca_ontology_facts;
