-- Project dashboard (page 15): the opening page, over the raw EBA_PROJECT* tables only.
-- It reads no ontology object on purpose: it shows what the data says before anything explains what it means.
set define off

create or replace package mca_dashboard authid definer as
  function page_html return clob;
end;
/

create or replace package body mca_dashboard as
  g_today date := trunc(sysdate);
  g_first date;   -- Monday of the first week
  g_last  date;   -- Sunday of the last week
  g_weeks pls_integer;

  function esc(p varchar2) return varchar2 is begin return apex_escape.html_attribute(p); end;
  function n(p number) return varchar2 is begin return to_char(p, 'FM999G999G999G990', 'nls_numeric_characters=''.,'''); end;
  function px(p number) return varchar2 is begin return to_char(round(p, 2), 'FM99990D09', 'nls_numeric_characters=''.,'''); end;
  function d(p date) return varchar2 is begin return to_char(p, 'FMDD Mon', 'nls_date_language=english'); end;
  function plural(p number, w varchar2) return varchar2 is begin return n(p) || ' ' || w || case when p <> 1 then 's' end; end;
  -- How far across the time axis a date sits, in percent.
  function pos(p date) return number is begin return (p - g_first) / (g_last + 1 - g_first) * 100; end;
  function st_class(p varchar2) return varchar2 is
  begin
    return case p when 'COMPLETED' then 'pd-done' when 'IN-PROGRESS' then 'pd-prog' when 'ASSIGNED' then 'pd-asgn' else 'pd-other' end;
  end;

  function frame(p_title varchar2, p_sub varchar2, p_body clob, p_question varchar2, p_table clob default null) return clob is
    h clob;
  begin
    h := '<section class="pd-frame"><h2>' || p_title || '</h2><p class="pd-sub">' || p_sub || '</p><div class="pd-body">';
    h := h || p_body;
    h := h || '</div><p class="pd-ask"><span class="fa fa-question-circle-o" aria-hidden="true"></span> ' || p_question || '</p>';
    if p_table is not null then
      h := h || '<details><summary>Show as a table</summary><div class="pd-scroll"><table>';
      h := h || p_table;
      h := h || '</table></div></details>';
    end if;
    return h || '</section>';
  end;

  function status_legend return varchar2 is
  begin
    return '<span><i class="pd-key pd-done"></i>Completed</span><span><i class="pd-key pd-prog"></i>In progress</span><span><i class="pd-key pd-asgn"></i>Assigned</span>';
  end;

  -- The axis labels under the heat map and over the Gantt: one for each month.
  function months return varchar2 is
    h varchar2(4000);
    m date := trunc(g_first, 'MM');
  begin
    while m <= g_last loop
      -- No label for a month with under 10 days on the axis: it would run into the next one.
      if least(last_day(m), g_last) - greatest(m, g_first) >= 9 then
        h := h || '<span style="left:' || px(pos(greatest(m, g_first))) || '%">' || to_char(m, 'Mon', 'nls_date_language=english') || '</span>';
      end if;
      m := add_months(m, 1);
    end loop;
    return '<div class="pd-months">' || h || '</div>';
  end;

  -- Frame 1. Bars and a line that share one scale: both count tasks.
  function weeks_html return clob is
    w constant number := 640; ht constant number := 290;
    x0 constant number := 30; y0 constant number := 254; top constant number := 14;
    l_step number; l_bar number; l_max number; l_tick number; x number; y number;
    l_stop date; svg clob; line varchar2(32000); dots varchar2(32000); hits varchar2(32000); t clob;
    l_month varchar2(10) := '-'; m varchar2(10); tip varchar2(400);
    function yy(p number) return number is begin return y0 - (y0 - top) * p / l_max; end;
  begin
    select greatest(nvl(max(count(*)), 1), 1) into l_max from eba_project_tasks group by trunc(end_date, 'IW');
    l_tick := case when l_max <= 10 then 2 when l_max <= 25 then 5 when l_max <= 50 then 10 else ceil(l_max / 50) * 10 end;
    l_max := ceil(l_max / l_tick) * l_tick;
    -- The line ends with the last full week, or later if later work is already complete.
    select greatest(trunc(g_today, 'IW') - 7, nvl(max(trunc(end_date, 'IW')), g_first)) into l_stop from eba_project_tasks where is_complete_yn = 'Y';
    l_step := (w - x0 - 6) / g_weeks;
    l_bar := least(24, l_step * .66);
    svg := '<svg viewBox="0 0 ' || w || ' ' || ht || '" role="img" aria-label="Tasks due each week, and how many of them are complete">';
    for i in 0 .. l_max / l_tick loop
      y := yy(i * l_tick);
      svg := svg || '<line class="' || case when i = 0 then 'pd-base' else 'pd-grid' end || '" x1="' || x0 || '" x2="' || w || '" y1="' || px(y) || '" y2="' || px(y) || '"/>'
        || '<text x="' || (x0 - 7) || '" y="' || px(y + 4) || '" text-anchor="end">' || i * l_tick || '</text>';
    end loop;
    t := '<tr><th>Week from</th><th class="n">Tasks due</th><th class="n">Complete</th></tr>';
    for r in (select g.wk, count(k.id) due, count(case when k.is_complete_yn = 'Y' then 1 end) done
                from (select g_first + 7 * (level - 1) wk from dual connect by level <= g_weeks) g
                left join eba_project_tasks k on trunc(k.end_date, 'IW') = g.wk
               group by g.wk order by g.wk) loop
      x := x0 + l_step * (r.wk - g_first) / 7;
      y := yy(r.due);
      if r.due > 0 then
        svg := svg || '<path class="pd-bar" d="M' || px(x + (l_step - l_bar) / 2) || ' ' || y0 || 'V' || px(least(y + 4, y0)) || 'q0 -4 4 -4h' || px(l_bar - 8) || 'q4 0 4 4V' || y0 || 'z"/>';
      end if;
      if r.wk <= l_stop then
        line := line || case when line is null then 'M' else 'L' end || px(x + l_step / 2) || ' ' || px(yy(r.done));
        dots := dots || '<circle class="pd-dot" r="4" cx="' || px(x + l_step / 2) || '" cy="' || px(yy(r.done)) || '"/>';
      end if;
      m := to_char(r.wk, 'Mon', 'nls_date_language=english');
      if m <> l_month and (r.wk > g_first or to_char(g_first + 7, 'MM') = to_char(g_first, 'MM')) then
        svg := svg || '<text x="' || px(x + (l_step - l_bar) / 2) || '" y="' || (y0 + 20) || '">' || m || '</text>';
        l_month := m;
      end if;
      tip := 'Week from ' || d(r.wk) || ': ' || plural(r.due, 'task') || ' due, ' || r.done || ' complete';
      hits := hits || '<rect class="pd-hit" x="' || px(x) || '" y="' || top || '" width="' || px(l_step) || '" height="' || (y0 - top) || '" data-tip="' || tip || '"/>';
      t := t || '<tr><td>' || d(r.wk) || '</td><td class="n">' || r.due || '</td><td class="n">' || r.done || '</td></tr>';
    end loop;
    svg := svg || '<path class="pd-line" d="' || line || '"/>';
    svg := svg || dots;
    svg := svg || hits;
    svg := svg || '</svg><div class="pd-legend"><span><i class="pd-key pd-done"></i>Tasks due</span><span><i class="pd-key pd-lkey"></i>Of those, complete</span></div>';
    return frame('Work due and work done', 'Tasks by the week they end', svg, 'Some weeks fall short. Does it matter?', t);
  end;

  -- Frame 2. Person by week.
  function heat_html return clob is
    h clob; t clob; l_who varchar2(255); first_row boolean := true;
  begin
    h := '<div class="pd-heat" style="--w:' || g_weeks || '">';
    t := '<tr><th>Person</th><th>Busiest week from</th><th class="n">Tasks that week</th><th class="n">Weeks with work</th></tr>';
    for r in (with g as (select g_first + 7 * (level - 1) wk from dual connect by level <= g_weeks),
                   p as (select assignee, count(*) tasks from eba_project_tasks where assignee is not null group by assignee)
              select p.assignee, p.tasks, g.wk, count(k.id) c
                from p cross join g
                left join eba_project_tasks k on k.assignee = p.assignee and k.start_date < g.wk + 7 and k.end_date >= g.wk
               group by p.assignee, p.tasks, g.wk order by p.tasks desc, p.assignee, g.wk) loop
      if l_who is null or l_who <> r.assignee then
        if not first_row then h := h || '</div>'; end if;
        first_row := false;
        l_who := r.assignee;
        h := h || '<div class="pd-hname">' || esc(r.assignee) || '</div><div class="pd-hrow">';
      end if;
      h := h || '<i class="pd-c' || least(r.c, 4) || '" data-tip="' || esc(r.assignee) || ', week from ' || d(r.wk) || ': ' || plural(r.c, 'task') || '"></i>';
    end loop;
    if not first_row then h := h || '</div>'; end if;
    h := h || '<div></div>' || months || '</div><div class="pd-legend"><span>Tasks in the week</span><span><i class="pd-key pd-c0"></i>0</span><span><i class="pd-key pd-c1"></i>1</span>'
      || '<span><i class="pd-key pd-c2"></i>2</span><span><i class="pd-key pd-c3"></i>3</span><span><i class="pd-key pd-c4"></i>4 or more</span></div>';
    for r in (with g as (select g_first + 7 * (level - 1) wk from dual connect by level <= g_weeks),
                   c as (select k.assignee, g.wk, count(*) cnt from g join eba_project_tasks k on k.start_date < g.wk + 7 and k.end_date >= g.wk
                          where k.assignee is not null group by k.assignee, g.wk)
              select assignee, max(cnt) top_cnt, min(wk) keep (dense_rank last order by cnt) wk, count(*) weeks from c group by assignee order by sum(cnt) desc, assignee) loop
      t := t || '<tr><td>' || esc(r.assignee) || '</td><td>' || d(r.wk) || '</td><td class="n">' || r.top_cnt || '</td><td class="n">' || r.weeks || '</td></tr>';
    end loop;
    return frame('Who is busy, and when', 'Tasks under way for each person, week by week', h, 'Dark means busy. Is it work that anything else depends on?', t);
  end;

  -- Frame 3. One bar for each project, from its first task's start to its last task's end.
  function gantt_html return clob is
    h clob; t clob; tip varchar2(1000);
  begin
    h := '<div class="pd-gantt"><div></div>' || months;
    t := '<tr><th>Project</th><th>Status</th><th>First task starts</th><th>Last task ends</th><th class="n">Tasks</th><th class="n">Complete</th><th class="n">Milestones</th></tr>';
    for r in (select p.id, p.name, s.code, s.description st, min(k.start_date) d1, max(k.end_date) d2, count(*) tasks,
                     count(case when k.is_complete_yn = 'Y' then 1 end) done,
                     (select count(*) from eba_project_milestones m where m.project_id = p.id) ms
                from eba_projects p join eba_project_tasks k on k.project_id = p.id left join eba_project_status s on s.id = p.status_id
               group by p.id, p.name, s.code, s.description order by d1, d2, p.name) loop
      tip := esc(r.name) || ': ' || esc(r.st) || ', ' || d(r.d1) || ' to ' || d(r.d2) || ', ' || r.done || ' of ' || plural(r.tasks, 'task') || ' complete';
      h := h || '<div class="pd-gname" title="' || esc(r.name) || '">' || esc(r.name) || '</div><div class="pd-grow"><b class="' || st_class(r.code) || '" tabindex="0" role="img" aria-label="' || tip
        || '" data-tip="' || tip || '" style="left:' || px(pos(r.d1)) || '%;width:' || px(pos(r.d2 + 1) - pos(r.d1)) || '%"></b>';
      for m in (select name, due_date from eba_project_milestones where project_id = r.id and due_date between g_first and g_last order by due_date) loop
        h := h || '<i class="pd-ms" style="left:' || px(pos(trunc(m.due_date) + .5)) || '%" data-tip="Milestone due ' || d(m.due_date) || ': ' || esc(m.name) || '"></i>';
      end loop;
      if g_today between g_first and g_last then
        h := h || '<u style="left:' || px(pos(g_today + .5)) || '%"></u>';
      end if;
      h := h || '</div>';
      t := t || '<tr><td>' || esc(r.name) || '</td><td>' || esc(r.st) || '</td><td>' || d(r.d1) || '</td><td>' || d(r.d2) || '</td><td class="n">' || r.tasks || '</td><td class="n">' || r.done
        || '</td><td class="n">' || r.ms || '</td></tr>';
    end loop;
    h := h || '</div><div class="pd-legend">' || status_legend || '<span><i class="pd-key pd-mkey"></i>Milestone due</span>'
      || case when g_today between g_first and g_last then '<span><i class="pd-key pd-tkey"></i>Today, ' || d(g_today) || '</span>' end || '</div>';
    return frame('The project timeline', 'From each project''s first task to its last', h, 'Which of these projects is late?', t);
  end;

  -- Frame 4. Badges are plain counts.
  function people_html return clob is
    h clob; b varchar2(1000); ini varchar2(10); pct number;
  begin
    h := '<div class="pd-people">';
    for r in (with k as (select assignee who, count(*) tasks, count(distinct project_id) projects, count(case when is_complete_yn = 'Y' then 1 end) done
                           from eba_project_tasks where assignee is not null group by assignee),
                   l as (select project_lead who, count(*) leads from eba_projects where project_lead is not null group by project_lead)
              select coalesce(k.who, l.who) who, nvl(k.tasks, 0) tasks, nvl(k.projects, 0) projects, nvl(k.done, 0) done, nvl(l.leads, 0) leads,
                     rank() over (order by nvl(k.tasks, 0) desc) rt, rank() over (order by nvl(k.projects, 0) desc) rp
                from k full join l on l.who = k.who order by nvl(l.leads, 0) desc, nvl(k.projects, 0) desc, nvl(k.tasks, 0) desc, 1) loop
      ini := upper(substr(r.who, 1, 1) || case when instr(r.who, ' ') > 0 then substr(r.who, instr(r.who, ' ', -1) + 1, 1) end);
      pct := case when r.tasks > 0 then round(r.done / r.tasks * 100) else 0 end;
      b := case when r.leads > 0 then '<em><span class="fa fa-star" aria-hidden="true"></span> Leads ' || r.leads || '</em>' end
        || case when r.rt = 1 then '<em><span class="fa fa-tasks" aria-hidden="true"></span> Most tasks</em>' end
        || case when r.rp = 1 then '<em><span class="fa fa-cubes" aria-hidden="true"></span> Most projects</em>' end
        || case when r.tasks > 0 and r.done = r.tasks then '<em><span class="fa fa-check" aria-hidden="true"></span> All done</em>' end;
      h := h || '<div class="pd-person"><div class="pd-av" style="--p:' || pct || '" data-tip="' || pct || '% of tasks complete"><span>' || esc(ini) || '</span><b data-tip="Works on ' || plural(r.projects, 'project') || '">' || r.projects
        || '</b></div><div class="pd-who"><strong>' || esc(r.who) || '</strong><small>' || r.done || ' of ' || plural(r.tasks, 'task') || ' done</small><div class="pd-dots">';
      for p in (select p.name, s.code, s.description st, count(*) c from eba_project_tasks k join eba_projects p on p.id = k.project_id left join eba_project_status s on s.id = p.status_id
                 where k.assignee = r.who group by p.id, p.name, s.code, s.description, s.display_order order by s.display_order desc, p.id) loop
        h := h || '<i class="' || st_class(p.code) || '" data-tip="' || esc(p.name) || ' (' || esc(p.st) || '): ' || plural(p.c, 'task') || '"></i>';
      end loop;
      h := h || '</div><div class="pd-badges">' || b || '</div></div></div>';
    end loop;
    h := h || '</div><div class="pd-legend"><span>One dot for each project:</span>' || status_legend || '</div>';
    return frame('People and their projects', 'The number is how many projects each person works on. The ring is the share of their tasks done.', h, 'Whose open work puts a project at risk?');
  end;

  function page_html return clob is
    h clob;
    procedure tile(p_v varchar2, p_l varchar2) is begin h := h || '<div><b>' || p_v || '</b><span>' || p_l || '</span></div>'; end;
  begin
    select trunc(min(start_date), 'IW'), trunc(max(end_date), 'IW') + 6 into g_first, g_last from eba_project_tasks;
    if g_first is null then return '<p>There are no project tasks to show.</p>'; end if;
    g_weeks := (g_last + 1 - g_first) / 7;
    h := '<div class="pd"><div class="pd-tiles">';
    for r in (select * from (select count(*) p, sum(budget) b from eba_projects),
                            (select count(*) t, count(case when is_complete_yn = 'Y' then 1 end) dn, sum(cost) c, count(distinct assignee) w from eba_project_tasks)) loop
      tile(n(r.p), 'projects');
      tile(n(r.dn) || ' <small>of ' || n(r.t) || '</small>', 'tasks complete');
      tile(n(r.w), 'people');
      tile(n(r.b), 'total budget');
      tile(n(r.c), 'task cost recorded');
    end loop;
    h := h || '</div><div class="pd-grid4">';
    h := h || weeks_html;
    h := h || heat_html;
    h := h || gantt_html;
    h := h || people_html;
    h := h || '</div><div class="pd-end"><div><strong>Plenty of data. Not much meaning.</strong><p>Every number here comes straight from the project tables. '
      || 'But ask a simple question, such as which projects are late, and the charts can''t say what "late" means.</p></div><a class="t-Button t-Button--hot" href="f?p='
      || v('APP_ID') || ':1:' || v('APP_SESSION') || '">See what the ontology adds</a></div></div>';
    return h;
  end;
end;
/
show errors
