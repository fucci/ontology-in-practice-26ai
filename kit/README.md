# Project milestones starter kit

MCA | Ontologies in Practice, Part 4. For Oracle Autonomous AI Database 26ai
(Serverless) with an APEX workspace. The examples call its schema **MCA_DEMO**: use your own.

**The story: late is not one thing.** A task can be late against the plan, a
project can have been delivered late, an open task can be overdue today, and a
project marked Completed can still have open work. The APEX sample's own
completed-projects view already counts lateness differently from a simple date
check. This kit names each meaning once, in `projects.ttl`, and lets the database
work out which projects need attention now and which are history.

## What is in the kit

| File | What it does | Used by |
|---|---|---|
| `projects.ttl` | The ontology: what a project, milestone and task are, live and completed projects, open and done tasks, the two agreed date rules, and what follows (Late task, Overdue task, Milestone at risk, Project at risk, Delivered late, Status needs review). | Section 8b loads it, section 10 reasons with it |
| `project-mapping.ttl` | Which sample IDs link a task to its milestone and project, and a milestone to its project. | Section 2 (RDF view) |
| `project-facts-mapping.ttl` | Names, dates, project status and task progress. | Section 7 (second RDF view) |
| `project-review.sql` | Everything you run, in numbered sections. | You |

## 1. Once, as ADMIN

Run these in Database Actions > SQL, signed in as ADMIN.

```sql
-- RDF query functions (SEM_MATCH, UPDATE_RDF_GRAPH) need Oracle Java on Serverless.
BEGIN
   DBMS_CLOUD_ADMIN.ENABLE_FEATURE(feature_name => 'JAVAVM');
END;
/
```

Then restart the database from the OCI console (Autonomous AI Database details >
More actions > Restart). Java finishes installing after the restart. Check it:

```sql
SELECT status, version FROM DBA_REGISTRY WHERE comp_id = 'JAVAVM';  -- expect VALID
```

Give MCA_DEMO what the RDF quick start asks for:

```sql
GRANT CREATE VIEW TO MCA_DEMO;
ALTER USER MCA_DEMO QUOTA UNLIMITED ON DATA;
```

To use Database Actions as MCA_DEMO, REST-enable the user: Database Actions >
Administration > Database Users > MCA_DEMO > Enable REST. (You can skip this and use
APEX SQL Workshop instead, see step 3.)

## 2. Install the sample data (as MCA_DEMO, in APEX)

1. Sign in to the MCA_DEMO APEX workspace.
2. SQL Workshop > Utilities > Sample Datasets.
3. Find **Project Data**, choose English, and Install (or Open, if already installed).
4. SQL Workshop > Object Browser: you should see `EBA_PROJECTS`,
   `EBA_PROJECT_STATUS`, `EBA_PROJECT_MILESTONES` and `EBA_PROJECT_TASKS` (plus
   to-dos, links and comments, which this kit does not use). Pick a task and follow
   its `MILESTONE_ID` to the milestone, then `PROJECT_ID` to the project.

The sample's dates are set relative to the day you install it: some projects
finished weeks ago, two are in progress and one starts in a couple of weeks. The
counts below are for the day of install. Reinstall the sample to get them again.

## 3. Where to run the SQL

- **Recommended:** Database Actions > SQL, signed in as MCA_DEMO. Paste one section at
  a time and use Run Script (F5), so the `/` lines are understood. DBMS output appears
  in its own tab.
- **Alternative:** APEX SQL Workshop > SQL Commands. Run one statement or one
  `BEGIN ... END;` block at a time, and leave out the line with the single `/`.

## 4. Part one: the clash report (sections preflight to 6)

| Section | Expect |
|---|---|
| Preflight | No rows, no error. An error means a table or column name differs. |
| 1 | Creates the private RDF network `MCA_PLAN_NET`. |
| 2 | Creates the RDF view `MCA_PLAN_GRAPH` from `project-mapping.ttl`. |
| 3 | Creates the view `MCA_MILESTONE_REVIEW`. |
| 4 | The clash list: 10 tasks in 8 projects, up to 6 days late. Look at the status column: 6 of the 8 projects are already Completed. |
| 5 | Zero rows: the graph and plain SQL agree. |
| 6 | Tasks missing a date or a valid link, or that end before they start: 3 rows. |

Up to here only the mapping is used. The ontology has not done anything yet, and a
plain date check calls 8 of 12 projects late, most of them long finished.

## 5. Part two: let the ontology do some work (sections 7 to 11)

| Section | What happens |
|---|---|
| 7 | Three helper views and a second RDF view `MCA_PLAN_FACTS` add names, dates, project status and whether each task is done. |
| 8a | Creates a stored RDF graph `MCA_PLAN_KB`. |
| 8b | Loads `projects.ttl` into it. |
| 8c | Copies the mapped facts from both RDF views into it. |
| 9a | Rule 1: a task that ends after its milestone's due date "finishes after" it. |
| 9b | Rule 2: a task whose scheduled end is before today is past its scheduled end. The DBMS output shows the review date. |
| 10 | Creates the inferred graph `MCA_PLAN_INF` with the OWL 2 RL rulebase. |
| 11a | `MCA_PROJECTS_AT_RISK`: 3 projects, each with the reason (Late task or Overdue task), the milestone and the task. |
| 11b | `MCA_PROJECT_STANDING`: 3 Project at risk, 5 Delivered late, 2 Status needs review (Train Developers is both). |
| 11c | The same questions without reasoning. The DBMS output says 0 and 0. |
| 11d | Zero rows: the reasoning matches a plain SQL check of every definition. |

**Why the .ttl files matter.** No table has an "at risk" column. The database works
out each conclusion from the definitions in `projects.ttl`:

- A task that finishes after its milestone is a **Late task**.
- An open task past its scheduled end is an **Overdue task**. This catches a task
  that was on time by the plan but has not been finished.
- A milestone with a late or overdue task is a **Milestone at risk**.
- An Assigned or In-progress project with a milestone at risk, or with overdue work,
  is a **Project at risk**.
- A Completed project with a milestone at risk was **Delivered late**: history to
  learn from, not a risk to act on.
- A Completed project that still has open tasks has a **Status needs review**.

Two things stay in SQL on purpose: the date comparisons in section 9 (OWL 2 RL cannot
compare dates) and the mapping of status codes in section 7. Everything else is
reasoning. Section 11c shows that without the definitions the same questions return
nothing, and section 11d shows how much plain SQL it takes to say the same thing by
hand. The wording in the reports also comes from the ontology, not from SQL.

**Try this.** In section 8b, change `"Project at risk"@en` to `"Needs attention"@en`.
Run the clean-up for `MCA_PLAN_INF`, `MCA_PROJECT_STANDING`, `MCA_PROJECTS_AT_RISK`
and `MCA_PLAN_KB`, then rerun 8a to 11b. The report's wording changes without any change to the SQL.

## 6. Show it in APEX

1. App Builder > Create > New Application. Add an Interactive Report page on
   `MCA_MILESTONE_REVIEW` ("Schedule clashes"), one on `MCA_PROJECTS_AT_RISK`
   ("Projects at risk") and one on `MCA_PROJECT_STANDING` ("Where every project
   stands").
2. Optional: with a Generative AI Service enabled for App Builder, open APEX
   Assistant in the Code Editor for a region's SQL query and ask it to order the
   clashes by days late with both dates visible.

## 7. Rerunning and troubleshooting

- Each create step fails if its object already exists. Use the commented lines in
  section 12 to drop what you need, in the order shown, then rerun.
- After rerunning 8c or 9, drop and re-create the inferred graph (section 10).
- To review on a later day, rerun 9b and then section 10. Tasks only ever become past
  their end, so nothing needs removing first.
- An error mentioning Java on a SEM_MATCH or UPDATE_RDF_GRAPH call means Oracle Java
  is not enabled yet (step 1).
- If section 4 is empty and no open task is past its end, section 11a is empty too.
  That is a valid result.

## What has been tested

The whole kit, preflight to section 11d, was run on 6 December 2026 on Oracle
Autonomous AI Database 26ai (23.26.4) with APEX 26.2, in a workspace schema, on the
day the Project Data sample was installed. Every section completed and returned the
results in the tables above: 10 clashes in section 4, 3 tasks in section 6, 4 rows
for 3 projects in 11a, 10 standings in 11b, 0 and 0 in 11c, and zero differences in
5 and 11d.

Two lessons from that run are already in the script:

- `UPDATE_RDF_GRAPH` names its source graphs `match_rdf_graphs`.
- Section 8c copies each RDF view on its own. Passing both views in one call
  copied only the first, so the knowledge graph had no names, dates or statuses and
  the reasoning found nothing.

- Sections 2 and 7 add your schema to each table name in the mappings. Without it,
  an APEX page that reads `MCA_MILESTONE_REVIEW` fails with ORA-00942, because the
  RDF view looks for the tables in the web server's schema, not yours.

When you write your own `SEM_MATCH` queries, pass the network owner as a literal
(your schema name in quotes, e.g. `'MCA_DEMO'`), not `USER`. The views in sections 3 and 11 already do this for you.
