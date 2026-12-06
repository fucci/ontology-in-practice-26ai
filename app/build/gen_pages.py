"""Generate the APEXlang pages of the MCA ontology demo app.

Run: python3 gen_pages.py <app-dir>
"""
import re
import sys
import textwrap
from pathlib import Path

APP = Path(sys.argv[1])


def ind(text, n):
    return textwrap.indent(text, " " * n)


def code(lang, body, n):
    body = textwrap.dedent(body).strip("\n")
    return ind("```" + lang + "\n" + body + "\n```", n)


def page_header(num, name, alias, title=None):
    return f"""page {num} (
    name: {name}
    alias: {alias}
    title: {title or name}
    appearance {{
        pageTemplate: @/standard
        templateOptions: #DEFAULT#
    }}
    navigation {{
        cursorFocus: doNotFocusCursor
    }}
    security {{
        pageAccessProtection: argumentsMustHaveChecksum
        formAutoComplete: false
    }}
"""


def static_region(ident, title, html, seq, slot="body", template="@/standard", new_row=True):
    row = "" if new_row else "\n            startNewRow: false"
    return f"""
    region {ident} (
        name: {title}
        title: {title}
        type: staticContent
        source {{
            htmlCode:
{code('html', html, 16)}
        }}
        layout {{
            sequence: {seq}
            slot: {slot}{row}
        }}
        appearance {{
            template: {template}
            templateOptions: #DEFAULT#
        }}
    )
"""


def plsql_region(ident, title, plsql, seq, new_row=True, template="@/standard"):
    row = "" if new_row else "\n            startNewRow: false"
    return f"""
    region {ident} (
        name: {title}
        title: {title}
        type: plSqlDynamicContent
        source {{
            plsqlCode:
{code('plsql', plsql, 16)}
        }}
        layout {{
            sequence: {seq}
            slot: body{row}
        }}
        appearance {{
            template: {template}
            templateOptions: #DEFAULT#
        }}
    )
"""


def sql_columns(sql):
    """Column aliases from 'expr as ALIAS' or bare column names in the select list."""
    select = re.search(r"select(.*?)\bfrom\b", sql, re.S | re.I).group(1)
    cols, depth, cur = [], 0, ""
    for ch in select:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            cols.append(cur)
            cur = ""
        else:
            cur += ch
    cols.append(cur)
    out = []
    for c in cols:
        c = c.strip()
        m = re.search(r"\bas\s+(\w+)\s*$", c, re.I)
        out.append((m.group(1) if m else c.split(".")[-1]).upper())
    return out


def classic_report(ident, title, sql, headings, seq, new_row=True, no_data="No data found.",
                   rows=50, items_to_submit=None, html_cols=()):
    cols = sql_columns(sql)
    row = "" if new_row else "\n            startNewRow: false"
    submit = ""
    if items_to_submit:
        submit = f"\n            pageItemsToSubmit: {items_to_submit}"
    col_txt = ""
    for i, c in enumerate(cols, 1):
        head = headings.get(c, c.replace("_", " ").title())
        if head is None:
            col_txt += f"""
        column {c} (
            reportColumnQueryId: {i}
            derivedColumn: N
            type: hidden
            layout {{
                sequence: {i}
            }}
        )
"""
            continue
        esc = ""
        if c in html_cols:
            esc = """
            security {
                escapeSpecialCharacters: false
            }"""
        col_txt += f"""
        column {c} (
            reportColumnQueryId: {i}
            derivedColumn: N
            heading {{
                heading: {head}
            }}
            layout {{
                sequence: {i}
            }}{esc}
        )
"""
    return f"""
    region {ident} (
        name: {title}
        title: {title}
        type: classicReport
        source {{
            location: localDatabase
            type: sqlQuery
            sqlQuery:
{code('sql', sql, 16)}{submit}
        }}
        layout {{
            sequence: {seq}
            slot: body{row}
        }}
        appearance {{
            template: @/standard
            templateOptions: #DEFAULT#
        }}
        reportLayout {{
            numberOfRows: {rows}
        }}
        componentAppearance {{
            template: @/standard
            templateOptions: [
                #DEFAULT#
                t-Report--stretch
                t-Report--rowHighlight
                t-Report--hideNoPagination
            ]
        }}
        messages {{
            whenNoDataFound: {no_data}
        }}
{col_txt}    )
"""


def interactive_report(ident, title, sql, headings, seq, types=None):
    cols = sql_columns(sql)
    types = types or {}
    col_txt = ""
    for i, c in enumerate(cols, 1):
        col_txt += f"""
        column {c} (
            type: plainText
            heading {{
                heading: {headings.get(c, c.replace('_', ' ').title())}
            }}
            layout {{
                sequence: {i}
            }}
            source {{
                dataType: {types.get(c, 'varchar2')}
            }}
        )
"""
    return f"""
    region {ident} (
        name: {title}
        title: {title}
        type: interactiveReport
        source {{
            location: localDatabase
            type: sqlQuery
            sqlQuery:
{code('sql', sql, 16)}
        }}
        layout {{
            sequence: {seq}
            slot: body
        }}
        appearance {{
            template: @/standard
            templateOptions: #DEFAULT#
        }}
        pagination {{
            type: rowRangesXToY
        }}
        messages {{
            whenNoDataFound: No data found.
        }}
        actionsMenu {{
            subscription: false
        }}
{col_txt}
        savedReport primary (
            visibility: primaryDefault
            view {{
                rowsPerPage: 50
            }}
        )
    )
"""


def button(ident, label, region, seq, hot=True):
    return f"""
    button {ident} (
        buttonName: {ident.upper()}
        label: {label}
        layout {{
            sequence: {seq}
            region: @{region}
            slot: next
        }}
        appearance {{
            buttonTemplate: @/text
            hot: {'true' if hot else 'false'}
            templateOptions: #DEFAULT#
        }}
        behavior {{
            warnOnUnsavedChanges: doNotCheck
        }}
    )
"""


_PROC_ID = [38000000000000000001]


def process(ident, name, plsql, seq, when_button, success=None):
    _PROC_ID[0] += 1
    msg = ""
    if success:
        msg = f"""
        successMessage {{
            successMessage: {success}
        }}"""
    return f"""
    process {ident} (
        name: {name}
        type: executeCode
        source {{
            plsqlCode:
{code('plsql', plsql, 16)}
        }}
        execution {{
            sequence: {seq}
        }}{msg}
        advanced {{
            executionMappingIdentifier: {_PROC_ID[0]}
        }}
        serverSideCondition {{
            whenButtonPressed: @{when_button}
        }}
    )
"""


def branch_to(page):
    return f"""
    branch (
        execution {{
            sequence: 10
        }}
        behavior {{
            target: {{
                page: {page}
            }}
        }}
    )
"""


def item(name, kind, label, region, seq, extra=""):
    return f"""
    pageItem {name} (
        type: {kind}
        label {{
            label: {label}
        }}
        layout {{
            sequence: {seq}
            region: @{region}
            slot: regionBody
        }}
        appearance {{
            template: @/optional-floating
            templateOptions: #DEFAULT#
        }}{extra}
    )
"""


def write(fname, text):
    (APP / "pages" / fname).write_text(text.rstrip() + "\n\n)\n")


# ---------------------------------------------------------------- page 1
p1 = page_header(1, "Late is not one thing", "HOME")
p1 += """
    region app-name (
        name: Hero
        title: Late is not one thing
        type: staticContent
        source {
            htmlCode:
                ```html
                <p>A plain date check calls a project late. The ontology (<code>projects.ttl</code>) names each kind of late, and the database reasoner sorts live risk from history. No table on this page has an at-risk column: every conclusion is inferred from the definitions.</p>
                ```
        }
        layout {
            sequence: 10
            slot: breadcrumbBar
        }
        appearance {
            template: @/hero
            templateOptions: #DEFAULT#
        }
        image {
            fileUrl: #APP_FILES#icons/app-icon-512.png
        }
    )
"""
p1 += plsql_region("before-after", "Same tables, two answers", """
    declare
        l_flagged number;
        l_total   number;
        l_risk    number;
        l_late    number;
        l_review  number;
        procedure tile(p_value number, p_label varchar2, p_note varchar2, p_color varchar2) is
        begin
            sys.htp.p('<div class="col col-3"><div style="border-left:6px solid ' || p_color
                || ';background:var(--ut-component-background-color,#fff);padding:14px 16px;margin:4px 0;border-radius:6px;box-shadow:0 1px 3px rgba(0,0,0,.12);">'
                || '<div style="font-size:42px;font-weight:700;line-height:1;">' || p_value || '</div>'
                || '<div style="font-size:16px;font-weight:600;margin-top:6px;">' || apex_escape.html(p_label) || '</div>'
                || '<div style="font-size:13px;opacity:.75;margin-top:4px;">' || apex_escape.html(p_note) || '</div>'
                || '</div></div>');
        end;
    begin
        select count(distinct project_id) into l_flagged from mca_milestone_review;
        select count(*) into l_total from eba_projects;
        select count(distinct case when standing = 'Project at risk' then project_id end),
               count(distinct case when standing = 'Delivered late' then project_id end),
               count(distinct case when standing = 'Status needs review' then project_id end)
          into l_risk, l_late, l_review
          from mca_project_standing;
        sys.htp.p('<div class="row">');
        tile(l_flagged, 'Late by a date check', 'of ' || l_total || ' projects have a task that ends after its milestone', '#707070');
        tile(l_risk, 'Project at risk', 'Live work that needs attention now', '#c0392b');
        tile(l_late, 'Delivered late', 'History to learn from, not a risk to act on', '#d68910');
        tile(l_review, 'Status needs review', 'Marked completed, but still has open tasks', '#2471a3');
        sys.htp.p('</div>');
        sys.htp.p('<p style="margin-top:12px;">Without the ontology, the same questions return nothing: no table says at risk. '
            || 'With it, the 8 flagged projects split into live risk and history, and two records that contradict themselves come to light.</p>');
    end;
""", 10)
p1 += classic_report("needs-attention", "Projects at risk, and why", """
    select project_name, reason, task_name, milestone_name
    from mca_projects_at_risk
    order by project_name, reason, task_name
""", {"PROJECT_NAME": "Project", "REASON": "Reason", "TASK_NAME": "Task", "MILESTONE_NAME": "Milestone"},
    20, no_data="Nothing needs attention today.")
p1 += classic_report("standings", "Where every project stands", """
    select standing, project_name, meaning
    from mca_project_standing
    order by case standing when 'Project at risk' then 1
                           when 'Status needs review' then 2
                           else 3 end, project_name
""", {"STANDING": "Conclusion", "PROJECT_NAME": "Project", "MEANING": "What it means"}, 30, new_row=False)
write("p00001-home.apx", p1)

# ---------------------------------------------------------------- page 2
p2 = page_header(2, "Schedule clashes", "CLASHES")
p2 += static_region("clash-intro", "The first meaning of late", """
    <p>Every task that is planned to finish after the milestone it contributes to. This is what a plain date check sees, before the ontology says anything. Look at the project status column: most of these projects finished weeks ago.</p>
""", 10)
p2 += interactive_report("clashes", "Schedule clashes", """
    select c.project_name, s.description as project_status, c.milestone_name,
           c.task_name, c.milestone_due_date, c.task_end_date, c.days_late
    from mca_milestone_review c
    join eba_projects p on p.id = c.project_id
    left join eba_project_status s on s.id = p.status_id
""", {"PROJECT_NAME": "Project", "PROJECT_STATUS": "Project status", "MILESTONE_NAME": "Milestone",
      "TASK_NAME": "Task", "MILESTONE_DUE_DATE": "Milestone due", "TASK_END_DATE": "Task ends",
      "DAYS_LATE": "Days late"}, 20,
    types={"MILESTONE_DUE_DATE": "date", "TASK_END_DATE": "date", "DAYS_LATE": "number"})
write("p00002-clashes.apx", p2)

# ---------------------------------------------------------------- page 3
p3 = page_header(3, "Explain a project", "EXPLAIN")
p3 += """
    region pick (
        name: Pick a project
        title: Pick a project
        type: staticContent
        layout {
            sequence: 10
            slot: body
        }
        appearance {
            template: @/standard
            templateOptions: #DEFAULT#
        }
    )
"""
p3 += item("P3_PROJECT_ID", "selectList", "Project", "pick", 10, """
        lov {
            type: sqlQuery
            sqlQuery:
                ```sql
                select p.name || ' (' || s.description || ')' as d, p.id as r
                from eba_projects p
                left join eba_project_status s on s.id = p.status_id
                order by p.name
                ```
            displayExtraValues: false
            displayNullValue: true
            nullDisplayValue: - Choose a project -
        }""")
p3 += button("explain", "Explain", "pick", 20)
p3 += classic_report("conclusions", "What the reasoner concluded", """
    select f.thing_kind, f.thing_name, f.class_name, f.class_meaning
    from mca_ontology_facts f
    where f.project_id = :P3_PROJECT_ID
      and f.class_name not in ('Done task', 'Active project', 'Completed project')
    order by case f.thing_kind when 'Project' then 1 when 'Milestone' then 2 else 3 end,
             f.thing_name, f.class_name
""", {"THING_KIND": "Kind", "THING_NAME": "Name", "CLASS_NAME": "Concluded", "CLASS_MEANING": "Meaning"},
    20, no_data="Choose a project. If nothing shows, the reasoner found nothing to flag.")
p3 += classic_report("vocabulary", "The ontology's vocabulary", """
    select class_name, parent_name, members, class_meaning
    from mca_ontology_classes
    where members > 0
    order by parent_name nulls first, members desc, class_name
""", {"CLASS_NAME": "Class", "PARENT_NAME": "Kind of", "MEMBERS": "Members", "CLASS_MEANING": "Meaning"},
    30, new_row=False)
p3 += branch_to(3)
write("p00003-explain.apx", p3)

# ---------------------------------------------------------------- page 4
p4 = page_header(4, "Ask the ontology", "ASK")
p4 += """
    region ask (
        name: Ask a question
        title: Ask a question
        type: staticContent
        layout {
            sequence: 10
            slot: body
        }
        appearance {
            template: @/standard
            templateOptions: #DEFAULT#
        }
    )
"""
p4 += item("P4_QUESTION", "textarea", "Your question", "ask", 10, """
        settings {
            autoHeight: true
        }
        default {
            type: static
            staticValue: Which projects are late, and what kind of late is each?
        }""")
p4 += item("P4_SERVICE", "selectList", "Model", "ask", 20, """
        lov {
            type: sqlQuery
            sqlQuery:
                ```sql
                select remote_server_name as d, remote_server_static_id as r
                from apex_workspace_remote_servers
                where remote_server_type = 'Generative AI Service'
                order by 1
                ```
            displayExtraValues: false
            displayNullValue: false
        }
        default {
            type: static
            staticValue: mca-genai
        }""")
p4 += button("ask_button", "Ask", "ask", 30)
p4 += """
    region answer (
        name: Answer
        title: Answer
        type: staticContent
        layout {
            sequence: 20
            slot: body
        }
        appearance {
            template: @/standard
            templateOptions: #DEFAULT#
        }
        serverSideCondition {
            type: itemIsNotNull
            item: P4_ANSWER
        }
    )
"""
p4 += item("P4_ANSWER", "displayOnly", "Answer", "answer", 10, """
        settings {
            format: plainText
        }""")
p4 += static_region("how", "How this works", """
    <p>The model never sees the tables. It is given the ontology's definitions and the conclusions the database reasoner drew from them, and told to answer only from those. That keeps "late" meaning what the team agreed it means.</p>
    <p>Try: <em>Is Train Developers a problem?</em> &middot; <em>Who owns overdue work?</em> &middot; <em>Which completed projects should we look at again, and why?</em></p>
""", 30)
p4 += plsql_region("grounding", "What the model is given", """
    begin
        sys.htp.p('<pre style="white-space:pre-wrap;font-size:12px;max-height:420px;overflow:auto;">'
            || apex_escape.html(dbms_lob.substr(mca_ontology_demo.grounding, 30000, 1)) || '</pre>');
    end;
""", 40, template="@/collapsible")
p4 += process("ask-model", "Ask the model", """
    :P4_ANSWER := dbms_lob.substr(
        mca_ontology_demo.ask(p_question => :P4_QUESTION, p_service => :P4_SERVICE),
        32000, 1);
""", 10, "ask_button")
p4 += branch_to(4)
write("p00004-ask.apx", p4)

# ---------------------------------------------------------------- page 5
p5 = page_header(5, "Meaning search", "SEARCH")
p5 += """
    region search (
        name: Search by meaning
        title: Search by meaning
        type: staticContent
        layout {
            sequence: 10
            slot: body
        }
        appearance {
            template: @/standard
            templateOptions: #DEFAULT#
        }
    )
"""
p5 += item("P5_QUERY", "textField", "Describe what you are looking for", "search", 10, """
        default {
            type: static
            staticValue: work that slipped but is already finished
        }""")
p5 += button("search_button", "Search", "search", 20)
p5 += button("build_index", "Rebuild index", "search", 30, hot=False)
p5 += plsql_region("index-info", "What is indexed", """
    declare
        l_rows number;
    begin
        select count(*) into l_rows from mca_meaning_index where embedding is not null;
        sys.htp.p('<p>' || l_rows || ' short texts are embedded with the workspace vector provider: '
            || 'the ontology''s definitions, the reasoner''s conclusions, every task and every project comment. '
            || 'A search matches meaning, not words, so "finished but slipped" finds <em>Delivered late</em>.</p>');
        if l_rows = 0 then
            sys.htp.p('<p><strong>The index is empty. Click Rebuild index once.</strong></p>');
        end if;
    end;
""", 20, new_row=False)
p5 += classic_report("results", "Closest matches", """
    select i.kind, i.title, i.body,
           round(1 - vector_distance(i.embedding, s.embedding, cosine), 3) as similarity
    from mca_meaning_index i
    join mca_meaning_search s on s.apex_session = :APP_SESSION
    where i.embedding is not null
    order by vector_distance(i.embedding, s.embedding, cosine)
    fetch first 12 rows only
""", {"KIND": "Kind", "TITLE": "About", "BODY": "Text", "SIMILARITY": "Similarity"}, 30,
    no_data="Enter a search and click Search.")
p5 += process("rebuild", "Rebuild index", """
    declare
        l_rows number;
    begin
        l_rows := mca_ontology_demo.build_index;
        apex_application.g_print_success_message := l_rows || ' texts embedded.';
    end;
""", 10, "build_index")
p5 += process("run-search", "Search", """
    mca_ontology_demo.search(:P5_QUERY);
""", 20, "search_button")
p5 += branch_to(5)
write("p00005-search.apx", p5)
print("pages written")
