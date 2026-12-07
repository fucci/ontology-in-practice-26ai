-- MCA | Ontology demo app: the object list at the end of page 14, Ontology Explained.
-- Run after ai-ops-setup.sql, setup.sql and ask-setup.sql. Re-runnable.
-- One row per MCA_ object in the schema, live from the data dictionary, with its group and purpose.
-- Indexes, partitions and LOBs are left out: they belong to the tables listed.
set define off
create or replace view mca_object_guide as
with known(object_name, grp, purpose, decided_by) as (
  select j.n, j.g, j.p, j.d from json_table(q'~[
   {"n":"MCA_PROJECT_STANDING","d":"Kit section 11b, using the meanings in projects.ttl","g":1,"p":"Where each project stands: at risk, delivered late, or status needs review. Page 1."},
   {"n":"MCA_PROJECTS_AT_RISK","d":"Kit section 11a, using the meanings in projects.ttl","g":1,"p":"Each project at risk, with the task and milestone behind it. Page 1."},
   {"n":"MCA_ONTOLOGY_FACTS","d":"App (setup.sql), using the meanings in projects.ttl","g":1,"p":"Every conclusion about every project, milestone and task. Page 3."},
   {"n":"MCA_ONTOLOGY_CLASSES","d":"App (setup.sql), using the meanings in projects.ttl","g":1,"p":"The ontology's own words: each class and what it means. Page 3."},
   {"n":"MCA_MILESTONE_REVIEW","d":"Kit section 3, using the links in project-mapping.ttl","g":1,"p":"The plain date check, read through the graph but with no reasoning. Page 2."},
   {"n":"MCA_QA_PROJECT","d":"App (ask-setup.sql), using the meanings in projects.ttl","g":1,"p":"Projects with their standing, budget and costs. Page 7."},
   {"n":"MCA_QA_MILESTONE","d":"App (ask-setup.sql), using the meanings in projects.ttl","g":1,"p":"Milestones, and whether each is at risk. Page 7."},
   {"n":"MCA_QA_TASK","d":"App (ask-setup.sql), using the meanings in projects.ttl","g":1,"p":"Tasks, and whether each is late or overdue. Page 7."},
   {"n":"MCA_QA_PERSON","d":"App (ask-setup.sql), using the meanings in projects.ttl","g":1,"p":"People, with the projects they lead and their late work. Page 7."},
   {"n":"MCA_QA_CONCLUSION","d":"App (ask-setup.sql), using the meanings in projects.ttl","g":1,"p":"One row for each conclusion the reasoner drew. Page 7."},
   {"n":"MCA_QA_CLASS","d":"App (ask-setup.sql), using the meanings in projects.ttl","g":1,"p":"The classes and their meanings, for the AI model to use. Page 7."},
   {"n":"MCA_QA_COMMENT","d":"App (ask-setup.sql)","g":1,"p":"Project comments, linked to their project. Page 7."},
   {"n":"MCA_ASK_CONCLUSION","d":"App (ask-setup.sql), using the meanings in projects.ttl","g":2,"p":"A stored copy of the conclusions, so the page 7 views answer quickly. Refreshed when you ask on page 7 or 8."},
   {"n":"MCA_ASK_CLASS","d":"App (ask-setup.sql), using the meanings in projects.ttl","g":2,"p":"A stored copy of the classes and their meanings, for the same reason."},
   {"n":"MCA_MEANING_INDEX","d":"App (setup.sql), using the meanings in projects.ttl","g":2,"p":"Definitions, conclusions, tasks and comments with their vectors. Page 5."},
   {"n":"MCA_RDF_PROJECTS","d":"Kit section 7, to feed project-facts-mapping.ttl","g":3,"p":"Project names and status, read from the EBA_ tables for the graph."},
   {"n":"MCA_RDF_MILESTONES","d":"Kit section 7, to feed project-facts-mapping.ttl","g":3,"p":"Milestone names and due dates, read from the EBA_ tables for the graph."},
   {"n":"MCA_RDF_TASKS","d":"Kit section 7, to feed project-facts-mapping.ttl","g":3,"p":"Task names, end dates and progress, read from the EBA_ tables for the graph."},
   {"n":"MCA_ASK_CONVERSATION","d":"App (ask-setup.sql)","g":4,"p":"Saved conversations on pages 6 to 8."},
   {"n":"MCA_ASK_TURN","d":"App (ask-setup.sql)","g":4,"p":"The questions and answers in each conversation."},
   {"n":"MCA_ASK_QUESTION","d":"App (ask-setup.sql)","g":4,"p":"Every question asked, with its queries, rows and answer."},
   {"n":"MCA_MEANING_SEARCH","d":"App (setup.sql)","g":4,"p":"The latest search of each session on page 5."},
   {"n":"MCA_QA_PEOPLE_BASE","d":"App (ask-setup.sql)","g":4,"p":"The list of people behind MCA_QA_PERSON."},
   {"n":"MCA_QA_NODE","d":"App (ask-setup.sql)","g":4,"p":"The items drawn in the graph picture on pages 7 and 8."},
   {"n":"MCA_QA_EDGE","d":"App (ask-setup.sql)","g":4,"p":"The links drawn in the graph picture on pages 7 and 8."},
   {"n":"MCA_ONTOLOGY_DEMO","d":"App (setup.sql)","g":4,"p":"The code behind pages 4 and 5."},
   {"n":"MCA_ASK","d":"App (ask-setup.sql)","g":4,"p":"The code that answers questions on pages 6 to 8."},
   {"n":"MCA_ONT_DIALOG","d":"App (ask-setup.sql)","g":4,"p":"The code that shows conversations, answers and records on pages 6 to 10."},
   {"n":"MCA_OBJECT_GUIDE","d":"App (explain-setup.sql)","g":4,"p":"This list."},
   {"n":"MCA_AI_CALL","d":"App (ai-ops-setup.sql)","g":5,"p":"One row for each AI call or database step."},
   {"n":"MCA_AI_REQUEST","d":"App (ai-ops-setup.sql)","g":5,"p":"One row for each question, search or index rebuild."},
   {"n":"MCA_AI_PRICE","d":"App (ai-ops-setup.sql)","g":5,"p":"The price of each model. Page 13."},
   {"n":"MCA_AI_BUDGET","d":"App (ai-ops-setup.sql)","g":5,"p":"The monthly AI budget. Page 13."},
   {"n":"MCA_AI_CALL_V","d":"App (ai-ops-setup.sql)","g":5,"p":"The call log with names and estimated cost. Page 12."},
   {"n":"MCA_AI_OPS_CALLS_V","d":"App (ai-ops-setup.sql)","g":5,"p":"The calls that match the page 11 filters."},
   {"n":"MCA_AI_OPS_REQUESTS_V","d":"App (ai-ops-setup.sql)","g":5,"p":"The requests that match the page 11 filters."},
   {"n":"MCA_AI_LOG","d":"App (ai-ops-setup.sql)","g":5,"p":"The code every AI call goes through: it times, counts and logs."},
   {"n":"MCA_AI_OPS","d":"App (ai-ops-setup.sql)","g":5,"p":"The code behind the AI Operations pages."},
   {"n":"MCA_DASHBOARD","d":"App (dashboard-setup.sql)","g":4,"p":"The code behind page 15, the opening dashboard. It reads only the EBA_ project tables."}
  ]~', '$[*]' columns (n varchar2(128) path '$.n', g number path '$.g', p varchar2(400) path '$.p', d varchar2(200) path '$.d')) j
), o as (
  select object_name, object_type, substr(object_name, instr(object_name, '#') + 1) short_name
    from user_objects
   where object_name like 'MCA\_%' escape '\' and object_type in ('TABLE', 'VIEW', 'PACKAGE', 'PROCEDURE', 'TRIGGER', 'SEQUENCE')
)
select g.grp group_no,
       case g.grp when 1 then '1. The ontology''s answers' when 2 then '2. Stored copies for speed' when 3 then '3. Feeds into the graph'
                  when 4 then '4. The app''s own tables, views and code' when 5 then '5. AI Operations'
                  when 6 then '6. Oracle''s RDF network' else '7. Other' end group_name,
       g.object_name, initcap(g.object_type) object_type,
       case g.object_type when 'TABLE' then 'Stored' when 'VIEW' then 'Worked out when read' else 'No data' end holds_data,
       g.purpose, g.decided_by
  from (select o.object_name, o.object_type,
               case when o.object_name like '%#%' then 6 else nvl(k.grp, 7) end grp,
               case when o.object_name not like '%#%' then nvl(k.purpose, 'Not described yet.')
                    when o.object_type = 'TRIGGER' then 'Oracle keeps the network''s own tables consistent.'
                    when o.object_type = 'SEQUENCE' then 'Numbers the network''s internal records.'
                    when o.object_type = 'PROCEDURE' then 'Internal Oracle code for the network.'
                    when o.short_name = 'RDF_LINK$' then 'The graph itself: every stored triple, including the reasoner''s conclusions.'
                    when o.short_name = 'RDF_VALUE$' then 'The text of every name, address and value used in the triples.'
                    when o.short_name like 'RDF_RR$%' then 'Details of a .ttl mapping loaded by the kit.'
                    when o.short_name = 'RDF_CRS_URI$' then 'Map coordinate systems. Not used by this demo.'
                    when regexp_like(o.short_name, '^(RDF|SEM)I_') then 'The inferred graph: what the reasoner concluded.'
                    when regexp_like(o.short_name, '^(RDF|SEM)R_') then 'The rules of ' || substr(o.short_name, 6)
                         || case when o.short_name like '%OWL2RL' then ', the rulebase this demo uses.' else '. Comes with every network; not used here.' end
                    when regexp_like(o.short_name, '^(RDF|SEM)[MTP]_MCA_PLAN_KB') then 'Oracle''s view of the knowledge graph: the ontology and the facts.'
                    when regexp_like(o.short_name, '^(RDF|SEM)[MTP]_MCA_PLAN_GRAPH') then 'Oracle''s view of the links mapped by project-mapping.ttl.'
                    when regexp_like(o.short_name, '^(RDF|SEM)[MTP]_MCA_PLAN_FACTS') then 'Oracle''s view of the facts mapped by project-facts-mapping.ttl.'
                    else 'Oracle''s own bookkeeping for the network.' end purpose,
               case when o.object_name not like '%#%' then nvl(k.decided_by, 'Not described yet.')
                    when o.short_name like 'RDF_RR$%' then 'Oracle, when kit sections 2 and 7 map the tables'
                    when regexp_like(o.short_name, '^(RDF|SEM)[MTP]_MCA_PLAN_GRAPH') then 'Oracle, when kit section 2 applies project-mapping.ttl'
                    when regexp_like(o.short_name, '^(RDF|SEM)[MTP]_MCA_PLAN_FACTS') then 'Oracle, when kit section 7 applies project-facts-mapping.ttl'
                    when regexp_like(o.short_name, '^(RDF|SEM)[MTP]_MCA_PLAN_KB') or o.short_name like 'SDO_RDF%'
                         then 'Oracle, when kit section 8a creates the knowledge graph'
                    when regexp_like(o.short_name, '^(RDF|SEM)I_') or o.short_name like 'RDF_RI_SHAD%'
                         then 'Oracle, when kit section 10 runs the reasoner'
                    else 'Oracle, when kit section 1 creates the network' end decided_by
          from o left join known k on k.object_name = o.object_name) g;
