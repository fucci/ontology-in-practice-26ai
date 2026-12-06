-- MCA | Project Data milestone review | Autonomous AI Database 26ai
-- "Late is not one thing." Install the English Project Data sample in APEX
-- first: it creates the EBA_PROJECT... tables in your workspace schema.
-- Use Database Actions SQL as the sample schema owner, with RDF network
-- creation privileges and quota on DATA. Run the preflight, then setup
-- sections 1 to 3 individually. Each setup section creates a named object.
-- If repeating the lab in the same schema, reuse the completed sections.
-- Sections 4 to 6 are read-only.
-- Sections 7 to 11 make the ontology (projects.ttl) do work: they load it,
-- apply the two agreed date rules and let the database infer which tasks are
-- late or overdue, which projects are at risk, which were delivered late,
-- and which have a status that needs review. Section 12 removes everything.
--
-- On Autonomous AI Database Serverless, SEM_MATCH and UPDATE_RDF_GRAPH need
-- Oracle Java enabled by an administrator (see README).
--
-- Preflight. Expect an empty result, with the columns resolved. If it fails,
-- check the sample name, schema, and column names in APEX Object Browser.
SELECT p.id AS project_id, p.name AS project_name, s.code AS project_status,
       m.id AS milestone_id, m.name AS milestone_name, m.due_date,
       t.id AS task_id, t.name AS task_name, t.start_date, t.end_date,
       t.is_complete_yn
FROM eba_projects p
JOIN eba_project_status s ON s.id = p.status_id
JOIN eba_project_milestones m ON m.project_id = p.id
JOIN eba_project_tasks t ON t.milestone_id = m.id AND t.project_id = p.id
WHERE 1 = 0;

-- 1. Private RDF network.
BEGIN
    sem_apis.create_rdf_network(
        'DATA', network_owner => USER, network_name => 'MCA_PLAN_NET'
    );
END;
/

-- 2. RDF view. This is the Turtle mapping from project-mapping.ttl. The REPLACE
-- adds your schema to each table name, so the graph still finds the tables when
-- an app (APEX) queries it as another database user.
BEGIN
    sem_apis.create_rdfview_graph(
        rdf_graph_name   => 'MCA_PLAN_GRAPH',
        tables           => NULL,
        r2rml_string     => REPLACE(q'~@prefix rr:   <http://www.w3.org/ns/r2rml#> .
@prefix map:  <https://example.org/mca/project-maps#> .
@prefix proj: <https://example.org/mca/projects#> .
@prefix xsd:  <http://www.w3.org/2001/XMLSchema#> .

# MCA | Which IDs link a task to its milestone and project, and a milestone
# to its project. Reads the APEX Project Data sample tables (EBA_ prefix).

map:Project a rr:TriplesMap ;
    rr:logicalTable [ rr:tableName "EBA_PROJECTS" ] ;
    rr:subjectMap [
        rr:template "https://example.org/mca/id/project/{ID}" ;
        rr:class proj:Project
    ] ;
    rr:predicateObjectMap [
        rr:predicate proj:sourceID ;
        rr:objectMap [ rr:column "ID" ; rr:datatype xsd:integer ]
    ] .

map:Milestone a rr:TriplesMap ;
    rr:logicalTable [ rr:tableName "EBA_PROJECT_MILESTONES" ] ;
    rr:subjectMap [
        rr:template "https://example.org/mca/id/milestone/{ID}" ;
        rr:class proj:Milestone
    ] ;
    rr:predicateObjectMap [
        rr:predicate proj:sourceID ;
        rr:objectMap [ rr:column "ID" ; rr:datatype xsd:integer ]
    ] ;
    rr:predicateObjectMap [
        rr:predicate proj:belongsTo ;
        rr:objectMap [
            rr:parentTriplesMap map:Project ;
            rr:joinCondition [ rr:child "PROJECT_ID" ; rr:parent "ID" ]
        ]
    ] .

map:Task a rr:TriplesMap ;
    rr:logicalTable [ rr:tableName "EBA_PROJECT_TASKS" ] ;
    rr:subjectMap [
        rr:template "https://example.org/mca/id/task/{ID}" ;
        rr:class proj:Task
    ] ;
    rr:predicateObjectMap [
        rr:predicate proj:sourceID ;
        rr:objectMap [ rr:column "ID" ; rr:datatype xsd:integer ]
    ] ;
    rr:predicateObjectMap [
        rr:predicate proj:contributesTo ;
        rr:objectMap [
            rr:parentTriplesMap map:Milestone ;
            rr:joinCondition [ rr:child "MILESTONE_ID" ; rr:parent "ID" ]
        ]
    ] ;
    rr:predicateObjectMap [
        rr:predicate proj:partOf ;
        rr:objectMap [
            rr:parentTriplesMap map:Project ;
            rr:joinCondition [ rr:child "PROJECT_ID" ; rr:parent "ID" ]
        ]
    ] .~',
                                'rr:tableName "', 'rr:tableName "' || USER || '.'),
        r2rml_string_fmt => 'TURTLE',
        network_owner    => USER,
        network_name     => 'MCA_PLAN_NET'
    );
END;
/

-- 3. Report view: trace Task -> Milestone -> Project in the RDF graph;
-- read labels and dates from the same sample tables. Calendar days are used.
DECLARE
    view_sql VARCHAR2(32767) := q'~
        CREATE VIEW mca_milestone_review AS
        SELECT p.id AS project_id, p.name AS project_name,
               m.id AS milestone_id, m.name AS milestone_name,
               t.id AS task_id, t.name AS task_name,
               TRUNC(m.due_date) AS milestone_due_date,
               TRUNC(t.end_date) AS task_end_date,
               TRUNC(t.end_date) - TRUNC(m.due_date) AS days_late
        FROM TABLE(sem_match(
            'PREFIX proj: <https://example.org/mca/projects#>
             SELECT ?task_key ?milestone_key ?project_key WHERE {
                 ?task proj:contributesTo ?milestone ; proj:sourceID ?task_key .
                 ?milestone proj:belongsTo ?project ; proj:sourceID ?milestone_key .
                 ?project proj:sourceID ?project_key .
             }',
            sem_models('MCA_PLAN_GRAPH'),
            NULL, NULL, NULL, NULL, NULL, NULL, NULL,
            __OWNER__, 'MCA_PLAN_NET'
        )) g
        JOIN eba_project_tasks t ON t.id = TO_NUMBER(g.task_key)
        JOIN eba_project_milestones m ON m.id = TO_NUMBER(g.milestone_key)
        JOIN eba_projects p ON p.id = TO_NUMBER(g.project_key)
                           AND t.project_id = p.id
        WHERE TRUNC(t.end_date) > TRUNC(m.due_date)
    ~';
BEGIN
    EXECUTE IMMEDIATE REPLACE(view_sql, '__OWNER__', dbms_assert.enquote_literal(USER));
END;
/

-- 4. APEX report query: the clash list, the first meaning of late.
-- On a fresh install of the sample this returns 10 tasks in 8 projects,
-- and 6 of those 8 projects are already marked Completed.
SELECT c.project_name, s.description AS project_status, c.milestone_name,
       c.task_name, c.milestone_due_date, c.task_end_date, c.days_late
FROM mca_milestone_review c
JOIN eba_projects p ON p.id = c.project_id
LEFT JOIN eba_project_status s ON s.id = p.status_id
ORDER BY c.days_late DESC, c.project_name, c.milestone_name, c.task_name, c.task_id;

-- 5. Reconciliation. Expect zero difference rows, even if section 4 is empty.
WITH source_rows AS (
    SELECT p.id AS project_id, m.id AS milestone_id, t.id AS task_id,
           TRUNC(t.end_date) - TRUNC(m.due_date) AS days_late
    FROM eba_projects p
    JOIN eba_project_milestones m ON m.project_id = p.id
    JOIN eba_project_tasks t ON t.milestone_id = m.id AND t.project_id = p.id
    WHERE TRUNC(t.end_date) > TRUNC(m.due_date)
)
SELECT COALESCE(s.task_id, g.task_id) AS task_id,
       s.days_late AS source_days, g.days_late AS graph_days
FROM source_rows s
FULL OUTER JOIN mca_milestone_review g
    ON g.project_id = s.project_id AND g.milestone_id = s.milestone_id
   AND g.task_id = s.task_id
WHERE s.task_id IS NULL OR g.task_id IS NULL OR s.days_late <> g.days_late;

-- 6. Tasks with too little or inconsistent information to assess.
-- A task "begins before it ends" (projects.ttl). On a fresh install, three
-- sample tasks end before they start.
SELECT t.id AS task_id, t.name AS task_name,
       CASE
           WHEN t.milestone_id IS NOT NULL AND m.id IS NULL
               THEN 'No matching milestone'
           WHEN m.id IS NOT NULL AND t.project_id <> m.project_id
               THEN 'Check project link'
           WHEN m.id IS NOT NULL AND m.due_date IS NULL
               THEN 'Missing milestone due date'
           WHEN t.end_date IS NULL THEN 'Missing task end date'
           WHEN t.end_date < t.start_date THEN 'Ends before it starts'
       END AS review_reason
FROM eba_project_tasks t
LEFT JOIN eba_project_milestones m ON m.id = t.milestone_id
WHERE (t.milestone_id IS NOT NULL AND m.id IS NULL)
   OR (m.id IS NOT NULL AND (t.project_id <> m.project_id OR m.due_date IS NULL))
   OR t.end_date IS NULL
   OR t.end_date < t.start_date
ORDER BY t.id;


-- =========================================================================
-- Part two: let the ontology do some work
-- =========================================================================

-- 7. Names, dates, status and progress for the knowledge graph.
-- Three helper views give each project its name and status, each milestone
-- its due date, and each task its scheduled end and whether it is done, as
-- calendar dates in YYYY-MM-DD form. STATUS_KEY and PROGRESS_KEY name the
-- individuals in projects.ttl. A second RDF view maps them using
-- project-facts-mapping.ttl. Rows with a missing value produce no triple.
CREATE OR REPLACE VIEW mca_rdf_projects AS
SELECT p.id, p.name,
       CASE s.code
           WHEN 'ASSIGNED'    THEN 'Assigned'
           WHEN 'IN-PROGRESS' THEN 'InProgress'
           WHEN 'COMPLETED'   THEN 'Completed'
       END AS status_key
FROM eba_projects p
LEFT JOIN eba_project_status s ON s.id = p.status_id;

CREATE OR REPLACE VIEW mca_rdf_milestones AS
SELECT id, project_id, name, TO_CHAR(TRUNC(due_date), 'YYYY-MM-DD') AS due_day
FROM eba_project_milestones;

CREATE OR REPLACE VIEW mca_rdf_tasks AS
SELECT id, project_id, milestone_id, name,
       TO_CHAR(TRUNC(end_date), 'YYYY-MM-DD') AS end_day,
       CASE WHEN NVL(is_complete_yn, 'N') = 'Y' THEN 'Done' ELSE 'Open' END
           AS progress_key
FROM eba_project_tasks;

BEGIN
    sem_apis.create_rdfview_graph(
        rdf_graph_name   => 'MCA_PLAN_FACTS',
        tables           => NULL,
        r2rml_string     => REPLACE(q'~@prefix rr:   <http://www.w3.org/ns/r2rml#> .
@prefix map:  <https://example.org/mca/project-maps#> .
@prefix proj: <https://example.org/mca/projects#> .
@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .
@prefix xsd:  <http://www.w3.org/2001/XMLSchema#> .

# MCA | Names, dates, project status and task progress for the knowledge graph.
# Reads the three helper views created in project-review.sql section 7.
# Same subject IRIs as project-mapping.ttl, so the facts join up.
# STATUS_KEY and PROGRESS_KEY name individuals defined in projects.ttl
# (proj:Assigned, proj:InProgress, proj:Completed, proj:Open, proj:Done).

map:ProjectFacts a rr:TriplesMap ;
    rr:logicalTable [ rr:tableName "MCA_RDF_PROJECTS" ] ;
    rr:subjectMap [ rr:template "https://example.org/mca/id/project/{ID}" ] ;
    rr:predicateObjectMap [
        rr:predicate rdfs:label ;
        rr:objectMap [ rr:column "NAME" ]
    ] ;
    rr:predicateObjectMap [
        rr:predicate proj:hasStatus ;
        rr:objectMap [ rr:template "https://example.org/mca/projects#{STATUS_KEY}" ]
    ] .

map:MilestoneFacts a rr:TriplesMap ;
    rr:logicalTable [ rr:tableName "MCA_RDF_MILESTONES" ] ;
    rr:subjectMap [ rr:template "https://example.org/mca/id/milestone/{ID}" ] ;
    rr:predicateObjectMap [
        rr:predicate rdfs:label ;
        rr:objectMap [ rr:column "NAME" ]
    ] ;
    rr:predicateObjectMap [
        rr:predicate proj:dueDate ;
        rr:objectMap [ rr:column "DUE_DAY" ; rr:datatype xsd:date ]
    ] .

map:TaskFacts a rr:TriplesMap ;
    rr:logicalTable [ rr:tableName "MCA_RDF_TASKS" ] ;
    rr:subjectMap [ rr:template "https://example.org/mca/id/task/{ID}" ] ;
    rr:predicateObjectMap [
        rr:predicate rdfs:label ;
        rr:objectMap [ rr:column "NAME" ]
    ] ;
    rr:predicateObjectMap [
        rr:predicate proj:endDate ;
        rr:objectMap [ rr:column "END_DAY" ; rr:datatype xsd:date ]
    ] ;
    rr:predicateObjectMap [
        rr:predicate proj:hasProgress ;
        rr:objectMap [ rr:template "https://example.org/mca/projects#{PROGRESS_KEY}" ]
    ] .~',
                                'rr:tableName "', 'rr:tableName "' || USER || '.'),
        r2rml_string_fmt => 'TURTLE',
        network_owner    => USER,
        network_name     => 'MCA_PLAN_NET'
    );
END;
/

-- 8. Knowledge graph: the ontology plus a copy of the mapped facts.
-- 8a. Create an ordinary (stored) RDF graph. Inference needs stored triples.
BEGIN
    sem_apis.create_rdf_graph('MCA_PLAN_KB', NULL, NULL,
        network_owner => USER, network_name => 'MCA_PLAN_NET');
END;
/

-- 8b. Load the ontology. This is projects.ttl, with @prefix written as PREFIX.
BEGIN
    sem_apis.update_rdf_graph(
        apply_rdf_graph => 'MCA_PLAN_KB',
        update_stmt     => q'~PREFIX proj: <https://example.org/mca/projects#>
PREFIX owl: <http://www.w3.org/2002/07/owl#>
PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
PREFIX xsd: <http://www.w3.org/2001/XMLSchema#>
PREFIX time: <http://www.w3.org/2006/time#>
INSERT DATA {
# MCA | Project milestones ontology.
# "Late is not one thing." This file names each meaning of late once, and
# says what follows from each. project-review.sql section 8 loads these
# statements into the database, and section 10 lets the database reason
# with them (OWL 2 RL).

<https://example.org/mca/projects> a owl:Ontology ;
    rdfs:label "MCA project milestones ontology"@en .

# --- The things a project manager talks about -------------------------------
proj:Project a owl:Class ;
    rdfs:label "Project"@en .
proj:Milestone a owl:Class ;
    rdfs:subClassOf time:Instant ;
    rdfs:label "Milestone"@en ;
    rdfs:comment "A milestone is a point in time: its due date."@en .
proj:Task a owl:Class ;
    rdfs:subClassOf time:ProperInterval ;
    rdfs:label "Task"@en ;
    rdfs:comment "A task has a beginning and an end, and begins before it ends."@en .

# --- Where a project and a task stand ----------------------------------------
proj:ProjectStatus a owl:Class ;
    rdfs:label "Project status"@en .
proj:Assigned   a proj:ProjectStatus ; rdfs:label "Assigned"@en .
proj:InProgress a proj:ProjectStatus ; rdfs:label "In progress"@en .
proj:Completed  a proj:ProjectStatus ; rdfs:label "Completed"@en .

proj:TaskProgress a owl:Class ;
    rdfs:label "Task progress"@en .
proj:Open a proj:TaskProgress ; rdfs:label "Open"@en .
proj:Done a proj:TaskProgress ; rdfs:label "Done"@en .

# --- How they relate ---------------------------------------------------------
proj:contributesTo a owl:ObjectProperty ;
    rdfs:domain proj:Task ;
    rdfs:range proj:Milestone ;
    rdfs:label "contributes to"@en .
proj:hasContributingTask a owl:ObjectProperty ;
    owl:inverseOf proj:contributesTo ;
    rdfs:label "has contributing task"@en .
proj:belongsTo a owl:ObjectProperty ;
    rdfs:domain proj:Milestone ;
    rdfs:range proj:Project ;
    rdfs:label "belongs to"@en .
proj:hasMilestone a owl:ObjectProperty ;
    owl:inverseOf proj:belongsTo ;
    rdfs:label "has milestone"@en .
proj:partOf a owl:ObjectProperty ;
    rdfs:domain proj:Task ;
    rdfs:range proj:Project ;
    rdfs:label "part of"@en ;
    rdfs:comment "Every task belongs to a project, even one with no milestone."@en .
proj:hasTask a owl:ObjectProperty ;
    owl:inverseOf proj:partOf ;
    rdfs:label "has task"@en .
proj:hasStatus a owl:ObjectProperty ;
    rdfs:domain proj:Project ;
    rdfs:range proj:ProjectStatus ;
    rdfs:label "has status"@en .
proj:hasProgress a owl:ObjectProperty ;
    rdfs:domain proj:Task ;
    rdfs:range proj:TaskProgress ;
    rdfs:label "has progress"@en .
proj:dueDate a owl:DatatypeProperty ;
    rdfs:domain proj:Milestone ;
    rdfs:range xsd:date ;
    rdfs:label "due date"@en .
proj:endDate a owl:DatatypeProperty ;
    rdfs:domain proj:Task ;
    rdfs:range xsd:date ;
    rdfs:label "scheduled end"@en .
proj:sourceID a owl:DatatypeProperty ;
    rdfs:range xsd:integer .

# --- Live and finished work (read from the status columns) -------------------
proj:ActiveProject a owl:Class ;
    rdfs:subClassOf proj:Project ;
    rdfs:label "Active project"@en .
proj:CompletedProject a owl:Class ;
    rdfs:subClassOf proj:Project ;
    owl:disjointWith proj:ActiveProject ;
    rdfs:label "Completed project"@en .
proj:StatusAssigned a owl:Restriction ;
    owl:onProperty proj:hasStatus ; owl:hasValue proj:Assigned ;
    rdfs:subClassOf proj:ActiveProject .
proj:StatusInProgress a owl:Restriction ;
    owl:onProperty proj:hasStatus ; owl:hasValue proj:InProgress ;
    rdfs:subClassOf proj:ActiveProject .
proj:StatusCompleted a owl:Restriction ;
    owl:onProperty proj:hasStatus ; owl:hasValue proj:Completed ;
    rdfs:subClassOf proj:CompletedProject .

proj:OpenTask a owl:Class ;
    rdfs:subClassOf proj:Task ;
    rdfs:label "Open task"@en .
proj:DoneTask a owl:Class ;
    rdfs:subClassOf proj:Task ;
    owl:disjointWith proj:OpenTask ;
    rdfs:label "Done task"@en .
proj:ProgressOpen a owl:Restriction ;
    owl:onProperty proj:hasProgress ; owl:hasValue proj:Open ;
    rdfs:subClassOf proj:OpenTask .
proj:ProgressDone a owl:Restriction ;
    owl:onProperty proj:hasProgress ; owl:hasValue proj:Done ;
    rdfs:subClassOf proj:DoneTask .

# --- The agreed rules (section 9 applies them to the dates) ------------------
# Rule 1, planned late: a task should end on or before the milestone it
# contributes to. A task that ends later "finishes after" that milestone.
proj:finishesAfter a owl:ObjectProperty ;
    rdfs:domain proj:Task ;
    rdfs:range proj:Milestone ;
    rdfs:label "finishes after"@en .
proj:hasLateTask a owl:ObjectProperty ;
    owl:inverseOf proj:finishesAfter ;
    rdfs:label "has late task"@en .
# Rule 2, past its end: on the review date, the task's scheduled end has gone.
# On its own that is not a problem: a done task is meant to be past its end.
proj:PastScheduledEnd a owl:Class ;
    rdfs:subClassOf proj:Task ;
    rdfs:label "Past its scheduled end"@en .

# --- Meanings of late (inferred, never stored in a table) --------------------
# Late task: planned to finish after its milestone.
proj:LateTask a owl:Class ;
    rdfs:subClassOf proj:Task ;
    rdfs:label "Late task"@en ;
    rdfs:comment "Planned to finish after the milestone it contributes to."@en .
proj:FinishesAfterSomeMilestone a owl:Restriction ;
    owl:onProperty proj:finishesAfter ;
    owl:someValuesFrom proj:Milestone ;
    rdfs:subClassOf proj:LateTask .

# Overdue task: still open, and its scheduled end has passed.
proj:OverdueTask a owl:Class ;
    rdfs:subClassOf proj:Task ;
    rdfs:label "Overdue task"@en ;
    rdfs:comment "Still open after its scheduled end."@en .
[ owl:intersectionOf ( proj:OpenTask proj:PastScheduledEnd ) ]
    rdfs:subClassOf proj:OverdueTask .

# A milestone with a late or an overdue task is a milestone at risk.
proj:MilestoneAtRisk a owl:Class ;
    rdfs:subClassOf proj:Milestone ;
    rdfs:label "Milestone at risk"@en .
proj:HasSomeLateTask a owl:Restriction ;
    owl:onProperty proj:hasLateTask ;
    owl:someValuesFrom proj:Task ;
    rdfs:subClassOf proj:MilestoneAtRisk .
proj:HasSomeOverdueTask a owl:Restriction ;
    owl:onProperty proj:hasContributingTask ;
    owl:someValuesFrom proj:OverdueTask ;
    rdfs:subClassOf proj:MilestoneAtRisk .

# Building blocks for the project-level definitions below.
proj:HasSomeMilestoneAtRisk a owl:Restriction ;
    owl:onProperty proj:hasMilestone ;
    owl:someValuesFrom proj:MilestoneAtRisk .
proj:HasSomeOverdueWork a owl:Restriction ;
    owl:onProperty proj:hasTask ;
    owl:someValuesFrom proj:OverdueTask .
proj:HasSomeOpenTask a owl:Restriction ;
    owl:onProperty proj:hasTask ;
    owl:someValuesFrom proj:OpenTask .

# Project at risk: still live, with a milestone at risk or overdue work.
proj:ProjectAtRisk a owl:Class ;
    rdfs:subClassOf proj:ActiveProject ;
    rdfs:label "Project at risk"@en ;
    rdfs:comment "Live work that needs attention now."@en .
[ owl:intersectionOf ( proj:ActiveProject proj:HasSomeMilestoneAtRisk ) ]
    rdfs:subClassOf proj:ProjectAtRisk .
[ owl:intersectionOf ( proj:ActiveProject proj:HasSomeOverdueWork ) ]
    rdfs:subClassOf proj:ProjectAtRisk .

# Delivered late: finished, but a milestone slipped on the way.
proj:DeliveredLate a owl:Class ;
    rdfs:subClassOf proj:CompletedProject ;
    rdfs:label "Delivered late"@en ;
    rdfs:comment "History to learn from, not a risk to act on."@en .
[ owl:intersectionOf ( proj:CompletedProject proj:HasSomeMilestoneAtRisk ) ]
    rdfs:subClassOf proj:DeliveredLate .

# --- When the record contradicts itself --------------------------------------
proj:StatusConflict a owl:Class ;
    rdfs:subClassOf proj:Project ;
    rdfs:label "Status needs review"@en ;
    rdfs:comment "Marked completed, but still has open tasks."@en .
[ owl:intersectionOf ( proj:CompletedProject proj:HasSomeOpenTask ) ]
    rdfs:subClassOf proj:StatusConflict .
}~',
        network_owner   => USER,
        network_name    => 'MCA_PLAN_NET'
    );
END;
/

-- 8c. Copy the facts from both RDF views into the knowledge graph,
-- one view at a time (a single call with both views copies only the first).
BEGIN
    FOR v IN (SELECT 'MCA_PLAN_GRAPH' AS graph_name FROM dual
              UNION ALL SELECT 'MCA_PLAN_FACTS' FROM dual) LOOP
        sem_apis.update_rdf_graph(
            apply_rdf_graph  => 'MCA_PLAN_KB',
            update_stmt      => 'INSERT { ?s ?p ?o } WHERE { ?s ?p ?o }',
            match_rdf_graphs => sem_models(v.graph_name),
            network_owner    => USER,
            network_name     => 'MCA_PLAN_NET'
        );
    END LOOP;
END;
/

-- 9. Apply the two agreed date rules. OWL 2 RL cannot compare dates, so the
-- comparisons happen here and the ontology takes it from there.
-- 9a. Rule 1, planned late: a task that ends after the due date of the
-- milestone it contributes to "finishes after" that milestone.
-- Finishing on the due date is on time. Missing dates assert nothing.
BEGIN
    sem_apis.update_rdf_graph(
        apply_rdf_graph => 'MCA_PLAN_KB',
        update_stmt     => q'~PREFIX proj: <https://example.org/mca/projects#>
INSERT { ?task proj:finishesAfter ?milestone }
WHERE {
    ?task proj:contributesTo ?milestone ;
          proj:endDate ?task_end .
    ?milestone proj:dueDate ?due .
    FILTER (?task_end > ?due)
}~',
        network_owner   => USER,
        network_name    => 'MCA_PLAN_NET'
    );
END;
/

-- 9b. Rule 2, past its end: on the review date (today), a task whose
-- scheduled end is before today is past its scheduled end. Whether that
-- matters (open or done) is left to the ontology. The review date is fixed
-- when you run this step: rerun 9b and section 10 to review another day.
DECLARE
    review_day CONSTANT VARCHAR2(10) := TO_CHAR(TRUNC(SYSDATE), 'YYYY-MM-DD');
BEGIN
    sem_apis.update_rdf_graph(
        apply_rdf_graph => 'MCA_PLAN_KB',
        update_stmt     => REPLACE(q'~PREFIX proj: <https://example.org/mca/projects#>
PREFIX xsd: <http://www.w3.org/2001/XMLSchema#>
INSERT { ?task a proj:PastScheduledEnd }
WHERE {
    ?task proj:endDate ?task_end .
    FILTER (?task_end < "__REVIEW_DAY__"^^xsd:date)
}~', '__REVIEW_DAY__', review_day),
        network_owner   => USER,
        network_name    => 'MCA_PLAN_NET'
    );
    dbms_output.put_line('Review date: ' || review_day);
END;
/

-- 10. Let the database reason with the ontology (OWL 2 RL rules).
-- This derives Late task, Overdue task, Milestone at risk, Project at risk,
-- Delivered late and Status needs review. If you rerun section 8c or 9,
-- drop and re-create this inferred graph (see section 12).
BEGIN
    sem_apis.create_inferred_graph(
        'MCA_PLAN_INF',
        sem_models('MCA_PLAN_KB'),
        sem_rulebases('OWL2RL'),
        network_owner => USER,
        network_name  => 'MCA_PLAN_NET'
    );
END;
/

-- 11a. Report view: "Which projects need attention now, and why?"
-- No table has an at-risk column. The status, the reason and their wording
-- come from the ontology. Use this view as the source of an APEX report.
DECLARE
    view_sql VARCHAR2(32767) := q'~
        CREATE OR REPLACE VIEW mca_projects_at_risk AS
        SELECT g.project_name, g.status, g.reason, g.milestone_name,
               g.task_name,
               TO_NUMBER(g.project_key) AS project_id,
               TO_NUMBER(g.task_key) AS task_id
        FROM TABLE(sem_match(
            'PREFIX proj: <https://example.org/mca/projects#>
             PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
             SELECT ?project_key ?project_name ?status ?reason
                    ?milestone_name ?task_key ?task_name WHERE {
                 ?project a proj:ProjectAtRisk ;
                          proj:sourceID ?project_key ;
                          rdfs:label ?project_name .
                 proj:ProjectAtRisk rdfs:label ?status .
                 ?task proj:partOf ?project ;
                       a ?kind ;
                       proj:sourceID ?task_key ;
                       rdfs:label ?task_name .
                 FILTER (?kind IN (proj:LateTask, proj:OverdueTask))
                 ?kind rdfs:label ?reason .
                 OPTIONAL { ?task proj:contributesTo ?milestone .
                            ?milestone rdfs:label ?milestone_name }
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

SELECT project_name, status, reason, milestone_name, task_name
FROM mca_projects_at_risk
ORDER BY project_name, reason, milestone_name, task_name;

-- 11b. Report view: "Where does every project stand?"
-- One row per project and conclusion. A project can carry two conclusions,
-- for example Delivered late and Status needs review.
DECLARE
    view_sql VARCHAR2(32767) := q'~
        CREATE OR REPLACE VIEW mca_project_standing AS
        SELECT TO_NUMBER(g.project_key) AS project_id, g.project_name,
               g.standing, g.meaning
        FROM TABLE(sem_match(
            'PREFIX proj: <https://example.org/mca/projects#>
             PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
             SELECT ?project_key ?project_name ?standing ?meaning WHERE {
                 ?project a ?class ;
                          proj:sourceID ?project_key ;
                          rdfs:label ?project_name .
                 FILTER (?class IN (proj:ProjectAtRisk, proj:DeliveredLate,
                                    proj:StatusConflict))
                 ?class rdfs:label ?standing ; rdfs:comment ?meaning .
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

SELECT standing, project_name, meaning
FROM mca_project_standing
ORDER BY standing, project_name;

-- 11c. The same questions without the ontology's reasoning.
-- Expect zeros: nothing in the data says "at risk" until the rules run.
DECLARE
    n_risk NUMBER;
    n_late NUMBER;
BEGIN
    EXECUTE IMMEDIATE REPLACE(q'~
        SELECT COUNT(*) FROM TABLE(sem_match(
            'PREFIX proj: <https://example.org/mca/projects#>
             SELECT ?project WHERE { ?project a proj:ProjectAtRisk }',
            sem_models('MCA_PLAN_KB'),
            NULL, NULL, NULL, NULL, NULL, NULL, NULL,
            __OWNER__, 'MCA_PLAN_NET'))~',
        '__OWNER__', dbms_assert.enquote_literal(USER)) INTO n_risk;
    EXECUTE IMMEDIATE REPLACE(q'~
        SELECT COUNT(*) FROM TABLE(sem_match(
            'PREFIX proj: <https://example.org/mca/projects#>
             SELECT ?project WHERE { ?project a proj:DeliveredLate }',
            sem_models('MCA_PLAN_KB'),
            NULL, NULL, NULL, NULL, NULL, NULL, NULL,
            __OWNER__, 'MCA_PLAN_NET'))~',
        '__OWNER__', dbms_assert.enquote_literal(USER)) INTO n_late;
    dbms_output.put_line('Projects at risk without inference: ' || n_risk);
    dbms_output.put_line('Projects delivered late without inference: ' || n_late);
END;
/

-- 11d. Check the reasoning against plain SQL. Expect zero difference rows.
-- The SQL below spells out every definition by hand: this is what the
-- ontology saves each report from repeating.
WITH task_facts AS (
    SELECT t.id AS task_id, t.project_id, t.milestone_id,
           CASE WHEN NVL(t.is_complete_yn, 'N') = 'Y' THEN 0 ELSE 1 END AS is_open,
           CASE WHEN TRUNC(t.end_date) > TRUNC(m.due_date) THEN 1 ELSE 0 END AS is_late,
           CASE WHEN NVL(t.is_complete_yn, 'N') <> 'Y'
                 AND TRUNC(t.end_date) < TRUNC(SYSDATE) THEN 1 ELSE 0 END AS is_overdue
    FROM eba_project_tasks t
    LEFT JOIN eba_project_milestones m ON m.id = t.milestone_id
), milestone_at_risk AS (
    SELECT DISTINCT milestone_id FROM task_facts
    WHERE milestone_id IS NOT NULL AND (is_late = 1 OR is_overdue = 1)
), project_facts AS (
    SELECT p.id AS project_id, s.code,
           CASE WHEN EXISTS (SELECT 1 FROM eba_project_milestones m
                             JOIN milestone_at_risk r ON r.milestone_id = m.id
                             WHERE m.project_id = p.id) THEN 1 ELSE 0 END AS has_ms_risk,
           CASE WHEN EXISTS (SELECT 1 FROM task_facts f
                             WHERE f.project_id = p.id AND f.is_overdue = 1)
                THEN 1 ELSE 0 END AS has_overdue,
           CASE WHEN EXISTS (SELECT 1 FROM task_facts f
                             WHERE f.project_id = p.id AND f.is_open = 1)
                THEN 1 ELSE 0 END AS has_open
    FROM eba_projects p
    LEFT JOIN eba_project_status s ON s.id = p.status_id
), sql_answer AS (
    SELECT project_id, 'Project at risk' AS standing FROM project_facts
    WHERE code IN ('ASSIGNED', 'IN-PROGRESS') AND (has_ms_risk = 1 OR has_overdue = 1)
    UNION ALL
    SELECT project_id, 'Delivered late' FROM project_facts
    WHERE code = 'COMPLETED' AND has_ms_risk = 1
    UNION ALL
    SELECT project_id, 'Status needs review' FROM project_facts
    WHERE code = 'COMPLETED' AND has_open = 1
), graph_answer AS (
    SELECT DISTINCT project_id, standing FROM mca_project_standing
)
SELECT COALESCE(s.project_id, g.project_id) AS project_id,
       COALESCE(s.standing, g.standing) AS standing,
       CASE WHEN s.project_id IS NULL THEN 'Only in graph'
            ELSE 'Only in SQL' END AS difference
FROM sql_answer s
FULL OUTER JOIN graph_answer g
    ON g.project_id = s.project_id AND g.standing = s.standing
WHERE s.project_id IS NULL OR g.project_id IS NULL;

-- 12. Clean up, in reverse order, to rerun from section 1 or section 7.
-- Run only the lines you need. Each statement is independent.
-- EXEC sem_apis.drop_inferred_graph('MCA_PLAN_INF', network_owner => USER, network_name => 'MCA_PLAN_NET');
-- DROP VIEW mca_project_standing;
-- DROP VIEW mca_projects_at_risk;
-- EXEC sem_apis.drop_rdf_graph('MCA_PLAN_KB', network_owner => USER, network_name => 'MCA_PLAN_NET');
-- EXEC sem_apis.drop_rdfview_graph('MCA_PLAN_FACTS', network_owner => USER, network_name => 'MCA_PLAN_NET');
-- DROP VIEW mca_rdf_tasks; DROP VIEW mca_rdf_milestones; DROP VIEW mca_rdf_projects;
-- DROP VIEW mca_milestone_review;
-- EXEC sem_apis.drop_rdfview_graph('MCA_PLAN_GRAPH', network_owner => USER, network_name => 'MCA_PLAN_NET');
-- EXEC sem_apis.drop_rdf_network(cascade => TRUE, network_owner => USER, network_name => 'MCA_PLAN_NET');
