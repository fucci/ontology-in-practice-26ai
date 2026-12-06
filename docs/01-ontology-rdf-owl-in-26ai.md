# Ontologies, RDF and OWL in Oracle AI Database 26ai and APEX

This page explains the pieces the demo uses, what each one does, and where it appears in this repository.

## The idea in one paragraph

An **ontology** writes down what the words in a domain mean, once, in a form a machine can apply. Here the
words are about projects: what a *late task* is, when a *milestone is at risk*, and why a finished project
that slipped is *history to learn from* rather than *a risk to act on*. The ontology is a file
(`kit/projects.ttl`) in **OWL**, the W3C Web Ontology Language, written in the **Turtle** syntax of **RDF**.
The database maps the existing tables to RDF without copying them, loads the ontology next to them, and lets
a **reasoner** derive every conclusion the definitions imply. SQL, SPARQL, APEX pages and AI models then
read those conclusions instead of each inventing their own meaning of "late".

## What Oracle AI Database 26ai provides

All of this is built in, under the RDF Graph feature (package `SEM_APIS`). Nothing is installed.

| Capability | What it does | In this demo |
|---|---|---|
| RDF network | A schema-private store for RDF graphs. | `MCA_PLAN_NET`, kit section 1 (`SEM_APIS.CREATE_RDF_NETWORK`). |
| RDF views (R2RML) | Presents relational tables as an RDF graph, live, with no copy. The mapping is a standard W3C R2RML file. | `MCA_PLAN_GRAPH` from `project-mapping.ttl` (section 2) and `MCA_PLAN_FACTS` from `project-facts-mapping.ttl` (section 7), via `SEM_APIS.CREATE_RDFVIEW_GRAPH`. |
| Stored RDF graphs and SPARQL UPDATE | A graph you can load Turtle into and change with SPARQL 1.1 Update. | `MCA_PLAN_KB` (section 8): the ontology plus the mapped facts, via `SEM_APIS.CREATE_RDF_GRAPH` and `SEM_APIS.UPDATE_RDF_GRAPH`. |
| OWL 2 RL reasoning | Builds an *inferred graph*: every triple the ontology's definitions imply, kept as an index. | `MCA_PLAN_INF` (section 10), `SEM_APIS.CREATE_INFERRED_GRAPH` with the `OWL2RL` rulebase. |
| SPARQL inside SQL | `SEM_MATCH` runs a SPARQL query as a table function, with or without inference, so its rows join to ordinary tables and views. | The views `MCA_PROJECTS_AT_RISK`, `MCA_PROJECT_STANDING` (section 11) and `MCA_ONTOLOGY_FACTS` (`app/setup.sql`); page 8's questions. |
| AI Vector Search | `VECTOR` columns and `VECTOR_DISTANCE`, so text can be found by meaning. | Page 5, table `MCA_MEANING_INDEX`. |

What the ontology says, in plain words (all of it is in `projects.ttl`):

- A task that finishes after its milestone is a **Late task**.
- An open task past its scheduled end is an **Overdue task**.
- A milestone with a late or overdue task is a **Milestone at risk**.
- An Assigned or In-progress project with a milestone at risk, or with overdue work, is a **Project at risk**.
- A Completed project with a milestone at risk was **Delivered late**: history, not a risk.
- A Completed project that still has open tasks has a **Status needs review**.

Two things stay in SQL on purpose: comparing dates (OWL 2 RL does not compare dates, so section 9 adds
"finishes after" and "past its scheduled end" with two small SPARQL updates) and mapping the sample's
status codes to the ontology's statuses (section 7). Everything else is reasoning, and the labels and
definitions shown in the reports come from the ontology too: rename a class in the `.ttl`, rerun, and
every report uses the new word with no SQL change (kit README, "Try this").

### Why Oracle Java must be on

On Autonomous AI Database, `SEM_MATCH` and `UPDATE_RDF_GRAPH` run on Oracle Java (OJVM), which is off by
default. Turning it on is a one-off ADMIN step plus a restart: see [02-configure.md](02-configure.md).

## What APEX provides

| Capability | In this demo |
|---|---|
| Generative AI services (Workspace Utilities) and `APEX_AI.GENERATE` | Pages 4, 6, 7 and 8 call the model through the workspace service. Credentials stay in the workspace, never in the app. |
| Vector providers and `APEX_AI.GET_VECTOR_EMBEDDINGS` | Page 5 embeds definitions, conclusions, tasks and comments, and each search. |
| APEXlang | The whole app is plain-text source (`app/apexlang`), validated and imported with SQLcl. |
| Ajax callbacks, dynamic content regions, modal dialogs | Pages 7 and 8 are single-page assistants calling one PL/SQL package; page 9 is the record dialog. |

## Three ways to ask a question (pages 6, 7 and 8)

All three follow one pattern: **the database finds the facts; the model only translates.**

1. The model gets a short profile of the data (tables or classes, what they mean, today's date) and the
   question, and writes up to three read-only queries as JSON.
2. Each query is checked before it runs: one `SELECT`, only that page's tables, no PL/SQL, packages,
   dictionary views or other schemas (SPARQL: `SELECT` only, no `SERVICE`, `FROM` or updates).
3. The query runs; a failed one goes back to the model once with its error.
4. The model words the answer from the rows only, citing items as `[p4]` (project), `[m7]` (milestone),
   `[t18]` (task), `[h3]` (person), `[c2]` (comment). Any cited item that is not in the rows triggers one
   rewrite.
5. Everything is stored in `MCA_ASK_QUESTION` and shown under "How this was answered".

What differs is what the model writes its queries against:

| Page | Queries over | What the model has to know |
|---|---|---|
| 6 Ask the Project | The raw `EBA_PROJECT*` tables. | Everything: it decides for itself what "late" or "at risk" means, and two models (or two runs) can decide differently. |
| 7 Ask the Ontology + | Views `MCA_QA_PROJECT`, `MCA_QA_MILESTONE`, `MCA_QA_TASK`, `MCA_QA_PERSON`, `MCA_QA_CONCLUSION`, `MCA_QA_CLASS`, `MCA_QA_COMMENT`, whose rows already carry the reasoner's conclusions (`STANDING`, `IS_LATE_TASK`, ...). | Only which column holds the agreed meaning. |
| 8 Ask the Ontology (SPARQL) | The RDF graph `MCA_PLAN_KB`, run through `SEM_MATCH` with OWL 2 RL inference. | The ontology's classes and properties. People, budgets and costs are not in the graph yet, and the page says so. |

The point of the demo is the difference between pages 6 and 7 on the same question.
