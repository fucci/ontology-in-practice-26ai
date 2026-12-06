"""Writes page 14, Ontology Explained, from the kit's own files, so the page always shows the real text.
Usage: python3 gen_explained_page.py <apexlang folder> <kit folder>. Run it again after changing the kit."""
import sys, re, html, pathlib
out, kit = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
ttl = {n: (kit / n).read_text() for n in ("projects.ttl", "project-mapping.ttl", "project-facts-mapping.ttl")}
sql = (kit / "project-review.sql").read_text()

def esc(s):  # also keeps APEX from reading & and # as substitutions
    return html.escape(s.strip("\n"), quote=False).replace("&", "\x00").replace("#", "&#35;").replace("\x00", "&")
def pre(s): return f'<pre class="mca-code" tabindex="0">{esc(s)}</pre>'
def details(title, note, code, is_open=False):
    return f'<details class="mca-d"{" open" if is_open else ""}><summary><strong>{title}</strong><span>{note}</span></summary>{pre(code)}</details>'
def section(start, end):
    a = sql.index(f"\n-- {start}") + 1
    return re.split(r"\n-- ={20,}", sql[a:sql.index(f"\n-- {end}", a)])[0]
def sparql(view):  # the query text inside a section 11 report view
    q = re.search(rf"VIEW {view} AS.*?sem_match\(\s*'(.*?)',\s*sem_models", sql, re.S).group(1)
    return re.sub(r"\n {13}", "\n", q)

CSS = ".mca-code{max-height:26rem;overflow:auto;margin:.5rem 0 0;padding:.75rem;font-size:.75rem;line-height:1.45;background:#f6f8fa;color:#1f2328;border:1px solid #d8dee4;border-radius:6px;white-space:pre}.mca-d{margin:0 0 .6rem;padding:.6rem .8rem;border:1px solid #d8dee4;border-radius:6px}.mca-d summary{cursor:pointer}.mca-d summary span{margin-left:.6rem;opacity:.8}.mca-2{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,420px),1fr));gap:1rem;margin-bottom:1rem}.mca-2>div{min-width:0}.mca-h{font-size:.9rem;font-weight:600;margin:0}.mca-code b{color:#0b5c8a}.mca-t{width:100%;border-collapse:collapse}.mca-t th,.mca-t td{padding:.45rem .6rem;border-bottom:1px solid #d8dee4;text-align:left;vertical-align:top}.mca-hi td{background:#f1f8f1;color:#1f2328}.mca-q{font-size:1.25rem;font-weight:700;margin:0 0 .5rem}.mca-a{padding:.75rem 1rem;border-left:5px solid #2e7d32;background:#f1f8f1;color:#1f2328;border-radius:4px}"

def region(rid, title, seq, kind, body):
    return f"""    region {rid} (
        name: {title}
        title: {title}
        type: {kind}
        source {{
{body}
        }}
        layout {{
            sequence: {seq}
            slot: body
        }}
        appearance {{
            template: @/standard
            templateOptions: #DEFAULT#
        }}
"""
def static(rid, title, seq, h):
    assert len(h.encode()) < 32000, (rid, len(h))
    body = "            htmlCode:\n                ```html\n" + "\n".join("                " + l for l in h.split("\n")) + "\n                ```"
    return region(rid, title, seq, "staticContent", body) + "    )\n\n"
def report(rid, title, seq, query, cols):
    body = "            location: localDatabase\n            type: sqlQuery\n            sqlQuery:\n                ```sql\n" + "\n".join("                " + l for l in query.split("\n")) + "\n                ```"
    r = region(rid, title, seq, "classicReport", body) + """        reportLayout {
            numberOfRows: 50
        }
        componentAppearance {
            template: @/standard
            templateOptions: [
                #DEFAULT#
                t-Report--stretch
                t-Report--rowHighlight
                t-Report--hideNoPagination
            ]
        }
        messages {
            whenNoDataFound: No rows today.
        }
"""
    for i, (c, h) in enumerate(cols, 1):
        r += f"""
        column {c} (
            reportColumnQueryId: {i}
            derivedColumn: N
            heading {{
                heading: {h}
            }}
            layout {{
                sequence: {i}
            }}
        )
"""
    return r + "    )\n\n"

p = static("ttl-files", "1. The ontology files (.ttl)", 10,
    "<p>Three text files in Turtle, the W3C format for RDF. One says what the words mean. Two say which tables and columns the facts come from. Select a file to open it.</p>"
    + details("projects.ttl", "The ontology: tasks, milestones and projects, and each meaning of late", ttl["projects.ttl"], True)
    + details("project-mapping.ttl", "The links: which task belongs to which milestone and project", ttl["project-mapping.ttl"])
    + details("project-facts-mapping.ttl", "The facts: names, dates, status and progress", ttl["project-facts-mapping.ttl"]))
p += static("sql-load", "2. How the files become RDF in the database", 20,
    "<p>You do not upload the .ttl files. Their text sits inside <code>project-review.sql</code>, as a quoted string (<code>q'~ ... ~'</code>) passed to Oracle's <code>SEM_APIS</code> package. These are the script's own sections, in the order they run.</p>"
    + details("Section 1", "Create a private RDF network", section("1. Private", "2. RDF view"))
    + details("Section 2", "project-mapping.ttl becomes an RDF view over the EBA_ tables", section("2. RDF view", "3. Report view"), True)
    + details("Section 7", "project-facts-mapping.ttl becomes a second RDF view", section("7. Names", "8. Knowledge")))
p += static("sql-reason", "3. How the database loads the meaning and reasons with it", 30,
    "<p>The ontology and the facts go into one knowledge graph. Two date rules are applied, then the OWL 2 RL reasoner works out the rest.</p>"
    + details("Section 8", "projects.ttl is loaded into the knowledge graph (with @prefix written as PREFIX), then the facts are copied in", section("8. Knowledge", "9. Apply"), True)
    + details("Section 9", "Apply the two date rules: planned late, and past its end", section("9. Apply", "10. Let"))
    + details("Section 10", "Let the database reason: nobody types in which projects are at risk", section("10. Let", "11a. Report")))
schema = re.search(r"parsingSchema: (\w+)", (out / "application.apx").read_text()).group(1)
q = sparql("mca_project_standing")
before = "SELECT standing, project_name, meaning, project_key\nFROM TABLE(SEM_MATCH(\n'"
after = f"""',
SEM_MODELS('MCA_PLAN_KB'),
SEM_RULEBASES('OWL2RL'),
NULL, NULL, NULL, NULL, NULL, NULL,
'{schema}', 'MCA_PLAN_NET'))
ORDER BY standing, project_name"""
p += static("sparql", "4. An example SPARQL query", 40,
    "<p>SPARQL asks the graph for patterns. This one reads: find every <code>?project</code> the reasoner placed in one of three classes, with the class's own name and meaning. No table stores these classes.</p>"
    + '<div class="mca-2"><div><h3 class="mca-h">The SPARQL query</h3>' + pre(q) + "</div>"
    + '<div><h3 class="mca-h">The same query, ready for the SQL window</h3><pre class="mca-code" tabindex="0"><b>'
    + esc(before) + "</b>" + esc(q) + "<b>" + esc(after) + "</b></pre></div></div>"
    + "<p>The SQL window only runs SQL, so Oracle's <code>SEM_MATCH</code> function carries the SPARQL as text. The bold lines are the SQL around it:</p>"
    + "<ul><li><code>SEM_MODELS('MCA_PLAN_KB')</code> is the graph to search: the ontology and the facts.</li>"
    + "<li><code>SEM_RULEBASES('OWL2RL')</code> turns the reasoning on.</li>"
    + f"<li><code>'{schema}', 'MCA_PLAN_NET'</code> are the owner and name of the RDF network.</li></ul>"
    + "<p><strong>Try it:</strong> copy the SQL into SQL Workshop &gt; SQL Commands and run it. Then change <code>SEM_RULEBASES('OWL2RL')</code> to <code>NULL</code> and run it again. With the reasoning off, no rows come back.</p>")
p += report("sparql-result", "What the query returns now", 50,
    "select standing, project_name, meaning\nfrom mca_project_standing\norder by case standing when 'Project at risk' then 1\n                       when 'Status needs review' then 2\n                       else 3 end, project_name",
    [("STANDING", "?standing"), ("PROJECT_NAME", "?project_name"), ("MEANING", "?meaning")])
p += region("question", "5. An example business question", 60, "dynamicContent", """            plsqlFunctionBody:
                ```plsql
                declare
                    l_flagged number;
                    l_risk    number;
                    l_names   varchar2(4000);
                begin
                    select count(distinct project_id) into l_flagged from mca_milestone_review;
                    select count(*), listagg(project_name, ', ') within group (order by project_name)
                      into l_risk, l_names
                      from (select distinct project_name from mca_projects_at_risk);
                    return '<p class="mca-q">Which projects need attention now, and why?</p>'
                        || '<p><strong>Without the ontology:</strong> a plain date check flags ' || l_flagged
                        || ' project(s), finished ones included.</p>'
                        || '<p><strong>With the ontology:</strong> &quot;needs attention now&quot; means <em>Project at risk</em>: '
                        || 'an active project with a milestone at risk or overdue work.</p>'
                        || '<p class="mca-a"><strong>Answer today:</strong> '
                        || case when l_risk = 0 then 'no project needs attention.'
                                else l_risk || case when l_risk = 1 then ' project needs' else ' projects need' end
                                     || ' attention: ' || apex_escape.html(l_names) || '. The table below gives the reason for each.' end || '</p>'
                        || '<p><a href="' || apex_escape.html_attribute(apex_page.get_url(p_page => 7))
                        || '">Ask it in your own words on Ask the Ontology +</a></p>';
                end;
                ```""") + "    )\n\n"
p += report("question-result", "The result, with the reason for each project", 70,
    "select project_name, reason, task_name, milestone_name\nfrom mca_projects_at_risk\norder by project_name, reason, task_name",
    [("PROJECT_NAME", "Project"), ("REASON", "Why"), ("TASK_NAME", "Task behind it"), ("MILESTONE_NAME", "Milestone")])
p += static("question-sparql", "The SPARQL behind this answer", 80, details("Show the query", "Section 11a of project-review.sql", sparql("mca_projects_at_risk")))

SQL7 = """SELECT project_ref, project_name, standing
FROM mca_qa_project
WHERE standing LIKE '%Project at risk%'"""
SPARQL8 = """PREFIX proj: <https://example.org/mca/projects#>
PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
SELECT ?project ?project_name WHERE {
    ?project a proj:ProjectAtRisk ;
             rdfs:label ?project_name .
}"""
def link(page, label): return f'<a href="f?p=&APP_ID.:{page}:&SESSION.">{label}</a>'
p += static("two-ways", "6. Two ways to ask the ontology", 90,
    "<p>Both pages take a question in plain English and give a plain-English answer with its sources. The difference is what the AI model writes to find that answer, and where the reasoning happens. Here is the same question, which projects are at risk, both ways:</p>"
    + '<div class="mca-2"><div><h3 class="mca-h">' + link(7, "Ask the Ontology +") + " (page 7): SQL over the conclusions</h3>" + pre(SQL7)
    + "<ul><li>The reasoner's conclusions are already in a column, <code>STANDING</code>, so the model writes ordinary SQL.</li><li>People, budgets and costs are there too.</li><li><strong>Best for:</strong> everyday business questions.</li></ul></div>"
    + '<div><h3 class="mca-h">' + link(8, "Ask the Ontology (SPARQL)") + " (page 8): SPARQL over the graph</h3>" + pre(SPARQL8)
    + "<ul><li>The model asks the graph itself, and the OWL 2 RL conclusions are used as the query runs.</li><li>People, budgets and costs are not in the graph.</li><li><strong>Best for:</strong> showing a technical audience RDF and OWL at work.</li></ul></div></div>"
    + "<p>On either page, open <strong>How this was answered</strong> to see the query the model wrote and the rows it got back.</p>")
USES = [(1, "Late is not one thing", "Reports built on the two SPARQL queries on this page", "Yes"),
        (2, "Schedule clashes", "The links in the RDF graph, then a plain date check", "No: this is the 'before' picture"),
        (3, "Explain a project", "Every conclusion about one project, its milestones and tasks", "Yes"),
        (4, "Ask the ontology", "The definitions and conclusions are given to the model with your question", "Yes"),
        (5, "Meaning search", "Searches the definitions and conclusions by meaning, with tasks and comments", "Yes"),
        (6, "Ask the Project", "None: the model writes SQL over the raw tables and decides for itself what late means", "No: compare it with pages 7 and 8"),
        (7, "Ask the Ontology +", "The model writes SQL over views that carry the conclusions", "Yes"),
        (8, "Ask the Ontology (SPARQL)", "The model writes SPARQL over the graph", "Yes")]
p += static("in-the-app", "7. Where you meet the ontology in this app", 100,
    "<p>One set of definitions feeds every page marked Yes. Pages 2 and 6 are there to compare. Select a page to open it.</p>"
    + '<div style="overflow-x:auto"><table class="mca-t"><thead><tr><th scope="col">Page</th><th scope="col">What it uses</th><th scope="col">Uses the reasoning?</th></tr></thead><tbody>'
    + "".join(f'<tr{" class=mca-hi" if n in (7, 8) else ""}><td>{n}. {link(n, t)}</td><td>{u}</td><td>{y}</td></tr>' for n, t, u, y in USES)
    + "</tbody></table></div><p>In an answer on page 7 or 8, you can also open the record of any project, milestone or task it cites, to see what the ontology concludes about it.</p>")

KNOW = [("What the words mean: task, milestone, and each kind of late", "projects.ttl", "The knowledge graph (section 8), and the standings views that read it (section 11)"),
        ("Which tables hold the links and the facts", "project-mapping.ttl and project-facts-mapping.ttl", "Two RDF views over the EBA_ tables, and three small feeder views (sections 2 and 7)"),
        ("The date rules: planned late, and past its end", "project-review.sql, section 9", "Extra facts in the graph. No new objects"),
        ("What follows from all of that", "project-review.sql, section 10: run the reasoner", "The inferred graph, with every conclusion"),
        ("What people want to ask", "project-review.sql, sections 3 and 11", "MCA_MILESTONE_REVIEW, MCA_PROJECTS_AT_RISK and MCA_PROJECT_STANDING")]
p += static("objects", "8. What the MCA_ objects in the schema are for", 110,
    '<h3 class="mca-h">The kit is applied knowledge</h3>'
    + "<p>The kit is <code>project-review.sql</code> and the three .ttl files. It takes what people know about projects, writes it down so a database can use it, and so decides what needs to be created:</p>"
    + '<div style="overflow-x:auto"><table class="mca-t"><thead><tr><th scope="col">What we know</th><th scope="col">Where the kit writes it down</th><th scope="col">What gets created</th></tr></thead><tbody>'
    + "".join(f"<tr><td>{a}</td><td>{b}</td><td>{c}</td></tr>" for a, b, c in KNOW) + "</tbody></table></div>"
    + "<p>Change the knowledge, rerun the kit, and the answers change with it. For a different subject, such as assets or cases, you would write new .ttl files and follow the same steps.</p>"
    + "<p>Two other things add objects. Oracle builds its own network when the kit asks for one, and this app adds views, tables and code for its pages. The <strong>Decided by</strong> column in the list below shows which it was for each object.</p>"
    + '<h3 class="mca-h">How to read the groups</h3>'
    + "<p>The app reads group 1, <strong>the ontology's answers</strong>, much as you would use data products: ready-made views that any SQL tool can query.</p>"
    + "<p>A view stores nothing, so the views are not what makes the queries fast. The speed comes from what is stored: the reasoner's conclusions, saved once in the RDF network (group 6), and the small copies in group 2.</p>"
    + "<p>Leave group 6 alone. Oracle manages it, and changing it by hand can break the graph.</p>")
p += report("object-groups", "The groups", 120,
    "select group_name, count(*) objects, count(case when object_type = 'Table' then 1 end) tables_, count(case when object_type = 'View' then 1 end) views_,\n       count(case when object_type not in ('Table', 'View') then 1 end) other_\nfrom mca_object_guide\ngroup by group_no, group_name\norder by group_no",
    [("GROUP_NAME", "Group"), ("OBJECTS", "Objects"), ("TABLES_", "Tables"), ("VIEWS_", "Views"), ("OTHER_", "Code and other")])
ir = region("object-list", "Every MCA_ object", 130, "interactiveReport", """            location: localDatabase
            type: sqlQuery
            sqlQuery:
                ```sql
                select group_name, object_name, object_type, holds_data, decided_by, purpose
                from mca_object_guide
                order by group_no, object_type, object_name
                ```""") + """        pagination {
            type: rowRangesXToYOfZ
        }
        messages {
            whenNoDataFound: No objects match. Search for a name or a word, such as STANDING.
        }
        actionsMenu {
            subscription: false
        }
"""
for i, (c, h) in enumerate([("GROUP_NAME", "Group"), ("OBJECT_NAME", "Object"), ("OBJECT_TYPE", "Type"), ("HOLDS_DATA", "Data"), ("DECIDED_BY", "Decided by"), ("PURPOSE", "What it is for")], 1):
    ir += f"""
        column {c} (
            type: plainText
            heading {{
                heading: {h}
            }}
            layout {{
                sequence: {i}
            }}
            source {{
                dataType: varchar2
            }}
        )
"""
p += ir + "    )\n\n"

(out / "pages" / "p00014-ontology-explained.apx").write_text(f"""page 14 (
    name: Ontology Explained
    alias: ONTOLOGY-EXPLAINED
    title: Ontology Explained
    appearance {{
        pageTemplate: @/standard
        templateOptions: #DEFAULT#
    }}
    navigation {{
        cursorFocus: doNotFocusCursor
        warnOnUnsavedChanges: false
    }}
    css {{
        inline: "{CSS}"
    }}
    security {{
        pageAccessProtection: argumentsMustHaveChecksum
        formAutoComplete: false
    }}

{p})
""")
