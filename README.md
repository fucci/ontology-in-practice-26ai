# Ontology in Practice on Oracle AI Database 26ai

**Late is not one thing.** A runnable demo of an ontology working inside Oracle AI Database 26ai
(Autonomous, Serverless) and Oracle APEX, on the APEX "Project Data" sample.

A plain date check calls 8 of 12 sample projects "late". Most of them finished weeks ago. A small
OWL ontology names what "late" means (a late task, an overdue task, a milestone at risk, a project at
risk, a project delivered late, a status that needs review), and the database works out which projects
need attention now and which are history: 3 at risk, 5 delivered late, 2 whose status needs review.
No table has an "at risk" column; every conclusion comes from the definitions in `projects.ttl`.

An APEX app then shows it working, and lets you ask questions in plain English three ways, side by side:

| Page | What it shows |
|---|---|
| 1 Late is not one thing | The basic demo: the date check against the ontology's verdicts, with the task behind each risk. |
| 2 Schedule clashes | The plain date check as an interactive report. |
| 3 Explain a project | Every conclusion the reasoner drew about one project, its milestones and tasks. |
| 4 Ask the ontology | A Generative AI model answers from the ontology's definitions and conclusions only, and shows its grounding. |
| 5 Meaning search | Vector search over definitions, conclusions, tasks and comments. |
| 6 Ask the Project | Chat over the raw `EBA_PROJECT*` tables: no ontology. The baseline. |
| 7 Ask the Ontology + | The model writes SQL over ontology views that carry the reasoner's conclusions. Cited answer, graph of the cited items, saved conversations, "How this was answered". |
| 8 Ask the Ontology (SPARQL) | The model writes SPARQL over the RDF graph, run with OWL 2 RL inference. |
| 9 Ontology record | One project, milestone, task, person or comment, and what the ontology concludes about it. |
| 10 Clean up | Counts of saved conversations per Ask page, and confirm-first buttons to delete them (per page, or all with the question log). |

Ask pages 6 and 7 "Which projects need attention now, and why?" and compare: over the raw tables the
model has to invent its own meaning of "late"; over the ontology it uses the agreed one.

## What is in this repository

```
kit/                     The starter kit: the ontology, the mappings and the SQL you run section by section
  projects.ttl             The ontology (OWL, Turtle)
  project-mapping.ttl      R2RML: how tasks, milestones and projects link
  project-facts-mapping.ttl  R2RML: names, dates, status and progress
  project-review.sql       Everything you run, in numbered sections (the .ttl files are embedded)
  README.md                The kit walkthrough, with the expected result of every section
app/
  setup.sql                Views over the inferred graph, meaning search tables, the package behind pages 1-5
  ask-setup.sql            The three question routes and what pages 6-9 show
  apexlang/                The APEX application, as APEXlang source (APEX 26.2)
  build/gen_pages.py       Regenerates pages 1-5 of the APEXlang source
docs/
  01-ontology-rdf-owl-in-26ai.md   What the database and APEX bring, and how this demo uses each piece
  02-configure.md                  Oracle Java, grants, Generative AI and vector services
  03-install.md                    Step by step install
  04-demo.md                       How to run the demo, with questions to ask and what to point out
```

No data is included. You install the Project Data sample from APEX (SQL Workshop > Utilities > Sample
Datasets), and you connect your own Generative AI and vector services.

## Quick start

1. Configure the database and the APEX workspace: [docs/02-configure.md](docs/02-configure.md).
2. Install the sample data, run the kit, the two setup scripts, and import the app:
   [docs/03-install.md](docs/03-install.md).
3. Run the demo: [docs/04-demo.md](docs/04-demo.md).

## Requirements

- Oracle Autonomous AI Database 26ai (Serverless), with Oracle Java enabled (an ADMIN step).
- Oracle APEX 26.2 and SQLcl 26.x to import the APEXlang source.
- For pages 4 to 8: an APEX Generative AI service (tested with OCI Generative AI and Gemini 2.5 Flash;
  Llama 4 Scout also works, less reliably on SPARQL). For page 5: an APEX vector provider (tested with
  OCI Cohere Embed v4).

## How the question answering stays honest

On pages 6 to 8 the model never reads the data. It is given a short profile (the tables or classes and
what they mean), writes read-only queries, and words an answer from the rows those queries return. Every
query is checked before it runs (one SELECT, only that page's tables, no PL/SQL or other schemas); a failed
query gets one correction; and any item the answer cites that is not in the rows gets one rewrite. Each
question is kept in `MCA_ASK_QUESTION` with its profile, queries, rows and timings, and the page shows
"How this was answered".

## Credits

Pages 6 to 8 are adapted from CaseWeave, the author's earlier APEX app for ontology question answering
over case evidence: its "Ask the case", "Ask the Ontology+" and "Ask the Ontology (SPARQL)" pages, and the
query-checking and citation method behind them.

## Licence

MIT: see [LICENSE](LICENSE).

