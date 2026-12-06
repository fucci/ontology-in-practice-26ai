"""Writes pages 11 to 13 (AI Operations, AI calls, AI prices and budget) of the APEXlang source.
Usage: python3 gen_ai_ops_pages.py <apexlang folder>"""
import sys, pathlib, textwrap
out = pathlib.Path(sys.argv[1]) / "pages"
CSS = ".mca-ops-tiles{display:flex;flex-wrap:wrap;gap:.75rem;margin-bottom:1rem}.mca-ops-tile{flex:1 1 170px;display:flex;flex-direction:column;padding:.7rem .9rem;border:1px solid #e3e3e3;border-left:4px solid #1a73b8;border-radius:6px;background:#fff;color:inherit;text-decoration:none}a.mca-ops-tile:hover,a.mca-ops-tile:focus{background:#f3f7fb;text-decoration:none;color:inherit}.mca-ops-v{font-size:1.55rem;font-weight:700;line-height:1.2}.mca-ops-l{font-weight:600;margin-top:.15rem}.mca-ops-s{font-size:.75rem;color:#666;margin-top:.2rem}.mca-ops-ok{border-left-color:#2e7d32}.mca-ops-attention{border-left-color:#e0a000}.mca-ops-failed{border-left-color:#c62828}.mca-ops-t{width:100%;border-collapse:collapse;font-size:.8125rem;margin-bottom:1rem}.mca-ops-t th,.mca-ops-t td{padding:.35rem .5rem;border-bottom:1px solid #e6e6e6;text-align:left;vertical-align:top}.mca-ops-t .n{text-align:right}.mca-ops-row-failed td{background:#fdeeee}.mca-ops-row-attention td{background:#fdf7e8}.mca-ops-h{font-size:.9rem;font-weight:600;margin:1rem 0 .5rem}.mca-ops-cols{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:1rem}.mca-ops-note{font-size:.75rem;color:#666}.mca-ops-bad{color:#c62828;font-size:.75rem}.mca-ops-none{color:#bbb}.mca-ops-scroll{overflow-x:auto}"

def ind(s, n): return textwrap.indent(textwrap.dedent(s).strip("\n"), " " * n)

def page(no, name, alias, body, css=True):
    return f"""page {no} (
    name: {name}
    alias: {alias}
    title: {name}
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
        authorizationScheme: @ai-ops-admin
        pageAccessProtection: argumentsMustHaveChecksum
        browserCache: false
    }}

{body}
)
"""

LAYOUT = """        layout {{
            sequence: {seq}
            slot: body{extra}
        }}
        appearance {{
            template: @/standard
            templateOptions: #DEFAULT#
        }}"""

def static(rid, name, seq, html):
    return f"""    region {rid} (
        name: {name}
        title: {name}
        type: staticContent
        source {{
            htmlCode: {html}
        }}
{LAYOUT.format(seq=seq, extra="")}
    )
"""

def dyn(rid, name, seq, call):
    return f"""    region {rid} (
        name: {name}
        title: {name}
        type: dynamicContent
        source {{
            plsqlFunctionBody: return {call};
        }}
{LAYOUT.format(seq=seq, extra="")}
    )
"""

def chart(rid, name, seq, sql, label, value, horizontal=False, same_row=False):
    orient = "        chartAppearance {\n            orientation: horizontal\n        }\n" if horizontal else ""
    return f"""    region {rid} (
        name: {name}
        title: {name}
        type: chart
{LAYOUT.format(seq=seq, extra=chr(10) + "            startNewRow: false" if same_row else "")}
{orient}        performance {{
            lazyLoading: true
        }}
        tooltip {{
            showSeriesName: false
        }}
        legend {{
            show: false
        }}

        series series (
            name: {name}
            execution {{
                sequence: 10
            }}
            source {{
                type: sqlQuery
                sqlQuery:
                    ```sql
{ind(sql, 20)}
                    ```
            }}
            columnMapping {{
                label: {label}
                value: {value}
            }}
            label {{
                show: true
            }}
            performance {{
                maxRowsToProcess: 400
            }}
        )

        axis x (
            name: x
            majorTicks {{
                show: auto
            }}
        )

        axis y (
            name: y
            value {{
                format: decimal
                decimalPlaces: 0
            }}
            majorTicks {{
                show: auto
            }}
        )
    )
"""

def item(name, typ, label, region, seq, extra="", new_row=False):
    if typ == "hidden":
        return f"""    pageItem {name} (
        type: hidden
        layout {{
            sequence: {seq}
            region: @{region}
            slot: regionBody
        }}
    )
"""
    row = "" if new_row else "\n            startNewRow: false"
    return f"""    pageItem {name} (
        type: {typ}
        label {{
            label: {label}
        }}
{extra}        layout {{
            sequence: {seq}
            region: @{region}
            slot: regionBody{row}
        }}
        appearance {{
            template: @/optional-above
        }}
"""

SUBMIT = """        settings {
            pageActionOnSelection: submitPage
            executeValidations: false
        }
"""
def lov_static(vals, null=None):
    n = f"nullDisplayValue: {null}" if null else "displayNullValue: false"
    return f"        lov {{\n            type: staticValues\n            staticValues: STATIC2:{vals}\n            displayExtraValues: false\n            {n}\n        }}\n"
def lov_sql(sql, null):
    return f"        lov {{\n            type: sqlQuery\n            sqlQuery: {sql}\n            displayExtraValues: false\n            nullDisplayValue: {null}\n        }}\n"
def default(v): return f"        default {{\n            type: static\n            staticValue: {v}\n        }}\n"
END = "    )\n"

def button(bid, label, region, seq, hot=False):
    return f"""    button {bid} (
        buttonName: {bid.replace('-', '_').upper()}
        label: {label}
        layout {{
            sequence: {seq}
            region: @{region}
            slot: create
        }}
        appearance {{
            buttonTemplate: @/text{chr(10) + "            hot: true" if hot else ""}
        }}
        behavior {{
            showProcessing: true
        }}
    )
"""

def process(pid, name, code, seq, msg, btn, emi):
    return f"""    process {pid} (
        name: {name}
        type: executeCode
        source {{
            plsqlCode: {code}
        }}
        execution {{
            sequence: {seq}
        }}
        successMessage {{
            successMessage: {msg}
        }}
        advanced {{
            executionMappingIdentifier: {emi}
        }}
        serverSideCondition {{
            whenButtonPressed: @{btn}
        }}
    )
"""

# ---------------------------------------------------------------- page 11
ARGS = "to_number(:P11_DAYS), to_number(:P11_PAGE), :P11_MODEL, :P11_USER"
WHERE = """where called_at >= systimestamp - numtodsinterval(to_number(nvl(:P11_DAYS, '30')), 'DAY')
   and (:P11_PAGE is null or page_id = to_number(:P11_PAGE))
   and (:P11_MODEL is null or model_id = :P11_MODEL)
   and (:P11_USER is null or user_name = :P11_USER)"""
PAGES = "Ask the ontology;4,Meaning search;5,Ask the Project;6,Ask the Ontology +;7,Ask the Ontology (SPARQL);8"
p = static("filters", "AI Operations", 10, "<p>Where the app's AI effort and usage go: what each question costs on each page, which step and model spend the tokens, how calls run, and what leaves the database. Select a linked figure to see the calls behind it. The log holds counts and times, never a question, prompt or answer, and Clean up does not touch it.</p>")
p += dyn("effort", "What one request takes", 20, f"mca_ai_ops.effort_html({ARGS})")
p += chart("tokens-by-page", "Tokens by page", 30, f"""
select page_name, sum(total_tokens) tokens
  from mca_ai_call_v
 {WHERE}
 group by page_name
having sum(total_tokens) > 0
 order by 2 desc""", "PAGE_NAME", "TOKENS", True)
p += chart("calls-by-day", "AI calls per day", 40, f"""
select to_char(trunc(cast(called_at at local as date)), 'DD Mon') day, count(*) calls
  from mca_ai_call_v
 {WHERE}
   and destination = 'AI_SERVICE'
 group by trunc(cast(called_at at local as date))
 order by trunc(cast(called_at at local as date))""", "DAY", "CALLS", same_row=True)
p += dyn("spend", "Usage and spend", 50, f"mca_ai_ops.spend_html({ARGS})")
p += dyn("grid", "By page and layer", 60, f"mca_ai_ops.grid_html({ARGS})")
p += dyn("health", "Health", 70, f"mca_ai_ops.health_html({ARGS})")
p += dyn("trust", "Trust", 80, f"mca_ai_ops.trust_html({ARGS})")
p += dyn("data", "Where the data went", 90, f"mca_ai_ops.data_html({ARGS})")
p += dyn("visits", "Page visits", 100, "mca_ai_ops.pages_html(to_number(:P11_DAYS), :P11_USER)")
p += item("P11_DAYS", "selectList", "Period", "filters", 10, SUBMIT + lov_static("Last 24 hours;1,Last 7 days;7,Last 30 days;30,Last 90 days;90,Last year;365"), True) + default(30) + END
p += item("P11_PAGE", "selectList", "Page", "filters", 20, SUBMIT + lov_static(PAGES, "- All pages -")) + END
p += item("P11_MODEL", "selectList", "Model", "filters", 30, SUBMIT + lov_sql("select distinct model_id d, model_id r from mca_ai_call where model_id is not null order by 1", "- All models -")) + END
p += item("P11_USER", "selectList", "User", "filters", 40, SUBMIT + lov_sql("select distinct user_name d, user_name r from mca_ai_call order by 1", "- All users -")) + END
(out / "p00011-ai-operations.apx").write_text(page(11, "AI Operations", "AI-OPERATIONS", p))

# ---------------------------------------------------------------- page 12
COLS = [("CALL_ID", "Call", "number"), ("CALLED_AT", "When", "date"), ("PAGE_NAME", "Page", "varchar2"), ("STEP_NAME", "Step", "varchar2"),
        ("LAYER_NAME", "Layer", "varchar2"), ("MODEL_ID", "Model", "varchar2"), ("STATUS", "Status", "varchar2"),
        ("ELAPSED_MS", "Time (ms)", "number"), ("INPUT_TOKENS", "Tokens in", "number"), ("OUTPUT_TOKENS", "Tokens out", "number"),
        ("HIDDEN_TOKENS", "Thinking tokens", "number"), ("TOTAL_TOKENS", "Tokens", "number"), ("EST_COST", "Est. cost", "number"),
        ("ROW_COUNT", "Rows", "number"), ("DEST_NAME", "Data went to", "varchar2"), ("USER_NAME", "User", "varchar2"),
        ("REQUEST_ID", "Request", "number"), ("BUDGET_FLAG", "Budget", "varchar2"), ("ERROR_TEXT", "Error", "varchar2"), ("SOURCE", "Source", "varchar2")]
cols = ""
for i, (c, h, t) in enumerate(COLS, 1):
    fmt = {"CALLED_AT": "DD Mon YYYY HH24:MI:SS", "EST_COST": "999G990D000000"}.get(c)
    f = f"            appearance {{\n                formatMask: {fmt}\n            }}\n" if fmt else ""
    cols += f"""
        column {c} (
            type: {'hidden' if c == 'CALL_ID' else 'plainText'}
            heading {{
                heading: {h}
            }}
            layout {{
                sequence: {i}
            }}
{f}            source {{
                dataType: {t}
            }}
        )
"""
p = static("filters", "AI calls", 10, "<p>Every call behind AI Operations, newest first, with the database steps done for the same request. Rows with source History were loaded from APEX's own log, which has only the total tokens.</p>")
p += f"""    region calls (
        name: Calls
        title: Calls
        type: interactiveReport
        source {{
            location: localDatabase
            type: sqlQuery
            sqlQuery:
                ```sql
                select call_id, cast(called_at at local as date) called_at, page_name, step_name, layer_name, model_id, status, elapsed_ms,
                       input_tokens, output_tokens, hidden_tokens, total_tokens, est_cost, row_count, dest_name, user_name,
                       request_id, budget_flag, error_text, initcap(source) source
                  from mca_ai_call_v
                 where called_at >= systimestamp - numtodsinterval(to_number(nvl(:P12_DAYS, '30')), 'DAY')
                   and (:P12_PAGE is null or page_id = to_number(:P12_PAGE))
                   and (:P12_LAYER is null or layer = :P12_LAYER)
                   and (:P12_MODEL is null or model_id = :P12_MODEL)
                   and (:P12_STATUS is null or status = :P12_STATUS)
                   and (:P12_DEST is null or destination = :P12_DEST)
                   and (:P12_STEP is null or step = :P12_STEP)
                   and (:P12_USER is null or user_name = :P12_USER)
                 order by call_id desc
                ```
        }}
{LAYOUT.format(seq=20, extra="")}
        pagination {{
            type: rowRangesXToY
        }}
        messages {{
            whenNoDataFound: No AI calls match these filters.
        }}
        actionsMenu {{
            subscription: false
        }}
{cols}    )
"""
for i, n in enumerate(["DAYS", "PAGE", "LAYER", "MODEL", "STATUS", "DEST", "STEP", "USER"], 1):
    extra = lov_static("Last 24 hours;1,Last 7 days;7,Last 30 days;30,Last 90 days;90,Last year;365") if n == "DAYS" else \
            lov_static(PAGES, "- All pages -") if n == "PAGE" else \
            lov_static("Language model;LLM,Embeddings;VECTOR,RDF graph and reasoner;RDF,SQL;SQL", "- All layers -") if n == "LAYER" else \
            lov_sql("select distinct model_id d, model_id r from mca_ai_call where model_id is not null order by 1", "- All models -") if n == "MODEL" else \
            lov_static("OK;OK,Failed;FAILED,Blocked;BLOCKED", "- Any status -") if n == "STATUS" else \
            lov_static("AI service;AI_SERVICE,Stayed in the database;IN_DATABASE,Not sent;NONE", "- Anywhere -") if n == "DEST" else \
            lov_sql("select distinct step_name d, step r from mca_ai_call_v order by 1", "- All steps -") if n == "STEP" else \
            lov_sql("select distinct user_name d, user_name r from mca_ai_call order by 1", "- All users -")
    lab = {"DAYS": "Period", "PAGE": "Page", "LAYER": "Layer", "MODEL": "Model", "STATUS": "Status", "DEST": "Data went to", "STEP": "Step", "USER": "User"}[n]
    p += item(f"P12_{n}", "selectList", lab, "filters", i * 10, SUBMIT + extra, i in (1, 5)) + (default(30) if n == "DAYS" else "") + END
(out / "p00012-ai-calls.apx").write_text(page(12, "AI calls", "AI-CALLS", p))

# ---------------------------------------------------------------- page 13
MIN0 = "        settings {\n            minValue: 0\n        }\n"
p = dyn("prices", "AI prices", 10, "mca_ai_ops.prices_html")
p += dyn("budget", "Monthly budget", 20, "mca_ai_ops.budget_html")
p += item("P13_MODEL", "selectList", "Model", "prices", 10, lov_sql("select m d, m r from (select model_name m from apex_workspace_ai_services where model_name is not null union select model_id from mca_ai_call where layer = 'LLM' and model_id is not null union select model_id from mca_ai_price) order by 1", "- Choose a model -"), True) + END
p += item("P13_IN", "numberField", "Input, per million tokens", "prices", 20, MIN0) + END
p += item("P13_OUT", "numberField", "Output, per million tokens", "prices", 30, MIN0) + END
p += item("P13_LIMIT", "numberField", "Monthly limit (empty for none)", "budget", 10, MIN0, True) + END
p += item("P13_ENFORCEMENT", "selectList", "When reached", "budget", 20, lov_static("Warn;WARN,Block;BLOCK")) + default("WARN") + END
p += item("P13_CURRENCY", "textField", "Currency of prices and limit", "budget", 30) + default("USD") + END
p += button("save-price", "Save price", "prices", 10, True) + button("delete-price", "Remove price", "prices", 20) + button("save-budget", "Save budget", "budget", 10, True)
p += """    process load-budget (
        name: Load the budget
        type: executeCode
        source {
            plsqlCode: select monthly_limit, enforcement, currency into :P13_LIMIT, :P13_ENFORCEMENT, :P13_CURRENCY from mca_ai_budget where id = 1;
        }
        execution {
            sequence: 10
            point: beforeHeader
        }
        advanced {
            executionMappingIdentifier: 38000000000000001301
        }
    )
"""
p += process("save-price", "Save the price", "mca_ai_ops.save_price(:P13_MODEL, :P13_IN, :P13_OUT);", 10, "Price saved.", "save-price", 38000000000000001302)
p += process("delete-price", "Remove the price", "mca_ai_ops.delete_price(:P13_MODEL);", 20, "Price removed.", "delete-price", 38000000000000001303)
p += process("save-budget", "Save the budget", "mca_ai_ops.save_budget(:P13_LIMIT, :P13_ENFORCEMENT, :P13_CURRENCY);", 30, "Budget saved.", "save-budget", 38000000000000001304)
(out / "p00013-ai-prices-and-budget.apx").write_text(page(13, "AI prices and budget", "AI-PRICES-AND-BUDGET", p))
