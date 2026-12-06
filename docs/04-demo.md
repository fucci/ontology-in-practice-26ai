# Running the demo

About 15 minutes. The story: **late is not one thing**, and an ontology lets every tool, person and AI model
use the same meaning of it. Numbers below are for the day the sample was installed; on later days they move.

## 1. The problem (page 2, Schedule clashes)

The plain date check: a task that ends after its milestone's due date. It flags 10 tasks in 8 of the 12
projects. Point at the status column: 6 of those 8 projects are already Completed. "Late" here mixes live
risk with old history, and the report cannot tell them apart.

## 2. The ontology's answer (page 1, Late is not one thing)

The same 8 projects, split by the ontology's definitions:

- **Project at risk** (3): live work that needs attention now, each with the milestone and the task behind it.
- **Delivered late** (5): completed projects that slipped. History to learn from, not a risk to act on.
- **Status needs review** (2): marked Completed, but still with open tasks.

No table has any of these columns. Open `kit/projects.ttl` and show that each verdict is a few lines of
OWL; the database's OWL 2 RL reasoner applied them to the mapped tables.

## 3. One project, explained (page 3)

Pick **Train Developers**. It is both Delivered late and Status needs review: the reasoner shows each
conclusion with its meaning, next to the milestones and tasks that led to it.

## 4. The same question, three ways (pages 6, 7 and 8)

Ask each page: **"Which projects need attention now, and why?"** (the first chip on each page).

- **Page 6, Ask the Project** (raw tables): the model has to decide for itself what "attention" and "late"
  mean, from the dates. Its answer depends on what it decided; in testing it named only Migrate Legacy
  Applications, and a different model or run can decide differently. Open "How this was answered" to see
  the rule it made up.
- **Page 7, Ask the Ontology +** (ontology views): the three projects at risk and the two whose status
  needs review, each explained with the ontology's own definition. Click a citation number to see the
  item in the graph, or open its record. "How this was answered" shows that the query only read the
  `STANDING` column: the meaning was already agreed.
- **Page 8, Ask the Ontology (SPARQL)**: the same answer from the RDF graph. The query asks for
  `proj:ProjectAtRisk`, a class no table stores; Oracle infers it at query time with OWL 2 RL.

That contrast is the point of the demo.

## 5. More questions to try

Each page has chips under the question box (they add the question; **Clear** empties the box) and
suggested questions in the left pane. Good ones:

| Question | Where | What to point out |
|---|---|---|
| Who owns the overdue and late tasks, and on which projects? | 7 | People come from the Who's Who pane; each task is cited. |
| Which milestones are at risk, and which tasks put them at risk? | 7, 8 | A milestone at risk follows from a late *or* overdue task. |
| Which projects cost more than their budget? | 6, 7 | Budget is plain data, not meaning: both pages answer it well. |
| Which completed projects were delivered late, and which milestones slipped? | 7, 8 | History, kept apart from risk. |
| Which tasks are overdue, and which milestones do they hold up? | 8 | Overdue means open past its end date, even when the plan was on time. |

Switch the model picker to compare models on the same question. Follow-up questions keep the
conversation: on pages 7 and 8, select an answer, then ask a follow-up.

## 6. Grounded answers and meaning search (pages 4 and 5)

- **Page 4, Ask the ontology**: the model gets only the ontology's definitions and the reasoner's
  conclusions as its grounding, shown on the page.
- **Page 5, Meaning search**: try "work that slipped but is already finished". Vector search finds
  delivered-late projects and their definitions without the word "late".

## 7. Change a word, not the SQL

In kit section 8b, change `"Project at risk"@en` to `"Needs attention"@en`, run the clean-up for
`MCA_PLAN_INF`, `MCA_PROJECT_STANDING`, `MCA_PROJECTS_AT_RISK` and `MCA_PLAN_KB`, and rerun sections 8a to
11b. `MCA_PROJECT_STANDING` now says "Needs attention", and no query changed: the wording comes from the
ontology. (The app's pages also name the classes in a few tiles, filters and prompts, in `app/setup.sql`,
`app/ask-setup.sql` and `app/build/gen_pages.py`, so for the app you would rename them there too.)

## 8. Reset between demos (page 10, Clean up)

Page 10 shows how many conversations and questions each Ask page holds. Delete one page's conversations,
or all of them with the question log, so the next audience starts from empty lists. Each button asks you
to confirm, and deletes for every user; the ontology, the conclusions and the project data are not touched.

