"""Writes page 15, Project dashboard. Usage: python3 app/build/gen_dashboard_page.py app/apexlang
The content comes from the package MCA_DASHBOARD (dashboard-setup.sql); this file holds the page's CSS and hover code."""
import re, sys, pathlib
CSS = """
.pd{color:#191919}.pd h2{font-size:1.05rem;font-weight:600;margin:0}.pd p{margin:0}
.pd-tiles{display:flex;flex-wrap:wrap;gap:12px;margin-bottom:16px}
.pd-tiles>div{flex:1 1 140px;background:#fff;border:1px solid #e7e7e7;border-radius:8px;padding:12px 16px}
.pd-tiles b{display:block;font-size:1.75rem;font-weight:600;line-height:1.2}.pd-tiles b small{font-size:1rem;font-weight:400;color:#666}.pd-tiles span{color:#666;font-size:.8125rem}
.pd-grid4{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:16px}
@media(max-width:1000px){.pd-grid4{grid-template-columns:minmax(0,1fr)}}
.pd-frame{background:#fff;border:1px solid #e7e7e7;border-radius:8px;padding:16px 20px;display:flex;flex-direction:column;min-width:0}
.pd-sub{color:#666;font-size:.8125rem}.pd-body{flex:1;display:flex;flex-direction:column;justify-content:center;padding:14px 0 10px}
.pd-ask{border-top:1px solid #e7e7e7;padding-top:10px;font-size:.875rem;font-weight:600}.pd-ask .fa{color:#666}
.pd svg{width:100%;height:auto;display:block}.pd svg text{font-size:12px;fill:#666}
.pd-grid{stroke:#e7e7e7}.pd-base{stroke:#c2c2c2}.pd-bar{fill:#257de0}
.pd-line{fill:none;stroke:#f47230;stroke-width:2;stroke-linejoin:round}.pd-dot{fill:#f47230;stroke:#fff;stroke-width:2}
.pd-hit{fill:transparent}.pd-hit:hover{fill:rgba(0,0,0,.05)}
.pd-legend{display:flex;flex-wrap:wrap;gap:4px 14px;font-size:.75rem;color:#666;margin-top:12px}.pd-legend span{display:inline-flex;align-items:center;gap:5px}
.pd-key{width:10px;height:10px;border-radius:2px;display:inline-block}
.pd-done{background:#257de0}.pd-prog{background:#f47230}.pd-asgn{background:#00b894}.pd-other{background:#8a8a8a}
.pd-lkey{height:2px;width:16px;background:#f47230}.pd-mkey{width:8px;height:8px;background:#191919;transform:rotate(45deg);border-radius:0}.pd-tkey{width:2px;height:12px;background:#dc3c3d}
.pd-c0{background:#f2f2f2}.pd-c1{background:#84b9f3}.pd-c2{background:#338ced}.pd-c3{background:#1b64be}.pd-c4{background:#0e3d7e}
.pd-heat{display:grid;grid-template-columns:minmax(90px,130px) minmax(0,1fr);gap:2px 10px;align-items:center}
.pd-hname,.pd-gname{font-size:.75rem;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.pd-hrow{display:grid;grid-template-columns:repeat(var(--w),minmax(0,1fr));gap:2px}.pd-hrow i{height:21px;border-radius:3px}.pd-hrow i:hover{outline:2px solid #191919}
.pd-months{position:relative;height:18px;font-size:.75rem;color:#666}.pd-months span{position:absolute;white-space:nowrap}
.pd-gantt{display:grid;grid-template-columns:minmax(110px,38%) minmax(0,1fr);gap:0 10px;align-items:center}
.pd-grow{position:relative;height:30px;border-bottom:1px solid #f0f0f0}
.pd-grow b{position:absolute;top:8px;height:14px;border-radius:4px;min-width:6px}.pd-grow b:hover,.pd-grow b:focus{outline:2px solid #191919;outline-offset:1px}
.pd-grow u{position:absolute;top:0;bottom:-1px;width:2px;margin-left:-1px;background:#dc3c3d;pointer-events:none}
.pd-ms{position:absolute;top:10px;width:10px;height:10px;margin-left:-5px;background:#191919;border:1px solid #fff;transform:rotate(45deg)}
.pd-people{display:grid;grid-template-columns:repeat(auto-fill,minmax(205px,1fr));gap:14px 12px}
.pd-person{display:flex;gap:12px;min-width:0}.pd-who{min-width:0}.pd-who strong{display:block;font-size:.8125rem;font-weight:600}.pd-who small{display:block;color:#666;font-size:.75rem}
.pd-av{position:relative;flex:none;width:48px;height:48px;border-radius:50%;background:conic-gradient(#257de0 calc(var(--p)*1%),#e7e7e7 0)}
.pd-av span{position:absolute;inset:4px;border-radius:50%;background:#fff;display:flex;align-items:center;justify-content:center;font-weight:600;font-size:.875rem}
.pd-av b{position:absolute;right:-6px;top:-4px;min-width:20px;height:20px;border-radius:10px;background:#191919;color:#fff;font-size:.6875rem;line-height:16px;text-align:center;border:2px solid #fff;padding:0 3px;box-sizing:border-box}
.pd-dots{display:flex;flex-wrap:wrap;gap:3px;margin:4px 0}.pd-dots i{width:10px;height:10px;border-radius:50%}
.pd-badges{display:flex;flex-wrap:wrap;gap:4px}.pd-badges em{font-style:normal;font-size:.6875rem;border:1px solid #c2c2c2;border-radius:10px;padding:0 7px;line-height:18px;white-space:nowrap}.pd-badges .fa{font-size:10px;color:#666}
.pd details{font-size:.75rem;margin-top:8px}.pd summary{cursor:pointer;color:#666}.pd-scroll{overflow:auto;max-height:260px}.pd table{border-collapse:collapse;width:100%;margin-top:6px}
.pd th,.pd td{text-align:left;padding:4px 8px;border-bottom:1px solid #e7e7e7}.pd .n{text-align:right;font-variant-numeric:tabular-nums}
.pd-end{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:12px 24px;margin-top:16px;background:#fff;border:1px solid #e7e7e7;border-radius:8px;padding:16px 20px}
.pd-end>div{flex:1 1 400px}.pd-end strong{font-size:1.05rem}
.pd-tip{position:fixed;z-index:1000;pointer-events:none;background:#191919;color:#fff;font-size:.75rem;padding:5px 9px;border-radius:5px;max-width:280px}
"""
JS = """// One tooltip for every mark that carries data-tip, on hover and on keyboard focus.
const tip = document.createElement('div');
tip.className = 'pd-tip';
tip.hidden = true;
tip.setAttribute('role', 'presentation');
document.body.append(tip);
const show = (mark, x, y) => {
    tip.hidden = !mark;
    if (!mark) return;
    tip.textContent = mark.dataset.tip;
    tip.style.left = Math.max(4, Math.min(x + 12, innerWidth - tip.offsetWidth - 8)) + 'px';
    tip.style.top = (y + 18 + tip.offsetHeight > innerHeight ? y - tip.offsetHeight - 10 : y + 18) + 'px';
};
document.addEventListener('mousemove', event => show(event.target.closest('.pd [data-tip]'), event.clientX, event.clientY));
document.addEventListener('focusin', event => {
    const mark = event.target.closest('.pd [data-tip]');
    const box = mark && mark.getBoundingClientRect();
    show(mark, box ? box.left : 0, box ? box.bottom - 10 : 0);
});
document.addEventListener('scroll', () => show(null), true);"""
if __name__ == "__main__":
    css = re.sub(r"\n", "", CSS)
    js = "\n".join(("            " + l).rstrip() for l in JS.split("\n"))
    (pathlib.Path(sys.argv[1]) / "pages" / "p00015-project-dashboard.apx").write_text(f"""page 15 (
    name: Project dashboard
    alias: PROJECT-DASHBOARD
    title: Project dashboard
    appearance {{
        pageTemplate: @/standard
        templateOptions: #DEFAULT#
    }}
    navigation {{
        cursorFocus: doNotFocusCursor
        warnOnUnsavedChanges: false
    }}
    javaScript {{
        executeWhenPageLoads:
            ```javascript-browser
{js}
            ```
    }}
    css {{
        inline: "{css}"
    }}
    security {{
        pageAccessProtection: argumentsMustHaveChecksum
    }}

    region dashboard (
        name: Project dashboard
        type: dynamicContent
        source {{
            plsqlFunctionBody: return mca_dashboard.page_html;
        }}
        layout {{
            sequence: 10
            slot: body
        }}
        appearance {{
            template: @/blank-with-attributes
            templateOptions: #DEFAULT#
        }}
    )

)
""")
