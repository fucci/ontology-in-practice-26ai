-- MCA | Ontology demo app: AI Operations (instrumentation, metering and the dashboard behind pages 11 to 13)
-- Run BEFORE setup.sql and ask-setup.sql: their packages make every AI call through MCA_AI_LOG.
-- Adapted from CaseWeave's AI Operations. Re-runnable: existing tables and their rows are kept.
-- The log never holds a question, a prompt or an answer: only references, counts, times and errors.
set define off

declare
  procedure ddl(p varchar2) is
  begin
    execute immediate p;
  exception when others then
    if sqlcode not in (-955) then raise; end if;  -- already there
  end;
begin
  -- One row per thing a person asked the app to do: a question, a search, an index rebuild.
  ddl(q'~create table mca_ai_request(
    request_id  number generated always as identity primary key,
    started_at  timestamp with time zone default systimestamp not null,
    page_id     number not null,
    kind        varchar2(10) not null check (kind in ('ASK', 'SEARCH', 'INDEX')),
    model_id    varchar2(200),
    user_name   varchar2(255),
    qa_id       number,                 -- mca_ask_question, while that row exists (no foreign key: the meter outlives Clean up)
    status      varchar2(10) default 'RUNNING' not null,
    elapsed_ms  number,
    source      varchar2(10) default 'LIVE' not null)~');
  -- One row per call: to a model, or a database step done for a request.
  ddl(q'~create table mca_ai_call(
    call_id       number generated always as identity primary key,
    called_at     timestamp with time zone default systimestamp not null,
    request_id    number references mca_ai_request on delete cascade,
    page_id       number,
    user_name     varchar2(255),
    layer         varchar2(10) not null check (layer in ('LLM', 'VECTOR', 'RDF', 'SQL')),
    step          varchar2(20) not null,
    model_id      varchar2(200),
    destination   varchar2(15) not null check (destination in ('AI_SERVICE', 'IN_DATABASE', 'NONE')),
    status        varchar2(10) not null check (status in ('OK', 'FAILED', 'BLOCKED')),
    error_code    varchar2(20),
    error_text    varchar2(400),
    elapsed_ms    number,
    input_tokens  number,
    output_tokens number,
    total_tokens  number,
    row_count     number,
    budget_flag   varchar2(10),
    source        varchar2(10) default 'LIVE' not null)~');
  ddl('create index mca_ai_call_i1 on mca_ai_call(called_at)');
  ddl('create index mca_ai_call_i2 on mca_ai_call(request_id)');
  ddl(q'~create table mca_ai_price(
    model_id      varchar2(200) primary key,
    input_per_m   number not null check (input_per_m >= 0),
    output_per_m  number not null check (output_per_m >= 0),
    updated_by    varchar2(255),
    updated_at    timestamp with time zone default systimestamp not null)~');
  -- One row: the app's monthly budget and the currency of all prices.
  ddl(q'~create table mca_ai_budget(
    id            number default 1 primary key check (id = 1),
    currency      varchar2(3) default 'USD' not null,
    monthly_limit number check (monthly_limit > 0),
    enforcement   varchar2(5) default 'WARN' not null check (enforcement in ('WARN', 'BLOCK')),
    updated_by    varchar2(255),
    updated_at    timestamp with time zone default systimestamp not null)~');
  execute immediate 'insert into mca_ai_budget(id) select 1 from dual where not exists (select 1 from mca_ai_budget)';
  commit;
end;
/

create or replace view mca_ai_call_v as
select c.call_id, c.called_at, c.request_id, c.page_id,
       case c.page_id when 4 then 'Ask the ontology' when 5 then 'Meaning search' when 6 then 'Ask the Project'
                      when 7 then 'Ask the Ontology +' when 8 then 'Ask the Ontology (SPARQL)'
                      else 'Other' end page_name,
       c.user_name, c.layer,
       case c.layer when 'LLM' then 'Language model' when 'VECTOR' then 'Embeddings' when 'RDF' then 'RDF graph and reasoner'
                    when 'SQL' then 'SQL' end layer_name,
       c.step,
       case c.step when 'PLAN' then 'Write the queries' when 'FIX' then 'Correct a failed query'
                   when 'ANSWER' then 'Word the answer' when 'REWRITE' then 'Rewrite after citation check'
                   when 'RUN_QUERY' then 'Run a query' when 'REFRESH' then 'Refresh the reasoner''s conclusions'
                   when 'GROUNDING' then 'Read definitions and conclusions'
                   when 'EMBED_QUERY' then 'Embed a search' when 'EMBED_INDEX' then 'Embed the index'
                   else initcap(replace(c.step, '_', ' ')) end step_name,
       c.model_id, c.destination,
       case c.destination when 'AI_SERVICE' then 'AI service' when 'IN_DATABASE' then 'Stayed in the database'
                          else 'Not sent (over budget)' end dest_name,
       c.status, c.error_code, c.error_text, c.elapsed_ms, c.input_tokens, c.output_tokens, c.total_tokens, c.row_count,
       c.budget_flag, c.source,
       -- Tokens a model spent thinking before it answered: in the total, in neither count, and billed as output.
       greatest(c.total_tokens - c.input_tokens - nvl(c.output_tokens, 0), 0) hidden_tokens,
       case when p.model_id is not null and c.input_tokens is not null then
         (c.input_tokens * p.input_per_m + greatest(nvl(c.output_tokens, 0), nvl(c.total_tokens, 0) - c.input_tokens) * p.output_per_m) / 1e6 end est_cost,
       b.currency
  from mca_ai_call c
  left join mca_ai_price p on p.model_id = c.model_id
  cross join mca_ai_budget b;

create or replace package mca_ai_log authid definer as
  -- A request: what the person asked for. The calls that follow belong to it until finish_request.
  procedure start_request(p_page number, p_kind varchar2, p_service varchar2, p_qa_id number default null);
  procedure finish_request(p_status varchar2);
  -- The two ways this app reaches a model. Both check the budget, time the call and log it, also when it fails.
  function generate(p_step varchar2, p_prompt clob, p_system clob, p_service varchar2, p_temperature number,
                    p_reasoning varchar2 default null) return clob;
  function embed(p_step varchar2, p_value clob, p_service varchar2) return vector;
  -- A database step done for the request. p_started is dbms_utility.get_time at its start.
  procedure log_db(p_layer varchar2, p_step varchar2, p_started number, p_rows number default null,
                   p_error varchar2 default null);
  -- Called by APEX after each model reply: this is where the real token counts come from.
  procedure on_response(p_param in apex_ai.t_chat_response_handler_param,
                        p_result in out nocopy apex_ai.t_chat_response_handler_result);
  -- Estimated spend so far this calendar month (priced calls only).
  function month_spend return number;
  function model_name(p_service varchar2) return varchar2;
end mca_ai_log;
/

create or replace package body mca_ai_log as
  type t_names is table of varchar2(200) index by varchar2(255);
  g_names   t_names;
  g_request number;
  g_page    number;
  g_t0      number;
  g_in      number;
  g_out     number;
  g_total   number;
  g_flag    varchar2(10);

  function who return varchar2 is
  begin
    return upper(nvl(sys_context('APEX$SESSION', 'APP_USER'), user));
  end;

  function model_name(p_service varchar2) return varchar2 is
    l varchar2(200);
  begin
    if p_service is null then return null; end if;
    if not g_names.exists(p_service) then
      select max(model_name) into l from apex_workspace_ai_services where remote_server_static_id = p_service;
      if l is null then
        select max(remote_server_name) into l from apex_workspace_remote_servers where remote_server_static_id = p_service;
      end if;
      g_names(p_service) := nvl(l, p_service);
    end if;
    return g_names(p_service);
  exception when others then
    return substr(p_service, 1, 200);
  end;

  procedure start_request(p_page number, p_kind varchar2, p_service varchar2, p_qa_id number default null) is
    pragma autonomous_transaction;
    l_model varchar2(200) := model_name(p_service);
    l_user  varchar2(255) := who;
  begin
    g_request := null; g_page := p_page; g_t0 := dbms_utility.get_time; g_flag := null;
    insert into mca_ai_request(page_id, kind, model_id, user_name, qa_id)
    values (p_page, p_kind, l_model, l_user, p_qa_id)
    returning request_id into g_request;
    commit;
  exception when others then
    rollback;  -- logging must never break the work it describes
    g_request := null;
  end;

  procedure finish_request(p_status varchar2) is
    pragma autonomous_transaction;
    l_ms number := (dbms_utility.get_time - g_t0) * 10;
  begin
    update mca_ai_request set status = p_status, elapsed_ms = l_ms where request_id = g_request;
    commit;
    g_request := null; g_page := null; g_t0 := null;
  exception when others then
    rollback;
    g_request := null; g_page := null; g_t0 := null;
  end;

  procedure log_call(p_layer varchar2, p_step varchar2, p_model varchar2, p_destination varchar2, p_status varchar2,
                     p_started number, p_in number default null, p_out number default null, p_total number default null,
                     p_rows number default null, p_error varchar2 default null) is
    pragma autonomous_transaction;
    l_user varchar2(255) := who;
    l_ms   number := case when p_started is not null then (dbms_utility.get_time - p_started) * 10 end;
    l_page number := nvl(g_page, to_number(sys_context('APEX$SESSION', 'APP_PAGE_ID') default null on conversion error));
  begin
    insert into mca_ai_call(request_id, page_id, user_name, layer, step, model_id, destination, status, error_code,
                            error_text, elapsed_ms, input_tokens, output_tokens, total_tokens, row_count, budget_flag)
    values (g_request, l_page, l_user, p_layer, p_step, p_model, p_destination, p_status,
            regexp_substr(p_error, 'ORA-\d+'), substr(regexp_substr(p_error, '[^' || chr(10) || ']+'), 1, 400), l_ms,
            p_in, p_out, p_total, p_rows, case when p_destination = 'AI_SERVICE' then g_flag end);
    commit;
  exception when others then
    rollback;
  end;

  function month_spend return number is
    n number;
  begin
    select nvl(sum(est_cost), 0) into n from mca_ai_call_v where called_at >= trunc(sysdate, 'MM');
    return n;
  end;

  procedure check_budget(p_layer varchar2, p_step varchar2, p_model varchar2) is
    b mca_ai_budget%rowtype;
  begin
    g_flag := null;
    select * into b from mca_ai_budget where id = 1;
    if b.monthly_limit is null or month_spend < b.monthly_limit then return; end if;
    if b.enforcement = 'BLOCK' then
      log_call(p_layer, p_step, p_model, 'NONE', 'BLOCKED', null,
               p_error => 'Monthly AI budget of ' || b.currency || ' ' || b.monthly_limit || ' reached.');
      raise_application_error(-20490, 'This month''s AI budget has been reached, so the call was not made. '
        || 'An administrator can raise it on the AI prices and budget page.');
    end if;
    g_flag := 'OVER';
  exception when no_data_found then null;
  end;

  procedure on_response(p_param in apex_ai.t_chat_response_handler_param,
                        p_result in out nocopy apex_ai.t_chat_response_handler_result) is
  begin
    if p_result.response.input_tokens is not null then g_in := nvl(g_in, 0) + p_result.response.input_tokens; end if;
    if p_result.response.output_tokens is not null then g_out := nvl(g_out, 0) + p_result.response.output_tokens; end if;
    if p_result.response.total_tokens is not null then g_total := nvl(g_total, 0) + p_result.response.total_tokens; end if;
  end;

  function generate(p_step varchar2, p_prompt clob, p_system clob, p_service varchar2, p_temperature number,
                    p_reasoning varchar2 default null) return clob is
    l_model varchar2(200) := model_name(p_service);
    t0      number;
    l_reply clob;
  begin
    check_budget('LLM', p_step, l_model);
    g_in := null; g_out := null; g_total := null;
    t0 := dbms_utility.get_time;
    begin
      l_reply := apex_ai.generate(p_prompt => p_prompt, p_system_prompt => p_system, p_service_static_id => p_service,
                                  p_temperature => p_temperature, p_reasoning_effort => p_reasoning,
                                  p_response_handler_procedure => lower($$plsql_unit_owner) || '.mca_ai_log.on_response');
    exception when others then
      log_call('LLM', p_step, l_model, 'AI_SERVICE', 'FAILED', t0, g_in, g_out, nvl(g_total, g_in + g_out), p_error => sqlerrm);
      raise;
    end;
    log_call('LLM', p_step, l_model, 'AI_SERVICE', 'OK', t0, g_in, g_out, nvl(g_total, g_in + g_out));
    return l_reply;
  end;

  function embed(p_step varchar2, p_value clob, p_service varchar2) return vector is
    l_model varchar2(200) := model_name(p_service);
    t0      number;
    l_vec   vector;
  begin
    check_budget('VECTOR', p_step, l_model);
    t0 := dbms_utility.get_time;
    begin
      l_vec := apex_ai.get_vector_embeddings(p_value => p_value, p_service_static_id => p_service);
    exception when others then
      log_call('VECTOR', p_step, l_model, 'AI_SERVICE', 'FAILED', t0, p_error => sqlerrm);
      raise;
    end;
    log_call('VECTOR', p_step, l_model, 'AI_SERVICE', 'OK', t0);  -- APEX reports no token count for embeddings
    return l_vec;
  end;

  procedure log_db(p_layer varchar2, p_step varchar2, p_started number, p_rows number default null,
                   p_error varchar2 default null) is
  begin
    log_call(p_layer, p_step, null, 'IN_DATABASE', case when p_error is null then 'OK' else 'FAILED' end, p_started,
             p_rows => p_rows, p_error => p_error);
  end;
end mca_ai_log;
/

create or replace package mca_ai_ops authid definer as
  -- The sections of page 11. p_days: how far back. The other filters are optional.
  function effort_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob;
  function grid_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob;
  function spend_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob;
  function health_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob;
  function trust_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob;
  function data_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob;
  function pages_html(p_days number, p_user varchar2) return clob;
  -- Page 13.
  function prices_html return clob;
  function budget_html return clob;
  procedure save_price(p_model varchar2, p_in number, p_out number);
  procedure delete_price(p_model varchar2);
  procedure save_budget(p_limit number, p_enforcement varchar2, p_currency varchar2);
  -- Workspace administrators only (the authorization scheme of pages 11 to 13).
  function is_admin return boolean;
  -- The filter of the section being built; read by the mca_ai_ops_*_v views.
  function f_days return number;
  function f_page return number;
  function f_model return varchar2;
  function f_user return varchar2;
end mca_ai_ops;
/

create or replace view mca_ai_ops_calls_v as
select * from mca_ai_call_v
 where called_at >= systimestamp - numtodsinterval(mca_ai_ops.f_days, 'DAY')
   and (mca_ai_ops.f_page is null or page_id = mca_ai_ops.f_page)
   and (mca_ai_ops.f_model is null or model_id = mca_ai_ops.f_model)
   and (mca_ai_ops.f_user is null or user_name = mca_ai_ops.f_user);

create or replace view mca_ai_ops_requests_v as
select r.*, case page_id when 4 then 'Ask the ontology' when 5 then 'Meaning search' when 6 then 'Ask the Project'
                         when 7 then 'Ask the Ontology +' when 8 then 'Ask the Ontology (SPARQL)' else 'Other' end page_name
  from mca_ai_request r
 where started_at >= systimestamp - numtodsinterval(mca_ai_ops.f_days, 'DAY')
   and (mca_ai_ops.f_page is null or page_id = mca_ai_ops.f_page)
   and (mca_ai_ops.f_model is null or model_id = mca_ai_ops.f_model)
   and (mca_ai_ops.f_user is null or user_name = mca_ai_ops.f_user);

create or replace package body mca_ai_ops as
  type t_filter is record(days number := 30, page number, model varchar2(200), usr varchar2(255));
  f t_filter;
  function f_days return number is begin return f.days; end;
  function f_page return number is begin return f.page; end;
  function f_model return varchar2 is begin return f.model; end;
  function f_user return varchar2 is begin return f.usr; end;

  function is_admin return boolean is
    n number;
  begin
    select count(*) into n from apex_workspace_apex_users
     where user_name = sys_context('APEX$SESSION', 'APP_USER') and is_admin = 'Yes';
    return n > 0;
  end;

  procedure need_admin is
  begin
    if not is_admin then raise_application_error(-20403, 'Only a workspace administrator can use AI Operations.'); end if;
  end;

  procedure set_filter(p_days number, p_page number, p_model varchar2, p_user varchar2) is
  begin
    need_admin;
    f.days := nvl(p_days, 30); f.page := p_page; f.model := p_model; f.usr := upper(p_user);
  end;

  function esc(p varchar2) return varchar2 is begin return apex_escape.html(p); end;

  function num(p number, p_dp pls_integer default 0) return varchar2 is
  begin
    return case when p is null then '&mdash;'
                else trim(to_char(round(p, p_dp), case when p_dp = 0 then 'FM999G999G999G990'
                                                       else 'FM999G999G990D' || rpad('0', p_dp, '0') end)) end;
  end;

  function ms(p number) return varchar2 is
  begin
    return case when p is null then '&mdash;' when p < 1000 then round(p) || ' ms'
                when p < 60000 then trim(to_char(p / 1000, 'FM990.0')) || ' s'
                else trim(to_char(p / 60000, 'FM99990.0')) || ' min' end;
  end;

  function pct(p_part number, p_whole number) return varchar2 is
  begin
    return case when nvl(p_whole, 0) = 0 then '&mdash;' else trim(to_char(100 * p_part / p_whole, 'FM990')) || '%' end;
  end;

  function currency return varchar2 is
    c varchar2(3);
  begin
    select nvl(max(currency), 'USD') into c from mca_ai_budget;
    return c;
  end;

  function calls_url(p_page number default null, p_layer varchar2 default null, p_status varchar2 default null,
                     p_dest varchar2 default null, p_step varchar2 default null, p_model varchar2 default null) return varchar2 is
  begin
    return apex_page.get_url(p_page => 12, p_clear_cache => '12',
      p_items => 'P12_DAYS,P12_PAGE,P12_LAYER,P12_MODEL,P12_STATUS,P12_DEST,P12_STEP,P12_USER',
      p_values => f.days || ',' || nvl(p_page, f.page) || ',' || p_layer || ',' || replace(nvl(p_model, f.model), ',') || ','
               || p_status || ',' || p_dest || ',' || p_step || ',' || replace(f.usr, ','));
  end;

  function link(p_text varchar2, p_url varchar2) return varchar2 is
  begin
    return '<a href="' || apex_escape.html_attribute(p_url) || '">' || p_text || '</a>';
  end;

  function tile(p_label varchar2, p_value varchar2, p_sub varchar2 default null, p_url varchar2 default null,
                p_tone varchar2 default null) return varchar2 is
    tag varchar2(1000) := case when p_url is not null then 'a' else 'div' end;
  begin
    return '<' || tag || case when p_url is not null then ' href="' || apex_escape.html_attribute(p_url) || '"' end
        || ' class="mca-ops-tile' || case when p_tone is not null then ' mca-ops-' || p_tone end || '">'
        || '<span class="mca-ops-v">' || p_value || '</span><span class="mca-ops-l">' || esc(p_label) || '</span>'
        || case when p_sub is not null then '<span class="mca-ops-s">' || p_sub || '</span>' end || '</' || tag || '>';
  end;

  -- What one question costs on each page: the same question can be asked on all of them.
  function effort_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob is
    h clob;
    n pls_integer := 0;
  begin
    set_filter(p_days, p_page, p_model, p_user);
    h := '<div class="mca-ops-scroll"><table class="mca-ops-t"><tr><th>Page</th><th>Request</th><th class="n">Requests</th><th class="n">AI calls each</th>'
      || '<th class="n">Tokens each</th><th class="n">Median time</th><th class="n">Model time each</th>'
      || '<th class="n">Database time each</th><th class="n">Cost each</th></tr>';
    for r in (with c as (select request_id, count(case when layer in ('LLM', 'VECTOR') then 1 end) ai,
                                sum(total_tokens) tok, sum(est_cost) cost,
                                sum(case when destination = 'AI_SERVICE' then elapsed_ms end) ai_ms,
                                sum(case when destination = 'IN_DATABASE' then elapsed_ms end) db_ms
                           from mca_ai_call_v where request_id is not null group by request_id)
              select q.page_id, q.page_name, q.kind, count(*) reqs, avg(c.ai) ai, avg(c.tok) tok, avg(c.cost) cost,
                     percentile_cont(0.5) within group (order by q.elapsed_ms) p50, avg(c.ai_ms) ai_ms, avg(c.db_ms) db_ms
                from mca_ai_ops_requests_v q left join c on c.request_id = q.request_id
               group by q.page_id, q.page_name, q.kind order by q.page_id, q.kind) loop
      n := n + 1;
      h := h || '<tr><td>' || link(esc(r.page_name), calls_url(p_page => r.page_id)) || '</td><td>'
        || case r.kind when 'ASK' then 'Question' when 'SEARCH' then 'Search' else 'Index rebuild' end
        || '</td><td class="n">' || num(r.reqs) || '</td><td class="n">' || num(r.ai, 1) || '</td><td class="n">' || num(r.tok)
        || '</td><td class="n">' || ms(r.p50) || '</td><td class="n">' || ms(r.ai_ms) || '</td><td class="n">' || ms(r.db_ms)
        || '</td><td class="n">' || num(r.cost, 5) || '</td></tr>';
    end loop;
    if n = 0 then return '<p class="mca-ops-note">No questions in this period.</p>'; end if;
    return h || '</table></div><p class="mca-ops-note">Averages for each request, except the median time. Database time is the queries, '
             || 'the RDF graph and the reasoner; it was not recorded before AI Operations was added.</p>';
  end;

  function grid_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob is
    h clob;
    function cell(p_page number, p_layer varchar2, p_n number, p_failed number, p_ms number) return varchar2 is
    begin
      return '<td class="n">' || case when p_n = 0 then '<span class="mca-ops-none">&middot;</span>'
          else link(num(p_n), calls_url(p_page => p_page, p_layer => p_layer))
            || case when p_failed > 0 then ' <span class="mca-ops-bad">' || num(p_failed) || ' failed</span>' end
            || '<br><span class="mca-ops-s">' || ms(p_ms) || '</span>' end || '</td>';
    end;
  begin
    set_filter(p_days, p_page, p_model, p_user);
    h := '<div class="mca-ops-scroll"><table class="mca-ops-t"><tr><th>Page</th><th class="n">Language model</th><th class="n">Embeddings</th>'
      || '<th class="n">RDF graph and reasoner</th><th class="n">SQL</th><th class="n">All</th></tr>';
    for r in (select page_id, page_name, count(*) n, count(case when status = 'FAILED' then 1 end) f, sum(elapsed_ms) t,
                     count(case when layer = 'LLM' then 1 end) n1, count(case when layer = 'LLM' and status = 'FAILED' then 1 end) f1, sum(case when layer = 'LLM' then elapsed_ms end) t1,
                     count(case when layer = 'VECTOR' then 1 end) n2, count(case when layer = 'VECTOR' and status = 'FAILED' then 1 end) f2, sum(case when layer = 'VECTOR' then elapsed_ms end) t2,
                     count(case when layer = 'RDF' then 1 end) n3, count(case when layer = 'RDF' and status = 'FAILED' then 1 end) f3, sum(case when layer = 'RDF' then elapsed_ms end) t3,
                     count(case when layer = 'SQL' then 1 end) n4, count(case when layer = 'SQL' and status = 'FAILED' then 1 end) f4, sum(case when layer = 'SQL' then elapsed_ms end) t4
                from mca_ai_ops_calls_v group by page_id, page_name order by page_id) loop
      h := h || '<tr><th>' || esc(r.page_name) || '</th>' || cell(r.page_id, 'LLM', r.n1, r.f1, r.t1)
        || cell(r.page_id, 'VECTOR', r.n2, r.f2, r.t2) || cell(r.page_id, 'RDF', r.n3, r.f3, r.t3)
        || cell(r.page_id, 'SQL', r.n4, r.f4, r.t4) || cell(r.page_id, null, r.n, r.f, r.t) || '</tr>';
    end loop;
    return h || '</table></div><p class="mca-ops-note">Calls, with their total time underneath.</p>';
  end;

  function spend_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob is
    h   clob;
    cur varchar2(3) := currency;
    b   mca_ai_budget%rowtype;
    s   number := mca_ai_log.month_spend;
  begin
    set_filter(p_days, p_page, p_model, p_user);
    select max(monthly_limit), max(enforcement) into b.monthly_limit, b.enforcement from mca_ai_budget;
    for r in (select count(case when destination = 'AI_SERVICE' then 1 end) calls, sum(input_tokens) tin, sum(output_tokens) tout,
                     sum(hidden_tokens) hid, sum(total_tokens) tok, sum(est_cost) cost,
                     count(case when total_tokens is not null and est_cost is null then 1 end) unpriced
                from mca_ai_ops_calls_v) loop
      h := '<div class="mca-ops-tiles">'
        || tile('AI calls', num(r.calls), 'sent to an AI service', calls_url(p_dest => 'AI_SERVICE'))
        || tile('Tokens', num(r.tok), case when r.tok is not null then num(r.tin) || ' in, ' || num(r.tout) || ' out, ' || num(r.hid) || ' thinking, where the split is known' end)
        || tile('Estimated cost', case when r.cost is null then '&mdash;' else cur || ' ' || num(r.cost, 4) end,
                case when r.unpriced > 0 then num(r.unpriced) || ' calls with tokens have no estimate' end,
                apex_page.get_url(p_page => 13), case when r.unpriced > 0 then 'attention' end)
        || tile('Budget this month', case when b.monthly_limit is null then 'Not set' else pct(s, b.monthly_limit) end,
                case when b.monthly_limit is not null then cur || ' ' || num(s, 2) || ' of ' || num(b.monthly_limit, 2) || ', then '
                     || case b.enforcement when 'BLOCK' then 'block' else 'warn' end end,
                apex_page.get_url(p_page => 13),
                case when b.monthly_limit is null then null when s >= b.monthly_limit then 'failed'
                     when s >= 0.8 * b.monthly_limit then 'attention' else 'ok' end)
        || '</div>';
    end loop;
    h := h || '<div class="mca-ops-cols"><div><h3 class="mca-ops-h">By model</h3><table class="mca-ops-t"><tr><th>Model</th>'
           || '<th class="n">Calls</th><th class="n">Tokens</th><th class="n">Cost</th></tr>';
    for r in (select model_id, count(*) calls, sum(total_tokens) tok, sum(est_cost) cost from mca_ai_ops_calls_v
               where model_id is not null group by model_id order by sum(total_tokens) desc nulls last) loop
      h := h || '<tr><td>' || link(esc(r.model_id), calls_url(p_model => r.model_id)) || '</td><td class="n">' || num(r.calls)
             || '</td><td class="n">' || num(r.tok) || '</td><td class="n">' || num(r.cost, 4) || '</td></tr>';
    end loop;
    h := h || '</table></div><div><h3 class="mca-ops-h">By step</h3><table class="mca-ops-t"><tr><th>Step</th>'
           || '<th class="n">Calls</th><th class="n">Tokens</th><th class="n">Time</th></tr>';
    for r in (select step, step_name, count(*) calls, sum(total_tokens) tok, sum(elapsed_ms) t from mca_ai_ops_calls_v
               group by step, step_name order by sum(total_tokens) desc nulls last, sum(elapsed_ms) desc) loop
      h := h || '<tr><td>' || link(esc(r.step_name), calls_url(p_step => r.step)) || '</td><td class="n">' || num(r.calls)
             || '</td><td class="n">' || num(r.tok) || '</td><td class="n">' || ms(r.t) || '</td></tr>';
    end loop;
    h := h || '</table></div><div><h3 class="mca-ops-h">By user</h3><table class="mca-ops-t"><tr><th>User</th>'
           || '<th class="n">AI calls</th><th class="n">Tokens</th><th class="n">Cost</th></tr>';
    for r in (select user_name, count(case when destination = 'AI_SERVICE' then 1 end) calls, sum(total_tokens) tok,
                     sum(est_cost) cost from mca_ai_ops_calls_v group by user_name order by 3 desc nulls last) loop
      h := h || '<tr><td>' || esc(r.user_name) || '</td><td class="n">' || num(r.calls) || '</td><td class="n">' || num(r.tok)
             || '</td><td class="n">' || num(r.cost, 4) || '</td></tr>';
    end loop;
    return h || '</table></div></div><p class="mca-ops-note">Token counts are the AI service''s own, as reported to APEX. '
             || 'APEX reports none for embeddings, so those show calls and time only. Thinking tokens are spent before the answer starts, and are priced as output.</p>';
  end;

  function health_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob is
    h clob;
  begin
    set_filter(p_days, p_page, p_model, p_user);
    for r in (select count(*) calls, count(case when status = 'FAILED' then 1 end) failed,
                     count(case when status = 'BLOCKED' then 1 end) blocked,
                     percentile_cont(0.5) within group (order by case when layer = 'LLM' then elapsed_ms end) p50,
                     percentile_cont(0.95) within group (order by case when layer = 'LLM' then elapsed_ms end) p95
                from mca_ai_ops_calls_v) loop
      h := '<div class="mca-ops-tiles">'
        || tile('Failed calls', num(r.failed), pct(r.failed, r.calls) || ' of ' || num(r.calls), calls_url(p_status => 'FAILED'),
                case when r.failed > 0 then 'failed' else 'ok' end)
        || tile('Median model reply', ms(r.p50), 'half the language model calls are quicker')
        || tile('Slowest 5%', ms(r.p95), 'of language model calls take longer than this')
        || tile('Blocked by the budget', num(r.blocked), null, calls_url(p_status => 'BLOCKED'),
                case when r.blocked > 0 then 'attention' end)
        || '</div>';
    end loop;
    h := h || '<div class="mca-ops-scroll"><table class="mca-ops-t"><tr><th>Layer</th><th>Model</th><th class="n">Calls</th><th class="n">Failed</th>'
           || '<th class="n">Median</th><th class="n">Slowest 5%</th><th>Last error</th></tr>';
    for r in (select layer, layer_name, model_id, count(*) calls, count(case when status = 'FAILED' then 1 end) failed,
                     percentile_cont(0.5) within group (order by elapsed_ms) p50,
                     percentile_cont(0.95) within group (order by elapsed_ms) p95,
                     max(case when status = 'FAILED' then error_text end)
                       keep (dense_rank last order by case when status = 'FAILED' then called_at end nulls first) last_err
                from mca_ai_ops_calls_v group by layer, layer_name, model_id order by layer, count(*) desc) loop
      h := h || '<tr' || case when r.failed > 0 then ' class="mca-ops-row-failed"' end || '><td>'
             || link(esc(r.layer_name), calls_url(p_layer => r.layer, p_model => r.model_id)) || '</td><td>' || esc(r.model_id)
             || '</td><td class="n">' || num(r.calls) || '</td><td class="n">' || num(r.failed) || '</td><td class="n">'
             || ms(r.p50) || '</td><td class="n">' || ms(r.p95) || '</td><td>' || esc(substr(r.last_err, 1, 160)) || '</td></tr>';
    end loop;
    return h || '</table></div>';
  end;

  function trust_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob is
    h clob;
  begin
    set_filter(p_days, p_page, p_model, p_user);
    h := '<div class="mca-ops-scroll"><table class="mca-ops-t"><tr><th>Page</th><th class="n">Questions</th><th class="n">Answered</th>'
      || '<th class="n">No rows found</th><th class="n">Failed</th><th class="n">Needed a query correction</th>'
      || '<th class="n">Needed a citation rewrite</th></tr>';
    for r in (with c as (select request_id, max(case when step = 'FIX' then 1 else 0 end) fix,
                                max(case when step = 'REWRITE' then 1 else 0 end) rew
                           from mca_ai_call where request_id is not null group by request_id)
              select q.page_id, q.page_name, count(*) n, count(case when q.status = 'DONE' then 1 end) done,
                     count(case when q.status = 'NO_DATA' then 1 end) nodata, count(case when q.status = 'FAILED' then 1 end) failed,
                     sum(c.fix) fix, sum(c.rew) rew
                from mca_ai_ops_requests_v q left join c on c.request_id = q.request_id
               where q.kind = 'ASK' group by q.page_id, q.page_name order by q.page_id) loop
      h := h || '<tr' || case when r.failed > 0 then ' class="mca-ops-row-attention"' end || '><td>' || esc(r.page_name)
             || '</td><td class="n">' || num(r.n) || '</td><td class="n">' || num(r.done) || '</td><td class="n">' || num(r.nodata)
             || '</td><td class="n">' || num(r.failed) || '</td><td class="n">'
             || case when r.page_id = 4 then 'n/a' else num(r.fix) end || '</td><td class="n">'
             || case when r.page_id = 4 then 'n/a' else num(r.rew) end || '</td></tr>';
    end loop;
    return h || '</table></div><p class="mca-ops-note">These come from checks the app makes itself: did the model''s query run, and is every '
             || 'item the answer cites in the rows returned. They are not scores a model gives itself.</p>';
  end;

  function data_html(p_days number, p_page number, p_model varchar2, p_user varchar2) return clob is
    h clob;
  begin
    set_filter(p_days, p_page, p_model, p_user);
    for r in (select count(*) n, count(case when destination = 'IN_DATABASE' then 1 end) inside,
                     count(case when destination = 'AI_SERVICE' and layer = 'LLM' then 1 end) llm,
                     count(case when destination = 'AI_SERVICE' and layer = 'VECTOR' then 1 end) vec
                from mca_ai_ops_calls_v) loop
      h := '<div class="mca-ops-tiles">'
        || tile('Stayed in the database', num(r.inside), 'SQL, SPARQL and OWL reasoning', calls_url(p_dest => 'IN_DATABASE'), 'ok')
        || tile('Sent to a language model', num(r.llm), 'the question, a short data profile, and the rows its queries returned',
                calls_url(p_layer => 'LLM', p_dest => 'AI_SERVICE'))
        || tile('Sent for embedding', num(r.vec), 'searches, definitions, conclusions, tasks and comments',
                calls_url(p_layer => 'VECTOR', p_dest => 'AI_SERVICE'))
        || '</div>';
    end loop;
    return h;
  end;

  -- Visits to every page, from APEX's own activity log.
  function pages_html(p_days number, p_user varchar2) return clob is
    h clob;
    l_app number := v('APP_ID');
    l_user varchar2(255) := upper(p_user);
    l_days number := nvl(p_days, 30);
  begin
    need_admin;
    h := '<div class="mca-ops-scroll"><table class="mca-ops-t"><tr><th>Group</th><th>Page</th><th class="n">Visits</th><th class="n">Users</th>'
      || '<th class="n">Average page time</th></tr>';
    for r in (select case when l.page_id = 15 then 'Project dashboard' when l.page_id in (1, 2, 3, 9, 14) then 'The ontology' when l.page_id in (4, 5, 6, 7, 8) then 'Ask and search'
                          else 'Management' end grp,
                     l.page_id, max(p.page_name) page_name, count(*) n, count(distinct l.apex_user) users, avg(l.elapsed_time) * 1000 t
                from apex_workspace_activity_log l
                join apex_application_pages p on p.application_id = l.application_id and p.page_id = l.page_id
               where l.application_id = l_app and l.page_view_type = 'Rendering' and l.page_id not in (0, 9999)
                 and l.view_date >= sysdate - l_days and (l_user is null or upper(l.apex_user) = l_user)
               group by l.page_id
               order by case when l.page_id = 15 then 0 when l.page_id in (1, 2, 3, 9, 14) then 1 when l.page_id in (4, 5, 6, 7, 8) then 2 else 3 end, l.page_id) loop
      h := h || '<tr><td>' || r.grp || '</td><td>' || esc(r.page_name) || '</td><td class="n">' || num(r.n) || '</td><td class="n">'
             || num(r.users) || '</td><td class="n">' || ms(r.t) || '</td></tr>';
    end loop;
    return h || '</table></div><p class="mca-ops-note">From APEX''s own activity log, which keeps about two weeks. Only the period and user filters apply.</p>';
  end;

  function prices_html return clob is
    h clob;
    cur varchar2(3) := currency;
  begin
    need_admin;
    h := '<p>Price per million tokens for each model, from your price list or contract. AI Operations uses these to estimate cost; '
      || 'a model with no price shows no cost. Changing a price changes past estimates too.</p>'
      || '<table class="mca-ops-t"><tr><th>Model</th><th class="n">Input</th><th class="n">Output</th><th>Updated</th></tr>';
    for r in (select m.model_id, p.input_per_m, p.output_per_m, p.updated_by, p.updated_at
                from (select model_name model_id from apex_workspace_ai_services where model_name is not null
                      union select model_id from mca_ai_call where layer = 'LLM' and model_id is not null
                      union select model_id from mca_ai_price) m
                left join mca_ai_price p on p.model_id = m.model_id order by m.model_id) loop
      h := h || '<tr><td>' || esc(r.model_id) || '</td><td class="n">' || case when r.input_per_m is null then 'No price' else cur || ' ' || num(r.input_per_m, 4) end
             || '</td><td class="n">' || case when r.output_per_m is null then 'No price' else cur || ' ' || num(r.output_per_m, 4) end || '</td><td>'
             || case when r.updated_at is not null then esc(r.updated_by) || ', ' || to_char(r.updated_at at local, 'DD Mon YYYY') end || '</td></tr>';
    end loop;
    return h || '</table>';
  end;

  function budget_html return clob is
    b mca_ai_budget%rowtype;
  begin
    need_admin;
    select * into b from mca_ai_budget where id = 1;
    return '<p>A monthly limit on the app''s estimated AI spend. <strong>Warn</strong> lets calls go ahead and flags them in the log; '
        || '<strong>Block</strong> refuses further AI calls until the next month or a higher limit. Calls with no price count as nothing, '
        || 'so enter prices first.</p><p><strong>Now:</strong> '
        || case when b.monthly_limit is null then 'no limit' else b.currency || ' ' || num(b.monthly_limit, 2) || ' a month, then '
                || case b.enforcement when 'BLOCK' then 'block' else 'warn' end end
        || '. Estimated spend this month: ' || b.currency || ' ' || num(mca_ai_log.month_spend, 4) || '.</p>';
  end;

  procedure save_price(p_model varchar2, p_in number, p_out number) is
    l_user varchar2(255) := sys_context('APEX$SESSION', 'APP_USER');
  begin
    need_admin;
    if p_model is null or p_in is null or p_out is null or p_in < 0 or p_out < 0 then
      raise_application_error(-20404, 'Choose a model and enter both prices (0 or more).');
    end if;
    merge into mca_ai_price t using (select p_model m from dual) s on (t.model_id = s.m)
    when matched then update set input_per_m = p_in, output_per_m = p_out, updated_by = l_user, updated_at = systimestamp
    when not matched then insert (model_id, input_per_m, output_per_m, updated_by) values (p_model, p_in, p_out, l_user);
  end;

  procedure delete_price(p_model varchar2) is
  begin
    need_admin;
    delete from mca_ai_price where model_id = p_model;
  end;

  procedure save_budget(p_limit number, p_enforcement varchar2, p_currency varchar2) is
    l_user varchar2(255) := sys_context('APEX$SESSION', 'APP_USER');
  begin
    need_admin;
    if p_limit <= 0 then raise_application_error(-20404, 'Enter a limit above 0, or leave it empty for no limit.'); end if;
    if not regexp_like(nvl(p_currency, 'USD'), '^[A-Za-z]{3}$') then raise_application_error(-20404, 'Use a three-letter currency code.'); end if;
    update mca_ai_budget set monthly_limit = p_limit, enforcement = nvl(p_enforcement, 'WARN'),
           currency = upper(nvl(p_currency, 'USD')), updated_by = l_user, updated_at = systimestamp where id = 1;
  end;
end mca_ai_ops;
/

select object_name, object_type, status from user_objects where object_name like 'MCA\_AI\_%' escape '\' and object_type in ('TABLE', 'VIEW', 'PACKAGE', 'PACKAGE BODY') order by 2, 1;

-- Clean up (run only what you need; setup.sql and ask-setup.sql need MCA_AI_LOG):
-- drop package mca_ai_ops; drop view mca_ai_ops_calls_v; drop view mca_ai_ops_requests_v; drop package mca_ai_log;
-- drop view mca_ai_call_v; drop table mca_ai_call purge; drop table mca_ai_request purge;
-- drop table mca_ai_price purge; drop table mca_ai_budget purge;
