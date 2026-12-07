# Install

Order matters: sample data, kit, `ai-ops-setup.sql`, `setup.sql`, `ask-setup.sql`, `explain-setup.sql`,
`dashboard-setup.sql`, then the app. Do [02-configure.md](02-configure.md)
first. The examples call your schema `MCA_DEMO`.

## 1. The sample data (APEX)

1. Sign in to your APEX workspace.
2. SQL Workshop > Utilities > Sample Datasets.
3. Find **Project Data**, choose English, and Install.
4. Check in SQL Workshop > Object Browser that you have `EBA_PROJECTS`, `EBA_PROJECT_STATUS`,
   `EBA_PROJECT_MILESTONES`, `EBA_PROJECT_TASKS` and `EBA_PROJECT_COMMENTS`.

The sample's dates are set relative to the day you install it, so the numbers in the kit README and in
[04-demo.md](04-demo.md) hold on install day. Reinstall the sample to get them again later.

## 2. The kit (`kit/project-review.sql`)

Run it as `MCA_DEMO`, one section at a time, from preflight to section 11, in Database Actions > SQL
(Run Script, F5) or SQLcl. The `.ttl` files are already embedded in the script; you do not upload them.

`kit/README.md` lists what every section should return. In short, on install day:

- Section 4, the plain date check: 10 clashing tasks in 8 projects, 6 of them already Completed.
- Section 11b, the ontology's verdict: 3 Project at risk, 5 Delivered late, 2 Status needs review.
- Sections 5 and 11d: zero differences between the reasoning and a hand-written SQL check.

The kit creates the RDF network `MCA_PLAN_NET`, the RDF views `MCA_PLAN_GRAPH` and `MCA_PLAN_FACTS`, the
graph `MCA_PLAN_KB`, the inferred graph `MCA_PLAN_INF`, and the views `MCA_MILESTONE_REVIEW`,
`MCA_PROJECTS_AT_RISK` and `MCA_PROJECT_STANDING`.

## 3. The app's database objects

Still as `MCA_DEMO`, from the `app` folder:

```
sql MCA_DEMO@<your_service>
@ai-ops-setup.sql
@setup.sql
@ask-setup.sql
@explain-setup.sql
@dashboard-setup.sql
```

- `ai-ops-setup.sql`: tables `MCA_AI_*`, package `MCA_AI_LOG` (every AI call goes through it, so run this first)
  and package `MCA_AI_OPS` (pages 11 to 13).
- `setup.sql`: views `MCA_ONTOLOGY_FACTS` and `MCA_ONTOLOGY_CLASSES` over the inferred graph, tables
  `MCA_MEANING_INDEX` and `MCA_MEANING_SEARCH`, package `MCA_ONTOLOGY_DEMO` (pages 1 to 5).
- `ask-setup.sql`: tables `MCA_ASK_*`, views `MCA_QA_*`, packages `MCA_ASK` (the three question routes)
  and `MCA_ONT_DIALOG` (what pages 6 to 10 show). It ends by listing the objects: all should be VALID.
- `explain-setup.sql`: view `MCA_OBJECT_GUIDE`, the object list on page 14.
- `dashboard-setup.sql`: package `MCA_DASHBOARD` (page 15, the opening dashboard). It reads only the `EBA_` tables.

All five scripts are re-runnable. If `setup.sql` says a table already exists, that is fine: it keeps the table.

**Upgrading an earlier install:** run all five scripts again, then import the app again. Your conversations are kept.

## 4. The APEX application

In SQLcl, connected as `MCA_DEMO`, from the repository folder:

```
apex validate -input app/apexlang
apex import -input app/apexlang -id 380 -workspace <YOUR_WORKSPACE> -schema MCA_DEMO
```

Any free application id works. If you choose another, change `380` in `ensure_session` in
`app/ask-setup.sql`: it is only used when you call the question routes from SQL, outside the app.

Page 14 shows a query to paste into SQL Commands, with `MCA_DEMO` as the owner of the RDF network. If your schema has
another name, use that name when you run it. To change the page itself, set `parsingSchema` in
`app/apexlang/application.apx`, run `python3 app/build/gen_explained_page.py app/apexlang kit`, and import again.

The app signs in with APEX accounts. Pages 11 to 13 open only for workspace administrators. Create a workspace user (Administration > Manage Users and Groups)
if you do not have one, then open the app.

## 5. First run

1. Open page 5, Meaning search, and click **Rebuild index** once (it embeds about 170 texts).
2. Open the app. It starts on the Project dashboard (page 15), with 12 projects and 125 tasks.
   Click **See what the ontology adds** to go to page 1. You should see the 8 projects the date check flags, split into the ontology's three verdicts.
3. Open page 7 and click a suggested question.
4. Optional: open page 13 and enter your price per million tokens for each model, from your own price list or
   contract. Until you do, page 11 shows tokens and time but no cost.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| An error mentioning Java on `SEM_MATCH` or `UPDATE_RDF_GRAPH` | Oracle Java is not on yet: [02-configure.md](02-configure.md), step 1. |
| ORA-00942 on page 1 for an `EBA_` table | The RDF views were created by an older kit without schema-qualified table names. Drop `MCA_PLAN_FACTS` and `MCA_PLAN_GRAPH` (kit section 12) and rerun sections 2 and 7, then 8 to 11. |
| "The request failed due to an internal AI Service error" (ORA-20959) | Check the Generative AI service in Workspace Utilities (its test button), its credential, and that its Static ID is `mca-genai` or the one you set. |
| Page 1 or 7 shows no verdicts | The inferred graph is out of date. Rerun kit section 9b, then drop and re-create `MCA_PLAN_INF` (section 10). |
| The numbers differ from the docs | The sample's dates move with its install date: that is expected. |
