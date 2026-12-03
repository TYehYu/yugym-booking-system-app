-- FINAL ATOMIC RELEASE; exact production baseline required. No Auth/employee seeds or backfill.
BEGIN;
SET LOCAL lock_timeout='5s';SET LOCAL statement_timeout='90s';
DO $identity$ BEGIN IF (select system_identifier::text from pg_control_system())<>'7637215626725903220' OR current_database()<>'postgres' OR current_user<>'postgres' THEN RAISE EXCEPTION 'PRODUCTION_IDENTITY_MISMATCH'; END IF; END $identity$;
-- A separately committed stop/drain barrier must precede this transaction; no automatic restore on error.
LOCK TABLE public.employees,public.shifts,public.leave_settlements,public.leave_account_audit,public.leave_settlement_corrections IN ACCESS EXCLUSIVE MODE;
DO $gate$ BEGIN
 IF to_regclass('public.leave_sources') IS NOT NULL THEN RAISE EXCEPTION 'OBJECT_CONFLICT'; END IF;
 IF (select jsonb_object_agg(oid::regprocedure::text,md5(pg_get_functiondef(oid))) from pg_proc where pronamespace='public'::regnamespace and proname like 'fn_leave_%') IS DISTINCT FROM '{"fn_leave_account_guard()": "6630c016a2fea54ef784e66ec7262be6", "fn_leave_adjust(text,text,numeric,numeric,jsonb,integer)": "12aa017728c3b6f43bc16a5f52b7de7f", "fn_leave_assert_admin()": "3c06f2a91b4c7801526842fde9fdd00b", "fn_leave_correct(text,text,text,numeric,text,jsonb)": "e1e93c0c97f07030b093fbd735ddedd8", "fn_leave_earned_for_year(numeric,date,date,integer,date)": "377ca8c8bc92bf9db24b1d833ae04a60", "fn_leave_evidence_guard()": "ec1e3aa3ad749231960380036490bf50", "fn_leave_finite(numeric)": "ce3b9ea193935f13b541888db9555bbb", "fn_leave_lock_emp(text)": "f565a9b4dc6dc05eac7474d9542a1ec3", "fn_leave_lock_op(text)": "0a68e57314f379ae929fb91f8db3c1bd", "fn_leave_normemp(text)": "7eea70662ffbe3fe3fdd9ed2516735b9", "fn_leave_open_year(integer,integer)": "18b2428f76436e6896447f5ac17901ec", "fn_leave_settle(text,text,integer,text,numeric,text,jsonb)": "457f28ca3982d75f324a79295a1e8fbe", "fn_leave_shift_apply(text[])": "ba42f4143300c420e28570264dcbc56d", "fn_leave_shift_guard_del()": "fd33500bc49cdabf56f26079e7191b78", "fn_leave_shift_guard_ins()": "cdd77bfcc90af28ea31cabdb908d6da9", "fn_leave_shift_guard_trunc()": "de0d02f5bd2569be4b556de2050421e9", "fn_leave_shift_guard_upd()": "c9c882972d21cea562c78742a4007b4d", "fn_leave_statutory_days(date,date)": "aaa48ac75b6f47942682465b8a14b097", "fn_leave_today()": "e6ffd6f4f0c5f0cd9d44c284eb8abd72"}'::jsonb THEN RAISE EXCEPTION 'FUNCTION_BASELINE_CHANGED';END IF;
 IF has_function_privilege('authenticated','public.fn_leave_settle(text,text,integer,text,numeric,text,jsonb)','execute') OR has_function_privilege('authenticated','public.fn_leave_adjust(text,text,numeric,numeric,jsonb,integer)','execute') OR has_function_privilege('authenticated','public.fn_leave_correct(text,text,text,numeric,text,jsonb)','execute') THEN RAISE EXCEPTION 'MAINTENANCE_NOT_CLOSED';END IF;
 IF (select count(*) from public.employees)<>14 OR (select md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' order by id collate "C"),'')) from public.employees t)<>'92d432ef3b0293e31726f2cf85b6a7de' THEN RAISE EXCEPTION 'BASELINE_CHANGED: employees';END IF;
IF (select count(*) from public.shifts)<>658 OR (select md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' order by id collate "C"),'')) from public.shifts t)<>'9eee2e4d9a06544463761b7d09e54308' THEN RAISE EXCEPTION 'BASELINE_CHANGED: shifts';END IF;
IF (select count(*) from public.leave_settlements)<>0 OR (select md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' order by id collate "C"),'')) from public.leave_settlements t)<>'d41d8cd98f00b204e9800998ecf8427e' THEN RAISE EXCEPTION 'BASELINE_CHANGED: leave_settlements';END IF;
IF (select count(*) from public.leave_account_audit)<>0 OR (select md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' order by id collate "C"),'')) from public.leave_account_audit t)<>'d41d8cd98f00b204e9800998ecf8427e' THEN RAISE EXCEPTION 'BASELINE_CHANGED: leave_account_audit';END IF;
IF (select count(*) from public.leave_settlement_corrections)<>0 OR (select md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' order by id collate "C"),'')) from public.leave_settlement_corrections t)<>'d41d8cd98f00b204e9800998ecf8427e' THEN RAISE EXCEPTION 'BASELINE_CHANGED: leave_settlement_corrections';END IF;
END $gate$;
ALTER TABLE public.leave_settlements ADD COLUMN source_snapshot jsonb;
--
-- PostgreSQL database dump
--


-- Dumped from database version 17.6
-- Dumped by pg_dump version 19.0

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: fn_leave_account_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_account_guard() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if new.al_carry_hours is distinct from old.al_carry_hours
     or new.al_earned_hours is distinct from old.al_earned_hours
     or new.al_settled_year is distinct from old.al_settled_year
     or new.al_account_year is distinct from old.al_account_year then
    if coalesce(current_setting('yugym.leave_ctx', true), '') = '1'
       and current_user not in ('anon','authenticated','service_role','authenticator') then
      return new;
    end if;
    raise exception 'LEAVE.USE_RPC: 特休帳戶（去年結轉／本年新增／帳戶年度／已結算年度）只能由「年度結算」或「特休調整」變更；若是舊頁面或開著舊資料的視窗，請重新整理後再操作';
  end if;
  return new;
end $$;


--
-- Name: fn_leave_adjust(text, text, numeric, numeric, jsonb, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_adjust(p_op_id text, p_emp_id text, p_carry numeric, p_earned numeric, p_expect jsonb, p_init_year integer DEFAULT NULL::integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;e public.employees%rowtype;old public.leave_account_audit%rowtype;req jsonb;st jsonb;cached jsonb;pre jsonb;post jsonb;result jsonb;s public.leave_sources%rowtype;
 yr int;delta numeric;source_id text;operation text;prev text;sync jsonb;reason text;evidence text;ops text[]:='{}';
begin
 actor:=public.fn_leave_financial_lock(p_op_id,p_emp_id);
 if public.fn_leave_hours_ok(p_carry) is not true or public.fn_leave_hours_ok(p_earned) is not true or p_carry<0 or p_earned<0 or p_carry>100000 or p_earned>100000 then raise exception 'LEAVE.BAD_HOURS';end if;
 if jsonb_typeof(p_expect) is distinct from 'object' or not(p_expect ?& array['carry','earned','settled_year','account_year','ledger_rev','reason','evidence']) or (p_expect-array['carry','earned','settled_year','account_year','ledger_rev','reason','evidence'])<>'{}'::jsonb then raise exception 'LEAVE.NEW_CLIENT_REQUIRED';end if;
 reason:=nullif(btrim(p_expect->>'reason'),'');evidence:=nullif(btrim(p_expect->>'evidence'),'');
 if reason is null or evidence is null or length(reason)>2000 or length(evidence)>2000 then raise exception 'LEAVE.REASON_EVIDENCE_REQUIRED';end if;
 if jsonb_typeof(p_expect->'reason')<>'string' or jsonb_typeof(p_expect->'evidence')<>'string' or jsonb_typeof(p_expect->'ledger_rev')<>'string' then raise exception 'LEAVE.BAD_EXPECT';end if;
 req:=jsonb_build_object('version','leave-ledger-adjust-v2','emp',p_emp_id,'carry',trim_scale(p_carry),'earned',trim_scale(p_earned),'expect',p_expect,'init_year',p_init_year);
 select * into old from public.leave_account_audit where op_id=p_op_id;
 if found then
  if old.kind='adjust' and old.params=req then return old.result||jsonb_build_object('replayed',true);end if;
  raise exception 'LEAVE.OP_CONFLICT';
 end if;
 perform public.fn_leave_assert_ledger_managed(p_emp_id);
 if public.fn_leave_ledger_mode_get() is distinct from 'on' then raise exception 'LEAVE.LEDGER_NOT_ON';end if;
 if not exists(select 1 from public.leave_ledger_scope where emp_id=p_emp_id) then raise exception 'LEAVE.LEDGER_NOT_MANAGED';end if;
 st:=public.fn_leave_adjust_state(p_emp_id);
 if st-'year' is distinct from p_expect-array['reason','evidence'] then raise exception 'LEAVE.STALE';end if;
 select * into e from public.employees where id=p_emp_id;
 if public.fn_leave_emp_eligible(p_emp_id)->>'state' is distinct from 'eligible' or e.status::text is distinct from 'active' then raise exception 'LEAVE.NOT_APPLICABLE';end if;
 yr:=public.fn_leave_open_year(e.al_settled_year,e.al_account_year);
 if yr is null then raise exception 'LEAVE.ACCOUNT_UNINIT_NEEDS_REVIEW';end if;
 if p_init_year is not null then raise exception 'LEAVE.ALREADY_INIT';end if;
 if yr>extract(year from public.fn_leave_today())::int then raise exception 'LEAVE.FUTURE_ACCOUNT';end if;
 if exists(select 1 from public.leave_settlements where emp_id=p_emp_id and year=yr) then raise exception 'LEAVE.YEAR_CLOSED';end if;
 if e.resign_date is not null and extract(year from e.resign_date)::int<yr then raise exception 'LEAVE.ADJUST_CLOSED';end if;
 if p_carry is distinct from e.al_carry_hours then raise exception 'LEAVE.CARRY_SOURCE_REVIEW_REQUIRED';end if;
 if exists(select 1 from public.leave_sources where emp_id=p_emp_id and kind='legacy' and public.fn_leave_src_total(id)>0 and not public.fn_leave_source_closed(id)) then raise exception 'LEAVE.LEGACY_SOURCE_UNRESOLVED';end if;
 if (public.fn_leave_ledger_audit(p_emp_id)->>'ok') is distinct from 'true' then raise exception 'LEAVE.ADJUST_AUDIT_FAILED';end if;
 select * into s from public.leave_sources where emp_id=p_emp_id and kind='earned' and source_year=yr;
 delta:=p_earned-e.al_earned_hours;
 if delta<>0 then
  if s.id is null then
   if e.al_earned_hours<>0 then raise exception 'LEAVE.SOURCE_MISSING';end if;
   source_id:=public.fn_leave_src_create('adj-src-'||md5(p_op_id),p_emp_id,'earned',yr,0,'adjust',evidence)->>'id';
  else source_id:=s.id;end if;
  if public.fn_leave_source_closed(source_id) then raise exception 'LEAVE.SOURCE_CLOSED';end if;
  operation:='adj-'||md5(p_op_id);
  perform public.fn_leave_ledger_post_batch(operation,p_emp_id,'owner',reason,jsonb_build_array(jsonb_build_object('kind',case when delta>0 then 'adjust_up' else 'adjust_down' end,'source',source_id,'hours',abs(delta),'reason',reason,'ref',evidence)));
  ops:=array_append(ops,operation);
 end if;
 pre:=jsonb_build_object('al_carry_hours',e.al_carry_hours,'al_earned_hours',e.al_earned_hours,'al_settled_year',e.al_settled_year,'al_account_year',e.al_account_year);
 post:=pre||jsonb_build_object('al_earned_hours',p_earned);
 prev:=coalesce(current_setting('yugym.leave_ctx',true),'');perform set_config('yugym.leave_ctx','1',true);
 update public.employees set al_earned_hours=p_earned where id=p_emp_id;
 perform set_config('yugym.leave_ctx',prev,true);
 sync:=public.fn_leave_ledger_sync(p_emp_id);
 if sync->>'status' is null or sync->>'status' not in ('synced','noop') then raise exception 'LEAVE.ADJUST_SYNC_FAILED';end if;
 if (public.fn_leave_ledger_audit(p_emp_id)->>'ok') is distinct from 'true' then raise exception 'LEAVE.POST_ADJUST_AUDIT_FAILED';end if;
 result:=jsonb_build_object('ok',true,'emp_id',p_emp_id,'year',yr,'initialized',false,'account_after',post,'ledger_ops',to_jsonb(ops),'state_after',public.fn_leave_adjust_state(p_emp_id));
 insert into public.leave_account_audit(id,op_id,kind,emp_id,year,params,result,before,after,actor_id,actor_name)
 values('lac-'||replace(gen_random_uuid()::text,'-',''),p_op_id,'adjust',p_emp_id,yr,req,result,pre,post,actor,(select name from public.employees where id=actor));
 return result||jsonb_build_object('replayed',false);
end $$;


--
-- Name: fn_leave_adjust_preview(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_adjust_preview(p_emp text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select public.fn_leave_adjust_state(p_emp) $$;


--
-- Name: fn_leave_adjust_state(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_adjust_state(p_emp text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare e public.employees%rowtype;cache jsonb;facts jsonb;
begin
 perform public.fn_leave_approval_lock(p_emp);
 select * into e from public.employees where id=p_emp;
 cache:=jsonb_build_object('carry',e.al_carry_hours,'earned',e.al_earned_hours,'settled_year',e.al_settled_year,'account_year',e.al_account_year);
 facts:=jsonb_build_object('cache',cache,'identity',jsonb_build_object('role',e.role,'status',e.status,'employment_type',e.employment_type,'hire_date',e.hire_date,'resign_date',e.resign_date),
 'sources',(select coalesce(jsonb_agg(to_jsonb(s) order by s.id),'[]'::jsonb) from public.leave_sources s where s.emp_id=p_emp),'basis_versions',(select coalesce(jsonb_agg(to_jsonb(v) order by v.source_id,v.version),'[]'::jsonb) from public.leave_source_basis_versions v where v.emp_id=p_emp),
 'verifications',(select coalesce(jsonb_agg(to_jsonb(v) order by v.id),'[]'::jsonb) from public.leave_source_verifications v where v.source_id in(select id from public.leave_sources where emp_id=p_emp)),
 'ledger',(select coalesce(jsonb_agg(to_jsonb(l) order by l.id),'[]'::jsonb) from public.leave_ledger l where l.emp_id=p_emp),
 'closures',(select coalesce(jsonb_agg(to_jsonb(c) order by c.source_id),'[]'::jsonb) from public.leave_source_closures c where c.emp_id=p_emp),
 'shifts',(select coalesce(jsonb_agg(to_jsonb(s) order by s.id),'[]'::jsonb) from public.shifts s where s.emp_id=p_emp));
 return cache||jsonb_build_object('ledger_rev',md5(facts::text),'year',public.fn_leave_open_year(e.al_settled_year,e.al_account_year));
end $$;


--
-- Name: fn_leave_alloc_fp(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_alloc_fp(p_alloc jsonb) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
 select md5(coalesce((select string_agg(coalesce(x->>'source','~pending')||'|'||coalesce(x->>'kind','')||'|'||coalesce(x->>'window_confirmed','')||'|'||trim_scale((x->>'hours')::numeric)::text,';' order by coalesce(x->>'source','~pending') collate "C")
                        from jsonb_array_elements(p_alloc) x),'')) $$;


--
-- Name: fn_leave_alloc_plan(jsonb, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_alloc_plan(p_sources jsonb, p_lines jsonb) RETURNS jsonb
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare s record; l record; need numeric; take numeric; avail jsonb:='{}'::jsonb; allocs jsonb:='[]'::jsonb; shorts jsonb:='[]'::jsonb; unc jsonb:='{}'::jsonb;
        ord text[]; sid text; a numeric; uf date; uu date; res jsonb;
begin
 if jsonb_typeof(p_sources) is distinct from 'array' or jsonb_typeof(p_lines) is distinct from 'array' then raise exception 'LEAVE.PLAN_BAD_INPUT'; end if;
 for s in select * from jsonb_to_recordset(p_sources) as x(id text,kind text,source_year integer,available numeric,usable_from date,usable_until date) loop
   if s.id is null or s.kind is null or s.kind not in ('legacy','carried','earned') or s.available is null or not public.fn_leave_finite(s.available) or s.available<0
      or ((s.usable_from is null)<>(s.usable_until is null)) or (s.usable_from is not null and s.usable_until<s.usable_from) then raise exception 'LEAVE.PLAN_BAD_SOURCE'; end if;
   if avail ? s.id then raise exception 'LEAVE.PLAN_BAD_SOURCE: 來源重複'; end if;
   avail:=avail||jsonb_build_object(s.id,s.available);
   if s.usable_from is null then unc:=unc||jsonb_build_object(s.id,s.available); end if;
 end loop;
 select array_agg(x.id order by case x.kind when 'legacy' then 0 when 'carried' then 1 else 2 end, x.source_year nulls first, x.id collate "C") into ord
   from jsonb_to_recordset(p_sources) as x(id text,kind text,source_year integer);
 if exists(select 1 from jsonb_to_recordset(p_lines) as x(ref text) group by x.ref having x.ref is null or count(*)>1) then raise exception 'LEAVE.PLAN_BAD_LINE: 列代號缺漏或重複'; end if;
 for l in select * from jsonb_to_recordset(p_lines) as x(ref text,"date" date,hours numeric,state text)
          order by case x.state when 'used' then 0 else 1 end, x."date", x.ref collate "C" loop
   if l.state is null or l.state not in ('used','reserved') or l."date" is null or l.hours is null or not public.fn_leave_finite(l.hours) or l.hours<=0 then raise exception 'LEAVE.PLAN_BAD_LINE'; end if;
   need:=l.hours;
   foreach sid in array coalesce(ord,'{}'::text[]) loop
     exit when need<=0;
     select x.usable_from,x.usable_until into uf,uu from jsonb_to_recordset(p_sources) as x(id text,usable_from date,usable_until date) where x.id=sid;
     if uf is null then continue; end if;
     a:=(avail->>sid)::numeric;
     if a>0 and l."date">=uf and l."date"<=uu then
       take:=least(need,a); avail:=jsonb_set(avail,array[sid],to_jsonb(a-take)); need:=need-take;
       allocs:=allocs||jsonb_build_object('line',l.ref,'source',sid,'hours',take,'state',l.state);
     end if;
   end loop;
   if need>0 then
     if l.state='used' then raise exception 'LEAVE.USED_EXCEEDS_SOURCES: 已用列 % 超出可用來源',l.ref; end if;
     shorts:=shorts||jsonb_build_object('line',l.ref,'hours',need,'state',l.state);
   end if;
 end loop;
 res:=jsonb_build_object('allocations',allocs,'shortfalls',shorts,'remaining',avail);
 if unc<>'{}'::jsonb then res:=res||jsonb_build_object('unconfirmed',unc); end if;
 return res;
end $$;


--
-- Name: fn_leave_approval_context_core(text, integer, numeric, text, text, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_approval_context_core(p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text, p_clock timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;person public.employees%rowtype;pol jsonb;bal jsonb;audit jsonb;facts jsonb;ledgerrev text;quote jsonb;choice_binding jsonb;
 cs public.leave_choice_cases%rowtype;ev jsonb;src jsonb;rate numeric;earned numeric:=0;carried numeric:=0;carrycash numeric:=0;rem numeric;
 now_at timestamptz;closed boolean;problems text[]:='{}';path text;disposition text;mode_value text;srcquotes jsonb:='[]'::jsonb;
begin
 if p_year is null or p_year not between 2026 and 9998 or public.fn_leave_finite(p_hourly) is not true or p_hourly<0
 or p_source is distinct from 'owner_documented' or p_ref is null or length(btrim(p_ref)) not between 1 and 2000 then raise exception 'LEAVE.BAD_BASIS: documented hourly and reference required; estimate sources refused';end if;
 actor:=public.fn_leave_approval_lock(p_emp);now_at:=coalesce(p_clock,clock_timestamp());closed:=(now_at at time zone 'Asia/Taipei')::date>=make_date(p_year+1,1,1);
 select * into person from public.employees where id=p_emp;
 pol:=public.fn_leave_review_policy_get(true);
 select mode into mode_value from public.leave_ledger_mode;
 if mode_value is null or mode_value not in ('shadow','on') then problems:=array_append(problems,'LEDGER_OFF');end if;
 if not closed then problems:=array_append(problems,'YEAR_NOT_ENDED');end if;
 if public.fn_leave_emp_eligible(p_emp)->>'state' is distinct from 'eligible' or person.status::text is distinct from 'active' then problems:=array_append(problems,'NOT_APPLICABLE');end if;
 if public.fn_leave_open_year(person.al_settled_year,person.al_account_year) is distinct from p_year then problems:=array_append(problems,'YEAR_NOT_OPEN');end if;
 if exists(select 1 from public.leave_settlements where emp_id=p_emp and year=p_year) then problems:=array_append(problems,'YEAR_CLOSED');end if;
 audit:=public.fn_leave_ledger_audit(p_emp);
 if (audit->>'ok') is distinct from 'true' then problems:=array_append(problems,'AUDIT_NOT_OK');end if;
 if (public.fn_leave_ledger_managed(p_emp)->>'managed') is distinct from 'true' then problems:=array_append(problems,'LEDGER_NOT_MANAGED');end if;
 if exists(select 1 from public.shifts s where s.emp_id=p_emp and s.leave_type='特休' and extract(year from s.date)::int=p_year
 and (public.fn_leave_finite(s.leave_hours) is not true or s.leave_hours<0 or public.fn_leave_line_confirmed(s.id) is distinct from s.leave_hours)) then problems:=array_append(problems,'UNRECONCILED_LINES');end if;
 if exists(select 1 from public.shifts s where s.emp_id=p_emp and extract(year from s.date)::int=p_year and jsonb_array_length(public.fn_leave_line_blockers(s.id))>0) then problems:=array_append(problems,'DISPUTED_LINES');end if;
 bal:=public.fn_leave_source_balance(p_emp);
 for src in select value from jsonb_array_elements(bal->'sources') loop
   if src->>'kind'='legacy' and ((src->>'available')::numeric>0 or (src->>'reserved_open')::numeric>0) then problems:=array_append(problems,'LEGACY_SOURCE_UNRESOLVED');continue;end if;
   if not ((src->>'kind'='earned' and (src->>'source_year')::int=p_year) or (src->>'kind'='carried' and (src->>'source_year')::int=p_year-1)) then continue;end if;
   rem:=(src->>'available')::numeric;
   if rem<0 then problems:=array_append(problems,'NEGATIVE_BALANCE');end if;
   if (src->>'window_confirmed') is distinct from 'true' and rem>0 then problems:=array_append(problems,'SOURCE_WINDOW_UNCONFIRMED');end if;
   if (src->>'blocks_settlement')='true' then problems:=array_append(problems,'SOURCE_BLOCKED');end if;
   rate:=p_hourly;
   if src->>'kind'='carried' then
     rate:=(src->>'basis_hourly')::numeric;
     if rem>0 and ((src->>'basis_status') is distinct from 'verified' or public.fn_leave_finite(rate) is not true or rate<=0) then problems:=array_append(problems,'CARRY_BASIS_UNCONFIRMED');end if;
     carried:=carried+rem;carrycash:=carrycash+coalesce(rem*rate,0);
   else earned:=earned+rem;end if;
   srcquotes:=srcquotes||jsonb_build_array(jsonb_build_object('source',src->>'id','kind',src->>'kind','source_year',src->'source_year','remaining',trim_scale(rem),'rate',trim_scale(rate)));
 end loop;
 if earned>0 and p_hourly=0 then problems:=array_append(problems,'HOURLY_REQUIRED');end if;
 select * into cs from public.leave_choice_cases where emp_id=p_emp and year=p_year;
 if cs.id is not null then select event into ev from public.leave_choice_events where case_id=cs.id and sequence=cs.revision;end if;
 if earned<=0 then path:='none_needed';disposition:='none_needed';
 elsif cs.status='submitted' then
   if ev->>'kind' is distinct from 'choose' or ev->>'choice' is distinct from cs.effective_choice or ev->>'basisRevision' is distinct from cs.basis_revision then problems:=array_append(problems,'CHOICE_EVIDENCE_MISMATCH');end if;
   path:='employee';disposition:=cs.effective_choice;
   if disposition is null or disposition not in ('cash','carry') then problems:=array_append(problems,'CHOICE_REQUIRED');end if;
 elsif closed then path:='default_cash';disposition:='cash';
 else path:='pending';disposition:=null;end if;
 choice_binding:=jsonb_build_object('path',path,'case',cs.id,'revision',cs.revision,'status',cs.status,'basis_revision',cs.basis_revision,'event_hash',ev->>'hash','disposition',disposition);
 -- Hash immutable histories too: changing hours back must not resurrect an old approval.
 facts:=jsonb_build_object('employee',jsonb_build_object('id',person.id,'role',person.role,'status',person.status,'employment_type',person.employment_type,'hire_date',person.hire_date,'account_year',person.al_account_year,'settled_year',person.al_settled_year,'carry',trim_scale(person.al_carry_hours),'earned',trim_scale(person.al_earned_hours)),
 'policy_version',pol->'version',
 'sources',(select coalesce(jsonb_agg(to_jsonb(q) order by q.id),'[]'::jsonb) from public.leave_sources q where q.emp_id=p_emp),'basis_versions',(select coalesce(jsonb_agg(to_jsonb(q) order by q.source_id,q.version),'[]'::jsonb) from public.leave_source_basis_versions q where q.emp_id=p_emp),
 'verifications',(select coalesce(jsonb_agg(to_jsonb(q) order by to_jsonb(q)::text collate "C"),'[]'::jsonb) from public.leave_source_verifications q where q.source_id in(select id from public.leave_sources where emp_id=p_emp)),
 'ledger',(select coalesce(jsonb_agg(to_jsonb(q) order by q.id),'[]'::jsonb) from public.leave_ledger q where q.emp_id=p_emp),
 'shifts',(select coalesce(jsonb_agg(to_jsonb(q) order by q.id),'[]'::jsonb) from public.shifts q where q.emp_id=p_emp),
 'disputes',(select coalesce(jsonb_agg(to_jsonb(q) order by q.id),'[]'::jsonb) from public.leave_line_disputes q where q.emp_id=p_emp),
 'confirmations',(select coalesce(jsonb_agg(to_jsonb(q) order by q.batch_id,q.line_ref),'[]'::jsonb) from public.leave_confirm_lines q where q.emp_id=p_emp),
 'reversals',(select coalesce(jsonb_agg(to_jsonb(q) order by q.id),'[]'::jsonb) from public.leave_confirm_reversals q where q.emp_id=p_emp));
 ledgerrev:=md5(facts::text);
 quote:=jsonb_build_object('employee',p_emp,'year',p_year,'year_ended',closed,'choice',choice_binding,'hourly',trim_scale(p_hourly),'hourly_source',p_source,'basis_ref',btrim(p_ref),'sources',srcquotes,
 'earned_remaining',trim_scale(earned),'carry_remaining',trim_scale(carried),'cash_amount_exact',trim_scale(carrycash+case when disposition='cash' then earned*p_hourly else 0 end),'cashout_amount',round(carrycash)+case when disposition='cash' then round(earned*p_hourly) else 0 end,'rounding_rule','carry_aggregate_round_plus_earned_aggregate_round','ledger_rev',ledgerrev);
 return quote||jsonb_build_object('basis_hash',md5(quote::text),'ready',cardinality(problems)=0,'problems',to_jsonb(problems),'observed_mode',mode_value,'actor',actor);
end $$;


--
-- Name: fn_leave_approval_lock(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_approval_lock(p_emp text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;
begin
 if public.fn_leave_review_caller()->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN';end if;
 if p_emp is null or length(p_emp) not between 1 and 200 then raise exception 'LEAVE.BAD_ARGS';end if;
 perform public.fn_leave_lock_emp(p_emp);
 perform pg_advisory_xact_lock_shared(hashtextextended('leave:ledger-mode',0));
 perform pg_advisory_xact_lock_shared(hashtextextended('leave:review-policy',0));
 actor:=public.fn_leave_lock_actors(p_emp);
 if actor=p_emp then raise exception 'LEAVE.SELF_APPROVAL';end if;
 return actor;
end $$;


--
-- Name: fn_leave_approval_preview(text, integer, numeric, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_approval_preview(p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select public.fn_leave_approval_context_core(p_emp,p_year,p_hourly,p_source,p_ref,null::timestamptz) $$;


--
-- Name: fn_leave_approval_take(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_approval_take(p_approval text, p_op text, p_expect jsonb) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select public.fn_leave_approval_take_core(p_approval,p_op,p_expect,null::timestamptz) $$;


--
-- Name: fn_leave_approval_take_core(text, text, jsonb, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_approval_take_core(p_approval text, p_op text, p_expect jsonb, p_clock timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare a public.leave_settlement_approvals%rowtype;u public.leave_approval_uses%rowtype;ctx jsonb;actor text;latest text;
begin
 if public.fn_leave_review_caller()->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN';end if;
 if p_op is null or length(p_op) not between 8 and 200 or p_approval is null or jsonb_typeof(p_expect) is distinct from 'object' or not(p_expect ?& array['ledger_rev','basis_hash']) or (p_expect-array['ledger_rev','basis_hash'])<>'{}'::jsonb then raise exception 'LEAVE.BAD_ARGS';end if;
 perform public.fn_leave_lock_op(p_op);
 select * into a from public.leave_settlement_approvals where id=p_approval;
 if not found then raise exception 'LEAVE.APPROVAL_MISSING';end if;
 actor:=public.fn_leave_approval_lock(a.emp_id);
 select * into u from public.leave_approval_uses where settlement_op=p_op;
 if found then
   if u.approval_id is distinct from p_approval or a.ledger_rev is distinct from p_expect->>'ledger_rev' or a.basis_hash is distinct from p_expect->>'basis_hash' then raise exception 'LEAVE.OP_CONFLICT';end if;
   return jsonb_build_object('replayed',true,'approval_id',p_approval);
 end if;
 if exists(select 1 from public.leave_approval_uses where approval_id=p_approval) then raise exception 'LEAVE.APPROVAL_USED';end if;
 if public.fn_leave_ledger_mode_get() is distinct from 'on' then raise exception 'LEAVE.LEDGER_NOT_ON';end if;
 select id into latest from public.leave_settlement_approvals where emp_id=a.emp_id and year=a.year order by revision desc limit 1;
 if latest is distinct from a.id then raise exception 'LEAVE.APPROVAL_SUPERSEDED';end if;
 ctx:=public.fn_leave_approval_context_core(a.emp_id,a.year,a.hourly,a.hourly_source,a.basis_ref,p_clock);
 if (ctx->>'ready') is distinct from 'true' then raise exception using message='LEAVE.APPROVAL_BLOCKED',detail=(ctx->'problems')::text;end if;
 if a.ledger_rev is distinct from p_expect->>'ledger_rev' or a.basis_hash is distinct from p_expect->>'basis_hash' or a.ledger_rev is distinct from ctx->>'ledger_rev' or a.basis_hash is distinct from ctx->>'basis_hash' then raise exception 'LEAVE.STALE';end if;
 insert into public.leave_approval_uses values(p_approval,p_op,actor,coalesce(p_clock,clock_timestamp()));
 return jsonb_build_object('replayed',false,'approval_id',p_approval);
end $$;


--
-- Name: fn_leave_approve(text, text, integer, numeric, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_approve(p_op text, p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text, p_expect jsonb) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select public.fn_leave_approve_core(p_op,p_emp,p_year,p_hourly,p_source,p_ref,p_expect,null::timestamptz) $$;


--
-- Name: fn_leave_approve_core(text, text, integer, numeric, text, text, jsonb, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_approve_core(p_op text, p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text, p_expect jsonb, p_clock timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare ctx jsonb;old public.leave_settlement_approvals%rowtype;req jsonb;ident text;rev int;
begin
 if public.fn_leave_review_caller()->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN';end if;
 if p_op is null or length(p_op) not between 8 and 200 or jsonb_typeof(p_expect) is distinct from 'object' or not (p_expect ?& array['ledger_rev','basis_hash']) or (p_expect-array['ledger_rev','basis_hash'])<>'{}'::jsonb then raise exception 'LEAVE.BAD_ARGS';end if;
 req:=jsonb_build_object('employee',p_emp,'year',p_year,'hourly',trim_scale(p_hourly),'hourly_source',p_source,'ref',btrim(p_ref),'expect',p_expect);
 perform public.fn_leave_lock_op(p_op);perform public.fn_leave_approval_lock(p_emp);
 select * into old from public.leave_settlement_approvals where op_id=p_op;
 if found then
   if old.request is distinct from req then raise exception 'LEAVE.OP_CONFLICT';end if;
   return jsonb_build_object('replayed',true,'approval_id',old.id,'revision',old.revision);
 end if;
 perform public.fn_leave_assert_ledger_managed(p_emp);
 ctx:=public.fn_leave_approval_context_core(p_emp,p_year,p_hourly,p_source,p_ref,p_clock);
 if (ctx->>'ready') is distinct from 'true' then raise exception using message='LEAVE.APPROVAL_BLOCKED',detail=(ctx->'problems')::text;end if;
 if ctx->>'ledger_rev' is distinct from p_expect->>'ledger_rev' or ctx->>'basis_hash' is distinct from p_expect->>'basis_hash' then raise exception 'LEAVE.STALE';end if;
 select coalesce(max(revision),0)+1 into rev from public.leave_settlement_approvals where emp_id=p_emp and year=p_year;
 ident:='lap-'||replace(gen_random_uuid()::text,'-','');
 insert into public.leave_settlement_approvals values(ident,p_op,p_emp,p_year,rev,req,trim_scale(p_hourly),p_source,btrim(p_ref),ctx->>'ledger_rev',ctx->>'basis_hash',ctx,ctx->>'actor',coalesce(p_clock,clock_timestamp()));
 return jsonb_build_object('replayed',false,'approval_id',ident,'revision',rev);
end $$;


--
-- Name: fn_leave_approver_ins_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_approver_ins_guard() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare r record; n int := 0; ok boolean := false;
begin
  for r in select e.id, e.status::text as st, e.role::text as rl from public.employees e where e.auth_id = new.auth_uid for share loop
    n := n + 1;
    ok := (r.id = new.employee_id and r.st = 'active' and r.rl = 'admin');
  end loop;
  if n <> 1 or ok is not true then
    raise exception 'LEAVE.APPROVER_MAP_INVALID: 授權時員工映射必須唯一、同一員工、在職且為管理員（取得 % 列）', n;
  end if;
  return new;
end $$;


--
-- Name: fn_leave_assert_admin(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_assert_admin() RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare v_id text := public.current_employee_id();
begin
  if auth.uid() is null or v_id is null or not coalesce(public.is_admin(), false)
     or not exists (select 1 from public.employees e where e.id = v_id and e.status::text = 'active') then
    raise exception 'LEAVE.FORBIDDEN: 只有在職管理員可以操作特休結算';
  end if;
  return v_id;
end $$;


--
-- Name: fn_leave_assert_ledger_managed(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_assert_ledger_managed(p_emp text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare m jsonb;
begin
 m:=public.fn_leave_ledger_managed(p_emp);
 if (m->>'managed') is distinct from 'true' then raise exception using message='LEAVE.LEDGER_NOT_MANAGED',detail=m->>'reason';end if;
end $$;


--
-- Name: fn_leave_backfill_emp(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_backfill_emp(p_run text, p_emp text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare e public.employees%rowtype; prev public.leave_backfill_runs%rowtype; v_snap jsonb; v_pre jsonb; v_aud jsonb; v_d jsonb; v_sync jsonb; v_info jsonb; v_res jsonb;
        leg_op text:='bf-'||p_emp||'-leg'; ear_op text:='bf-'||p_emp||'-ear'; v_g numeric; v_id text; v_ids text[]:='{}'; v_new int:=0; v_prev int; v_fresh boolean;
        v_sumg numeric; v_lines numeric; v_net numeric; v_bad text[]:='{}'; v_status text; v_code text; v_msg text; v_state text; v_ops text[]; v_n_src int; v_n_led int; v_cons int;
        v_old_rem numeric; v_usable numeric; v_pend numeric; v_legunc numeric;
begin
 if p_run is null or length(p_run) not between 8 and 200 or p_emp is null then raise exception 'LEAVE.BAD_ARGS'; end if;
 if not exists(select 1 from public.leave_ledger_scope where emp_id=p_emp) then raise exception 'LEAVE.ENROLLMENT_REQUIRED: 需先經核對名單明確納管，不自動擴大範圍'; end if;
 perform public.fn_leave_lock_op(p_run); perform public.fn_leave_lock_emp(p_emp);
 select * into prev from public.leave_backfill_runs where run_id=p_run;
 if found then
   if prev.emp_id=p_emp then return jsonb_build_object('replayed',true,'status',prev.status,'result',prev.result,'error_code',prev.error_code,'error_msg',prev.error_msg); end if;
   raise exception 'LEAVE.OP_CONFLICT: 同 run 已用在不同員工';
 end if;
 select * into e from public.employees where id=p_emp;
 if not found then raise exception 'LEAVE.NOT_FOUND: 找不到員工'; end if;
 select jsonb_build_object('al_carry',e.al_carry_hours::text,'al_earned',e.al_earned_hours::text,'account_year',e.al_account_year,'settled_year',e.al_settled_year,
          'shift_count',count(*),'shift_hours',coalesce(sum(s.leave_hours),0)::text,'shift_hash',md5(coalesce(string_agg(s.id||'|'||s.date::text||'|'||s.leave_hours::text,E'\n' order by s.id),''))) into v_snap
   from public.shifts s where s.emp_id=p_emp and s.leave_type='特休';
 begin
   if e.al_account_year is null then raise exception 'LEAVE.B3_STOP: al_account_year 尚未初始化（不推定）'; end if;
   if e.al_settled_year is not null then raise exception 'LEAVE.B3_STOP: 已有結算標記（需 carried 來源與結算紀錄，另行處理；不推定）'; end if;
   if e.al_carry_hours is null or e.al_earned_hours is null then raise exception 'LEAVE.B3_STOP: al_* 為空（不推定為 0）'; end if;
   v_pre:=public.fn_leave_precision_precheck(p_emp);
   if (v_pre->>'ok')<>'true' then raise exception 'LEAVE.BAD_PRECISION: 精度預檢不過（超過兩位小數；不進位、不截斷、不改寫）%',v_pre::text; end if;
   select count(*) into v_n_src from public.leave_sources where emp_id=p_emp; select count(*) into v_n_led from public.leave_ledger where emp_id=p_emp;
   select count(*) into v_prev from public.leave_backfill_runs where emp_id=p_emp and status in ('completed','noop');
   v_fresh:=(v_prev=0);
   if (v_n_src>0 or v_n_led>0) and v_fresh then raise exception 'LEAVE.B3_STOP: 員工已有來源或帳本分錄但沒有完成的 backfill 紀錄（不混入、不重複）'; end if;
   if exists(select 1 from public.leave_sources where emp_id=p_emp and op_id not in (leg_op,ear_op)) then raise exception 'LEAVE.B3_STOP: 員工有非 backfill 來源（不混入）'; end if;
   -- 忠實轉錄（確定性操作碼；值為 0 不建來源；不寫 adjust／grant）
   select id,granted_hours into v_id,v_g from public.leave_sources where op_id=leg_op;
   if found then
     if v_g<>e.al_carry_hours then raise exception 'LEAVE.B3_SNAPSHOT_CHANGED: al_carry_hours（%）與已轉錄來源（%）不一致',e.al_carry_hours,v_g; end if;
   elsif e.al_carry_hours>0 then
     v_id:=public.fn_leave_src_create_hist(leg_op,p_emp,'legacy',e.al_account_year,e.al_carry_hours,p_run,jsonb_build_object('note','al_carry_hours 登錄數字忠實轉錄；來源年度與可用期間待查，不推定；原始給假依據不可得'))->>'id';
     v_ids:=v_ids||v_id; v_new:=v_new+1;
   end if;
   select id,granted_hours into v_id,v_g from public.leave_sources where op_id=ear_op;
   if found then
     if v_g<>e.al_earned_hours then raise exception 'LEAVE.B3_SNAPSHOT_CHANGED: al_earned_hours（%）與已轉錄來源（%）不一致',e.al_earned_hours,v_g; end if;
   elsif e.al_earned_hours>0 then
     v_id:=public.fn_leave_src_create_hist(ear_op,p_emp,'earned',e.al_account_year,e.al_earned_hours,p_run,jsonb_build_object('note','al_earned_hours 登錄數字忠實轉錄；原始給假依據不可得'))->>'id';
     v_ids:=v_ids||v_id; v_new:=v_new+1;
   end if;
   if not exists(select 1 from public.leave_ledger_scope where emp_id=p_emp) then
     perform public.fn_leave_ledger_scope_add('bfsc-'||p_emp,p_emp,'B3 backfill 自動登記範圍（僅合成員工）'); v_new:=v_new+1;
   end if;
   -- 既有排班：只預留（migration 路徑；不寫 consume）
   v_sync:=public.fn_leave_ledger_sync_via(p_emp,'migration');
   if v_sync->>'status'='blocked_precision' then raise exception 'LEAVE.BAD_PRECISION: 同步被精度預檢擋下 %',(v_sync->'detail')::text; end if;
   -- 四維對帳
   v_aud:=public.fn_leave_ledger_audit(p_emp); v_d:=v_aud->'dimensions';
   select coalesce(sum(granted_hours),0) into v_sumg from public.leave_sources where emp_id=p_emp and op_id in (leg_op,ear_op);
   if not ((v_d->'totals'->>'ok')='true' and v_sumg=e.al_carry_hours+e.al_earned_hours) then v_bad:=array_append(v_bad,'totals'); end if;
   select coalesce(sum(leave_hours),0) into v_lines from public.shifts where emp_id=p_emp and leave_type='特休' and coalesce(leave_hours,0)>0;
   select coalesce(sum(case when kind='reserve' then hours when kind='release' then -hours else 0 end),0) into v_net from public.leave_ledger where emp_id=p_emp and line_ref is not null;
   if not ((v_d->'reserved'->>'ok')='true' and v_net=v_lines) then v_bad:=array_append(v_bad,'reserved'); end if;
   select count(*) into v_cons from public.leave_ledger where emp_id=p_emp and kind='consume';
   if not ((v_d->'used'->>'ok')='true' and (not v_fresh or v_cons=0)) then v_bad:=array_append(v_bad,'used'); end if;
   if not ((v_d->'shortfall'->>'ok')='true') then v_bad:=array_append(v_bad,'shortfall'); end if;
   if cardinality(v_bad)>0 then raise exception 'LEAVE.B3_RECONCILE_FAILED: 對帳維度不符 %（整員工回滾，留待對帳；不修數字）',array_to_string(v_bad,','); end if;
   -- 顯示差異（只記錄、不判定）
   select (e.al_carry_hours+e.al_earned_hours)-coalesce(sum(leave_hours) filter (where extract(year from date)=e.al_account_year),0) into v_old_rem from public.shifts where emp_id=p_emp and leave_type='特休' and coalesce(leave_hours,0)>0;
   select coalesce(sum(public.fn_leave_src_available(s.id)),0) into v_usable from public.leave_sources s where s.emp_id=p_emp and (public.fn_leave_src_window(s.id)->>'confirmed')::boolean;
   select coalesce(sum(case when l.kind='reserve' then l.hours else -l.hours end),0) into v_pend from public.leave_ledger l where l.emp_id=p_emp and l.source_id is null;
   select coalesce(sum(s.granted_hours),0) into v_legunc from public.leave_sources s where s.emp_id=p_emp and not (public.fn_leave_src_window(s.id)->>'confirmed')::boolean;
   v_info:=jsonb_build_object('old_screen_remaining',v_old_rem::text,'ledger_usable_remaining',v_usable::text,'pending_hours',v_pend::text,'legacy_unconfirmed_hours',v_legunc::text,
          'note','舊畫面剩餘＝總額−排班加總；帳本可用額度只含期間已確認的來源；差異為顯示差異，列待對帳');
   v_ops:=coalesce((select array_agg(x) from jsonb_array_elements_text(coalesce(v_sync->'batch_ops','[]'::jsonb)) x),'{}');
   v_status:=case when not v_fresh and v_new=0 and coalesce((v_sync->>'wrote')::int,0)=0 then 'noop' else 'completed' end;
   v_res:=jsonb_build_object('dimensions',jsonb_build_object('totals',true,'reserved',true,'used',true,'shortfall',true),'sync',v_sync,'display',v_info,'fresh',v_fresh);
   insert into public.leave_backfill_runs(run_id,emp_id,status,snapshot,result,source_ids,batch_ops) values(p_run,p_emp,v_status,v_snap,v_res,v_ids,v_ops);
   return jsonb_build_object('replayed',false,'status',v_status,'result',v_res);
 exception when others then
   get stacked diagnostics v_state=returned_sqlstate, v_msg=message_text;
   if v_state in ('40P01','40001','55P03','57014') then raise; end if;
   v_status:=case when v_msg like 'LEAVE.B3_SNAPSHOT_CHANGED%' then 'snapshot_changed' else 'pending_reconcile' end;
   v_code:=split_part(v_msg,':',1);
   insert into public.leave_backfill_runs(run_id,emp_id,status,snapshot,error_code,error_msg) values(p_run,p_emp,v_status,v_snap,v_code,left(v_msg,1500));
   return jsonb_build_object('replayed',false,'status',v_status,'error_code',v_code,'error_msg',left(v_msg,1500));
 end;
end $$;


--
-- Name: fn_leave_choice_action(text, text, text, integer, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_choice_action(p_op text, p_case text, p_action text, p_revision integer, p_choice text, p_basis text, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare c public.leave_choice_cases%rowtype; previous public.leave_choice_events%rowtype;
 actor text; n integer; req jsonb; ev jsonb; d date; prevhash text; eligibility jsonb; st text; p_clock timestamptz:=clock_timestamp();
begin
 if auth.uid() is null or p_op is null or length(p_op) not between 1 and 200 or p_case is null or length(p_case) not between 1 and 100 or (p_reason is not null and length(p_reason)>2000) or p_action is null or p_action not in ('choose','return') then raise exception 'LEAVE.BAD_COMMAND';end if;
 -- Static case identity read only; re-fetch under row lock before deciding state.
 select * into c from public.leave_choice_cases where id=p_case;
 if not found then raise exception 'LEAVE.CASE_NOT_FOUND';end if;
 perform public.fn_leave_lock_op(p_op);perform public.fn_leave_lock_emp(c.emp_id);
 if p_action='return' then
  actor:=public.fn_leave_lock_actors(c.emp_id);
  if actor=c.emp_id then raise exception 'LEAVE.SELF_APPROVAL';end if;
 else
  -- No caller-supplied actor/role flags. Uniqueness is additionally protected by the identity draft.
  perform 1 from public.employees where id=c.emp_id for share;
  select count(*),min(id),min(status::text) into n,actor,st from public.employees where auth_id=auth.uid();
  if n<>1 or actor is distinct from c.emp_id or st is distinct from 'active' then raise exception 'LEAVE.FORBIDDEN';end if;
 end if;
 select * into c from public.leave_choice_cases where id=p_case for update;
 eligibility:=public.fn_leave_emp_eligible(c.emp_id);
 if eligibility->>'state' is distinct from 'eligible' then raise exception 'LEAVE.NOT_APPLICABLE';end if;
 req:=jsonb_build_object('case',p_case,'actor',actor,'action',p_action,'revision',p_revision,'choice',p_choice,'basis',p_basis,'reason',p_reason);
 select * into previous from public.leave_choice_events where op_id=p_op;
 if found then
  if previous.request is distinct from req then raise exception 'LEAVE.OP_CONFLICT';end if;
  return jsonb_build_object('replayed',true,'event',previous.event);
 end if;
 d:=(p_clock at time zone 'Asia/Taipei')::date;
 if p_clock is null or d<make_date(c.year,12,1) or d>=make_date(c.year+1,1,1) then raise exception 'LEAVE.WINDOW_CLOSED';end if;
 if p_revision is distinct from c.revision then raise exception 'LEAVE.STALE';end if;
 if p_action='choose' then
  if c.status='submitted' then raise exception 'LEAVE.CHOICE_LOCKED';end if;
  if p_choice is null or p_choice not in ('cash','carry') then raise exception 'LEAVE.INVALID_CHOICE';end if;
  if p_basis is distinct from c.basis_revision then raise exception 'LEAVE.BASIS_CHANGED';end if;
 else
  if c.status<>'submitted' then raise exception 'LEAVE.NOT_SUBMITTED';end if;
  if p_reason is null or btrim(p_reason)='' then raise exception 'LEAVE.REASON_REQUIRED';end if;
 end if;
 select event->>'hash' into prevhash from public.leave_choice_events where case_id=p_case order by sequence desc limit 1;
 ev:=jsonb_build_object('sequence',c.revision+1,'actor',actor,'kind',p_action,'choice',case when p_action='choose' then p_choice else null end,
  'scope','year_end_unused_earned','basisRevision',c.basis_revision,'reason',p_reason,'previousHash',prevhash,'recordedAt',p_clock);
 -- Hash is a chain consistency aid, not a legal signature or standalone tamper-proof mechanism.
 ev:=ev||jsonb_build_object('hash',md5(ev::text));
 insert into public.leave_choice_events values(p_op,p_case,c.revision+1,req,ev);
 update public.leave_choice_cases set revision=c.revision+1,status=case when p_action='choose' then 'submitted' else 'returned' end,
  effective_choice=case when p_action='choose' then p_choice else null end where id=p_case;
 if p_action='return' then
  insert into public.leave_choice_notifications values(p_op,c.emp_id,'choice_returned',p_reason||'。請於 '||c.year||'/12/31（台北時間）前重新送出；期限內未重新送出，將依預設折薪，由老闆核准。',p_clock);
 end if;
 return jsonb_build_object('replayed',false,'event',ev);
end $$;


--
-- Name: fn_leave_choice_admin(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_choice_admin(p_year integer DEFAULT NULL::integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;rows jsonb;
begin
 actor:=public.fn_leave_choice_self();perform public.fn_leave_assert_admin();
 if p_year is null then p_year:=extract(year from public.fn_leave_today())::integer;end if;
 if p_year not between 2026 and 9998 then raise exception 'LEAVE.BAD_ARGS';end if;
 select coalesce(jsonb_agg(jsonb_build_object('employeeId',e.id,'name',e.name,'eligibility',public.fn_leave_emp_eligible(e.id)->>'state',
 'readiness',public.fn_leave_data_ready(e.id),'caseId',c.id,'revision',c.revision,'basisRevision',c.basis_revision,'status',coalesce(c.status,'not_offered'),'choice',c.effective_choice)
 order by e.id collate "C"),'[]'::jsonb) into rows
 from public.employees e left join public.leave_choice_cases c on c.emp_id=e.id and c.year=p_year
 where e.status::text='active' and e.invite_status is distinct from 'pending';
 return jsonb_build_object('isOwner',public.fn_leave_choice_is_owner(),'year',p_year,'items',rows);
end $$;


--
-- Name: fn_leave_choice_history(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_choice_history(p_case text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;target text;outcome jsonb;
begin
 actor:=public.fn_leave_choice_self();
 select emp_id into target from public.leave_choice_cases where id=p_case;
 if not found then raise exception 'LEAVE.CASE_NOT_FOUND';end if;
 if target<>actor then perform public.fn_leave_assert_admin();end if;
 select coalesce(jsonb_agg(jsonb_build_object('operationId',op_id,'sequence',sequence,'kind',event->>'kind',
 'choice',event->>'choice','reason',event->>'reason','basisRevision',event->>'basisRevision','recordedAt',event->>'recordedAt') order by sequence),'[]'::jsonb)
 into outcome from public.leave_choice_events where case_id=p_case;
 return outcome;
end $$;


--
-- Name: fn_leave_choice_inbox(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_choice_inbox() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;n integer;outbox jsonb;st text;p_clock timestamptz:=clock_timestamp();
begin
 select count(*),min(id),min(status::text) into n,actor,st from public.employees where auth_id=auth.uid();
 if n<>1 or st is distinct from 'active' then raise exception 'LEAVE.FORBIDDEN';end if;
 select coalesce(jsonb_agg(jsonb_build_object('eventOp',x.event_op,'kind',x.kind,'message',x.message,'createdAt',x.created_at,
 'read',r.event_op is not null,
 'windowOpen',p_clock is not null and (p_clock at time zone 'Asia/Taipei')::date>=make_date(c.year,12,1) and (p_clock at time zone 'Asia/Taipei')::date<make_date(c.year+1,1,1),
 'deadlineLapsed',p_clock is not null and (p_clock at time zone 'Asia/Taipei')::date>=make_date(c.year+1,1,1),
 'taskState',case when c.status='returned' and e.sequence=c.revision then case when (p_clock at time zone 'Asia/Taipei')::date>=make_date(c.year+1,1,1) then 'expired' else 'pending' end else 'completed' end,
 'actionRequired',c.status='returned' and e.sequence=c.revision and p_clock is not null and (p_clock at time zone 'Asia/Taipei')::date>=make_date(c.year,12,1) and (p_clock at time zone 'Asia/Taipei')::date<make_date(c.year+1,1,1)) order by x.created_at,x.event_op),'[]'::jsonb) into outbox
 from public.leave_choice_notifications x join public.leave_choice_events e on e.op_id=x.event_op
 join public.leave_choice_cases c on c.id=e.case_id
 left join public.leave_choice_reads r on r.event_op=x.event_op where x.recipient_emp=actor;
 return outbox;
end $$;


--
-- Name: fn_leave_choice_is_owner(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_choice_is_owner() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select count(*)=1 from public.leave_approvers a join public.employees e on e.id=a.employee_id and e.auth_id=a.auth_uid
 where a.auth_uid=auth.uid() and a.active and e.role::text='admin' and e.status::text='active'
$$;


--
-- Name: fn_leave_choice_offer(text, text, integer, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_choice_offer(p_op text, p_emp text, p_year integer, p_basis text, p_label text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;caseid text;req jsonb;prev public.leave_choice_events%rowtype;ev jsonb;e public.employees%rowtype;
begin
 if p_op is null or length(p_op) not between 1 and 200 or p_emp is null or p_year is null
 or p_year not between 2026 and 9998 or p_basis is null or length(p_basis) not between 1 and 100 or p_label is null or length(btrim(p_label)) not between 1 and 1000 then raise exception 'LEAVE.BAD_ARGS';end if;
 perform public.fn_leave_lock_op(p_op);perform public.fn_leave_lock_emp(p_emp);
 actor:=public.fn_leave_lock_actors(p_emp);
 if actor=p_emp then raise exception 'LEAVE.SELF_APPROVAL';end if;
 if public.fn_leave_emp_eligible(p_emp)->>'state' is distinct from 'eligible' then raise exception 'LEAVE.NOT_APPLICABLE';end if;
 req:=jsonb_build_object('actor',actor,'action','offer','emp',p_emp,'year',p_year,'basis',p_basis,'label',p_label);
 select * into prev from public.leave_choice_events where op_id=p_op;
 if found then if prev.request is distinct from req then raise exception 'LEAVE.OP_CONFLICT';end if;
 return jsonb_build_object('replayed',true,'caseId',prev.case_id,'revision',0);end if;
 if public.fn_leave_today()<make_date(p_year,12,1) or public.fn_leave_today()>=make_date(p_year+1,1,1) then raise exception 'LEAVE.WINDOW_CLOSED';end if;
 select * into e from public.employees where id=p_emp;
 if public.fn_leave_open_year(e.al_settled_year,e.al_account_year) is distinct from p_year then raise exception 'LEAVE.YEAR_NOT_NEXT';end if;
 if exists(select 1 from public.leave_choice_cases where emp_id=p_emp and year=p_year) then raise exception 'LEAVE.CASE_EXISTS';end if;
 caseid:='lvc-'||replace(gen_random_uuid()::text,'-','');
 insert into public.leave_choice_cases(id,emp_id,year,basis_revision) values(caseid,p_emp,p_year,p_basis);
 ev:=jsonb_build_object('sequence',0,'actor',actor,'kind','offer','scope','year_end_unused_earned','basisRevision',p_basis,'basisLabel',p_label,'recordedAt',clock_timestamp());
 ev:=ev||jsonb_build_object('hash',md5(ev::text));
 insert into public.leave_choice_events values(p_op,caseid,0,req,ev);
 return jsonb_build_object('replayed',false,'caseId',caseid,'revision',0);
end $$;


--
-- Name: fn_leave_choice_read(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_choice_read(p_event text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;n integer;st text;
begin
 select count(*),min(id),min(status::text) into n,actor,st from public.employees where auth_id=auth.uid();
 if n<>1 or st is distinct from 'active' or not exists(select 1 from public.leave_choice_notifications where event_op=p_event and recipient_emp=actor) then raise exception 'LEAVE.FORBIDDEN';end if;
 insert into public.leave_choice_reads values(p_event,actor,clock_timestamp()) on conflict(event_op) do nothing;
 return jsonb_build_object('read',true); -- Does not choose, consent, approve or clear the pending task.
end $$;


--
-- Name: fn_leave_choice_self(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_choice_self() RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare n integer;actor text;st text;
begin
 select count(*),min(id),min(status::text) into n,actor,st from public.employees where auth_id=auth.uid();
 if n<>1 or st is distinct from 'active' then raise exception 'LEAVE.FORBIDDEN';end if;
 return actor;
end $$;


--
-- Name: fn_leave_confirmed_guard(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_confirmed_guard(p_emp text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare r record;
begin
 for r in select g.ref,g.net,g.d from (
            select l.line_ref as ref,
                   sum(case when l.kind='consume' then l.hours when l.kind='unconsume' then -l.hours else 0 end) as cn,
                   sum(case when l.kind='reserve' then l.hours when l.kind='release' then -l.hours else 0 end) as net,
                   (array_agg(l.line_date order by l.created_at desc, l.id desc) filter (where l.kind='reserve'))[1] as d
              from public.leave_ledger l where l.emp_id=p_emp and l.line_ref is not null group by l.line_ref) g
           where g.cn>0
 loop
   if not exists(select 1 from public.shifts s where s.id=r.ref and s.emp_id=p_emp and s.leave_type='特休' and s.date=r.d and s.leave_hours=r.net) then
     raise exception 'LEAVE.LINE_CONFIRMED: 排班列 % 已確認使用，不能修改或刪除；須先由老闆撤銷確認',r.ref;
   end if;
 end loop;
end $$;


--
-- Name: fn_leave_correct(text, text, text, numeric, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_correct(p_op_id text, p_settlement_id text, p_disposition text, p_hourly numeric, p_reason text, p_expect jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare target text;
begin
 if public.fn_leave_review_caller()->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN';end if;
 select emp_id into target from public.leave_settlements where id=p_settlement_id;if not found then raise exception 'LEAVE.NOT_FOUND';end if;
 if jsonb_typeof(p_expect) is distinct from 'object' or not(p_expect ?& array['approval_id','ledger_rev','basis_hash','ref']) or (p_expect-array['approval_id','ledger_rev','basis_hash','ref'])<>'{}'::jsonb
  or jsonb_typeof(p_expect->'approval_id') is distinct from 'string' or jsonb_typeof(p_expect->'ledger_rev') is distinct from 'string' or jsonb_typeof(p_expect->'basis_hash') is distinct from 'string' or jsonb_typeof(p_expect->'ref') is distinct from 'string'
 then raise exception 'LEAVE.NEW_CLIENT_REQUIRED: p_expect must be exactly approval_id, ledger_rev, basis_hash, ref (strings)';end if;
 if p_hourly is null or p_disposition is null then raise exception 'LEAVE.BAD_ARGS';end if;
 if nullif(btrim(p_reason),'') is null then raise exception 'LEAVE.REASON_REQUIRED';end if;
 -- private clock is always null: the public entrance accepts no caller-supplied time.
 return public.fn_leave_correct_apply_core(p_op_id,p_settlement_id,p_disposition,p_hourly,p_reason,p_expect->>'ref',p_expect-'ref',null::timestamptz);
end $$;


--
-- Name: fn_leave_correct_apply_core(text, text, text, numeric, text, text, jsonb, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_correct_apply_core(p_op text, p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text, p_basis jsonb, p_clock timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare emp text;actor text;actor_name text;req jsonb;old public.leave_account_audit%rowtype;app public.leave_correction_approvals%rowtype;ctx jsonb;mode_value text;
 s public.leave_settlements%rowtype;e public.employees%rowtype;cache jsonb;sethash text;cid text;vid text;v_seq int;carried text;prev numeric;ver int;versions jsonb:='[]'::jsonb;res jsonb;now_at timestamptz;before_rev text;
begin
 if public.fn_leave_review_caller()->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN';end if;
 select emp_id into emp from public.leave_settlements where id=p_settlement;if not found then raise exception 'LEAVE.NOT_FOUND';end if;
 actor:=public.fn_leave_financial_lock(p_op,emp);
 if jsonb_typeof(p_basis) is distinct from 'object' or not(p_basis ?& array['approval_id','ledger_rev','basis_hash']) or (p_basis-array['approval_id','ledger_rev','basis_hash'])<>'{}'::jsonb then raise exception 'LEAVE.NEW_CLIENT_REQUIRED: approval_id,ledger_rev,basis_hash required';end if;
 if p_reason is null or length(btrim(p_reason)) not between 1 and 500 or p_ref is null or length(btrim(p_ref)) not between 1 and 2000 then raise exception 'LEAVE.REASON_REQUIRED';end if;
 req:=jsonb_build_object('version','leave-ledger-v2','settlement',p_settlement,'disposition',p_disposition,'hourly',trim_scale(p_hourly),'reason',btrim(p_reason),'ref',btrim(p_ref),'basis',p_basis);
 select * into old from public.leave_account_audit where op_id=p_op;
 if found then
  if old.kind='correct' and old.params=req then return old.result||jsonb_build_object('replayed',true);end if;
  raise exception 'LEAVE.OP_CONFLICT';
 end if;
 select mode into mode_value from public.leave_ledger_mode;
 perform public.fn_leave_assert_ledger_managed(emp);
 if mode_value is distinct from 'on' then raise exception 'LEAVE.LEDGER_NOT_ON';end if;
 select * into app from public.leave_correction_approvals where id=p_basis->>'approval_id';
 if not found then raise exception 'LEAVE.APPROVAL_MISSING';end if;
 if app.settlement_id is distinct from p_settlement or app.disposition is distinct from p_disposition or app.hourly is distinct from p_hourly or app.reason is distinct from btrim(p_reason) or app.basis_ref is distinct from btrim(p_ref) then raise exception 'LEAVE.APPROVAL_MISMATCH';end if;
 ctx:=public.fn_leave_correction_approval_verify_core(app.id,jsonb_build_object('ledger_rev',p_basis->'ledger_rev','basis_hash',p_basis->'basis_hash'));
 now_at:=coalesce(p_clock,clock_timestamp());
 select * into s from public.leave_settlements where id=p_settlement;select * into e from public.employees where id=emp;select name into actor_name from public.employees where id=actor;
 cache:=jsonb_build_object('carry',e.al_carry_hours,'earned',e.al_earned_hours,'settled_year',e.al_settled_year,'account_year',e.al_account_year);
 sethash:=md5(to_jsonb(s)::text);before_rev:=public.fn_leave_adjust_state(emp)->>'ledger_rev';
 select coalesce(max(q.seq),0)+1 into v_seq from public.leave_settlement_corrections q where q.settlement_id=s.id;
 if v_seq-1 is distinct from (ctx->>'seq')::int then raise exception 'LEAVE.STALE';end if;
 carried:=ctx->>'carried_source';
 if carried is not null then prev:=public.fn_leave_source_basis_effective(carried);versions:=jsonb_build_array(jsonb_build_object('source',carried,'prev',prev,'next',p_hourly));end if;
 cid:='lvcr-'||replace(gen_random_uuid()::text,'-','');
 insert into public.leave_settlement_corrections(id,settlement_id,emp_id,year,seq,op_id,reason,before,after,delta,account_before,account_after,used_open_year,actor_id,actor_name,rule_version)
 values(cid,s.id,emp,s.year,v_seq,p_op,btrim(p_reason),ctx->'effective',ctx->'proposed',ctx->'delta',jsonb_build_object('cache',cache,'ledger_rev',before_rev),jsonb_build_object('cache',cache,'basis_versions',versions),null,actor,actor_name,'leave-ledger-v2');
 if carried is not null then
  select coalesce(max(version),0)+1 into ver from public.leave_source_basis_versions where source_id=carried;
  vid:='lvbv-'||replace(gen_random_uuid()::text,'-','');
  insert into public.leave_source_basis_versions(id,source_id,emp_id,version,basis_hourly,prev_basis,settlement_id,correction_id,approval_id,op_id,actor,created_at)
  values(vid,carried,emp,ver,p_hourly,prev,s.id,cid,app.id,p_op,actor,now_at);
 end if;
 insert into public.leave_correction_approval_uses(approval_id,correction_op,correction_id,actor,used_at) values(app.id,p_op,cid,actor,now_at);
 select * into e from public.employees where id=emp;
 if cache is distinct from jsonb_build_object('carry',e.al_carry_hours,'earned',e.al_earned_hours,'settled_year',e.al_settled_year,'account_year',e.al_account_year) then raise exception 'LEAVE.POST_CORRECT_CACHE_CHANGED';end if;
 if sethash is distinct from (select md5(to_jsonb(x)::text) from public.leave_settlements x where x.id=s.id) then raise exception 'LEAVE.POST_CORRECT_SETTLEMENT_CHANGED';end if;
 if carried is not null and public.fn_leave_source_basis_effective(carried) is distinct from p_hourly then raise exception 'LEAVE.POST_CORRECT_BASIS_MISMATCH';end if;
 if (public.fn_leave_ledger_audit(emp)->>'ok') is distinct from 'true' then raise exception 'LEAVE.POST_CORRECT_AUDIT_FAILED';end if;
 res:=jsonb_build_object('ok',true,'correction_id',cid,'seq',v_seq,'settlement_id',s.id,'emp_id',emp,'year',s.year,'approval_id',app.id,'disposition',p_disposition,'hourly',p_hourly,'delta',ctx->'delta','basis_versions',versions,'amount_after',ctx#>'{proposed,amount}');
 insert into public.leave_account_audit(id,op_id,kind,emp_id,year,params,result,before,after,actor_id,actor_name)
 values('lac-'||replace(gen_random_uuid()::text,'-',''),p_op,'correct',emp,s.year,req,res,cache,cache,actor,actor_name);
 return res||jsonb_build_object('replayed',false);
end $$;


--
-- Name: fn_leave_correction_approval_preview(text, text, numeric, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_correction_approval_preview(p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select public.fn_leave_correction_context_core(p_settlement,p_disposition,p_hourly,p_reason,p_ref) $$;


--
-- Name: fn_leave_correction_approval_verify_core(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_correction_approval_verify_core(p_approval text, p_expect jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare a public.leave_correction_approvals%rowtype;ctx jsonb;latest text;
begin
 if public.fn_leave_review_caller()->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN';end if;
 if p_approval is null or jsonb_typeof(p_expect) is distinct from 'object' or not(p_expect ?& array['ledger_rev','basis_hash']) or (p_expect-array['ledger_rev','basis_hash'])<>'{}'::jsonb then raise exception 'LEAVE.BAD_ARGS';end if;
 select * into a from public.leave_correction_approvals where id=p_approval;
 if not found then raise exception 'LEAVE.APPROVAL_MISSING';end if;
 perform public.fn_leave_approval_lock(a.emp_id);
 if exists(select 1 from public.leave_correction_approval_uses where approval_id=a.id) then raise exception 'LEAVE.APPROVAL_USED';end if;
 select id into latest from public.leave_correction_approvals where settlement_id=a.settlement_id order by revision desc limit 1;
 if latest is distinct from a.id then raise exception 'LEAVE.APPROVAL_SUPERSEDED';end if;
 ctx:=public.fn_leave_correction_context_core(a.settlement_id,a.disposition,a.hourly,a.reason,a.basis_ref);
 if (ctx->>'ready') is distinct from 'true' then raise exception using message='LEAVE.APPROVAL_BLOCKED',detail=(ctx->'problems')::text;end if;
 if a.ledger_rev is distinct from p_expect->>'ledger_rev' or a.basis_hash is distinct from p_expect->>'basis_hash' or a.ledger_rev is distinct from ctx->>'ledger_rev' or a.basis_hash is distinct from ctx->>'basis_hash' then raise exception 'LEAVE.STALE';end if;
 return ctx;
end $$;


--
-- Name: fn_leave_correction_approve(text, text, text, numeric, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_correction_approve(p_op text, p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text, p_expect jsonb) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select public.fn_leave_correction_approve_core(p_op,p_settlement,p_disposition,p_hourly,p_reason,p_ref,p_expect,null::timestamptz) $$;


--
-- Name: fn_leave_correction_approve_core(text, text, text, numeric, text, text, jsonb, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_correction_approve_core(p_op text, p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text, p_expect jsonb, p_clock timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare emp text;ctx jsonb;old public.leave_correction_approvals%rowtype;req jsonb;rev int;ident text;
begin
 if public.fn_leave_review_caller()->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN';end if;
 if p_op is null or length(p_op) not between 8 and 200 or jsonb_typeof(p_expect) is distinct from 'object' or not(p_expect ?& array['ledger_rev','basis_hash']) or (p_expect-array['ledger_rev','basis_hash'])<>'{}'::jsonb then raise exception 'LEAVE.BAD_ARGS';end if;
 req:=jsonb_build_object('settlement',p_settlement,'disposition',p_disposition,'hourly',trim_scale(p_hourly),'reason',btrim(p_reason),'ref',btrim(p_ref),'expect',p_expect);
 select emp_id into emp from public.leave_settlements where id=p_settlement;
 if not found then raise exception 'LEAVE.NOT_FOUND';end if;
 perform public.fn_leave_lock_op(p_op);perform public.fn_leave_approval_lock(emp);
 select * into old from public.leave_correction_approvals where op_id=p_op;
 if found then
  if old.request is distinct from req then raise exception 'LEAVE.OP_CONFLICT';end if;
  return jsonb_build_object('replayed',true,'approval_id',old.id,'revision',old.revision);
 end if;
 perform public.fn_leave_assert_ledger_managed(emp);
 ctx:=public.fn_leave_correction_context_core(p_settlement,p_disposition,p_hourly,p_reason,p_ref);
 if (ctx->>'ready') is distinct from 'true' then raise exception using message='LEAVE.APPROVAL_BLOCKED',detail=(ctx->'problems')::text;end if;
 if ctx->>'ledger_rev' is distinct from p_expect->>'ledger_rev' or ctx->>'basis_hash' is distinct from p_expect->>'basis_hash' then raise exception 'LEAVE.STALE';end if;
 select coalesce(max(revision),0)+1 into rev from public.leave_correction_approvals where settlement_id=p_settlement;
 ident:='lcap-'||replace(gen_random_uuid()::text,'-','');
 insert into public.leave_correction_approvals(id,op_id,settlement_id,emp_id,year,revision,base_seq,request,disposition,hourly,reason,basis_ref,ledger_rev,basis_hash,snapshot,approver,approved_at)
 values(ident,p_op,p_settlement,emp,(ctx->>'year')::int,rev,(ctx->>'seq')::int,req,p_disposition,p_hourly,btrim(p_reason),btrim(p_ref),ctx->>'ledger_rev',ctx->>'basis_hash',ctx,ctx->>'actor',coalesce(p_clock,clock_timestamp()));
 return jsonb_build_object('replayed',false,'approval_id',ident,'revision',rev);
end $$;


--
-- Name: fn_leave_correction_context_core(text, text, numeric, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_correction_context_core(p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare emp text;s public.leave_settlements%rowtype;prv jsonb;problems text[]:='{}';mode_value text;carried public.leave_sources%rowtype;ncar int;effdisp text;effh numeric;earned numeric;
 ledgerrev text;quote jsonb;actor text;audit jsonb;carried_id text;
begin
 if public.fn_leave_review_caller()->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN';end if;
 if p_reason is null or length(btrim(p_reason)) not between 1 and 500 or p_ref is null or length(btrim(p_ref)) not between 1 and 2000 or p_disposition is null or p_disposition not in('cash','carry') then raise exception 'LEAVE.BAD_BASIS: reason, documented wage evidence and cash/carry disposition required';end if;
 select emp_id into emp from public.leave_settlements where id=p_settlement;
 if not found then raise exception 'LEAVE.NOT_FOUND';end if;
 actor:=public.fn_leave_approval_lock(emp);
 prv:=public.fn_leave_correction_preview(p_settlement,p_disposition,p_hourly);
 select * into s from public.leave_settlements where id=p_settlement;
 effdisp:=prv#>>'{effective,disposition}';effh:=(prv#>>'{effective,hourly}')::numeric;earned:=(prv#>>'{effective,earned_remaining}')::numeric;
 select mode into mode_value from public.leave_ledger_mode;
 if mode_value is null or mode_value not in('shadow','on') then problems:=array_append(problems,'LEDGER_OFF');end if;
 if p_disposition is distinct from effdisp then problems:=array_append(problems,'DISPOSITION_CHANGE_REFUSED');end if;
 if effh is not distinct from p_hourly then problems:=array_append(problems,'HOURLY_UNCHANGED');end if;
 if earned<=0 then problems:=array_append(problems,'NO_EARNED_TO_CORRECT');end if;
 if effdisp='carry' and earned>0 then
  select count(*) into ncar from public.leave_sources where emp_id=emp and kind='carried' and origin='settlement' and origin_ref=s.id;
  if ncar<>1 then problems:=array_append(problems,'CARRIED_SOURCE_MISSING');
  else
   select * into carried from public.leave_sources where emp_id=emp and kind='carried' and origin='settlement' and origin_ref=s.id;carried_id:=carried.id;
   if public.fn_leave_source_closed(carried.id) then problems:=array_append(problems,'CARRIED_SOURCE_CLOSED');end if;
   if carried.granted_hours is distinct from s.carryover_hours then problems:=array_append(problems,'CARRIED_SOURCE_HOURS_MISMATCH');end if;
   if public.fn_leave_source_basis_effective(carried.id) is distinct from effh then problems:=array_append(problems,'BASIS_VERSION_MISMATCH');end if;
  end if;
 end if;
 audit:=public.fn_leave_ledger_audit(emp);
 if (audit->>'ok') is distinct from 'true' then problems:=array_append(problems,'AUDIT_NOT_OK');end if;
 if (public.fn_leave_ledger_managed(emp)->>'managed') is distinct from 'true' then problems:=array_append(problems,'LEDGER_NOT_MANAGED');end if;
 ledgerrev:=md5(jsonb_build_object('account',prv->>'ledger_rev','preview',prv->>'basis_hash',
  'versions',(select coalesce(jsonb_agg(to_jsonb(q) order by q.source_id,q.version),'[]'::jsonb) from public.leave_source_basis_versions q where q.emp_id=emp),
  'choice_cases',(select coalesce(jsonb_agg(to_jsonb(c) order by c.id),'[]'::jsonb) from public.leave_choice_cases c where c.emp_id=emp and c.year=s.year),
  'choice_events',(select coalesce(jsonb_agg(to_jsonb(e) order by e.case_id,e.sequence),'[]'::jsonb) from public.leave_choice_events e where e.case_id in(select id from public.leave_choice_cases where emp_id=emp and year=s.year)))::text);
 quote:=jsonb_build_object('settlement',s.id,'employee',emp,'year',s.year,'seq',(prv->>'seq')::int,'disposition',p_disposition,'hourly',trim_scale(p_hourly),'reason',btrim(p_reason),'basis_ref',btrim(p_ref),
  'effective',prv->'effective','proposed',prv->'proposed','delta',prv->'delta','carried_source',carried_id,'ledger_rev',ledgerrev);
 return quote||jsonb_build_object('basis_hash',md5(quote::text),'ready',cardinality(problems)=0,'problems',to_jsonb(problems),'observed_mode',mode_value,'actor',actor);
end $$;


--
-- Name: fn_leave_correction_preview(text, text, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_correction_preview(p_settlement text, p_disposition text, p_hourly numeric) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare emp text;e public.employees%rowtype;s public.leave_settlements%rowtype;c public.leave_settlement_corrections%rowtype;original jsonb;effective jsonb;proposed jsonb;seq int:=0;fingerprint text;account jsonb;
begin
 if public.fn_leave_review_caller()->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN';end if;
 select emp_id into emp from public.leave_settlements where id=p_settlement;
 if not found then raise exception 'LEAVE.NOT_FOUND';end if;
 perform public.fn_leave_approval_lock(emp);
 select * into e from public.employees where id=emp;select * into s from public.leave_settlements where id=p_settlement;
 if s.rule_version is distinct from 'leave-ledger-v2' or s.source_snapshot is null then raise exception 'LEAVE.CORRECT_LEGACY';end if;
 if e.al_settled_year is distinct from s.year or exists(select 1 from public.leave_settlements where emp_id=emp and year>s.year) then raise exception 'LEAVE.CORRECT_NOT_LATEST';end if;
 original:=public.fn_leave_correction_quote(s.year,s.source_snapshot,s.earned_disposition,s.cashout_hourly);
 if original->'amount' is distinct from to_jsonb(s.cashout_amount) or original->'cashout_hours' is distinct from to_jsonb(s.cashout_hours) or original->'carryover_hours' is distinct from to_jsonb(s.carryover_hours) or original->'carry_remaining' is distinct from to_jsonb(s.carry_remain) or original->'earned_remaining' is distinct from to_jsonb(s.earned_remain) then raise exception 'LEAVE.SETTLEMENT_SNAPSHOT_MISMATCH';end if;
 effective:=original;
 select * into c from public.leave_settlement_corrections where settlement_id=s.id order by seq desc limit 1;
 if found then
  effective:=public.fn_leave_correction_quote(s.year,s.source_snapshot,c.after->>'disposition',(c.after->>'hourly')::numeric);seq:=c.seq;
  if effective->'amount' is distinct from c.after->'amount' or effective->'cashout_hours' is distinct from c.after->'cashout_hours' or effective->'carryover_hours' is distinct from c.after->'carryover_hours' then raise exception 'LEAVE.CORRECTION_HISTORY_MISMATCH';end if;
 end if;
 proposed:=public.fn_leave_correction_quote(s.year,s.source_snapshot,p_disposition,p_hourly);
 account:=public.fn_leave_adjust_state(emp);
 fingerprint:=md5(jsonb_build_object('original',to_jsonb(s),'effective',effective,'proposed',proposed,'seq',seq,'account',account,'corrections',(select coalesce(jsonb_agg(to_jsonb(q) order by q.seq),'[]'::jsonb) from public.leave_settlement_corrections q where q.settlement_id=s.id))::text);
 return jsonb_build_object('status','preview_only','ready',false,'settlement_id',s.id,'year',s.year,'seq',seq,'effective',effective,'proposed',proposed,
 'delta',jsonb_build_object('amount',(proposed->>'amount')::numeric-(effective->>'amount')::numeric,'cashout_hours',(proposed->>'cashout_hours')::numeric-(effective->>'cashout_hours')::numeric,'carryover_hours',(proposed->>'carryover_hours')::numeric-(effective->>'carryover_hours')::numeric),
 'ledger_rev',account->>'ledger_rev','basis_hash',fingerprint,'requires_new_choice',p_disposition is distinct from effective->>'disposition','requires_independent_approval',true,'blockers',jsonb_build_array('CORRECTION_WRITE_NOT_IMPLEMENTED'));
end $$;


--
-- Name: fn_leave_correction_quote(integer, jsonb, text, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_correction_quote(p_year integer, p_snapshot jsonb, p_disposition text, p_hourly numeric) RETURNS jsonb
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare src jsonb;sid text;kind text;sy int;hrs numeric;granted numeric;rate numeric;seen text[]:='{}';earned numeric:=0;carried numeric:=0;carrymoney numeric:=0;lines jsonb:='[]';act text;
begin
 if p_year is null or p_year not between 2026 and 2200 or jsonb_typeof(p_snapshot) is distinct from 'array' or p_disposition is null or p_disposition not in ('cash','carry','none_needed') or public.fn_leave_finite(p_hourly) is not true or p_hourly<0 or p_hourly>1000000 then raise exception 'LEAVE.BAD_CORRECTION_QUOTE';end if;
 for src in select value from jsonb_array_elements(p_snapshot) loop
  if jsonb_typeof(src) is distinct from 'object' or not(src ?& array['source','kind','source_year','granted','remaining','action','rate']) then raise exception 'LEAVE.BAD_SOURCE_SNAPSHOT';end if;
  sid:=src->>'source';kind:=src->>'kind';
  if sid is null or length(sid)=0 or sid=any(seen) or kind is null or kind not in ('earned','carried','legacy') then raise exception 'LEAVE.BAD_SOURCE_SNAPSHOT';end if;
  seen:=array_append(seen,sid);sy:=(src->>'source_year')::integer;hrs:=(src->>'remaining')::numeric;granted:=(src->>'granted')::numeric;
  if public.fn_leave_hours_ok(hrs) is not true or public.fn_leave_hours_ok(granted) is not true or hrs<0 or granted<0 or hrs>granted or src->>'action' is null or src->>'action' not in ('cash','carry','empty') or (hrs=0 and src->>'action'<>'empty') or (hrs>0 and src->>'action'='empty') then raise exception 'LEAVE.BAD_SOURCE_SNAPSHOT';end if;
  if (kind='earned' and sy is distinct from p_year) or (kind='carried' and sy is distinct from p_year-1) then raise exception 'LEAVE.SOURCE_YEAR_MISMATCH';end if;
  if kind='legacy' and hrs>0 then raise exception 'LEAVE.LEGACY_SOURCE_UNRESOLVED';end if;
  if kind<>'earned' and src->>'action'='carry' then raise exception 'LEAVE.NO_RECARRY';end if;
  if kind='earned' then earned:=earned+hrs;rate:=p_hourly;
  else
   rate:=(src->>'rate')::numeric;
   if hrs>0 and (public.fn_leave_finite(rate) is not true or rate<=0) then raise exception 'LEAVE.SOURCE_BASIS_UNCONFIRMED';end if;
   carried:=carried+hrs;carrymoney:=carrymoney+case when hrs>0 then hrs*rate else 0 end;
  end if;
  act:=case when hrs=0 then 'empty' when kind='earned' and p_disposition='carry' then 'carry' else 'cash' end;
  lines:=lines||jsonb_build_array(jsonb_build_object('source',sid,'kind',kind,'source_year',sy,'remaining',hrs,'rate',rate,'action',act));
 end loop;
 if (earned=0 and p_disposition<>'none_needed') or (earned>0 and p_disposition='none_needed') then raise exception 'LEAVE.BAD_DISPOSITION';end if;
 if earned>0 and p_hourly<=0 then raise exception 'LEAVE.HOURLY_REQUIRED';end if;
 return jsonb_build_object('disposition',p_disposition,'hourly',p_hourly,'earned_remaining',earned,'carry_remaining',carried,'cashout_hours',carried+case when p_disposition='cash' then earned else 0 end,
 'carryover_hours',case when p_disposition='carry' then earned else 0 end,'amount',round(carrymoney)+case when p_disposition='cash' then round(earned*p_hourly) else 0 end,
 'rounding_rule','carry_aggregate_round_plus_earned_aggregate_round','source_quote',lines);
end $$;


--
-- Name: fn_leave_data_ready(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_data_ready(p_emp text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare e public.employees%rowtype; y integer; missing jsonb := '[]'::jsonb;
begin
  select * into e from public.employees where id=p_emp;
  if not found then return jsonb_build_object('ready',false,'code','LEAVE.EMP_NOT_FOUND');end if;
  if e.hire_date is null then missing:=missing||jsonb_build_array('hire_date');end if;
  y:=public.fn_leave_open_year(e.al_settled_year,e.al_account_year);
  if y is null then missing:=missing||jsonb_build_array('account_year');end if;
  if e.al_carry_hours>0 then
    -- A legacy numeric balance alone is NOT evidence of origin or wage basis.
    -- No inference of origin year, no fallback to today's hourly wage; no clearing the balance.
    -- Verified manual legacy source/basis storage is not implemented yet, so legacy carry blocks here.
    if y is null or not exists(select 1 from public.leave_settlements s where s.emp_id=p_emp and s.year=y-1
          and s.rule_version is not null and s.cashout_hourly is not null
          and public.fn_leave_finite(s.cashout_hourly) and s.cashout_hourly>=0) then
      missing:=missing||jsonb_build_array('carry_source_and_basis');
    end if;
  end if;
  return jsonb_build_object('ready',jsonb_array_length(missing)=0,
    'code',case when jsonb_array_length(missing)>0 then 'LEAVE.DATA_MISSING' else null end,
    'missing',missing,'known_carry_hours',e.al_carry_hours);
end $$;


--
-- Name: fn_leave_earned_for_year(numeric, date, date, integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_earned_for_year(p_stored numeric, p_hire date, p_resign date, p_year integer, p_today date) RETURNS numeric
    LANGUAGE plpgsql IMMUTABLE
    AS $$
declare v_stat integer; v_full numeric; v_ys date := make_date(p_year,1,1); v_ye date := make_date(p_year,12,31);
        v_s date; v_e date; v_in integer; v_diy integer;
begin
  if p_resign is null or extract(year from p_resign)::int <> p_year then return coalesce(p_stored,0); end if;
  v_stat := public.fn_leave_statutory_days(p_hire, p_today);
  v_full := case when v_stat is not null then v_stat * 6 else coalesce(p_stored,0) end;
  v_s := case when p_hire is not null and p_hire > v_ys then p_hire else v_ys end;
  v_e := case when p_resign < v_ye then p_resign else v_ye end;
  v_in := greatest(0, (v_e - v_s) + 1);
  v_diy := (v_ye - v_ys) + 1;
  return round(v_full * 2 * least(v_in, v_diy)::numeric / v_diy) / 2;
end $$;


--
-- Name: fn_leave_emp_eligible(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_emp_eligible(p_emp text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare e record; m record; v_t text;
begin
  select * into e from public.employees where id = p_emp;
  if not found then return jsonb_build_object('state','unknown','code','LEAVE.EMP_NOT_FOUND'); end if;
  select * into m from public.leave_eligibility_marks where employee_id = p_emp;
  if found and m.status = 'confirmed_excluded' then return jsonb_build_object('state','excluded','code','LEAVE.NOT_APPLICABLE','rule','A1'); end if;
  if found and m.status = 'pending_review'      then return jsonb_build_object('state','unknown','code','LEAVE.ELIGIBILITY_UNKNOWN','rule','A2'); end if;
  if e.role::text = 'front_desk'                then return jsonb_build_object('state','excluded','code','LEAVE.NOT_APPLICABLE','rule','A3'); end if;
  if e.invite_status is not distinct from 'pending' then return jsonb_build_object('state','excluded','code','LEAVE.NOT_APPLICABLE','rule','A4'); end if;
  v_t := nullif(btrim(e.employment_type::text), '');
  if v_t is null or v_t not in ('full_time','part_time','intern','contractor','partner','workstudy') then
    return jsonb_build_object('state','unknown','code','LEAVE.ELIGIBILITY_UNKNOWN','rule','A5','field','employment_type');
  end if;
  if v_t in ('contractor','partner')            then return jsonb_build_object('state','excluded','code','LEAVE.NOT_APPLICABLE','rule','A6'); end if;
  return jsonb_build_object('state','eligible','rule','A7');
end $$;


--
-- Name: fn_leave_evidence_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_evidence_guard() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  raise exception 'LEAVE.EVIDENCE_PROTECTED: 特休結算證據（%）不可修改、刪除或清空；員工刪除若牽動結算紀錄也會被擋。更正請走受控處理方案', TG_TABLE_NAME;
end $$;


--
-- Name: fn_leave_finance_employee_state(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_finance_employee_state(p_emp text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare e public.employees%rowtype;s jsonb;m jsonb;q jsonb;a jsonb;mode_value text;reasons text[]:='{}';yr int;
begin
 perform public.fn_leave_approval_lock(p_emp);select * into e from public.employees where id=p_emp;
 s:=public.fn_leave_adjust_state(p_emp);m:=public.fn_leave_ledger_managed(p_emp);q:=public.fn_leave_emp_eligible(p_emp);a:=public.fn_leave_ledger_audit(p_emp);mode_value:=public.fn_leave_ledger_mode_get();yr:=(s->>'year')::int;
 if m->>'managed' is distinct from 'true' then reasons:=array_append(reasons,'LEDGER_NOT_MANAGED');end if;
 if q->>'state' is distinct from 'eligible' or e.status::text is distinct from 'active' then reasons:=array_append(reasons,'NOT_APPLICABLE');end if;
 if mode_value is distinct from 'on' then reasons:=array_append(reasons,'LEDGER_NOT_ON');end if;
 if a->>'ok' is distinct from 'true' then reasons:=array_append(reasons,'AUDIT_NOT_OK');end if;
 if yr is null then reasons:=array_append(reasons,'ACCOUNT_UNINIT');elsif yr>extract(year from public.fn_leave_today())::int then reasons:=array_append(reasons,'FUTURE_ACCOUNT');end if;
 if exists(select 1 from public.leave_sources where emp_id=p_emp and kind='legacy' and public.fn_leave_src_total(id)>0 and not public.fn_leave_source_closed(id)) then reasons:=array_append(reasons,'LEGACY_SOURCE_UNRESOLVED');end if;
 if e.resign_date is not null and extract(year from e.resign_date)::int<yr then reasons:=array_append(reasons,'ADJUST_CLOSED');end if;
 return jsonb_build_object('employee',p_emp,'account',s,'managed',m,'eligibility',q,'mode',mode_value,'audit_ok',a->'ok','adjust_base_ready',cardinality(reasons)=0,'adjust_blockers',to_jsonb(reasons));
end $$;


--
-- Name: fn_leave_finance_inbox(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_finance_inbox() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;result jsonb;
begin
 actor:=public.fn_leave_choice_self();
 select coalesce(jsonb_agg(x.item order by x.ts desc,x.kind,x.id),'[]'::jsonb) into result from(
  select s.id,'settlement'::text kind,s.created_at ts,jsonb_build_object('kind','settlement','sourceId',s.id,'year',s.year,'recordedAt',s.created_at,'amount',s.cashout_amount,'cashHours',s.cashout_hours,'carryHours',s.carryover_hours,'disposition',s.earned_disposition,'paymentStatus','unconfirmed','read',exists(select 1 from public.leave_finance_notice_reads r where r.kind='settlement' and r.source_id=s.id and r.emp_id=actor)) item
  from public.leave_settlements s where s.emp_id=actor and s.rule_version='leave-ledger-v2'
  union all
  select c.id,'correction'::text,c.created_at,jsonb_build_object('kind','correction','sourceId',c.id,'year',c.year,'recordedAt',c.created_at,'amount',c.after->'amount','amountChange',c.delta->'amount','cashHours',c.after->'cashout_hours','carryHours',c.after->'carryover_hours','disposition',c.after->>'disposition','paymentStatus','unconfirmed','read',exists(select 1 from public.leave_finance_notice_reads r where r.kind='correction' and r.source_id=c.id and r.emp_id=actor))
  from public.leave_settlement_corrections c where c.emp_id=actor and c.rule_version='leave-ledger-v2'
 ) x;
 return result;
end $$;


--
-- Name: fn_leave_finance_notice_read(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_finance_notice_read(p_kind text, p_source_id text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;sid text;cid text;
begin
 actor:=public.fn_leave_choice_self();
 if p_kind is null or p_kind not in('settlement','correction') or nullif(p_source_id,'') is null then raise exception 'LEAVE.BAD_ARGS';end if;
 if p_kind='settlement' then select id into sid from public.leave_settlements where id=p_source_id and emp_id=actor and rule_version='leave-ledger-v2';if sid is null then raise exception 'LEAVE.FORBIDDEN';end if;
 else select id into cid from public.leave_settlement_corrections where id=p_source_id and emp_id=actor and rule_version='leave-ledger-v2';if cid is null then raise exception 'LEAVE.FORBIDDEN';end if;end if;
 insert into public.leave_finance_notice_reads(kind,source_id,emp_id,settlement_id,correction_id) values(p_kind,p_source_id,actor,sid,cid) on conflict(kind,source_id,emp_id) do nothing;
 return jsonb_build_object('read',true,'kind',p_kind,'sourceId',p_source_id);
end $$;


--
-- Name: fn_leave_financial_lock(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_financial_lock(p_op text, p_emp text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
begin
 if public.fn_leave_review_caller()->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN';end if;
 if p_op is null or length(p_op) not between 8 and 200 then raise exception 'LEAVE.BAD_ARGS';end if;
 perform public.fn_leave_lock_op(p_op);
 return public.fn_leave_approval_lock(p_emp);
end $$;


--
-- Name: fn_leave_finite(numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_finite(p numeric) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    AS $$
  select p is not null and p <> 'NaN'::numeric and p <> 'Infinity'::numeric and p <> '-Infinity'::numeric $$;


--
-- Name: fn_leave_flags_fp(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_flags_fp(p_flags jsonb) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
 select md5('ac='||(p_flags->>'attendance_conflict')||';nae='||(p_flags->>'no_attendance_evidence')||';uf='||(p_flags->>'unfunded')
            ||';dp='||coalesce(p_flags->>'disputed','')||';ds='||coalesce(p_flags->>'dispute_seq','')||';ce='||coalesce(p_flags->>'confirm_epoch','')) $$;


--
-- Name: fn_leave_hours_ok(numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_hours_ok(p numeric) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    AS $$
 select p is not null and public.fn_leave_finite(p) and p=round(p,2) $$;


--
-- Name: fn_leave_ledger_audit(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_audit(p_emp text, p_lines jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare e public.employees%rowtype; v_lines jsonb; v_open int; carry_l numeric; earn_l numeric; v_t jsonb; v_r jsonb; v_u jsonb; v_s jsonb;
        res_bad jsonb; used_bad jsonb; plan jsonb; srcs jsonb; plines jsonb; sh_exp jsonb; sh_act jsonb; v_exp numeric; v_act numeric; v_ut numeric;
begin
 select * into e from public.employees where id=p_emp;
 if not found then raise exception 'LEAVE.NOT_FOUND: 找不到員工'; end if;
 v_lines:=coalesce(p_lines,(select coalesce(jsonb_agg(jsonb_build_object('ref',s.id,'date',s.date,'hours',s.leave_hours) order by s.id),'[]'::jsonb)
                              from public.shifts s where s.emp_id=p_emp and s.leave_type='特休' and coalesce(s.leave_hours,0)>0));
 -- (1) 總額：帳本來源總額（含調整）對 employees.al_* 快取（快取語意＝總額，不是剩餘）
 v_open:=public.fn_leave_open_year(e.al_settled_year,e.al_account_year);
 if v_open is null then v_t:=jsonb_build_object('ok',false,'note','帳戶年度尚未初始化');
 else
   select coalesce(sum(public.fn_leave_src_total(s.id)) filter (where (s.kind='carried' and s.source_year=v_open-1) or s.kind='legacy'),0),
          coalesce(sum(public.fn_leave_src_total(s.id)) filter (where s.kind='earned' and s.source_year=v_open),0) into carry_l, earn_l
     from public.leave_sources s where s.emp_id=p_emp and not public.fn_leave_source_closed(s.id);
   v_t:=jsonb_build_object('ok',(carry_l=e.al_carry_hours and earn_l=e.al_earned_hours),'ledger_carry',carry_l,'cache_carry',e.al_carry_hours,'ledger_earned',earn_l,'cache_earned',e.al_earned_hours);
 end if;
 -- (2) 預留：逐列淨預留（含 pending）對排班列時數
 select coalesce(jsonb_agg(q.r),'[]'::jsonb) into res_bad from (
   select coalesce(ln.ref,lg.ref) as r from jsonb_to_recordset(v_lines) as ln(ref text,hours numeric)
     full join (select l.line_ref as ref, sum(case when l.kind='reserve' then l.hours when l.kind='release' then -l.hours else 0 end) as net
                  from public.leave_ledger l where l.emp_id=p_emp and l.line_ref is not null group by l.line_ref) lg on lg.ref=ln.ref
    where coalesce(ln.hours,0)<>coalesce(lg.net,0) order by 1 limit 50) q;
 select coalesce(sum(x.hours),0) into v_exp from jsonb_to_recordset(v_lines) as x(ref text,hours numeric);
 select coalesce(sum(case when l.kind='reserve' then l.hours when l.kind='release' then -l.hours else 0 end),0) into v_act from public.leave_ledger l where l.emp_id=p_emp and l.line_ref is not null;
 v_r:=jsonb_build_object('ok',jsonb_array_length(res_bad)=0,'expected_hours',v_exp,'ledger_hours',v_act,'mismatched_lines',res_bad);
 -- (3) 已用：consume 淨額不得超過該列預留淨額與排班列時數
 select coalesce(jsonb_agg(z.ref),'[]'::jsonb) into used_bad from (
   select g.ref from (select l.line_ref as ref,
        sum(case when l.kind='consume' then l.hours when l.kind='unconsume' then -l.hours else 0 end) as u,
        sum(case when l.kind='reserve' then l.hours when l.kind='release' then -l.hours else 0 end) as rr
      from public.leave_ledger l where l.emp_id=p_emp and l.line_ref is not null group by l.line_ref) g
   left join jsonb_to_recordset(v_lines) as ln(ref text,hours numeric) on ln.ref=g.ref
   where g.u>g.rr or g.u>coalesce(ln.hours,0) order by 1 limit 50) z;
 select coalesce(sum(case when l.kind='consume' then l.hours when l.kind='unconsume' then -l.hours else 0 end),0) into v_ut from public.leave_ledger l where l.emp_id=p_emp;
 v_u:=jsonb_build_object('ok',jsonb_array_length(used_bad)=0,'used_hours',v_ut,'violations',used_bad);
 -- (4) 缺額：帳本 pending（無來源預留）對「依目前來源重新規劃」的缺額
 srcs:=(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'kind',s.kind,'source_year',s.source_year,
          'available',public.fn_leave_src_total(s.id)-coalesce((select sum(l.hours) from public.leave_ledger l where l.source_id=s.id and l.kind in ('cash_out','carry_forward','expire')),0),
          'usable_from',x.w->>'from','usable_until',x.w->>'until')),'[]'::jsonb)
          from public.leave_sources s cross join lateral (select public.fn_leave_src_window(s.id) as w) x where s.emp_id=p_emp);
 plines:=(select coalesce(jsonb_agg(jsonb_build_object('ref',ln.ref,'date',ln."date",'hours',ln.hours,'state',case when coalesce(cn.u,0)>0 then 'used' else 'reserved' end)),'[]'::jsonb)
            from jsonb_to_recordset(v_lines) as ln(ref text,"date" text,hours numeric)
            left join (select l.line_ref as ref, sum(case when l.kind='consume' then l.hours when l.kind='unconsume' then -l.hours else 0 end) as u from public.leave_ledger l where l.emp_id=p_emp and l.line_ref is not null group by l.line_ref) cn on cn.ref=ln.ref);
 begin plan:=public.fn_leave_alloc_plan(srcs,plines); exception when others then plan:=jsonb_build_object('error',sqlerrm); end;
 sh_exp:=coalesce((select jsonb_object_agg(z->>'line',z->'hours') from jsonb_array_elements(coalesce(plan->'shortfalls','[]'::jsonb)) z),'{}'::jsonb);
 sh_act:=coalesce((select jsonb_object_agg(q.ref,q.net) from (select l.line_ref as ref, sum(case when l.kind='reserve' then l.hours else -l.hours end) as net from public.leave_ledger l
            where l.emp_id=p_emp and l.source_id is null group by l.line_ref having sum(case when l.kind='reserve' then l.hours else -l.hours end)<>0) q),'{}'::jsonb);
 v_s:=jsonb_build_object('ok',(plan->>'error') is null and sh_exp=sh_act,'expected',sh_exp,'ledger_pending',sh_act)||case when (plan->>'error') is not null then jsonb_build_object('error',plan->>'error') else '{}'::jsonb end;
 return jsonb_build_object('emp',p_emp,'dimensions',jsonb_build_object('totals',v_t,'reserved',v_r,'used',v_u,'shortfall',v_s),
   'ok',((v_t->>'ok')='true') and ((v_r->>'ok')='true') and ((v_u->>'ok')='true') and ((v_s->>'ok')='true'));
end $$;


--
-- Name: fn_leave_ledger_gate(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_gate(p_emp text, p_lines jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare m text; a jsonb; reasons text[]:='{}'; d text; b text;
begin
 select mode into m from public.leave_ledger_mode;
 a:=public.fn_leave_ledger_audit(p_emp,p_lines);
 if m<>'on' then reasons:=array_append(reasons,'MODE_NOT_ON'); end if;
 for d in select key from jsonb_each(a->'dimensions') where (value->>'ok') is distinct from 'true' loop reasons:=array_append(reasons,'AUDIT_'||upper(d)); end loop;
 for b in select x->>'id' from jsonb_array_elements(public.fn_leave_source_balance(p_emp)->'sources') x where (x->>'blocks_settlement')::boolean loop reasons:=array_append(reasons,'SOURCE_BLOCKS:'||b); end loop;
 return jsonb_build_object('mode',m,'settle_allowed',cardinality(reasons)=0,'reasons',to_jsonb(reasons),'audit',a);
end $$;


--
-- Name: fn_leave_ledger_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_guard() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare s public.leave_sources%rowtype; r public.leave_ledger%rowtype; t public.leave_sources%rowtype;
        v_closed boolean:=false; v_avail numeric; v_used numeric; v_open numeric; w jsonb;
begin
 perform public.fn_leave_lock_emp(new.emp_id);
 if new.kind in ('reserve','adjust_up') and new.via<>'migration' and public.fn_leave_emp_eligible(new.emp_id)->>'state' is distinct from 'eligible' then
   raise exception 'LEAVE.NOT_APPLICABLE: 員工目前不適用特休，不得新增預留或增加額度（歷史轉錄須經 migration 路徑）';
 end if;
 if new.source_id is not null then
   select * into s from public.leave_sources where id=new.source_id;
   if not found then raise exception 'LEAVE.SOURCE_NOT_FOUND'; end if;
   if s.emp_id<>new.emp_id then raise exception 'LEAVE.LEDGER_EMP_MISMATCH: 分錄員工與來源員工不符'; end if;
   select public.fn_leave_source_closed(s.id) into v_closed;
   v_avail := public.fn_leave_src_available(s.id);
 end if;
 if new.kind='reserve' then
   if new.source_id is not null then
     if v_closed then raise exception 'LEAVE.SOURCE_CLOSED: 此來源已收尾，不得再預留'; end if;
     w := public.fn_leave_src_window(s.id);
     if not coalesce((w->>'confirmed')::boolean,false) then raise exception 'LEAVE.WINDOW_UNCONFIRMED: 此來源的可用期間尚未確認，不計為可用，不得預留'; end if;
     if new.line_date<(w->>'from')::date or new.line_date>(w->>'until')::date then raise exception 'LEAVE.OUTSIDE_WINDOW: 日期不在此來源的可用期間（% ～ %）',w->>'from',w->>'until'; end if;
     if new.hours>v_avail then raise exception 'LEAVE.INSUFFICIENT: 來源可用額度 % 小時，不足 % 小時',v_avail,new.hours; end if;
   end if;
 elsif new.kind in ('release','consume') then
   select * into r from public.leave_ledger where id=new.reverses;
   if not found or r.kind<>'reserve' or r.emp_id<>new.emp_id or r.source_id is distinct from new.source_id or r.line_ref is distinct from new.line_ref then
     raise exception 'LEAVE.BAD_REVERSE: % 必須指向同員工、同來源、同排班列的預留分錄',new.kind;
   end if;
   if new.source_id is not null and v_closed then raise exception 'LEAVE.SOURCE_CLOSED: 此來源已收尾，不得再異動'; end if;
   select coalesce(sum(x.hours),0) into v_used from public.leave_ledger x where x.reverses=r.id and x.kind in ('release','consume');
   v_used := v_used - coalesce((select sum(u.hours) from public.leave_ledger u where u.kind='unconsume' and u.reverses in (select c.id from public.leave_ledger c where c.kind='consume' and c.reverses=r.id)),0);
   if v_used+new.hours>r.hours then raise exception 'LEAVE.REVERSE_EXCEEDS: 沖銷／確認合計 % 超過原預留 %',v_used+new.hours,r.hours; end if;
 elsif new.kind='unconsume' then
   select * into r from public.leave_ledger where id=new.reverses;
   if not found or r.kind<>'consume' or r.emp_id<>new.emp_id or r.source_id is distinct from new.source_id or r.line_ref is distinct from new.line_ref then
     raise exception 'LEAVE.BAD_REVERSE: unconsume 必須指向同員工、同來源、同排班列的 consume 分錄';
   end if;
   if v_closed then raise exception 'LEAVE.SOURCE_CLOSED: 此來源已收尾，須走受控更正'; end if;
   select coalesce(sum(x.hours),0) into v_used from public.leave_ledger x where x.reverses=r.id and x.kind='unconsume';
   if v_used+new.hours>r.hours then raise exception 'LEAVE.REVERSE_EXCEEDS: 撤銷合計 % 超過原確認 %',v_used+new.hours,r.hours; end if;
 elsif new.kind in ('adjust_up','adjust_down') then
   if v_closed then raise exception 'LEAVE.SOURCE_CLOSED: 此來源已收尾，不得再調整'; end if;
   if new.kind='adjust_down' and new.hours>v_avail then raise exception 'LEAVE.ADJUST_BELOW_ALLOCATED: 調減 % 超過可用額度 %（不得扣到已預留或已用的小時）',new.hours,v_avail; end if;
 else
   select coalesce(sum(case when l.kind='reserve' then l.hours when l.kind='release' then -l.hours when l.kind='consume' then -l.hours when l.kind='unconsume' then l.hours else 0 end),0) into v_open
     from public.leave_ledger l where l.source_id=s.id;
   if v_open>0 then raise exception 'LEAVE.UNRECONCILED_LINES: 來源仍有 % 小時預留未確認或未取消，不得收尾',v_open; end if;
   if new.hours>v_avail then raise exception 'LEAVE.INSUFFICIENT: 來源可收尾額度 % 小時，不足 % 小時',v_avail,new.hours; end if;
   if new.kind='carry_forward' then
     if s.kind<>'earned' then raise exception 'LEAVE.NO_RECARRY: 只有本年新增（earned）可以結轉；遞延與舊結轉不得再遞延'; end if;
     if new.hours<>v_avail then raise exception 'LEAVE.CARRY_NOT_FULL: 結轉必須是來源的全部剩餘 %（收到 %）',v_avail,new.hours; end if;
     select * into t from public.leave_sources where id=new.target_source_id;
     if not found or t.kind<>'carried' or t.emp_id<>new.emp_id or t.source_year<>s.source_year or t.granted_hours<>new.hours then
       raise exception 'LEAVE.BAD_TARGET: 結轉目標來源與本分錄不符';
     end if;
   end if;
 end if;
 if new.batch_op is null or new.op_id<>new.batch_op or not exists(select 1 from public.leave_ledger_batches b where b.op_id=new.batch_op and b.emp_id=new.emp_id) then
   raise exception 'LEAVE.BATCH_REQUIRED: 分錄必須屬於已登記的批次（經 fn_leave_ledger_post_batch）';
 end if;
 return new;
end $$;


--
-- Name: fn_leave_ledger_hook(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_hook(p_emp text, p_kind text DEFAULT 'shift'::text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare v_mode text; v_res jsonb; v_aud jsonb; v_status text; v_state text; v_msg text; v_ok boolean; v_dims jsonb; v_m jsonb; v_elig jsonb;
begin
 perform public.fn_leave_lock_emp(p_emp);
 perform pg_advisory_xact_lock_shared(hashtextextended('leave:ledger-mode',0));
  select mode into v_mode from public.leave_ledger_mode;
 if v_mode='off' then
   insert into public.leave_ledger_shadow_log(id,emp_id,mode,trigger_kind,status,detail) values('lsl-'||replace(gen_random_uuid()::text,'-',''),p_emp,v_mode,p_kind,'skipped_off',jsonb_build_object('note','mode off：未同步，帳本可能落後'));
   return;
 end if;
 if v_mode='on' then
   -- X3: this hook is only reached for leave ('特休') shift changes of employees inside the scope (the shift triggers filter on leave_type).
   v_m:=public.fn_leave_ledger_managed(p_emp);
   if (v_m->>'managed') is distinct from 'true' then
     if v_m->>'reason'='NO_INIT_RUN' then
       -- never completed initialisation: keep the schedule, do not sync, record that it needs reconciliation (financial entrances refuse this employee)
       insert into public.leave_ledger_shadow_log(id,emp_id,mode,trigger_kind,status,detail) values('lsl-'||replace(gen_random_uuid()::text,'-',''),p_emp,v_mode,p_kind,'skipped_unmanaged',jsonb_build_object('reason','NO_INIT_RUN','note','never completed B3 initialisation: schedule kept, ledger not synced, awaiting reconciliation'));
       return;
     end if;
     -- was managed and lost it (INIT_RUN_UNRESOLVED / INIT_SOURCE_MISSING) or any other state: a leave-ledger change must not silently fall behind
     raise exception using message='LEAVE.LEDGER_NOT_MANAGED',detail=v_m->>'reason';
   end if;
   -- Valid initialisation does not imply current leave eligibility. Preserve the existing scheduling policy; no new entitlement or ledger reservation is created here.
   v_elig:=public.fn_leave_emp_eligible(p_emp);
   if v_elig->>'state' is distinct from 'eligible' then
     insert into public.leave_ledger_shadow_log(id,emp_id,mode,trigger_kind,status,detail)
     values('lsl-'||replace(gen_random_uuid()::text,'-',''),p_emp,v_mode,p_kind,'skipped_ineligible',jsonb_build_object('managed',true,'eligibility',v_elig,'note','schedule retained; no new ledger reservation; eligibility requires review'));
     return;
   end if;
   -- managed: sync in the SAME transaction as the shift write; no sub-transaction, no swallowed error
   v_res:=public.fn_leave_ledger_sync(p_emp);
   v_aud:=public.fn_leave_ledger_audit(p_emp);v_dims:=v_aud->'dimensions';v_status:=v_res->>'status';
   if v_status is null or v_status not in ('synced','noop') then raise exception using message='LEAVE.LEDGER_SYNC_FAILED',detail=coalesce(v_status,'null');end if;
   -- same dimensions the shadow branch already treats as the shift-write audit (reserved/used/shortfall); totals_ok is only logged, as in shadow
   if (v_aud->>'ok') is distinct from 'true' or (((v_dims->'totals'->>'ok')='true') and ((v_dims->'reserved'->>'ok')='true') and ((v_dims->'used'->>'ok')='true') and ((v_dims->'shortfall'->>'ok')='true')) is not true then raise exception using message='LEAVE.LEDGER_AUDIT_DIFF',detail=v_dims::text;end if;
   insert into public.leave_ledger_shadow_log(id,emp_id,mode,trigger_kind,status,wrote_rows,batch_ops,audit) values('lsl-'||replace(gen_random_uuid()::text,'-',''),p_emp,v_mode,p_kind,v_status,coalesce((v_res->>'wrote')::int,0),coalesce((select array_agg(x) from jsonb_array_elements_text(coalesce(v_res->'batch_ops','[]'::jsonb)) x),'{}'),jsonb_build_object('totals_ok',v_dims->'totals'->>'ok','reserved_ok','true','used_ok','true','shortfall_ok','true'));
   return;
 end if;
 if v_mode<>'shadow' then raise exception 'LEAVE.LEDGER_ON_NOT_AVAILABLE: unknown mode'; end if;
 begin
   v_res:=public.fn_leave_ledger_sync(p_emp);
   v_aud:=public.fn_leave_ledger_audit(p_emp);
   v_dims:=v_aud->'dimensions';
   v_ok:=(v_dims->'reserved'->>'ok')='true' and (v_dims->'used'->>'ok')='true' and (v_dims->'shortfall'->>'ok')='true';
   v_status:=v_res->>'status';
   if v_status in ('synced','noop') and not v_ok then v_status:='audit_diff'; end if;
   insert into public.leave_ledger_shadow_log(id,emp_id,mode,trigger_kind,status,wrote_rows,batch_ops,audit,detail)
   values('lsl-'||replace(gen_random_uuid()::text,'-',''),p_emp,v_mode,p_kind,v_status,coalesce((v_res->>'wrote')::int,0),
          coalesce((select array_agg(x) from jsonb_array_elements_text(coalesce(v_res->'batch_ops','[]'::jsonb)) x),'{}'),
          jsonb_build_object('totals_ok',v_dims->'totals'->>'ok','reserved_ok',v_dims->'reserved'->>'ok','used_ok',v_dims->'used'->>'ok','shortfall_ok',v_dims->'shortfall'->>'ok',
                             'dimensions',case when v_ok and (v_dims->'totals'->>'ok')='true' then null else v_dims end),
          case when v_res ? 'detail' then v_res->'detail' else null end);
 exception when others then
   get stacked diagnostics v_state=returned_sqlstate, v_msg=message_text;
   if v_state in ('40P01','40001','55P03','57014') then raise; end if;
   insert into public.leave_ledger_shadow_log(id,emp_id,mode,trigger_kind,status,error_code,error_msg,detail)
   values('lsl-'||replace(gen_random_uuid()::text,'-',''),p_emp,v_mode,p_kind,'error',v_state,left(v_msg,1000),
          jsonb_build_object('note','同步子交易已回滾，排班寫入不受影響；帳本可能與排班不一致，見稽核'));
 end;
end $$;


--
-- Name: fn_leave_ledger_managed(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_managed(p_emp text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare done public.leave_backfill_runs%rowtype;missing int;
begin
 if p_emp is null or not exists(select 1 from public.employees where id=p_emp) then return jsonb_build_object('managed',false,'reason','NO_EMPLOYEE');end if;
 if not exists(select 1 from public.leave_ledger_scope where emp_id=p_emp) then return jsonb_build_object('managed',false,'reason','NOT_IN_SCOPE');end if;
 select * into done from public.leave_backfill_runs where emp_id=p_emp and status='completed' order by created_at asc,run_id collate "C" asc limit 1;
 if not found then return jsonb_build_object('managed',false,'reason','NO_INIT_RUN');end if;
 if exists(select 1 from public.leave_backfill_runs r where r.emp_id=p_emp and r.status not in('completed','noop') and r.created_at>=done.created_at) then return jsonb_build_object('managed',false,'reason','INIT_RUN_UNRESOLVED');end if;
 select count(*) into missing from unnest(coalesce(done.source_ids,'{}'::text[])) x where not exists(select 1 from public.leave_sources s where s.id=x and s.emp_id=p_emp);
 if missing>0 then return jsonb_build_object('managed',false,'reason','INIT_SOURCE_MISSING');end if;
 return jsonb_build_object('managed',true,'reason','INITIALIZED','run_id',done.run_id);
end $$;


--
-- Name: fn_leave_ledger_mode_get(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_mode_get() RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$ select mode from public.leave_ledger_mode $$;


--
-- Name: fn_leave_ledger_mode_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_mode_guard() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
 if tg_op='UPDATE' and coalesce(current_setting('yugym.ledger_ctx',true),'')='1' and current_user not in ('anon','authenticated','service_role','authenticator') then return new; end if;
 raise exception 'LEAVE.STATIC_TABLE: leave_ledger_mode 只能由 fn_leave_ledger_mode_set 修改，且不可刪除';
end $$;


--
-- Name: fn_leave_ledger_mode_set(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_mode_set(p_op text, p_mode text, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare cur text; lg public.leave_ledger_mode_log%rowtype;
begin
 if p_op is null or length(p_op) not between 8 and 200 or p_mode is null or p_mode not in ('off','shadow','on') or p_reason is null or length(btrim(p_reason))=0 or length(p_reason)>2000 then raise exception 'LEAVE.BAD_ARGS'; end if;
 perform public.fn_leave_lock_op(p_op);
 select * into lg from public.leave_ledger_mode_log where op_id=p_op;
 if found then
   if lg.to_mode=p_mode and lg.reason=p_reason then return jsonb_build_object('replayed',true,'from',lg.from_mode,'to',lg.to_mode); end if;
   raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同的模式變更';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('leave:ledger-mode',0));
 select mode into cur from public.leave_ledger_mode;
 insert into public.leave_ledger_mode_log(id,op_id,from_mode,to_mode,reason,actor_id) values('llm-'||replace(gen_random_uuid()::text,'-',''),p_op,cur,p_mode,p_reason,public.current_employee_id());
 perform set_config('yugym.ledger_ctx','1',true);
 update public.leave_ledger_mode set mode=p_mode,reason=p_reason,changed_by=public.current_employee_id(),changed_at=now();
 perform set_config('yugym.ledger_ctx','',true);
 return jsonb_build_object('replayed',false,'from',cur,'to',p_mode);
end $$;


--
-- Name: fn_leave_ledger_post(text, text, text, text, numeric, text, date, text, text, numeric, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_post(p_op text, p_emp text, p_kind text, p_source text, p_hours numeric, p_line_ref text DEFAULT NULL::text, p_line_date date DEFAULT NULL::date, p_reverses text DEFAULT NULL::text, p_reason text DEFAULT NULL::text, p_basis_hourly numeric DEFAULT NULL::numeric, p_origin_ref text DEFAULT NULL::text, p_pending_reason text DEFAULT NULL::text, p_via text DEFAULT 'test'::text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare v_r jsonb;
begin
 if p_hours is not null and public.fn_leave_finite(p_hours) and p_hours<>round(p_hours,2) then raise exception 'LEAVE.BAD_PRECISION: 小時最多 2 位小數（收到 %）；不進位',p_hours; end if;
 if p_op is null or p_emp is null or p_kind is null or not public.fn_leave_hours_ok(p_hours) or p_hours<=0 then raise exception 'LEAVE.BAD_ARGS'; end if;
 v_r:=public.fn_leave_ledger_post_batch(p_op,p_emp,p_via,p_reason,jsonb_build_array(jsonb_build_object('kind',p_kind,'source',p_source,'hours',p_hours,'line_ref',p_line_ref,
      'line_date',p_line_date,'reverses',p_reverses,'basis_hourly',p_basis_hourly,'origin_ref',p_origin_ref,'pending_reason',p_pending_reason)));
 return jsonb_build_object('replayed',(v_r->>'replayed')::boolean,'id',v_r->'ids'->>0,'target_source_id',v_r->'targets'->>0);
end $$;


--
-- Name: fn_leave_ledger_post_batch(text, text, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_post_batch(p_op text, p_emp text, p_via text, p_reason text, p_rows jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $_$
declare e jsonb; k text; v_n int; v_hash text; hdr public.leave_ledger_batches%rowtype; old public.leave_ledger%rowtype;
        v_ids text[]:='{}'; v_tids text[]:='{}'; i int:=0; v_kind text; v_src text; v_hours numeric; v_rev text; v_tid text; v_id text; s public.leave_sources%rowtype;
        v_actor text:=public.current_employee_id(); v_basis numeric; v_oref text; v_idx int; v_canon jsonb; v_rowreason text;
begin
 if p_op is null or length(p_op) not between 8 and 200 or p_emp is null or p_via is null or p_via not in ('shift_trigger','owner','settlement','migration','test')
    or (p_reason is not null and length(p_reason)>2000) or jsonb_typeof(p_rows) is distinct from 'array' then raise exception 'LEAVE.BAD_ARGS'; end if;
 v_n:=jsonb_array_length(p_rows);
 if v_n not between 1 and 200 then raise exception 'LEAVE.BAD_ARGS: 批次列數需為 1～200'; end if;
 for e in select value from jsonb_array_elements(p_rows) loop
   if jsonb_typeof(e)<>'object' then raise exception 'LEAVE.BAD_ARGS'; end if;
   for k in select jsonb_object_keys(e) loop
     if k not in ('kind','source','hours','line_ref','line_date','reverses','reverses_seq','basis_hourly','origin_ref','pending_reason','ref','reason') then raise exception 'LEAVE.BAD_ARGS: 不認得的欄位 %',k; end if;
   end loop;
   if (e->>'kind') is null or (e->>'kind') not in ('reserve','release','consume','unconsume','cash_out','carry_forward','expire','adjust_up','adjust_down') then raise exception 'LEAVE.BAD_ARGS: 分錄種類不合法'; end if;
   if (e->>'hours') is null or (e->>'hours') !~ '^[0-9]+(\.[0-9]+)?$' then raise exception 'LEAVE.BAD_ARGS: hours 必須是正數'; end if;
   v_hours:=(e->>'hours')::numeric;
   if v_hours<>round(v_hours,2) then raise exception 'LEAVE.BAD_PRECISION: 小時最多 2 位小數（收到 %）；不進位',v_hours; end if;
   if v_hours<=0 then raise exception 'LEAVE.BAD_ARGS: hours 必須大於 0'; end if;
   if (e->>'basis_hourly') is not null and (e->>'basis_hourly') !~ '^[0-9]+(\.[0-9]+)?$' then raise exception 'LEAVE.BAD_ARGS: basis_hourly 不合法'; end if;
   if (e->>'line_date') is not null and (e->>'line_date') !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'LEAVE.BAD_ARGS: line_date 不合法'; end if;
   if (e->>'reverses') is not null and (e->>'reverses_seq') is not null then raise exception 'LEAVE.BAD_ARGS: reverses 與 reverses_seq 不可並用'; end if;
   if (e->>'reverses_seq') is not null and (e->>'reverses_seq') !~ '^[0-9]+$' then raise exception 'LEAVE.BAD_ARGS: reverses_seq 不合法'; end if;
 end loop;
 select jsonb_build_object('emp',p_emp,'via',p_via,'reason',p_reason,'rows',jsonb_agg(jsonb_build_object('k',x.e->>'kind','s',x.e->>'source','h',trim_scale((x.e->>'hours')::numeric),
   'l',x.e->>'line_ref','d',x.e->>'line_date','rv',x.e->>'reverses','rs',x.e->>'reverses_seq','b',trim_scale((x.e->>'basis_hourly')::numeric),'o',x.e->>'origin_ref',
   'p',x.e->>'pending_reason','f',x.e->>'ref','r',x.e->>'reason') order by x.ord)) into v_canon
   from jsonb_array_elements(p_rows) with ordinality as x(e,ord);
 v_hash:=md5(v_canon::text);
 perform public.fn_leave_lock_op(p_op); perform public.fn_leave_lock_emp(p_emp);
 select * into hdr from public.leave_ledger_batches where op_id=p_op;
 if found then
   if hdr.params_hash=v_hash and hdr.emp_id=p_emp then
     return jsonb_build_object('replayed',true,
       'ids',(select jsonb_agg(l.id order by l.batch_seq) from public.leave_ledger l where l.batch_op=p_op),
       'targets',(select jsonb_agg(l.target_source_id order by l.batch_seq) from public.leave_ledger l where l.batch_op=p_op));
   end if;
   raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同的批次內容（整批比對）';
 end if;
 select * into old from public.leave_ledger where op_id=p_op and batch_op is null limit 1;   -- A 包時期（無批次標頭）的單列分錄：相容 replay
 if found then
   e:=p_rows->0;
   if v_n=1 and old.emp_id=p_emp and old.via=p_via and old.kind=(e->>'kind') and old.source_id is not distinct from (e->>'source') and old.hours=(e->>'hours')::numeric
      and old.line_ref is not distinct from (e->>'line_ref') and old.line_date is not distinct from (e->>'line_date')::date and old.reverses is not distinct from (e->>'reverses')
      and old.pending_reason is not distinct from (e->>'pending_reason') and old.reason is not distinct from coalesce(e->>'reason',p_reason) and old.ref is not distinct from (e->>'ref') then
     return jsonb_build_object('replayed',true,'ids',jsonb_build_array(old.id),'targets',jsonb_build_array(old.target_source_id));
   end if;
   raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同的分錄參數（A 時期單列分錄）';
 end if;
 insert into public.leave_ledger_batches(op_id,emp_id,via,params_hash,row_count,actor_id) values(p_op,p_emp,p_via,v_hash,v_n,v_actor);
 for e in select value from jsonb_array_elements(p_rows) loop
   v_kind:=e->>'kind'; v_src:=e->>'source'; v_hours:=(e->>'hours')::numeric; v_rev:=e->>'reverses'; v_tid:=null; v_rowreason:=coalesce(e->>'reason',p_reason);
   if (e->>'reverses_seq') is not null then
     v_idx:=(e->>'reverses_seq')::int;
     if v_idx>=i then raise exception 'LEAVE.BAD_ARGS: reverses_seq 必須指向同批較早的列'; end if;
     v_rev:=v_ids[v_idx+1];
   end if;
   if v_kind='carry_forward' then
     if v_src is null then raise exception 'LEAVE.BAD_ARGS'; end if;
     select * into s from public.leave_sources where id=v_src;
     if not found then raise exception 'LEAVE.SOURCE_NOT_FOUND'; end if;
     if s.emp_id<>p_emp then raise exception 'LEAVE.LEDGER_EMP_MISMATCH: 分錄員工與來源員工不符'; end if;
     if s.kind<>'earned' then raise exception 'LEAVE.NO_RECARRY: 只有本年新增（earned）可以結轉；遞延與舊結轉不得再遞延'; end if;
     v_basis:=(e->>'basis_hourly')::numeric; v_oref:=e->>'origin_ref';
     if v_basis is null or v_oref is null or length(btrim(v_oref))=0 then raise exception 'LEAVE.BASIS_REQUIRED: 結轉必須帶折薪基準與結算來源'; end if;
     v_tid:='lvs-'||replace(gen_random_uuid()::text,'-','');
     perform set_config('yugym.ledger_ctx','1',true);
     insert into public.leave_sources(id,emp_id,kind,source_year,granted_hours,usable_from,usable_until,origin,origin_ref,basis_hourly,basis_status,basis_ref,op_id,actor_id)
     values(v_tid,p_emp,'carried',s.source_year,v_hours,make_date(s.source_year+1,1,1),make_date(s.source_year+1,12,31),'settlement',v_oref,v_basis,'verified',
            jsonb_build_object('origin_ref',v_oref,'from_source',s.id),p_op||'|src'||i,v_actor);
     perform set_config('yugym.ledger_ctx','',true);
   end if;
   v_id:='lvl-'||replace(gen_random_uuid()::text,'-','');
   insert into public.leave_ledger(id,emp_id,source_id,kind,hours,line_ref,line_date,line_snapshot,reverses,target_source_id,pending_reason,via,reason,actor_id,op_id,ref,batch_op,batch_seq)
   values(v_id,p_emp,v_src,v_kind,v_hours,e->>'line_ref',(e->>'line_date')::date,
          case when e->>'line_ref' is not null then jsonb_build_object('emp',p_emp,'date',e->>'line_date','hours',v_hours) end,
          v_rev,v_tid,e->>'pending_reason',p_via,v_rowreason,v_actor,p_op,e->>'ref',p_op,i);
   v_ids:=array_append(v_ids,v_id); v_tids:=array_append(v_tids,v_tid); i:=i+1;
 end loop;
 return jsonb_build_object('replayed',false,'ids',to_jsonb(v_ids),'targets',to_jsonb(v_tids));
end $_$;


--
-- Name: fn_leave_ledger_resync(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_resync(p_emp text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare v_mode text; v_row jsonb;
begin
 if not exists(select 1 from public.leave_ledger_scope where emp_id=p_emp) then raise exception 'LEAVE.NOT_IN_SCOPE: 員工不在 B2 範圍內'; end if;
 select mode into v_mode from public.leave_ledger_mode;
 if v_mode='off' then raise exception 'LEAVE.LEDGER_OFF: mode 為 off，不重算；先設回 shadow（附理由）'; end if;
 perform public.fn_leave_ledger_hook(p_emp,'resync');
 select to_jsonb(l) into v_row from public.leave_ledger_shadow_log l where l.emp_id=p_emp and l.txid=txid_current() and l.trigger_kind='resync' order by l.created_at desc,l.id desc limit 1;
 return v_row;
end $$;


--
-- Name: fn_leave_ledger_scope_add(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_scope_add(p_op text, p_emp text, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare cur public.leave_ledger_scope%rowtype;
begin
 if p_op is null or length(p_op) not between 8 and 200 or p_emp is null or p_reason is null or length(btrim(p_reason))=0 or length(p_reason)>2000 then raise exception 'LEAVE.BAD_ARGS'; end if;
 perform public.fn_leave_lock_op(p_op);
 select * into cur from public.leave_ledger_scope where op_id=p_op;
 if found then
   if cur.emp_id=p_emp and cur.reason=p_reason then return jsonb_build_object('replayed',true); end if;
   raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同的範圍登記';
 end if;
 if not exists(select 1 from public.employees where id=p_emp) then raise exception 'LEAVE.NOT_FOUND: 找不到員工'; end if;
 perform public.fn_leave_lock_emp(p_emp);
 if exists(select 1 from public.leave_ledger_scope where emp_id=p_emp) then raise exception 'LEAVE.SCOPE_EXISTS: 員工已在範圍內'; end if;
 insert into public.leave_ledger_scope(emp_id,op_id,reason,actor_id) values(p_emp,p_op,p_reason,public.current_employee_id());
 return jsonb_build_object('replayed',false);
end $$;


--
-- Name: fn_leave_ledger_sync(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_sync(p_emp text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$ select public.fn_leave_ledger_sync_via(p_emp,'shift_trigger') $$;


--
-- Name: fn_leave_ledger_sync_via(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_ledger_sync_via(p_emp text, p_via text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare pre jsonb; v_conf text[]; lns jsonb; srcs jsonb; plan jsonb; v_rel jsonb:='[]'::jsonb; v_res jsonb:='[]'::jsonb; v_all jsonb; v_total int; i int:=0;
        d record; rr record; need numeric; take numeric; v_op text; chunk jsonb; ops text[]:='{}';
begin
 if p_via not in ('shift_trigger','migration') then raise exception 'LEAVE.BAD_ARGS: via'; end if;
 perform public.fn_leave_lock_emp(p_emp);
 pre:=public.fn_leave_precision_precheck(p_emp);
 if (pre->>'ok')<>'true' then return jsonb_build_object('status','blocked_precision','detail',pre); end if;
 select coalesce(array_agg(z.ref),'{}') into v_conf from (
   select l.line_ref as ref from public.leave_ledger l where l.emp_id=p_emp and l.line_ref is not null
    group by l.line_ref having sum(case when l.kind='consume' then l.hours when l.kind='unconsume' then -l.hours else 0 end)>0) z;
 select coalesce(jsonb_agg(jsonb_build_object('ref',s.id,'date',s.date,'hours',s.leave_hours,'state','reserved') order by s.id),'[]'::jsonb) into lns
   from public.shifts s where s.emp_id=p_emp and s.leave_type='特休' and coalesce(s.leave_hours,0)>0 and not (s.id = any(v_conf));
 select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'kind',s.kind,'source_year',s.source_year,
          'available',public.fn_leave_src_available(s.id)+coalesce(h.held,0),'usable_from',x.w->>'from','usable_until',x.w->>'until')),'[]'::jsonb) into srcs
   from public.leave_sources s cross join lateral (select public.fn_leave_src_window(s.id) as w) x
   left join lateral (select sum(case when l.kind='reserve' then l.hours when l.kind='release' then -l.hours else 0 end) as held
                        from public.leave_ledger l where l.source_id=s.id and l.line_ref is not null and not (l.line_ref = any(v_conf))) h on true
  where s.emp_id=p_emp;
 plan:=public.fn_leave_alloc_plan(srcs,lns);
 for d in
   with des as (
     select a.line, a.source, sh.date as dt, sum(a.hours) as hrs
       from jsonb_to_recordset(plan->'allocations') as a(line text,source text,hours numeric) join public.shifts sh on sh.id=a.line group by a.line,a.source,sh.date
     union all
     select f.line, null::text, sh.date, sum(f.hours)
       from jsonb_to_recordset(plan->'shortfalls') as f(line text,hours numeric) join public.shifts sh on sh.id=f.line group by f.line,sh.date),
   cur as (
     select l.line_ref as line, l.source_id as source, l.line_date as dt,
            sum(case when l.kind='reserve' then l.hours when l.kind='release' then -l.hours else 0 end) as hrs
       from public.leave_ledger l where l.emp_id=p_emp and l.line_ref is not null and not (l.line_ref = any(v_conf)) group by l.line_ref,l.source_id,l.line_date)
   select coalesce(des.line,cur.line) as line, coalesce(des.source,cur.source) as source, coalesce(des.dt,cur.dt) as dt,
          coalesce(des.hrs,0)-coalesce(cur.hrs,0) as delta, (coalesce(des.line,cur.line) is not null and coalesce(des.source,cur.source) is null) as pending
     from des full join cur on des.line=cur.line and des.source is not distinct from cur.source and des.dt=cur.dt
    where coalesce(des.hrs,0)<>coalesce(cur.hrs,0)
    order by 1,2 nulls first,3
 loop
   if d.delta<0 then
     need:=-d.delta;
     for rr in select l.id, l.hours-(coalesce((select sum(x.hours) from public.leave_ledger x where x.reverses=l.id and x.kind in ('release','consume')),0)
                                   -coalesce((select sum(u.hours) from public.leave_ledger u where u.kind='unconsume' and u.reverses in (select c.id from public.leave_ledger c where c.kind='consume' and c.reverses=l.id)),0)) as rem
                 from public.leave_ledger l where l.emp_id=p_emp and l.kind='reserve' and l.line_ref=d.line and l.source_id is not distinct from d.source and l.line_date=d.dt
                order by l.created_at,l.id
     loop
       exit when need<=0;
       if rr.rem>0 then
         take:=least(need,rr.rem);
         v_rel:=v_rel||jsonb_build_array(jsonb_build_object('kind','release','source',d.source,'hours',take,'line_ref',d.line,'line_date',d.dt,'reverses',rr.id)
                          ||case when d.pending then jsonb_build_object('pending_reason','unfunded') else '{}'::jsonb end);
         need:=need-take;
       end if;
     end loop;
     if need>0 then raise exception 'LEAVE.SYNC_INCONSISTENT: 無法為 % 找到足夠可沖銷的預留（缺 %）',d.line,need; end if;
   else
     v_res:=v_res||jsonb_build_array(jsonb_build_object('kind','reserve','source',d.source,'hours',d.delta,'line_ref',d.line,'line_date',d.dt)
                    ||case when d.pending then jsonb_build_object('pending_reason','unfunded') else '{}'::jsonb end);
   end if;
 end loop;
 v_all:=v_rel||v_res; v_total:=jsonb_array_length(v_all);
 while i<v_total loop
   select jsonb_agg(t.e order by t.o) into chunk from jsonb_array_elements(v_all) with ordinality as t(e,o) where t.o>i and t.o<=i+200;
   v_op:='lgs-'||replace(gen_random_uuid()::text,'-','');
   perform public.fn_leave_ledger_post_batch(v_op,p_emp,p_via,case when p_via='migration' then 'B3 backfill 同步（只預留，不認定已休）' else '特休排班同步（B2）' end,chunk);
   ops:=ops||v_op; i:=i+200;
 end loop;
 return jsonb_build_object('status',case when v_total=0 then 'noop' else 'synced' end,'wrote',v_total,'batch_ops',to_jsonb(ops));
end $$;


--
-- Name: fn_leave_line_alloc(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_alloc(p_line text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select coalesce(jsonb_agg(jsonb_build_object('source',z.source_id,'kind',z.skind,'window_confirmed',z.wc,'hours',trim_scale(z.net)) order by coalesce(z.source_id,'~pending') collate "C"),'[]'::jsonb)
   from (select l.source_id,s.kind as skind,case when s.id is null then null else (public.fn_leave_src_window(s.id)->>'confirmed')::boolean end as wc,
                sum(case when l.kind='reserve' then l.hours else -l.hours end) as net
           from public.leave_ledger l left join public.leave_sources s on s.id=l.source_id
          where l.line_ref=p_line and l.kind in ('reserve','release') group by l.source_id,s.id,s.kind
         having sum(case when l.kind='reserve' then l.hours else -l.hours end)<>0) z $$;


--
-- Name: fn_leave_line_blockers(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_blockers(p_line text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select case when (public.fn_leave_line_dispute_state(p_line)->>'state')='disputed'
             then jsonb_build_array(jsonb_build_object('kind','dispute','seq',(public.fn_leave_line_dispute_state(p_line)->>'seq')::int,'dispute_id',public.fn_leave_line_dispute_state(p_line)->>'id'))
             else '[]'::jsonb end $$;


--
-- Name: fn_leave_line_confirm_epoch(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_confirm_epoch(p_line text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select count(*)::int from public.leave_confirm_lines where line_ref=p_line $$;


--
-- Name: fn_leave_line_confirmed(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_confirmed(p_line_ref text) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select coalesce(sum(case when kind='consume' then hours when kind='unconsume' then -hours else 0 end),0) from public.leave_ledger where line_ref=p_line_ref $$;


--
-- Name: fn_leave_line_dispute(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_dispute(p_op text, p_line text, p_reason text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select public.fn_leave_line_dispute_apply('dispute',p_op,p_line,p_reason) $$;


--
-- Name: fn_leave_line_dispute_apply(text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_dispute_apply(p_kind text, p_op text, p_line text, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare c jsonb; v_cls text; v_reason text; v_hash text; o public.leave_line_disputes%rowtype; sh public.shifts%rowtype; v_emp text; pol jsonb; st jsonb; v_seq int; v_id text; v_pol int;
begin
 v_reason:=btrim(coalesce(p_reason,''));
 if p_kind not in ('dispute','dispute_clear') or p_op is null or length(p_op) not between 8 and 200 or p_line is null or length(btrim(p_line))=0 then raise exception 'LEAVE.BAD_ARGS: 爭議參數不完整'; end if;
 if length(v_reason)=0 or length(v_reason)>2000 then raise exception 'LEAVE.REASON_REQUIRED: 理由必填（1～2000 字）'; end if;
 c:=public.fn_leave_review_caller(); v_cls:=c->>'class';
 if v_cls not in ('owner','admin') then raise exception 'LEAVE.FORBIDDEN: 只有老闆或（政策允許的）管理員可以標爭議'; end if;
 if p_kind='dispute_clear' and v_cls<>'owner' then raise exception 'LEAVE.FORBIDDEN: 只有老闆可以解除爭議'; end if;
 v_hash:=md5(jsonb_build_object('kind',p_kind,'line',p_line,'reason',v_reason)::text);
 perform public.fn_leave_lock_op(p_op);
 c:=public.fn_leave_review_caller();
 if c->>'class' is distinct from v_cls then raise exception 'LEAVE.FORBIDDEN: 鎖後身分已改變'; end if;
 select * into o from public.leave_line_disputes where op_id=p_op;
 if found then
   if o.params_hash<>v_hash then raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同的爭議內容'; end if;
   if v_cls<>'owner' and o.actor_id<>c->>'id' then raise exception 'LEAVE.FORBIDDEN: 無權讀回他人的爭議紀錄'; end if;
   return jsonb_build_object('replayed',true,'id',o.id,'seq',o.seq,'kind',o.kind,'line_ref',o.line_ref);
 end if;
 select * into sh from public.shifts where id=p_line;
 if not found then raise exception 'LEAVE.LINE_NOT_FOUND: 找不到排班列'; end if;
 v_emp:=sh.emp_id;
 if p_kind='dispute' then
   pol:=public.fn_leave_review_policy_need(array['prep_roles']);
   if v_cls='admin' and (pol->'settings'->>'prep_roles')<>'owner_and_admin' then raise exception 'LEAVE.FORBIDDEN: 目前政策只允許老闆標爭議'; end if;
 end if;
 perform public.fn_leave_lock_emp(v_emp);
 if p_kind='dispute' then
   perform pg_advisory_xact_lock_shared(hashtextextended('leave:review-policy',0));
   pol:=public.fn_leave_review_policy_need(array['prep_roles']); v_pol:=(pol->>'version')::int;
   if v_cls='admin' and (pol->'settings'->>'prep_roles')<>'owner_and_admin' then raise exception 'LEAVE.FORBIDDEN: 目前政策只允許老闆標爭議'; end if;
 end if;
 perform 1 from public.employees where id=any(array[v_emp,c->>'id']) order by id collate "C" for share;
 c:=public.fn_leave_review_caller();
 if c->>'class' is distinct from v_cls then raise exception 'LEAVE.FORBIDDEN: 鎖後身分已改變'; end if;
 select * into sh from public.shifts where id=p_line;
 if not found then raise exception 'LEAVE.LINE_NOT_FOUND: 找不到排班列'; end if;
 if sh.emp_id<>v_emp then raise exception 'LEAVE.STALE: 排班列已換員工，請重試'; end if;
 if sh.leave_type is distinct from '特休' or coalesce(sh.leave_hours,0)<=0 then raise exception 'LEAVE.NOT_LEAVE_LINE: 這不是特休排班列'; end if;
 if public.fn_leave_line_confirmed(p_line)>0 then raise exception 'LEAVE.LINE_CONFIRMED: 已確認列不適用爭議；已確認列的更正請走沖銷'; end if;
 st:=public.fn_leave_line_dispute_state(p_line);
 if p_kind='dispute' and st->>'state'='disputed' then raise exception 'LEAVE.ALREADY_DISPUTED: 此列已在爭議中'; end if;
 if p_kind='dispute_clear' and st->>'state' is distinct from 'disputed' then raise exception 'LEAVE.NOT_DISPUTED: 此列目前沒有爭議'; end if;
 v_seq:=(st->>'seq')::int+1; v_id:='lld-'||replace(gen_random_uuid()::text,'-','');
 insert into public.leave_line_disputes(id,line_ref,emp_id,seq,kind,reason,actor_id,actor_class,policy_version,op_id,params_hash)
   values(v_id,p_line,v_emp,v_seq,p_kind,v_reason,c->>'id',v_cls,case when p_kind='dispute' then v_pol end,p_op,v_hash);
 return jsonb_build_object('replayed',false,'id',v_id,'seq',v_seq,'kind',p_kind,'line_ref',p_line,'state',case when p_kind='dispute' then 'disputed' else 'cleared' end);
end $$;


--
-- Name: fn_leave_line_dispute_clear(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_dispute_clear(p_op text, p_line text, p_reason text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select public.fn_leave_line_dispute_apply('dispute_clear',p_op,p_line,p_reason) $$;


--
-- Name: fn_leave_line_dispute_state(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_dispute_state(p_line text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select coalesce((select jsonb_build_object('state',case when d.kind='dispute' then 'disputed' else 'cleared' end,'seq',d.seq,'id',d.id)
                    from public.leave_line_disputes d where d.line_ref=p_line order by d.seq desc limit 1),
                 jsonb_build_object('state','none','seq',0,'id',null)) $$;


--
-- Name: fn_leave_line_flags(text, date, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_flags(p_emp text, p_date date, p_line text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select jsonb_build_object(
   'attendance_conflict',exists(select 1 from public.attendance a where a.emp_id=p_emp and a.date=p_date and (a.clock_in is not null or a.clock_out is not null)),
   'no_attendance_evidence',(p_date<date '2026-07-01') or not coalesce((select e.need_punch from public.employees e where e.id=p_emp),false),
   'unfunded',coalesce((select sum(case when l.kind='reserve' then l.hours else -l.hours end) from public.leave_ledger l where l.line_ref=p_line and l.source_id is null and l.kind in ('reserve','release')),0)>0,
   'disputed',(public.fn_leave_line_dispute_state(p_line)->>'state')='disputed',
   'dispute_seq',(public.fn_leave_line_dispute_state(p_line)->>'seq')::int,
   'confirm_epoch',public.fn_leave_line_confirm_epoch(p_line)) $$;


--
-- Name: fn_leave_line_fp(text, date, text, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_fp(p_emp text, p_date date, p_type text, p_hours numeric) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
 select md5(coalesce(p_emp,'')||'|'||coalesce(p_date::text,'')||'|'||coalesce(p_type,'')||'|'||coalesce(trim_scale(p_hours)::text,'')) $$;


--
-- Name: fn_leave_line_reverse(text, text, jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_line_reverse(p_op text, p_line text, p_expect jsonb, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare c jsonb; v_reason text; v_hash text; v_params jsonb; o public.leave_confirm_reversals%rowtype; sh public.shifts%rowtype; v_emp text; k text; v_exp_fp text; v_exp_h numeric; v_exp_b text;
        v_cb text; v_epoch int; v_mode text; v_conf numeric; r record; v_rows jsonb:='[]'::jsonb; v_cids text[]:='{}'; v_uids text[]; v_op text; v_total numeric:=0; v_rs jsonb; v_rops text[]:='{}'; v_aud jsonb; v_id text; v_ops text[]:='{}'; v_i int; v_chunk jsonb; v_cbops text[];
begin
 v_reason:=btrim(coalesce(p_reason,''));
 if p_op is null or length(p_op) not between 8 and 200 or p_line is null or length(btrim(p_line))=0 or p_expect is null or jsonb_typeof(p_expect)<>'object' then raise exception 'LEAVE.BAD_ARGS: 沖銷參數不完整'; end if;
 if length(v_reason)=0 or length(v_reason)>2000 then raise exception 'LEAVE.REASON_REQUIRED: 沖銷理由必填（1～2000 字）'; end if;
 for k in select jsonb_object_keys(p_expect) loop if k not in ('line_fp','confirmed_hours','batch_id') then raise exception 'LEAVE.BAD_ARGS: p_expect 不認得的欄位 %',k; end if; end loop;
 if jsonb_typeof(p_expect->'line_fp') is distinct from 'string' or jsonb_typeof(p_expect->'confirmed_hours') is distinct from 'number' or jsonb_typeof(p_expect->'batch_id') is distinct from 'string' then raise exception 'LEAVE.BAD_ARGS: p_expect 需含 line_fp、confirmed_hours、batch_id'; end if;
 v_exp_fp:=p_expect->>'line_fp'; v_exp_h:=(p_expect->>'confirmed_hours')::numeric; v_exp_b:=p_expect->>'batch_id';
 c:=public.fn_leave_review_caller();
 if c->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN: 只有老闆可以沖銷'; end if;
 v_params:=jsonb_build_object('line',p_line,'expect',p_expect,'reason',v_reason); v_hash:=md5(v_params::text);
 perform public.fn_leave_lock_op(p_op);
 c:=public.fn_leave_review_caller();
 if c->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN: 鎖後身分已改變'; end if;
 select * into o from public.leave_confirm_reversals where op_id=p_op;
 if found then
   if o.params_hash=v_hash then return jsonb_build_object('replayed',true,'reversal_id',o.id,'line_ref',o.line_ref,'reversed_hours',o.reversed_hours,'unconsume_ids',to_jsonb(o.unconsume_ids),'ledger_ops',to_jsonb(o.ledger_ops),'resync_ops',to_jsonb(o.resync_ops)); end if;
   raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同的沖銷內容';
 end if;
 select * into sh from public.shifts where id=p_line;
 if not found then raise exception 'LEAVE.LINE_NOT_FOUND: 找不到排班列'; end if;
 v_emp:=sh.emp_id;
 -- 取鎖（全序的子序列）：員工鎖 → 模式共享 → 員工列
 perform public.fn_leave_lock_emp(v_emp);
 perform public.fn_leave_assert_ledger_managed(v_emp);
 perform pg_advisory_xact_lock_shared(hashtextextended('leave:ledger-mode',0));
 perform 1 from public.employees where id=any(array[v_emp,c->>'id']) order by id collate "C" for share;
 c:=public.fn_leave_review_caller();
 if c->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN: 鎖後身分已改變'; end if;
 select mode into v_mode from public.leave_ledger_mode;
 if v_mode='off' then raise exception 'LEAVE.LEDGER_OFF: 帳本 mode 為 off，沖銷後無法明確 resync，不得沖銷'; end if;
 select * into sh from public.shifts where id=p_line;
 if not found or sh.emp_id<>v_emp then raise exception 'LEAVE.STALE: 排班列已變動，請重新讀取'; end if;
 v_conf:=public.fn_leave_line_confirmed(p_line);
 if v_conf<=0 then raise exception 'LEAVE.NOT_CONFIRMED: 此列目前沒有已確認的量（未確認、或已被沖銷）'; end if;
 select l.batch_id into v_cb from public.leave_confirm_lines l join public.leave_confirm_batches b on b.id=l.batch_id where l.line_ref=p_line order by b.confirmed_at desc,l.batch_id desc limit 1;
 v_epoch:=public.fn_leave_line_confirm_epoch(p_line);
 select b.ledger_ops into v_cbops from public.leave_confirm_batches b where b.id=v_cb;
 if v_cb is null then raise exception 'LEAVE.NOT_CONFIRMED: 找不到此列的確認紀錄（不是經 C2 確認的列），不能沖銷'; end if;
 if v_exp_b<>v_cb or v_exp_h<>v_conf or v_exp_fp<>public.fn_leave_line_fp(sh.emp_id,sh.date,sh.leave_type,sh.leave_hours) then raise exception 'LEAVE.STALE: 沖銷依據（原確認批次、已確認時數、列內容指紋）與現況不符，請重新讀取'; end if;
 if exists(select 1 from public.employees x where x.id=v_emp and x.al_settled_year is not null and x.al_settled_year>=extract(year from sh.date)::int)
    or exists(select 1 from public.leave_settlements ls where ls.emp_id=v_emp and ls.year=extract(year from sh.date)::int)
    or exists(select 1 from public.leave_ledger z where z.kind in ('cash_out','carry_forward','expire') and z.source_id in (select cc.source_id from public.leave_ledger cc where cc.kind='consume' and cc.line_ref=p_line)) then
   raise exception 'LEAVE.YEAR_CLOSED: 該列所屬年度已結算封存（或來源已收尾），不能一般沖銷；須走受控更正';
 end if;
 -- 寫入：unconsume（指回原 consume；只沖銷剩餘量）
 for r in select cn.id,cn.source_id,cn.line_date,cn.batch_op,cn.hours-coalesce((select sum(u.hours) from public.leave_ledger u where u.kind='unconsume' and u.reverses=cn.id),0) as rem
            from public.leave_ledger cn where cn.kind='consume' and cn.line_ref=p_line and cn.emp_id=v_emp order by cn.created_at,cn.id loop
   if r.rem>0 then
     -- 只記錄「本次真正沖銷」的 consume；且必須屬於目前這次確認批次（歷史上已完全沖銷的舊 consume 不會被列入）
     if v_cbops is null or not (r.batch_op=any(v_cbops)) then raise exception 'LEAVE.REVERSE_MIXED_BATCH: 該列有開放的 consume 不屬於目前確認批次，無法確定沖銷範圍，已停止（不任意推定）'; end if;
     v_cids:=v_cids||r.id;
     v_rows:=v_rows||jsonb_build_array(jsonb_build_object('kind','unconsume','source',r.source_id,'hours',r.rem,'line_ref',p_line,'line_date',r.line_date,'reverses',r.id)); v_total:=v_total+r.rem;
   end if;
 end loop;
 if jsonb_array_length(v_rows)=0 or v_total<>v_conf then raise exception 'LEAVE.REVERSE_INCONSISTENT: 可沖銷量 % 與已確認量 % 不符，已停止',v_total,v_conf; end if;
 -- 每 200 列一個帳本批次（B1 上限）；子操作碼由父 op／員工／offset 確定性衍生；全部在同一外層交易，任一塊失敗＝全部回滾
 v_i:=0;
 while v_i<jsonb_array_length(v_rows) loop
   select jsonb_agg(t.x order by t.o) into v_chunk from jsonb_array_elements(v_rows) with ordinality as t(x,o) where t.o>v_i and t.o<=v_i+200;
   v_op:='rev-'||md5(p_op||'|'||v_emp||'|'||v_i::text);
   perform public.fn_leave_ledger_post_batch(v_op,v_emp,'owner','C3 老闆沖銷：'||left(v_reason,200),v_chunk);
   v_ops:=v_ops||v_op; v_i:=v_i+200;
 end loop;
 select array_agg(l.id order by l.id) into v_uids from public.leave_ledger l where l.batch_op=any(v_ops);
 if cardinality(v_uids)<>cardinality(v_cids)
    or (select count(*) from public.leave_ledger u where u.id=any(v_uids) and u.kind='unconsume' and u.reverses=any(v_cids))<>cardinality(v_uids)
    or exists(select 1 from unnest(v_cids) as cid where not exists(select 1 from public.leave_ledger u where u.id=any(v_uids) and u.reverses=cid)) then
   raise exception 'LEAVE.REVERSE_VERIFY_FAILED: consume 與 unconsume 的指回關係不精確一一對應，已回滾';
 end if;
 -- 明確 resync：沖銷後該列回到一般預留，分攤變動歸屬於這次沖銷（紀錄於 resync_ops）
 v_rs:=public.fn_leave_ledger_sync(v_emp);
 if v_rs->>'status' not in ('synced','noop') then raise exception 'LEAVE.REVERSE_RESYNC_BLOCKED: 沖銷後 resync 被阻擋（%），已回滾',v_rs->>'status'; end if;
 v_rops:=coalesce((select array_agg(x) from jsonb_array_elements_text(coalesce(v_rs->'batch_ops','[]'::jsonb)) x),'{}');
 v_id:='lcv-'||replace(gen_random_uuid()::text,'-','');
 insert into public.leave_confirm_reversals(id,op_id,params_hash,line_ref,emp_id,confirm_batch_id,confirm_epoch,reversed_hours,reason,consume_ids,unconsume_ids,ledger_ops,resync_ops,resync_status,actor_id)
   values(v_id,p_op,v_hash,p_line,v_emp,v_cb,v_epoch,v_total,v_reason,v_cids,v_uids,v_ops,v_rops,v_rs->>'status',c->>'id');
 -- 寫後驗證
 if public.fn_leave_line_confirmed(p_line)<>0 then raise exception 'LEAVE.REVERSE_VERIFY_FAILED: 沖銷後該列仍有已確認量，已回滾'; end if;
 v_aud:=public.fn_leave_ledger_audit(v_emp)->'dimensions';
 if not ((v_aud->'reserved'->>'ok')='true' and (v_aud->'used'->>'ok')='true' and (v_aud->'shortfall'->>'ok')='true') then raise exception 'LEAVE.REVERSE_VERIFY_FAILED: 沖銷後員工 % 對帳不一致，已回滾',v_emp; end if;
 return jsonb_build_object('replayed',false,'reversal_id',v_id,'line_ref',p_line,'reversed_hours',v_total,'unconsume_ids',to_jsonb(v_uids),'ledger_ops',to_jsonb(v_ops),'resync_ops',to_jsonb(v_rops),'resync_status',v_rs->>'status');
end $$;


--
-- Name: fn_leave_lock_actors(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_lock_actors(p_target text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare v_uid uuid := auth.uid(); v_oid text; v_ids text[]; v_id text; r record; n int := 0; v_m text;
begin
  if v_uid is null then raise exception 'LEAVE.FORBIDDEN: 未登入'; end if;
  select employee_id into v_oid from public.leave_approvers where auth_uid = v_uid and active;
  if not found then raise exception 'LEAVE.FORBIDDEN: 只有指定的老闆可以執行此操作'; end if;
  select status into v_m from public.leave_eligibility_marks where employee_id = p_target;
  if v_m = 'confirmed_excluded' then raise exception 'LEAVE.NOT_APPLICABLE: 此員工不適用特休'; end if;
  if v_m = 'pending_review'     then raise exception 'LEAVE.ELIGIBILITY_UNKNOWN: 此員工資格待確認'; end if;
  select array_agg(x order by x collate "C") into v_ids from (select distinct unnest(array[v_oid, p_target]) as x) u;
  foreach v_id in array v_ids loop
    if v_id = p_target then perform 1 from public.employees where id = v_id for update;
    else                    perform 1 from public.employees where id = v_id for share; end if;
    if not found then raise exception 'LEAVE.EMP_NOT_FOUND: 員工 % 不存在', v_id; end if;
  end loop;
  for r in select e.id, e.status::text as st, e.role::text as rl from public.employees e where e.auth_id = v_uid for share loop
    n := n + 1;
    if r.id is distinct from v_oid or r.st is distinct from 'active' or r.rl is distinct from 'admin' then
      raise exception 'LEAVE.FORBIDDEN: 核准人帳號映射或狀態不符';
    end if;
  end loop;
  if n <> 1 then raise exception 'LEAVE.FORBIDDEN: 核准人帳號映射必須恰好一列（取得 % 列）', n; end if;
  return v_oid;
end $$;


--
-- Name: fn_leave_lock_emp(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_lock_emp(p_emp text) RETURNS void
    LANGUAGE sql
    AS $$
  select pg_advisory_xact_lock(hashtextextended('leave:emp:' || p_emp, 0)) $$;


--
-- Name: fn_leave_lock_op(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_lock_op(p_op text) RETURNS void
    LANGUAGE sql
    AS $$
  select pg_advisory_xact_lock(hashtextextended('leave:op:' || p_op, 0)) $$;


--
-- Name: fn_leave_map_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_map_guard() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if tg_op = 'INSERT' then
    if new.auth_id is not null and exists (select 1 from public.leave_approvers where auth_uid = new.auth_id) then
      raise exception 'LEAVE.MAP_LOCKED: 不可新增使用核准人登入帳號的員工列';
    end if;
    if exists (select 1 from public.leave_approvers where employee_id = new.id) then
      raise exception 'LEAVE.MAP_LOCKED: 不可重建核准人所綁定的員工主鍵';
    end if;
    return new;
  elsif tg_op = 'UPDATE' then
    if old.auth_id is distinct from new.auth_id
       and exists (select 1 from public.leave_approvers where auth_uid in (old.auth_id, new.auth_id)) then
      raise exception 'LEAVE.MAP_LOCKED: 不可把任何員工列的 auth_id 改成／改離核准人登入帳號';
    end if;
    if old.id is distinct from new.id
       and exists (select 1 from public.leave_approvers where employee_id in (old.id, new.id)) then
      raise exception 'LEAVE.MAP_LOCKED: 不可變更核准人所綁定的員工主鍵';
    end if;
    return new;
  else
    if exists (select 1 from public.leave_approvers where employee_id = old.id) then
      raise exception 'LEAVE.MAP_LOCKED: 不可刪除核准人所綁定的員工列';
    end if;
    return old;
  end if;
end $$;


--
-- Name: fn_leave_map_guard_trunc(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_map_guard_trunc() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if exists (select 1 from public.leave_approvers) then raise exception 'LEAVE.MAP_LOCKED: 已有核准人，不可清空 employees'; end if;
  return null;
end $$;


--
-- Name: fn_leave_my_choice(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_my_choice(p_year integer DEFAULT NULL::integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;e public.employees%rowtype;c public.leave_choice_cases%rowtype;elig jsonb;data jsonb;w boolean;lastreturn text;basislabel text;
begin
 actor:=public.fn_leave_choice_self();
 if p_year is null then p_year:=extract(year from public.fn_leave_today())::integer;end if;
 if p_year not between 2026 and 9998 then raise exception 'LEAVE.BAD_ARGS';end if;
 select * into e from public.employees where id=actor;
 elig:=public.fn_leave_emp_eligible(actor);data:=public.fn_leave_data_ready(actor);
 select * into c from public.leave_choice_cases where emp_id=actor and year=p_year;
 w:=public.fn_leave_today()>=make_date(p_year,12,1) and public.fn_leave_today()<make_date(p_year+1,1,1);
 if c.id is not null then
 select event->>'reason' into lastreturn from public.leave_choice_events where case_id=c.id and event->>'kind'='return' order by sequence desc limit 1;
 select event->>'basisLabel' into basislabel from public.leave_choice_events where case_id=c.id and sequence=0;
 end if;
 return jsonb_build_object('name',e.name,'year',p_year,'caseId',c.id,'revision',c.revision,'basisRevision',c.basis_revision,'basisLabel',basislabel,
 'eligibility',elig->>'state','status',coalesce(c.status,'pending'),'choice',c.effective_choice,'returnReason',lastreturn,
 'windowOpen',w,'deadlineLapsed',public.fn_leave_today()>=make_date(p_year+1,1,1),
 'canChoose',w and c.id is not null and c.status in ('pending','returned') and elig->>'state'='eligible',
 'missing',case when elig->>'state'='eligible' then data->'missing' else '[]'::jsonb end,
 'carryRecordedHours',case when elig->>'state'='eligible' and public.fn_leave_open_year(e.al_settled_year,e.al_account_year)=p_year then e.al_carry_hours else null end,
 'earnedRecordedHours',case when elig->>'state'='eligible' and public.fn_leave_open_year(e.al_settled_year,e.al_account_year)=p_year then e.al_earned_hours else null end,
 'carryRemainingHours',null,'earnedRemainingHours',null,'carrySourceYear',null,'carryReserved',null,'earnedReserved',null);
 -- Source allocation/usage adapter is a separate release component; unknown projection is never zero.
end $$;


--
-- Name: fn_leave_normemp(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_normemp(p text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select case coalesce(p,'full_time') when 'fulltime' then 'full_time' when 'parttime' then 'part_time'
    when 'partner' then 'contractor' when 'workstudy' then 'intern' else coalesce(p,'full_time') end $$;


--
-- Name: fn_leave_open_year(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_open_year(p_settled integer, p_account_year integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when p_settled is not null then p_settled + 1 else p_account_year end $$;


--
-- Name: fn_leave_precision_precheck(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_precision_precheck(p_emp text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 with bl as (
   select s.emp_id,s.id,s.leave_hours from public.shifts s
    where s.leave_type='特休' and s.leave_hours is not null and (p_emp is null or s.emp_id=p_emp)
      and (not public.fn_leave_finite(s.leave_hours) or s.leave_hours<>round(s.leave_hours,2))),
 ba as (
   select e.id,e.al_carry_hours,e.al_earned_hours from public.employees e
    where (p_emp is null or e.id=p_emp)
      and ((e.al_carry_hours is not null and (not public.fn_leave_finite(e.al_carry_hours) or e.al_carry_hours<>round(e.al_carry_hours,2)))
        or (e.al_earned_hours is not null and (not public.fn_leave_finite(e.al_earned_hours) or e.al_earned_hours<>round(e.al_earned_hours,2)))))
 select jsonb_build_object('ok',(select count(*) from bl)=0 and (select count(*) from ba)=0,
   'bad_lines',coalesce((select jsonb_agg(jsonb_build_object('emp',bl.emp_id,'ref',bl.id,'hours',bl.leave_hours::text) order by bl.emp_id,bl.id) from bl),'[]'::jsonb),
   'bad_accounts',coalesce((select jsonb_agg(jsonb_build_object('emp',ba.id,'carry',ba.al_carry_hours::text,'earned',ba.al_earned_hours::text) order by ba.id) from ba),'[]'::jsonb)) $$;


--
-- Name: fn_leave_review_caller(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_caller() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare v_uid uuid:=auth.uid(); n int; v_id text; v_role text; v_st text; v_app boolean;
begin
 if v_uid is null then return jsonb_build_object('class','none'); end if;
 select count(*),min(e.id),min(e.role::text),min(e.status::text) into n,v_id,v_role,v_st from public.employees e where e.auth_id=v_uid;
 if n<>1 or v_st is distinct from 'active' then return jsonb_build_object('class','none'); end if;
 select exists(select 1 from public.leave_approvers a where a.auth_uid=v_uid and a.active and a.employee_id=v_id) into v_app;
 if v_app and v_role='admin' then return jsonb_build_object('class','owner','id',v_id); end if;
 if v_role='admin' then return jsonb_build_object('class','admin','id',v_id); end if;
 return jsonb_build_object('class','none');
end $$;


--
-- Name: fn_leave_review_confirm(text, text, text, text[], jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_confirm(p_op text, p_snapshot text, p_hash text, p_lines text[], p_ack jsonb, p_note text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select public.fn_leave_review_confirm_core(p_op,p_snapshot,p_hash,p_lines,p_ack,p_note,null::timestamptz) $$;


--
-- Name: fn_leave_review_confirm_core(text, text, text, text[], jsonb, text, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_confirm_core(p_op text, p_snapshot text, p_hash text, p_lines text[], p_ack jsonb, p_note text, p_clock timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare c jsonb; s public.leave_confirm_snapshots%rowtype; pol jsonb; ttl text; lines text[]; emps text[]; e text; k text; v_params jsonb; v_hash text; b public.leave_confirm_batches%rowtype;
        v_now timestamptz; v_lt text; v_today date; v_mend date; it public.leave_confirm_items%rowtype; sh public.shifts%rowtype; v_alloc jsonb; v_flags jsonb; v_ack text; v_need boolean;
        stale jsonb:='[]'::jsonb; blocked jsonb:='[]'::jsonb; closed jsonb:='[]'::jsonb; unfunded jsonb:='[]'::jsonb; unconf jsonb:='[]'::jsonb; ackmiss jsonb:='[]'::jsonb; ackunx jsonb:='[]'::jsonb; napp jsonb:='[]'::jsonb; audbad jsonb:='[]'::jsonb;
        v_elig jsonb; v_aud jsonb; v_rows jsonb; v_row_cnt int; v_total numeric:=0; v_n int:=0; v_bid text; v_ops text[]:='{}'; v_op text; v_i int; v_chunk jsonb; v_all jsonb; r record; v_sum numeric; v_ids text[]; v_mode text; v_c0 int; v_c1 int; v_lines_json jsonb;
begin
 -- ① 參數
 if p_op is null or length(p_op) not between 8 and 200 or p_snapshot is null or p_hash is null or p_lines is null or cardinality(p_lines)=0 or cardinality(p_lines)>500
    or p_note is null or length(btrim(p_note))=0 or length(p_note)>2000 or p_ack is null or jsonb_typeof(p_ack)<>'object' then raise exception 'LEAVE.BAD_ARGS: 確認參數不完整（需明確、非空、≤500 的逐列清單、確認文字物件與 attestation）'; end if;
 if exists(select 1 from unnest(p_lines) l where l is null or length(btrim(l))=0) then raise exception 'LEAVE.BAD_ARGS: 清單含空值'; end if;
 select array_agg(distinct l collate "C" order by l collate "C") into lines from unnest(p_lines) l;
 if cardinality(lines)<>cardinality(p_lines) then raise exception 'LEAVE.BAD_ARGS: 清單不可重複'; end if;
 for k in select jsonb_object_keys(p_ack) loop
   if not (k = any(lines)) then raise exception 'LEAVE.BAD_ARGS: 確認文字含不在清單內的列 %',k; end if;
   if jsonb_typeof(p_ack->k)<>'string' or length(p_ack->>k)>500 then raise exception 'LEAVE.BAD_ARGS: 確認文字必須是 ≤500 字的字串（%）',k; end if;
 end loop;
 -- ② owner（鎖前）
 c:=public.fn_leave_review_caller();
 if c->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN: 只有老闆可以確認'; end if;
 v_params:=jsonb_build_object('snapshot',p_snapshot,'hash',p_hash,'lines',to_jsonb(lines),'ack',p_ack,'note',p_note); v_hash:=md5(v_params::text);
 -- ③ 操作碼鎖與重送（已提交的事實不因之後政策變動而不可讀回）
 perform public.fn_leave_lock_op(p_op);
 c:=public.fn_leave_review_caller();
 if c->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN: 鎖後身分已改變'; end if;
 select * into b from public.leave_confirm_batches where op_id=p_op;
 if found then
   if b.params_hash=v_hash then
     return jsonb_build_object('replayed',true,'batch_id',b.id,'snapshot_id',b.snapshot_id,'row_count',b.row_count,'total_hours',b.total_hours,'emp_ids',to_jsonb(b.emp_ids),'ledger_ops',to_jsonb(b.ledger_ops));
   end if;
   raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同的確認內容';
 end if;
 -- ④ 鎖前快速失敗（非權威；政策完整→快照存在→清單在快照內）
 pol:=public.fn_leave_review_policy_get(false);
 select * into s from public.leave_confirm_snapshots where id=p_snapshot;
 if not found then raise exception 'LEAVE.SNAPSHOT_NOT_FOUND: 找不到快照'; end if;
 if s.scope_kind='month' then pol:=public.fn_leave_review_policy_get(true); end if;
 if (select count(*) from public.leave_confirm_items i where i.snapshot_id=s.id and i.line_ref=any(lines))<>cardinality(lines) then raise exception 'LEAVE.LINE_NOT_IN_SNAPSHOT: 清單含不在快照內的列'; end if;
 select array_agg(distinct i.emp_id collate "C" order by i.emp_id collate "C") into emps from public.leave_confirm_items i where i.snapshot_id=s.id and i.line_ref=any(lines);
 -- ⑤ 取鎖（權威；固定順序）：員工鎖（排序）→ 政策共享鎖 → 員工列 FOR SHARE → attendance 表 SHARE 鎖
 foreach e in array emps loop perform public.fn_leave_lock_emp(e); end loop;
 perform pg_advisory_xact_lock_shared(hashtextextended('leave:ledger-mode',0));
 perform pg_advisory_xact_lock_shared(hashtextextended('leave:review-policy',0));
 perform 1 from public.employees where id = any(emps||array[c->>'id']) order by id collate "C" for share;
 v_lt:=current_setting('lock_timeout'); perform set_config('lock_timeout','5s',true);
 begin lock table public.attendance in share mode;
 exception when lock_not_available then raise exception 'LEAVE.BUSY: 出勤表暫時被寫入，無法在不被並行修改的前提下確認，請稍後重試'; end;
 perform set_config('lock_timeout',v_lt,true);
 v_now:=coalesce(p_clock,clock_timestamp()); v_today:=(v_now at time zone 'Asia/Taipei')::date;
 -- ⑥ 鎖後重驗（任一不符＝整批拒絕、零寫入）
 c:=public.fn_leave_review_caller();
 if c->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN: 鎖後身分已改變'; end if;
 pol:=public.fn_leave_review_policy_get(s.scope_kind='month');
 if (pol->>'version')::int<>s.policy_version then raise exception 'LEAVE.POLICY_CHANGED: 政策版本已由 % 變為 %，不得沿用舊快照，請重新預備',s.policy_version,pol->>'version'; end if;
 if s.snapshot_hash<>p_hash or public.fn_leave_review_hash_stored(s.id)<>p_hash then raise exception 'LEAVE.HASH_MISMATCH: 快照雜湊不符'; end if;
 if s.scope_kind='month' and (pol->'settings'->>'month_close_required')='true' then
   v_mend:=((s.scope_key||'-01')::date+interval '1 month')::date-1;
   if v_today<=v_mend then raise exception 'LEAVE.MONTH_NOT_CLOSED: 政策要求該月結束後才能確認（%）',s.scope_key; end if;
 end if;
 ttl:=pol->'settings'->>'snapshot_ttl_hours';
 if ttl<>'none' and v_now>s.created_at+make_interval(hours=>ttl::int) then raise exception 'LEAVE.SNAPSHOT_EXPIRED: 快照已超過政策期限（% 小時）',ttl; end if;
 select mode into v_mode from public.leave_ledger_mode;
 if v_mode='off' then raise exception 'LEAVE.LEDGER_OFF: 帳本 mode 為 off（排班未同步），不得確認'; end if;
 foreach e in array emps loop
   v_elig:=public.fn_leave_emp_eligible(e);
   if v_elig->>'state'<>'eligible' then napp:=napp||jsonb_build_array(jsonb_build_object('emp',e,'reason',coalesce(v_elig->>'code',v_elig->>'state'))); continue; end if;
   perform public.fn_leave_assert_ledger_managed(e);
   v_aud:=public.fn_leave_ledger_audit(e)->'dimensions';
   if not ((v_aud->'reserved'->>'ok')='true' and (v_aud->'used'->>'ok')='true' and (v_aud->'shortfall'->>'ok')='true') then audbad:=audbad||jsonb_build_array(jsonb_build_object('emp',e,'dims',v_aud)); end if;
 end loop;
 for it in select * from public.leave_confirm_items i where i.snapshot_id=s.id and i.line_ref=any(lines) order by i.emp_id collate "C",i.line_ref collate "C" loop
   select * into sh from public.shifts where id=it.line_ref;
   if not found or sh.emp_id<>it.emp_id or sh.leave_type is distinct from '特休' or sh.date<>it.line_date or sh.leave_hours is distinct from it.hours
      or public.fn_leave_line_fp(sh.emp_id,sh.date,sh.leave_type,sh.leave_hours)<>it.line_fp then
     stale:=stale||jsonb_build_array(jsonb_build_object('line',it.line_ref,'reason','line_changed')); continue;
   end if;
   v_alloc:=public.fn_leave_line_alloc(it.line_ref); v_flags:=public.fn_leave_line_flags(it.emp_id,it.line_date,it.line_ref);
   if public.fn_leave_alloc_fp(v_alloc)<>it.alloc_fp then stale:=stale||jsonb_build_array(jsonb_build_object('line',it.line_ref,'reason','allocation_changed')); end if;
   if public.fn_leave_flags_fp(v_flags)<>it.flags_fp then stale:=stale||jsonb_build_array(jsonb_build_object('line',it.line_ref,'reason','flags_changed')); end if;
   if public.fn_leave_line_confirmed(it.line_ref)>0 then stale:=stale||jsonb_build_array(jsonb_build_object('line',it.line_ref,'reason','already_confirmed')); end if;
   if jsonb_array_length(public.fn_leave_line_blockers(it.line_ref))>0 then blocked:=blocked||jsonb_build_array(jsonb_build_object('line',it.line_ref,'blockers',public.fn_leave_line_blockers(it.line_ref))); end if;
   if exists(select 1 from public.employees x where x.id=it.emp_id and x.al_settled_year is not null and x.al_settled_year>=extract(year from it.line_date)::int)
      or exists(select 1 from public.leave_settlements ls where ls.emp_id=it.emp_id and ls.year=extract(year from it.line_date)::int)
      or exists(select 1 from jsonb_array_elements(v_alloc) a where a->>'source' is not null and exists(select 1 from public.leave_ledger z where z.source_id=a->>'source' and z.kind in ('cash_out','carry_forward','expire'))) then
     closed:=closed||jsonb_build_array(jsonb_build_object('line',it.line_ref)); end if;
   if (v_flags->>'unfunded')='true' or exists(select 1 from jsonb_array_elements(v_alloc) a where a->>'source' is null) then unfunded:=unfunded||jsonb_build_array(jsonb_build_object('line',it.line_ref)); end if;
   if exists(select 1 from jsonb_array_elements(v_alloc) a where a->>'source' is not null and (a->>'window_confirmed') is distinct from 'true') then unconf:=unconf||jsonb_build_array(jsonb_build_object('line',it.line_ref)); end if;
   v_need:=(v_flags->>'attendance_conflict')='true' or (v_flags->>'no_attendance_evidence')='true'; v_ack:=p_ack->>it.line_ref;
   if v_need and (v_ack is null or length(btrim(v_ack))=0) then ackmiss:=ackmiss||jsonb_build_array(jsonb_build_object('line',it.line_ref,'flags',v_flags)); end if;
   if not v_need and v_ack is not null then ackunx:=ackunx||jsonb_build_array(jsonb_build_object('line',it.line_ref)); end if;
 end loop;
 if jsonb_array_length(stale)>0 then raise exception using message='LEAVE.STALE: 快照之後內容已變動，整批拒絕，請重新預備', detail=stale::text; end if;
 if jsonb_array_length(blocked)>0 then raise exception using message='LEAVE.LINE_BLOCKED: 清單含被阻擋的列，整批拒絕', detail=blocked::text; end if;
 if jsonb_array_length(closed)>0 then raise exception using message='LEAVE.YEAR_CLOSED: 清單含已結算封存年度（或來源已收尾）的列，整批拒絕', detail=closed::text; end if;
 if jsonb_array_length(unfunded)>0 then raise exception using message='LEAVE.UNFUNDED_LINE: 清單含缺額列（無來源可確認），整批拒絕', detail=unfunded::text; end if;
 if jsonb_array_length(unconf)>0 then raise exception using message='LEAVE.UNCONFIRMED_SOURCE: 清單含分攤到「可用期間未確認」來源的列，整批拒絕', detail=unconf::text; end if;
 if jsonb_array_length(napp)>0 then raise exception using message='LEAVE.NOT_APPLICABLE: 清單含非 eligible 員工的列，整批拒絕', detail=napp::text; end if;
 if jsonb_array_length(audbad)>0 then raise exception using message='LEAVE.AUDIT_NOT_OK: 員工帳本對帳不一致，不得在不一致的帳上確認', detail=audbad::text; end if;
 if jsonb_array_length(ackmiss)>0 then raise exception using message='LEAVE.ACK_REQUIRED: 有出勤衝突或缺乏出勤證據的列必須逐列提供確認文字（沒有資料不當成沒有衝突）', detail=ackmiss::text; end if;
 if jsonb_array_length(ackunx)>0 then raise exception using message='LEAVE.ACK_UNEXPECTED: 對沒有旗標的列提供了確認文字', detail=ackunx::text; end if;
 -- ⑦ 寫入：consume 分錄（B1 批次；批次碼由 p_op 與員工確定性衍生）
 v_bid:='lcb-'||replace(gen_random_uuid()::text,'-','');
 foreach e in array emps loop
   v_all:='[]'::jsonb;
   for it in select * from public.leave_confirm_items i where i.snapshot_id=s.id and i.line_ref=any(lines) and i.emp_id=e order by i.line_ref collate "C" loop
     v_sum:=0;
     for r in select l.id,l.source_id,l.line_date,l.hours-(coalesce((select sum(x.hours) from public.leave_ledger x where x.reverses=l.id and x.kind in ('release','consume')),0)
                         -coalesce((select sum(u.hours) from public.leave_ledger u where u.kind='unconsume' and u.reverses in (select cc.id from public.leave_ledger cc where cc.kind='consume' and cc.reverses=l.id)),0)) as rem
                from public.leave_ledger l where l.emp_id=e and l.kind='reserve' and l.line_ref=it.line_ref and l.source_id is not null order by l.created_at,l.id loop
       if r.rem>0 then
         v_all:=v_all||jsonb_build_array(jsonb_build_object('kind','consume','source',r.source_id,'hours',r.rem,'line_ref',it.line_ref,'line_date',r.line_date,'reverses',r.id)); v_sum:=v_sum+r.rem;
       end if;
     end loop;
     if v_sum<>it.hours then raise exception 'LEAVE.CONFIRM_INCONSISTENT: 列 % 的開放預留合計 % 不等於時數 %，已停止',it.line_ref,v_sum,it.hours; end if;
     v_total:=v_total+it.hours; v_n:=v_n+1;
   end loop;
   v_i:=0;
   while v_i<jsonb_array_length(v_all) loop
     select jsonb_agg(t.x order by t.o) into v_chunk from jsonb_array_elements(v_all) with ordinality as t(x,o) where t.o>v_i and t.o<=v_i+200;
     v_op:='cfm-'||md5(p_op||'|'||e||'|'||v_i::text);
     perform public.fn_leave_ledger_post_batch(v_op,e,'owner','C2 老闆確認：'||left(btrim(p_note),200),v_chunk);
     v_ops:=v_ops||v_op; v_i:=v_i+200;
   end loop;
 end loop;
 insert into public.leave_confirm_batches(id,op_id,params_hash,snapshot_id,snapshot_hash,policy_version,policy_test_fixture,emp_ids,row_count,total_hours,note,ledger_ops,confirmed_by)
   values(v_bid,p_op,v_hash,s.id,s.snapshot_hash,s.policy_version,s.policy_test_fixture,emps,v_n,v_total,p_note,v_ops,c->>'id');
 for it in select * from public.leave_confirm_items i where i.snapshot_id=s.id and i.line_ref=any(lines) order by i.emp_id collate "C",i.line_ref collate "C" loop
   select array_agg(l.id order by l.id) into v_ids from public.leave_ledger l where l.kind='consume' and l.line_ref=it.line_ref and l.batch_op=any(v_ops);
   insert into public.leave_confirm_lines(batch_id,line_ref,emp_id,line_date,hours,line_fp,alloc_fp,flags,ack,consume_ids)
     values(v_bid,it.line_ref,it.emp_id,it.line_date,it.hours,it.line_fp,it.alloc_fp,it.flags,nullif(btrim(p_ack->>it.line_ref),''),coalesce(v_ids,'{}'));
 end loop;
 -- ⑧ 寫後驗證（任一不符＝例外＝全部回滾）
 foreach e in array emps loop
   v_aud:=public.fn_leave_ledger_audit(e)->'dimensions';
   if not ((v_aud->'reserved'->>'ok')='true' and (v_aud->'used'->>'ok')='true' and (v_aud->'shortfall'->>'ok')='true') then raise exception 'LEAVE.CONFIRM_VERIFY_FAILED: 員工 % 確認後對帳不一致，已回滾',e; end if;
 end loop;
 for it in select * from public.leave_confirm_items i where i.snapshot_id=s.id and i.line_ref=any(lines) loop
   if public.fn_leave_line_confirmed(it.line_ref)<>it.hours then raise exception 'LEAVE.CONFIRM_VERIFY_FAILED: 列 % 確認量不等於時數，已回滾',it.line_ref; end if;
 end loop;
 return jsonb_build_object('replayed',false,'batch_id',v_bid,'snapshot_id',s.id,'row_count',v_n,'total_hours',v_total,'emp_ids',to_jsonb(emps),'ledger_ops',to_jsonb(v_ops));
end $$;


--
-- Name: fn_leave_review_hash(text, text, date, integer, jsonb, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_hash(p_kind text, p_key text, p_through date, p_policy_version integer, p_header_core jsonb, p_items jsonb) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
 select md5('lrv1|'||p_kind||'|'||p_key||'|'||p_through::text||'|'||p_policy_version::text||'|'||p_header_core::text||'|'||
   coalesce((select string_agg((i->>'emp_id')||'|'||(i->>'line_ref')||'|'||(i->>'line_date')||'|'||trim_scale((i->>'hours')::numeric)::text||'|'||(i->>'line_fp')||'|'||(i->>'alloc_fp')||'|'||(i->'alloc')::text||'|'||(i->>'flags_fp')||'|'||(i->'flags')::text,E'\n'
                       order by (i->>'emp_id') collate "C",(i->>'line_ref') collate "C") from jsonb_array_elements(p_items) i),'')) $$;


--
-- Name: fn_leave_review_hash_stored(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_hash_stored(p_id text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select public.fn_leave_review_hash(s.scope_kind,s.scope_key,s.through_date,s.policy_version,s.header->'core',
   coalesce((select jsonb_agg(jsonb_build_object('emp_id',i.emp_id,'line_ref',i.line_ref,'line_date',i.line_date,'hours',i.hours,'line_fp',i.line_fp,'alloc_fp',i.alloc_fp,'alloc',i.alloc,'flags_fp',i.flags_fp,'flags',i.flags)) from public.leave_confirm_items i where i.snapshot_id=s.id),'[]'::jsonb))
   from public.leave_confirm_snapshots s where s.id=p_id $$;


--
-- Name: fn_leave_review_policy_get(boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_policy_get(p_need_month boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare r public.leave_review_policy%rowtype; miss text[]:='{}';
begin
 select * into r from public.leave_review_policy order by version desc limit 1;
 if not found then raise exception 'LEAVE.POLICY_UNSET: 尚無任何政策版本（缺：%）',case when p_need_month then 'month_close_required,prep_roles,snapshot_ttl_hours' else 'prep_roles,snapshot_ttl_hours' end; end if;
 if p_need_month and not (r.settings ? 'month_close_required') then miss:=array_append(miss,'month_close_required'); end if;
 if not (r.settings ? 'prep_roles') then miss:=array_append(miss,'prep_roles'); end if;
 if not (r.settings ? 'snapshot_ttl_hours') then miss:=array_append(miss,'snapshot_ttl_hours'); end if;
 if cardinality(miss)>0 then raise exception 'LEAVE.POLICY_UNSET: 政策版本 % 缺必要鍵：%',r.version,array_to_string(miss,','); end if;
 return jsonb_build_object('version',r.version,'settings',r.settings,'test_fixture',r.test_fixture);
end $$;


--
-- Name: fn_leave_review_policy_need(text[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_policy_need(p_keys text[]) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare r public.leave_review_policy%rowtype; miss text[]:='{}'; k text;
begin
 select * into r from public.leave_review_policy order by version desc limit 1;
 if not found then raise exception 'LEAVE.POLICY_UNSET: 尚無任何政策版本（缺：%）',array_to_string(p_keys,','); end if;
 foreach k in array p_keys loop if not (r.settings ? k) then miss:=array_append(miss,k); end if; end loop;
 if cardinality(miss)>0 then raise exception 'LEAVE.POLICY_UNSET: 政策版本 % 缺必要鍵：%',r.version,array_to_string(miss,','); end if;
 return jsonb_build_object('version',r.version,'settings',r.settings,'test_fixture',r.test_fixture);
end $$;


--
-- Name: fn_leave_review_policy_set(text, jsonb, text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_policy_set(p_op text, p_settings jsonb, p_reason text, p_test_fixture boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare c jsonb; old public.leave_review_policy%rowtype; v_ver int;
begin
 if p_op is null or length(p_op) not between 8 and 200 or p_reason is null or length(btrim(p_reason))=0 or length(p_reason)>2000 or p_test_fixture is null or not public.fn_leave_review_policy_valid(p_settings) then raise exception 'LEAVE.BAD_ARGS: 政策參數不合法'; end if;
 if p_test_fixture and p_reason not like 'TEST FIXTURE%' then raise exception 'LEAVE.BAD_ARGS: 測試用政策的理由必須以 TEST FIXTURE 開頭'; end if;
 c:=public.fn_leave_review_caller();
 if c->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN: 只有老闆可以設定政策'; end if;
 perform public.fn_leave_lock_op(p_op); perform pg_advisory_xact_lock(hashtextextended('leave:review-policy',0));
 c:=public.fn_leave_review_caller();
 if c->>'class' is distinct from 'owner' then raise exception 'LEAVE.FORBIDDEN: 只有老闆可以設定政策'; end if;
 select * into old from public.leave_review_policy where op_id=p_op;
 if found then
   if old.settings=p_settings and old.reason=p_reason and old.test_fixture=p_test_fixture then return jsonb_build_object('replayed',true,'version',old.version); end if;
   raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同的政策內容';
 end if;
 select coalesce(max(version),0)+1 into v_ver from public.leave_review_policy;
 insert into public.leave_review_policy(version,op_id,settings,test_fixture,reason,actor_id) values(v_ver,p_op,p_settings,p_test_fixture,p_reason,c->>'id');
 return jsonb_build_object('replayed',false,'version',v_ver);
end $$;


--
-- Name: fn_leave_review_policy_valid(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_policy_valid(s jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    AS $_$
declare k text; v jsonb;
begin
 if s is null or jsonb_typeof(s)<>'object' then return false; end if;
 for k,v in select key,value from jsonb_each(s) loop
   if k='month_close_required' then if jsonb_typeof(v)<>'boolean' then return false; end if;
   elsif k='prep_roles' then if jsonb_typeof(v)<>'string' or (v#>>'{}') not in ('owner_only','owner_and_admin') then return false; end if;
   elsif k='snapshot_ttl_hours' then
     if jsonb_typeof(v)='number' then if (v#>>'{}')!~'^[0-9]+$' or (v#>>'{}')::numeric<1 or (v#>>'{}')::numeric>8760 then return false; end if;
     elsif jsonb_typeof(v)='string' then if (v#>>'{}')<>'none' then return false; end if;
     else return false; end if;
   else return false; end if;
 end loop;
 return true;
end $_$;


--
-- Name: fn_leave_review_preview(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_preview(p_op text, p_scope jsonb) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select public.fn_leave_review_preview_core(p_op,p_scope,public.fn_leave_today()) $$;


--
-- Name: fn_leave_review_preview_core(text, jsonb, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_preview_core(p_op text, p_scope jsonb, p_clock date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $_$
declare c jsonb; v_cls text; pol jsonb; v_kind text; v_key text; v_through date; v_from date; v_to date; v_emps text[]; v_k text; e text; v_params jsonb; v_hash text; old public.leave_confirm_snapshots%rowtype;
        v_elig jsonb; v_aud jsonb; v_emp_info jsonb:='[]'::jsonb; v_ok_emps text[]:='{}'; v_excl_emps jsonb:='[]'::jsonb; v_excl_lines jsonb:='[]'::jsonb; v_items jsonb:='[]'::jsonb;
        r record; v_net numeric; v_alloc jsonb; v_flags jsonb; v_future int:=0; v_conf int:=0; v_header jsonb; v_core jsonb; v_id text; v_total numeric:=0; v_n int:=0; v_role text; v_month text; v_year int; v_ms date;
begin
 if p_op is null or length(p_op) not between 8 and 200 or p_scope is null or jsonb_typeof(p_scope)<>'object' or p_clock is null then raise exception 'LEAVE.BAD_ARGS'; end if;
 for v_k in select jsonb_object_keys(p_scope) loop
   if v_k not in ('kind','month','year','through','emps') then raise exception 'LEAVE.BAD_ARGS: 不認得的範圍欄位 %',v_k; end if;
 end loop;
 v_kind:=p_scope->>'kind';
 if v_kind not in ('month','history') then raise exception 'LEAVE.BAD_ARGS: kind 必須是 month 或 history'; end if;
 if jsonb_typeof(p_scope->'emps') is distinct from 'array' or jsonb_array_length(p_scope->'emps') not between 1 and 50 then raise exception 'LEAVE.BAD_ARGS: emps 必須是 1～50 位員工的明確清單（不接受全部）'; end if;
 if exists(select 1 from jsonb_array_elements(p_scope->'emps') x where jsonb_typeof(x)<>'string') then raise exception 'LEAVE.BAD_ARGS: emps 元素必須是字串'; end if;
 select array_agg(distinct x collate "C" order by x collate "C") into v_emps from jsonb_array_elements_text(p_scope->'emps') x;
 if cardinality(v_emps)<>jsonb_array_length(p_scope->'emps') then raise exception 'LEAVE.BAD_ARGS: emps 不可重複'; end if;
 if v_kind='month' then
   if (p_scope ? 'year') or (p_scope ? 'through') or (p_scope->>'month') is null or (p_scope->>'month')!~'^\d{4}-(0[1-9]|1[0-2])$' then raise exception 'LEAVE.BAD_ARGS: month 範圍需為 {kind,month:YYYY-MM,emps}'; end if;
   v_month:=p_scope->>'month'; v_ms:=(v_month||'-01')::date; v_from:=v_ms; v_to:=(v_ms+interval '1 month')::date-1; v_key:=v_month;
 else
   if (p_scope ? 'month') or (p_scope->>'year') is null or (p_scope->>'year')!~'^\d{4}$' or (p_scope->>'through') is null or (p_scope->>'through')!~'^\d{4}-\d{2}-\d{2}$' then raise exception 'LEAVE.BAD_ARGS: history 範圍需為 {kind,year,through,emps}'; end if;
   v_year:=(p_scope->>'year')::int; v_through:=(p_scope->>'through')::date;
   if extract(year from v_through)::int<>v_year or v_through>p_clock then raise exception 'LEAVE.BAD_ARGS: through 必須在 year 內且不得晚於今天'; end if;
   v_from:=make_date(v_year,1,1); v_to:=v_through; v_key:=v_year::text||'-history';
 end if;
 -- ① 身分分類（鎖前）：非在職管理員／核准人一律 FORBIDDEN（含員工本人）
 c:=public.fn_leave_review_caller(); v_cls:=c->>'class';
 if v_cls not in ('owner','admin') then raise exception 'LEAVE.FORBIDDEN: 只有老闆或（政策允許的）管理員可以預備快照'; end if;
 -- ② 政策完整性（缺漏＝POLICY_UNSET）
 pol:=public.fn_leave_review_policy_get(v_kind='month');
 if v_cls='admin' and (pol->'settings'->>'prep_roles')<>'owner_and_admin' then raise exception 'LEAVE.FORBIDDEN: 目前政策只允許老闆預備快照'; end if;
 if v_kind='month' and (pol->'settings'->>'month_close_required')='true' and p_clock<=v_to then raise exception 'LEAVE.MONTH_NOT_CLOSED: 政策要求該月結束後才能預備（%）',v_month; end if;
 if v_kind='month' then v_through:=least(v_to,p_clock); end if;
 -- ③ 鎖（沿既有鎖序）：lock_op → 員工依 id 排序 → 鎖後重驗身分與政策
 perform public.fn_leave_lock_op(p_op);
 foreach e in array v_emps loop perform public.fn_leave_lock_emp(e); end loop;
 c:=public.fn_leave_review_caller(); if c->>'class' is distinct from v_cls then raise exception 'LEAVE.FORBIDDEN: 鎖後身分已改變'; end if;
 if (public.fn_leave_review_policy_get(v_kind='month')->>'version')::int<>(pol->>'version')::int then raise exception 'LEAVE.POLICY_CHANGED: 預備途中政策版本已改變，請重試'; end if;
 v_role:=case v_cls when 'owner' then 'owner' else 'admin_prep' end;
 v_params:=jsonb_build_object('kind',v_kind,'key',v_key,'through',v_through,'emps',to_jsonb(v_emps));
 v_hash:=md5(v_params::text);
 select * into old from public.leave_confirm_snapshots where op_id=p_op;
 if found then
   if old.params_hash=v_hash then return public.fn_leave_review_view_core(old.id)||jsonb_build_object('replayed',true); end if;
   raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同的預備範圍';
 end if;
 -- ④ 員工資格與對帳狀態（資訊；排除者逐一列出理由，不靜默略過）
 foreach e in array v_emps loop
   if not exists(select 1 from public.employees where id=e) then raise exception 'LEAVE.BAD_ARGS: 找不到員工 %',e; end if;
   v_elig:=public.fn_leave_emp_eligible(e);
   if v_elig->>'state'<>'eligible' then
     v_excl_emps:=v_excl_emps||jsonb_build_array(jsonb_build_object('id',e,'reason',coalesce(v_elig->>'code',v_elig->>'state')));
     continue;
   end if;
   if (public.fn_leave_ledger_managed(e)->>'managed') is distinct from 'true' then
     v_excl_emps:=v_excl_emps||jsonb_build_array(jsonb_build_object('id',e,'reason','LEDGER_NOT_MANAGED:'||(public.fn_leave_ledger_managed(e)->>'reason')));
     continue;
   end if;
   v_ok_emps:=array_append(v_ok_emps,e);
   v_aud:=public.fn_leave_ledger_audit(e)->'dimensions';
   v_emp_info:=v_emp_info||jsonb_build_array(jsonb_build_object('id',e,'audit',jsonb_build_object('totals',v_aud->'totals'->>'ok','reserved',v_aud->'reserved'->>'ok','used',v_aud->'used'->>'ok','shortfall',v_aud->'shortfall'->>'ok')));
 end loop;
 -- ⑤ 逐列
 for r in select s.id,s.emp_id,s.date,s.leave_type,s.leave_hours from public.shifts s
           where s.emp_id=any(v_ok_emps) and s.leave_type='特休' and coalesce(s.leave_hours,0)>0 and s.date>=v_from and s.date<=v_to
           order by s.emp_id collate "C",s.id collate "C"
 loop
   if r.date>v_through then v_future:=v_future+1; continue; end if;
   if public.fn_leave_line_confirmed(r.id)>0 then v_conf:=v_conf+1; continue; end if;
   select coalesce(sum(case when kind='reserve' then hours else -hours end),0) into v_net from public.leave_ledger where line_ref=r.id and kind in ('reserve','release');
   if v_net=0 then v_excl_lines:=v_excl_lines||jsonb_build_array(jsonb_build_object('ref',r.id,'reason','no_ledger_reserve')); continue; end if;
   if v_net<>r.leave_hours then v_excl_lines:=v_excl_lines||jsonb_build_array(jsonb_build_object('ref',r.id,'reason','ledger_mismatch')); continue; end if;
   v_alloc:=public.fn_leave_line_alloc(r.id); v_flags:=public.fn_leave_line_flags(r.emp_id,r.date,r.id);
   v_items:=v_items||jsonb_build_array(jsonb_build_object('emp_id',r.emp_id,'line_ref',r.id,'line_date',r.date,'hours',r.leave_hours,'line_fp',public.fn_leave_line_fp(r.emp_id,r.date,r.leave_type,r.leave_hours),
            'alloc_fp',public.fn_leave_alloc_fp(v_alloc),'alloc',v_alloc,'flags_fp',public.fn_leave_flags_fp(v_flags),'flags',v_flags));
   v_total:=v_total+r.leave_hours; v_n:=v_n+1;
 end loop;
 v_core:=jsonb_build_object('emps',v_emp_info,'excluded_emps',v_excl_emps,'excluded_lines',v_excl_lines,'counts',jsonb_build_object('already_confirmed',v_conf,'future_dated',v_future));
 v_header:=jsonb_build_object('core',v_core,'scope',p_scope,'policy',jsonb_build_object('version',pol->'version','test_fixture',pol->'test_fixture'));
 v_id:='lcs-'||replace(gen_random_uuid()::text,'-','');
 insert into public.leave_confirm_snapshots(id,op_id,params_hash,scope_kind,scope_key,through_date,clock_date,header,row_count,total_hours,snapshot_hash,policy_version,policy_test_fixture,policy_settings,created_by,created_by_role)
   values(v_id,p_op,v_hash,v_kind,v_key,v_through,p_clock,v_header,v_n,v_total,public.fn_leave_review_hash(v_kind,v_key,v_through,(pol->>'version')::int,v_core,v_items),(pol->>'version')::int,(pol->>'test_fixture')::boolean,pol->'settings',c->>'id',v_role);
 insert into public.leave_confirm_items(snapshot_id,line_ref,emp_id,line_date,hours,line_fp,alloc,alloc_fp,flags,flags_fp)
   select v_id,i->>'line_ref',i->>'emp_id',(i->>'line_date')::date,(i->>'hours')::numeric,i->>'line_fp',i->'alloc',i->>'alloc_fp',i->'flags',i->>'flags_fp' from jsonb_array_elements(v_items) i;
 return public.fn_leave_review_view_core(v_id)||jsonb_build_object('replayed',false);
end $_$;


--
-- Name: fn_leave_review_view(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_view(p_snapshot text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare c jsonb; pol jsonb; v jsonb;
begin
 c:=public.fn_leave_review_caller();
 if c->>'class' not in ('owner','admin') then raise exception 'LEAVE.FORBIDDEN: 只有老闆或（政策允許的）管理員可以檢視快照'; end if;
 if c->>'class'='admin' then
   pol:=public.fn_leave_review_policy_get(false);
   if (pol->'settings'->>'prep_roles')<>'owner_and_admin' then raise exception 'LEAVE.FORBIDDEN: 目前政策只允許老闆檢視快照'; end if;
 end if;
 v:=public.fn_leave_review_view_core(p_snapshot);
 if v is null then raise exception 'LEAVE.SNAPSHOT_NOT_FOUND: 找不到快照'; end if;
 return v;
end $$;


--
-- Name: fn_leave_review_view_core(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_review_view_core(p_id text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select jsonb_build_object('snapshot',jsonb_build_object('id',s.id,'hash',s.snapshot_hash,'kind',s.scope_kind,'key',s.scope_key,'through',s.through_date,'row_count',s.row_count,'total_hours',s.total_hours,
          'policy_version',s.policy_version,'policy_test_fixture',s.policy_test_fixture,'created_by_role',s.created_by_role,'header',s.header),
   'items',coalesce((select jsonb_agg(jsonb_build_object('emp_id',i.emp_id,'line_ref',i.line_ref,'line_date',i.line_date,'hours',i.hours,'line_fp',i.line_fp,'alloc_fp',i.alloc_fp,'alloc',i.alloc,'flags_fp',i.flags_fp,'flags',i.flags)
          order by i.emp_id collate "C",i.line_ref collate "C") from public.leave_confirm_items i where i.snapshot_id=s.id),'[]'::jsonb))
   from public.leave_confirm_snapshots s where s.id=p_id $$;


--
-- Name: fn_leave_settle(text, text, integer, text, numeric, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_settle(p_op_id text, p_emp_id text, p_year integer, p_disposition text, p_hourly numeric, p_hourly_source text, p_basis jsonb) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select public.fn_leave_settle_v2_core(p_op_id,p_emp_id,p_year,p_disposition,p_hourly,p_hourly_source,p_basis,null::timestamptz) $$;


--
-- Name: fn_leave_settle_v2_core(text, text, integer, text, numeric, text, jsonb, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_settle_v2_core(p_op_id text, p_emp_id text, p_year integer, p_disposition text, p_hourly numeric, p_hourly_source text, p_basis jsonb, p_clock timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
declare actor text;actor_name text;person public.employees%rowtype;app public.leave_settlement_approvals%rowtype;old public.leave_account_audit%rowtype;
 req jsonb;ctx jsonb;expectation jsonb;now_at timestamptz;ident text;source_row public.leave_sources%rowtype;rows jsonb:='[]';ops text[]:='{}';part jsonb;result jsonb;
 pre jsonb;post jsonb;res jsonb;src_snapshot jsonb:='[]';rem numeric;rate numeric;action text;mode_value text;carry_in numeric;earned_in numeric;used numeric;carry_rem numeric;earned_rem numeric;forward numeric;cash_hours numeric;amount numeric;offset_n int:=0;operation text;previous_ctx text;sync_result jsonb;
begin
 actor:=public.fn_leave_financial_lock(p_op_id,p_emp_id);
 if p_year is null or p_year not between 2026 and 2200 or public.fn_leave_finite(p_hourly) is not true or p_hourly<0 or p_hourly>1000000 then raise exception 'LEAVE.BAD_ARGS';end if;
 if jsonb_typeof(p_basis) is distinct from 'object' or not(p_basis ?& array['approval_id','ledger_rev','basis_hash']) or (p_basis-array['approval_id','ledger_rev','basis_hash'])<>'{}'::jsonb then raise exception 'LEAVE.NEW_CLIENT_REQUIRED: approval_id,ledger_rev,basis_hash required';end if;
 req:=jsonb_build_object('version','leave-ledger-v2','emp',p_emp_id,'year',p_year,'disposition',p_disposition,'hourly',trim_scale(p_hourly),'hourly_source',p_hourly_source,'basis',p_basis);
 select * into old from public.leave_account_audit where op_id=p_op_id;
 if found then
  if old.kind='settle' and old.params=req then return old.result||jsonb_build_object('replayed',true);end if;
  raise exception 'LEAVE.OP_CONFLICT';
 end if;
 select mode into mode_value from public.leave_ledger_mode;
 perform public.fn_leave_assert_ledger_managed(p_emp_id);
 if mode_value is distinct from 'on' then raise exception 'LEAVE.LEDGER_NOT_ON';end if;
 if p_hourly_source is distinct from 'owner_documented' then raise exception 'LEAVE.BAD_BASIS';end if;
 select * into app from public.leave_settlement_approvals where id=p_basis->>'approval_id';
 if not found then raise exception 'LEAVE.APPROVAL_MISSING';end if;
 if app.emp_id is distinct from p_emp_id or app.year is distinct from p_year or app.hourly is distinct from p_hourly or app.hourly_source is distinct from p_hourly_source then raise exception 'LEAVE.APPROVAL_MISMATCH';end if;
 now_at:=coalesce(p_clock,clock_timestamp());
 ctx:=public.fn_leave_approval_context_core(p_emp_id,p_year,p_hourly,p_hourly_source,app.basis_ref,now_at);
 if (ctx->>'ready') is distinct from 'true' then raise exception using message='LEAVE.SETTLE_BLOCKED',detail=(ctx->'problems')::text;end if;
 if p_disposition is distinct from ctx#>>'{choice,disposition}' then raise exception 'LEAVE.CHOICE_MISMATCH';end if;
 expectation:=jsonb_build_object('ledger_rev',p_basis->'ledger_rev','basis_hash',p_basis->'basis_hash');
 perform public.fn_leave_approval_take_core(app.id,p_op_id,expectation,now_at);
 select * into person from public.employees where id=p_emp_id;
 select name into actor_name from public.employees where id=actor;
 ident:='lvst-'||replace(gen_random_uuid()::text,'-','');carry_in:=person.al_carry_hours;earned_in:=person.al_earned_hours;
 carry_rem:=(ctx->>'carry_remaining')::numeric;earned_rem:=(ctx->>'earned_remaining')::numeric;
 forward:=case when p_disposition='carry' then earned_rem else 0 end;cash_hours:=carry_rem+case when p_disposition='cash' then earned_rem else 0 end;amount:=(ctx->>'cashout_amount')::numeric;
 select coalesce(sum(case when kind='consume' then hours when kind='unconsume' then -hours else 0 end),0) into used from public.leave_ledger where emp_id=p_emp_id and extract(year from line_date)::int=p_year;
 for source_row in select * from public.leave_sources where emp_id=p_emp_id and ((kind='earned' and source_year=p_year) or (kind='carried' and source_year=p_year-1) or kind='legacy') order by id collate "C" loop
  rem:=public.fn_leave_src_available(source_row.id);rate:=case when source_row.kind='earned' then p_hourly else public.fn_leave_source_basis_effective(source_row.id) end;
  if rem<0 or public.fn_leave_source_closed(source_row.id) then raise exception 'LEAVE.SOURCE_STATE_INVALID';end if;
  action:=case when rem=0 then 'empty' when source_row.kind='earned' and p_disposition='carry' then 'carry' else 'cash' end;
  if rem>0 and (source_row.kind='legacy' or (source_row.kind='carried' and (public.fn_leave_finite(rate) is not true or rate<=0))) then raise exception 'LEAVE.SOURCE_BASIS_UNCONFIRMED';end if;
  src_snapshot:=src_snapshot||jsonb_build_array(jsonb_build_object('source',source_row.id,'kind',source_row.kind,'source_year',source_row.source_year,'granted',public.fn_leave_src_total(source_row.id),'remaining',rem,'action',action,'rate',rate));
  if rem>0 then rows:=rows||jsonb_build_array(jsonb_build_object('kind',case when action='carry' then 'carry_forward' else 'cash_out' end,'source',source_row.id,'hours',rem,'basis_hourly',rate,'origin_ref',ident));end if;
 end loop;
 while offset_n<jsonb_array_length(rows) loop
  select jsonb_agg(elem order by ord) into part from jsonb_array_elements(rows) with ordinality z(elem,ord) where ord>offset_n and ord<=offset_n+200;
  operation:='set-'||md5(p_op_id||'|'||offset_n::text);
  perform public.fn_leave_ledger_post_batch(operation,p_emp_id,'settlement','年度結算（已核准）',part);ops:=ops||operation;offset_n:=offset_n+200;
 end loop;
 pre:=jsonb_build_object('al_carry_hours',carry_in,'al_earned_hours',earned_in,'al_settled_year',person.al_settled_year,'al_account_year',person.al_account_year);
 post:=jsonb_build_object('al_carry_hours',forward,'al_earned_hours',0,'al_settled_year',p_year,'al_account_year',person.al_account_year);
 insert into public.leave_settlements(id,emp_id,year,carry_hours,earned_hours,used_hours,cashout_hours,carryover_hours,settled_date,operator,carry_remain,earned_remain,earned_disposition,cashout_hourly,cashout_amount,hourly_source,basis,op_id,actor_id,rule_version,pre_state,post_state,source_snapshot)
 values(ident,p_emp_id,p_year,carry_in,earned_in,used,cash_hours,forward,(now_at at time zone 'Asia/Taipei')::date,actor_name,carry_rem,earned_rem,p_disposition,p_hourly,amount,p_hourly_source,ctx||jsonb_build_object('approval_id',app.id),p_op_id,actor,'leave-ledger-v2',pre,post,src_snapshot);
 insert into public.leave_source_closures(source_id,emp_id,year,settlement_id,approval_id,action,remaining,closed_at)
 select elem->>'source',p_emp_id,p_year,ident,app.id,elem->>'action',(elem->>'remaining')::numeric,now_at from jsonb_array_elements(src_snapshot) elem;
 previous_ctx:=coalesce(current_setting('yugym.leave_ctx',true),'');perform set_config('yugym.leave_ctx','1',true);
 update public.employees set al_carry_hours=forward,al_earned_hours=0,al_settled_year=p_year where id=p_emp_id;
 perform set_config('yugym.leave_ctx',previous_ctx,true);
 sync_result:=public.fn_leave_ledger_sync(p_emp_id);
 if sync_result->>'status' not in ('synced','noop') then raise exception 'LEAVE.POST_SETTLE_SYNC_FAILED';end if;
 if (public.fn_leave_ledger_audit(p_emp_id)->>'ok') is distinct from 'true' then raise exception 'LEAVE.POST_SETTLE_AUDIT_FAILED';end if;
 res:=jsonb_build_object('ok',true,'settlement_id',ident,'emp_id',p_emp_id,'year',p_year,'next_year',p_year+1,'carry_in',carry_in,'earned_granted',earned_in,'used',used,'carry_remain',carry_rem,'earned_remain',earned_rem,'disposition',p_disposition,'carry_forward',forward,'cashout_hours',cash_hours,'hourly',p_hourly,'amount',amount,'account_after',post,'approval_id',app.id,'ledger_ops',to_jsonb(ops),'source_snapshot',src_snapshot);
 insert into public.leave_account_audit(id,op_id,kind,emp_id,year,params,result,before,after,actor_id,actor_name)
 values('lac-'||replace(gen_random_uuid()::text,'-',''),p_op_id,'settle',p_emp_id,p_year,req,res,pre,post,actor,actor_name);
 return res||jsonb_build_object('replayed',false);
end $$;


--
-- Name: fn_leave_shift_apply(text[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_shift_apply(p_pairs text[]) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare r record; v_last text := null; v_emp text;
begin
  for r in select split_part(x,'|',1) as emp, split_part(x,'|',2)::int as yr
             from (select distinct unnest(p_pairs) as x) u order by 1, 2
  loop
    if v_last is distinct from r.emp then perform public.fn_leave_lock_emp(r.emp); v_last := r.emp; end if;
    if exists (select 1 from public.employees e where e.id = r.emp and e.al_settled_year is not null and e.al_settled_year >= r.yr)
       or exists (select 1 from public.leave_settlements l where l.emp_id = r.emp and l.year = r.yr) then
      raise exception 'LEAVE.YEAR_CLOSED: 員工 % 的 % 年度特休已結算封存，不能新增、修改或刪除該年度的特休排班', r.emp, r.yr;
    end if;
  end loop;
  -- B2 守門段（不可停用）：帳本有 consume（已確認使用）事實的員工，其已確認列不得被修改／刪除；與 mode、範圍、同步 hook 無關
  for v_emp in select distinct u.e from (select split_part(x,'|',1) as e from unnest(p_pairs) x) u
                where exists (select 1 from public.leave_ledger l where l.emp_id = u.e and l.kind = 'consume') order by 1
  loop
    perform public.fn_leave_confirmed_guard(v_emp);
  end loop;
  -- B2 同步段（可停用）：只處理 leave_ledger_scope 內的員工
  for v_emp in select distinct u.e from (select split_part(x,'|',1) as e from unnest(p_pairs) x) u
                where exists (select 1 from public.leave_ledger_scope s where s.emp_id = u.e) order by 1
  loop
    perform public.fn_leave_ledger_hook(v_emp, 'shift');
  end loop;
end $$;


--
-- Name: fn_leave_shift_guard_del(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_shift_guard_del() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  perform public.fn_leave_shift_apply(coalesce((select array_agg(distinct s.emp_id || '|' || extract(year from s.date)::int)
                                                  from ot s where s.leave_type = '特休'), '{}'));
  return null;
end $$;


--
-- Name: fn_leave_shift_guard_ins(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_shift_guard_ins() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  perform public.fn_leave_shift_apply(coalesce((select array_agg(distinct s.emp_id || '|' || extract(year from s.date)::int)
                                                  from nt s where s.leave_type = '特休'), '{}'));
  return null;
end $$;


--
-- Name: fn_leave_shift_guard_trunc(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_shift_guard_trunc() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  if exists (select 1 from public.leave_settlements) or exists (select 1 from public.employees e where e.al_settled_year is not null) then
    raise exception 'LEAVE.YEAR_CLOSED: 已有特休結算封存的年度，不能清空排班表（TRUNCATE）';
  end if;
  return null;
end $$;


--
-- Name: fn_leave_shift_guard_upd(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_shift_guard_upd() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare v text[];
begin
  select coalesce(array_agg(distinct p), '{}') into v from (
    select o.emp_id || '|' || extract(year from o.date)::int as p
      from ot o join nt n on n.id = o.id
     where (o.leave_type = '特休' or n.leave_type = '特休')
       and (o.emp_id, o.date, o.leave_type, o.leave_hours) is distinct from (n.emp_id, n.date, n.leave_type, n.leave_hours)
       and o.leave_type = '特休'
    union
    select n.emp_id || '|' || extract(year from n.date)::int
      from ot o join nt n on n.id = o.id
     where (o.leave_type = '特休' or n.leave_type = '特休')
       and (o.emp_id, o.date, o.leave_type, o.leave_hours) is distinct from (n.emp_id, n.date, n.leave_type, n.leave_hours)
       and n.leave_type = '特休'
    union
    -- 主鍵被改（OLD／NEW 以 id 配不上）：視為「舊列刪除＋新列新增」，原員工年度與新員工年度都要檢查
    select o.emp_id || '|' || extract(year from o.date)::int from ot o
     where o.leave_type = '特休' and not exists (select 1 from nt n where n.id = o.id)
    union
    select n.emp_id || '|' || extract(year from n.date)::int from nt n
     where n.leave_type = '特休' and not exists (select 1 from ot o where o.id = n.id)
  ) z;
  perform public.fn_leave_shift_apply(v);
  return null;
end $$;


--
-- Name: fn_leave_source_balance(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_source_balance(p_emp text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 with a as (
   select s.id,s.kind,s.source_year,s.granted_hours,s.basis_status,public.fn_leave_source_basis_effective(s.id) as basis_hourly,s.basis_hourly as basis_original,public.fn_leave_source_basis_version(s.id) as basis_version,s.basis_ref,public.fn_leave_src_window(s.id) as w,
     coalesce(sum(case when l.kind='adjust_up' then l.hours else 0 end),0) as up,
     coalesce(sum(case when l.kind='adjust_down' then l.hours else 0 end),0) as dn,
     coalesce(sum(case when l.kind='reserve' then l.hours when l.kind='release' then -l.hours when l.kind='consume' then -l.hours when l.kind='unconsume' then l.hours else 0 end),0) as ro,
     coalesce(sum(case when l.kind='consume' then l.hours when l.kind='unconsume' then -l.hours else 0 end),0) as used,
     coalesce(sum(case when l.kind='cash_out' then l.hours else 0 end),0) as co,
     coalesce(sum(case when l.kind='carry_forward' then l.hours else 0 end),0) as cf,
     coalesce(sum(case when l.kind='expire' then l.hours else 0 end),0) as ex,
     coalesce(sum(case when l.kind='reserve' then l.hours when l.kind='release' then -l.hours when l.kind in ('cash_out','carry_forward','expire') then l.hours else 0 end),0) as taken
   from public.leave_sources s left join public.leave_ledger l on l.source_id=s.id where s.emp_id=p_emp group by s.id),
 b as (
   select a.*, a.granted_hours+a.up-a.dn-a.taken as avail,
     exists(select 1 from public.leave_source_verifications v where v.source_id=a.id) as ver,
     case when a.kind='legacy' and not exists(select 1 from public.leave_source_verifications v where v.source_id=a.id) then 'unverified'
          when a.basis_ref->>'employee_state' is not null and a.basis_ref->>'employee_state'<>'eligible' then 'transcribed_ineligible' else 'ok' end as rs
   from a)
 select jsonb_build_object('sources',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'kind',b.kind,'source_year',b.source_year,'granted',b.granted_hours,
     'adjusted_up',b.up,'adjusted_down',b.dn,'adjusted',b.up-b.dn,'reserved_open',b.ro,'used',b.used,'cash_out',b.co,'carry_forward',b.cf,'expired',b.ex,'available',b.avail,
     'usable_from',b.w->>'from','usable_until',b.w->>'until','window_confirmed',(b.w->>'confirmed')::boolean,
     'usable_hours',case when (b.w->>'confirmed')::boolean then b.avail else 0 end,
     'basis_status',b.basis_status,'basis_hourly',b.basis_hourly,'basis_original',b.basis_original,'basis_version',b.basis_version,'verified',(b.kind<>'legacy' and b.basis_status='verified') or b.ver,
     'reconcile_status',b.rs,'blocks_settlement',(b.rs<>'ok' and (b.avail>0 or b.ro>0)))
     order by case b.kind when 'legacy' then 0 when 'carried' then 1 else 2 end, b.source_year nulls first, b.id collate "C") from b),'[]'::jsonb),
   'pending_hours',coalesce((select sum(case when l.kind='reserve' then l.hours else -l.hours end) from public.leave_ledger l where l.emp_id=p_emp and l.source_id is null),0))
$$;


--
-- Name: fn_leave_source_basis_effective(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_source_basis_effective(p_source text) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select coalesce((select v.basis_hourly from public.leave_source_basis_versions v where v.source_id=p_source order by v.version desc limit 1),(select s.basis_hourly from public.leave_sources s where s.id=p_source)) $$;


--
-- Name: fn_leave_source_basis_version(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_source_basis_version(p_source text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select coalesce((select max(v.version) from public.leave_source_basis_versions v where v.source_id=p_source),0) $$;


--
-- Name: fn_leave_source_closed(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_source_closed(p_source text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
 select exists(select 1 from public.leave_source_closures where source_id=p_source) or exists(select 1 from public.leave_ledger where source_id=p_source and kind in ('cash_out','carry_forward','expire')) $$;


--
-- Name: fn_leave_source_view(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_source_view(p_emp text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare actor text:=public.fn_leave_choice_self(); target text; b jsonb;
begin
 target:=coalesce(p_emp,actor);
 if target<>actor then perform public.fn_leave_assert_admin(); end if;
 b:=public.fn_leave_source_balance(target);
 return jsonb_build_object('employee',target,'sources',coalesce((select jsonb_agg(jsonb_build_object('id',x->>'id','kind',x->>'kind','source_year',x->'source_year',
   'granted',x->'granted','adjusted',x->'adjusted','reserved_open',x->'reserved_open','used',x->'used','available',x->'available','usable_hours',x->'usable_hours',
   'usable_from',x->'usable_from','usable_until',x->'usable_until','window_confirmed',x->'window_confirmed','basis_status',x->>'basis_status','basis_hourly',x->'basis_hourly',
   'verified',x->'verified','reconcile_status',x->>'reconcile_status','blocks_settlement',x->'blocks_settlement')) from jsonb_array_elements(b->'sources') x),'[]'::jsonb),
   'pending_hours',b->'pending_hours');
end $$;


--
-- Name: fn_leave_sources_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_sources_guard() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
 perform public.fn_leave_lock_emp(new.emp_id);
 if new.kind='carried' and (coalesce(current_setting('yugym.ledger_ctx',true),'')<>'1' or current_user in ('anon','authenticated','service_role','authenticator')) then
   raise exception 'LEAVE.CARRY_VIA_LEDGER: 遞延來源只能由 carry_forward 分錄建立';
 end if;
 return new;
end $$;


--
-- Name: fn_leave_src_available(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_src_available(p_source text) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select s.granted_hours
  + coalesce((select sum(case when l.kind='adjust_up' then l.hours when l.kind='adjust_down' then -l.hours else 0 end) from public.leave_ledger l where l.source_id=s.id),0)
  - coalesce((select sum(case when l.kind='reserve' then l.hours when l.kind='release' then -l.hours else 0 end) from public.leave_ledger l where l.source_id=s.id),0)
  - coalesce((select sum(l.hours) from public.leave_ledger l where l.source_id=s.id and l.kind in ('cash_out','carry_forward','expire')),0)
 from public.leave_sources s where s.id=p_source $$;


--
-- Name: fn_leave_src_check(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_src_check(p_emp text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare v jsonb:='[]'::jsonb; x record;
begin
 for x in select s.id from public.leave_sources s where s.emp_id=p_emp and public.fn_leave_src_available(s.id)<0 loop v:=v||jsonb_build_array('NEGATIVE_AVAILABLE:'||x.id); end loop;
 for x in select r.id from public.leave_ledger r where r.emp_id=p_emp and r.kind='reserve' and
   coalesce((select sum(y.hours) from public.leave_ledger y where y.reverses=r.id and y.kind in ('release','consume')),0)
   - coalesce((select sum(u.hours) from public.leave_ledger u where u.kind='unconsume' and u.reverses in (select c.id from public.leave_ledger c where c.kind='consume' and c.reverses=r.id)),0) > r.hours loop
   v:=v||jsonb_build_array('OVER_REVERSED_RESERVE:'||x.id); end loop;
 for x in select c.id from public.leave_ledger c where c.emp_id=p_emp and c.kind='consume' and
   coalesce((select sum(u.hours) from public.leave_ledger u where u.reverses=c.id and u.kind='unconsume'),0)>c.hours loop v:=v||jsonb_build_array('OVER_REVERSED_CONSUME:'||x.id); end loop;
 for x in select l.id from public.leave_ledger l join public.leave_sources s on s.id=l.source_id where l.emp_id=p_emp and l.kind='carry_forward' and s.kind<>'earned' loop v:=v||jsonb_build_array('RECARRY:'||x.id); end loop;
 return jsonb_build_object('ok',jsonb_array_length(v)=0,'violations',v);
end $$;


--
-- Name: fn_leave_src_create(text, text, text, integer, numeric, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_src_create(p_op text, p_emp text, p_kind text, p_year integer, p_hours numeric, p_origin text, p_origin_ref text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare prev public.leave_sources%rowtype; v_id text; v_actor text:=public.current_employee_id();
begin
 if p_hours is not null and public.fn_leave_finite(p_hours) and p_hours<>round(p_hours,2) then raise exception 'LEAVE.BAD_PRECISION: 小時最多 2 位小數（收到 %）；不進位',p_hours; end if;
 if p_op is null or length(p_op) not between 8 and 200 or p_emp is null or p_kind not in ('earned','legacy') or p_year is null or p_year not between 2000 and 9998
    or not public.fn_leave_hours_ok(p_hours) or p_hours<0 or p_origin not in ('adjust','backfill') then raise exception 'LEAVE.BAD_ARGS'; end if;
 perform public.fn_leave_lock_op(p_op); perform public.fn_leave_lock_emp(p_emp);
 select * into prev from public.leave_sources where op_id=p_op;
 if found then
   if prev.emp_id<>p_emp or prev.kind<>p_kind or prev.granted_hours<>p_hours or prev.origin<>p_origin or prev.origin_ref is distinct from p_origin_ref
      or (p_kind='earned' and (prev.usable_from is distinct from make_date(p_year,1,1) or prev.usable_until is distinct from make_date(p_year,12,31)))
      or (p_kind='legacy' and (prev.usable_from is not null or (prev.basis_ref->>'account_year')::int is distinct from p_year)) then
     raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同參數';
   end if;
   return jsonb_build_object('replayed',true,'id',prev.id);
 end if;
 if public.fn_leave_emp_eligible(p_emp)->>'state' is distinct from 'eligible' then raise exception 'LEAVE.NOT_APPLICABLE'; end if;
 v_id:='lvs-'||replace(gen_random_uuid()::text,'-','');
 if p_kind='earned' then
   insert into public.leave_sources(id,emp_id,kind,source_year,granted_hours,usable_from,usable_until,origin,origin_ref,basis_hourly,basis_status,basis_ref,op_id,actor_id)
   values(v_id,p_emp,'earned',p_year,p_hours,make_date(p_year,1,1),make_date(p_year,12,31),p_origin,p_origin_ref,null,'pending',null,p_op,v_actor);
 else
   insert into public.leave_sources(id,emp_id,kind,source_year,granted_hours,usable_from,usable_until,origin,origin_ref,basis_hourly,basis_status,basis_ref,op_id,actor_id)
   values(v_id,p_emp,'legacy',null,p_hours,null,null,p_origin,p_origin_ref,null,'unknown',jsonb_build_object('account_year',p_year,'window','unconfirmed'),p_op,v_actor);
 end if;
 return jsonb_build_object('replayed',false,'id',v_id);
end $$;


--
-- Name: fn_leave_src_create_hist(text, text, text, integer, numeric, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_src_create_hist(p_op text, p_emp text, p_kind text, p_year integer, p_hours numeric, p_run text, p_note jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare prev public.leave_sources%rowtype; v_id text; v_actor text:=public.current_employee_id(); v_el jsonb; v_ref jsonb;
begin
 if p_hours is not null and public.fn_leave_finite(p_hours) and p_hours<>round(p_hours,2) then raise exception 'LEAVE.BAD_PRECISION: 小時最多 2 位小數（收到 %）；不進位',p_hours; end if;
 if p_op is null or length(p_op) not between 8 and 200 or p_emp is null or p_kind not in ('earned','legacy') or p_year is null or p_year not between 2000 and 9998
    or not public.fn_leave_hours_ok(p_hours) or p_hours<0 or p_run is null or length(btrim(p_run))=0 then raise exception 'LEAVE.BAD_ARGS'; end if;
 perform public.fn_leave_lock_op(p_op); perform public.fn_leave_lock_emp(p_emp);
 select * into prev from public.leave_sources where op_id=p_op;
 if found then
   if prev.emp_id<>p_emp or prev.kind<>p_kind or prev.granted_hours<>p_hours or prev.origin<>'backfill' or prev.basis_ref->>'run' is distinct from p_run
      or (p_kind='earned' and prev.source_year is distinct from p_year) or (p_kind='legacy' and (prev.basis_ref->>'account_year')::int is distinct from p_year) then
     raise exception 'LEAVE.OP_CONFLICT: 同操作碼已用在不同參數';
   end if;
   return jsonb_build_object('replayed',true,'id',prev.id);
 end if;
 if not exists(select 1 from public.employees where id=p_emp) then raise exception 'LEAVE.NOT_FOUND: 找不到員工'; end if;
 v_el:=public.fn_leave_emp_eligible(p_emp);
 v_ref:=jsonb_build_object('transcribed',true,'run',p_run,'employee_state',v_el->>'state','rule',v_el->>'rule','note',p_note,'account_year',p_year)
        || case when p_kind='legacy' then jsonb_build_object('window','unconfirmed') else '{}'::jsonb end;
 v_id:='lvs-'||replace(gen_random_uuid()::text,'-','');
 if p_kind='earned' then
   insert into public.leave_sources(id,emp_id,kind,source_year,granted_hours,usable_from,usable_until,origin,origin_ref,basis_hourly,basis_status,basis_ref,op_id,actor_id)
   values(v_id,p_emp,'earned',p_year,p_hours,make_date(p_year,1,1),make_date(p_year,12,31),'backfill',p_run,null,'pending',v_ref,p_op,v_actor);
 else
   insert into public.leave_sources(id,emp_id,kind,source_year,granted_hours,usable_from,usable_until,origin,origin_ref,basis_hourly,basis_status,basis_ref,op_id,actor_id)
   values(v_id,p_emp,'legacy',null,p_hours,null,null,'backfill',p_run,null,'unknown',v_ref,p_op,v_actor);
 end if;
 return jsonb_build_object('replayed',false,'id',v_id,'employee_state',v_el->>'state');
end $$;


--
-- Name: fn_leave_src_total(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_src_total(p_source text) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select s.granted_hours+coalesce((select sum(case when l.kind='adjust_up' then l.hours when l.kind='adjust_down' then -l.hours else 0 end) from public.leave_ledger l where l.source_id=s.id),0)
 from public.leave_sources s where s.id=p_source $$;


--
-- Name: fn_leave_src_window(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_src_window(p_source text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
 select case when s.kind='legacy' then
   coalesce((select jsonb_build_object('from',make_date(v.source_year+1,1,1),'until',make_date(v.source_year+1,12,31),'confirmed',true)
               from public.leave_source_verifications v where v.source_id=s.id),
            jsonb_build_object('from',null,'until',null,'confirmed',false))
  else jsonb_build_object('from',s.usable_from,'until',s.usable_until,'confirmed',true) end
 from public.leave_sources s where s.id=p_source $$;


--
-- Name: fn_leave_static_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_static_guard() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
begin
  raise exception 'LEAVE.STATIC_TABLE: % 為靜態表，只能由受控 migration 維護', tg_table_name;
end $$;


--
-- Name: fn_leave_statutory_days(date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_statutory_days(p_hire date, p_today date) RETURNS integer
    LANGUAGE plpgsql IMMUTABLE
    AS $$
declare v_days integer; v_years integer;
begin
  if p_hire is null then return null; end if;
  v_days := greatest(0, p_today - p_hire);
  v_years := extract(year from p_today)::int - extract(year from p_hire)::int;
  if extract(month from p_today) < extract(month from p_hire)
     or (extract(month from p_today) = extract(month from p_hire) and extract(day from p_today) < extract(day from p_hire)) then
    v_years := v_years - 1;
  end if;
  v_years := greatest(0, v_years);
  if v_days < 182 then return 0; end if;
  if v_days < 365 then return 3; end if;
  if v_years < 2 then return 7; end if;
  if v_years < 3 then return 10; end if;
  if v_years < 5 then return 14; end if;
  if v_years < 10 then return 15; end if;
  return least(30, 15 + (v_years - 9));
end $$;


--
-- Name: fn_leave_today(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_today() RETURNS date
    LANGUAGE sql STABLE
    AS $$
  select (now() at time zone 'Asia/Taipei')::date $$;


--
-- Name: fn_leave_verif_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE OR REPLACE FUNCTION public.fn_leave_verif_guard() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
declare s public.leave_sources%rowtype;
begin
 select * into s from public.leave_sources where id=new.source_id;
 if not found or s.kind<>'legacy' then raise exception 'LEAVE.VERIFY_LEGACY_ONLY: 只能對舊結轉（legacy）來源補證據'; end if;
 return new;
end $$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: leave_approval_uses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_approval_uses (
    approval_id text NOT NULL,
    settlement_op text NOT NULL,
    actor text NOT NULL,
    used_at timestamp with time zone NOT NULL,
    CONSTRAINT leave_approval_uses_settlement_op_check CHECK (((length(settlement_op) >= 8) AND (length(settlement_op) <= 200)))
);


--
-- Name: leave_approvers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_approvers (
    auth_uid uuid NOT NULL,
    employee_id text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    evidence_ref text NOT NULL,
    verified_at timestamp with time zone NOT NULL
);


--
-- Name: leave_backfill_runs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_backfill_runs (
    run_id text NOT NULL,
    emp_id text NOT NULL,
    status text NOT NULL,
    snapshot jsonb NOT NULL,
    result jsonb,
    error_code text,
    error_msg text,
    source_ids text[] DEFAULT '{}'::text[] NOT NULL,
    batch_ops text[] DEFAULT '{}'::text[] NOT NULL,
    txid bigint DEFAULT txid_current() NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT leave_backfill_runs_run_id_check CHECK (((length(run_id) >= 8) AND (length(run_id) <= 200))),
    CONSTRAINT leave_backfill_runs_status_check CHECK ((status = ANY (ARRAY['completed'::text, 'noop'::text, 'pending_reconcile'::text, 'snapshot_changed'::text])))
);


--
-- Name: leave_choice_cases; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_choice_cases (
    id text NOT NULL,
    emp_id text NOT NULL,
    year integer NOT NULL,
    basis_revision text NOT NULL,
    revision integer DEFAULT 0 NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    effective_choice text,
    CONSTRAINT leave_choice_cases_check CHECK (((status = 'submitted'::text) = (effective_choice IS NOT NULL))),
    CONSTRAINT leave_choice_cases_effective_choice_check CHECK ((effective_choice = ANY (ARRAY['cash'::text, 'carry'::text]))),
    CONSTRAINT leave_choice_cases_revision_check CHECK ((revision >= 0)),
    CONSTRAINT leave_choice_cases_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'submitted'::text, 'returned'::text]))),
    CONSTRAINT leave_choice_cases_year_check CHECK (((year >= 2026) AND (year <= 9998)))
);


--
-- Name: leave_choice_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_choice_events (
    op_id text NOT NULL,
    case_id text NOT NULL,
    sequence integer NOT NULL,
    request jsonb NOT NULL,
    event jsonb NOT NULL,
    CONSTRAINT leave_choice_events_sequence_check CHECK ((sequence >= 0))
);


--
-- Name: leave_choice_notifications; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_choice_notifications (
    event_op text NOT NULL,
    recipient_emp text NOT NULL,
    kind text NOT NULL,
    message text NOT NULL,
    created_at timestamp with time zone NOT NULL,
    CONSTRAINT leave_choice_notifications_kind_check CHECK ((kind = 'choice_returned'::text))
);


--
-- Name: leave_choice_reads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_choice_reads (
    event_op text NOT NULL,
    reader_emp text NOT NULL,
    read_at timestamp with time zone NOT NULL
);


--
-- Name: leave_confirm_batches; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_confirm_batches (
    id text NOT NULL,
    op_id text NOT NULL,
    params_hash text NOT NULL,
    snapshot_id text NOT NULL,
    snapshot_hash text NOT NULL,
    policy_version integer NOT NULL,
    policy_test_fixture boolean NOT NULL,
    emp_ids text[] NOT NULL,
    row_count integer NOT NULL,
    total_hours numeric NOT NULL,
    note text NOT NULL,
    ledger_ops text[] NOT NULL,
    confirmed_by text NOT NULL,
    confirmed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT leave_confirm_batches_note_check CHECK (((length(btrim(note)) > 0) AND (length(note) <= 2000))),
    CONSTRAINT leave_confirm_batches_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_confirm_batches_row_count_check CHECK ((row_count >= 1)),
    CONSTRAINT leave_confirm_batches_total_hours_check CHECK ((total_hours > (0)::numeric))
);


--
-- Name: leave_confirm_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_confirm_items (
    snapshot_id text NOT NULL,
    line_ref text NOT NULL,
    emp_id text NOT NULL,
    line_date date NOT NULL,
    hours numeric NOT NULL,
    line_fp text NOT NULL,
    alloc jsonb NOT NULL,
    alloc_fp text NOT NULL,
    flags jsonb NOT NULL,
    flags_fp text NOT NULL,
    CONSTRAINT leave_confirm_items_hours_check CHECK (((hours > (0)::numeric) AND (hours = round(hours, 2))))
);


--
-- Name: leave_confirm_lines; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_confirm_lines (
    batch_id text NOT NULL,
    line_ref text NOT NULL,
    emp_id text NOT NULL,
    line_date date NOT NULL,
    hours numeric NOT NULL,
    line_fp text NOT NULL,
    alloc_fp text NOT NULL,
    flags jsonb NOT NULL,
    ack text,
    consume_ids text[] NOT NULL,
    CONSTRAINT lcl_ack_required CHECK (((NOT (((flags ->> 'attendance_conflict'::text) = 'true'::text) OR ((flags ->> 'no_attendance_evidence'::text) = 'true'::text))) OR ((ack IS NOT NULL) AND (length(btrim(ack)) > 0)))),
    CONSTRAINT leave_confirm_lines_consume_ids_check CHECK ((cardinality(consume_ids) >= 1)),
    CONSTRAINT leave_confirm_lines_hours_check CHECK ((hours > (0)::numeric))
);


--
-- Name: leave_confirm_reversals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_confirm_reversals (
    id text NOT NULL,
    op_id text NOT NULL,
    params_hash text NOT NULL,
    line_ref text NOT NULL,
    emp_id text NOT NULL,
    confirm_batch_id text NOT NULL,
    confirm_epoch integer NOT NULL,
    reversed_hours numeric NOT NULL,
    reason text NOT NULL,
    consume_ids text[] NOT NULL,
    unconsume_ids text[] NOT NULL,
    ledger_ops text[] NOT NULL,
    resync_ops text[] DEFAULT '{}'::text[] NOT NULL,
    resync_status text NOT NULL,
    actor_id text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT leave_confirm_reversals_confirm_epoch_check CHECK ((confirm_epoch >= 1)),
    CONSTRAINT leave_confirm_reversals_consume_ids_check CHECK ((cardinality(consume_ids) >= 1)),
    CONSTRAINT leave_confirm_reversals_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_confirm_reversals_reason_check CHECK (((length(btrim(reason)) > 0) AND (length(reason) <= 2000))),
    CONSTRAINT leave_confirm_reversals_reversed_hours_check CHECK ((reversed_hours > (0)::numeric)),
    CONSTRAINT leave_confirm_reversals_unconsume_ids_check CHECK ((cardinality(unconsume_ids) >= 1))
);


--
-- Name: leave_confirm_snapshots; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_confirm_snapshots (
    id text NOT NULL,
    op_id text NOT NULL,
    params_hash text NOT NULL,
    scope_kind text NOT NULL,
    scope_key text NOT NULL,
    through_date date NOT NULL,
    clock_date date NOT NULL,
    header jsonb NOT NULL,
    row_count integer NOT NULL,
    total_hours numeric NOT NULL,
    snapshot_hash text NOT NULL,
    policy_version integer NOT NULL,
    policy_test_fixture boolean NOT NULL,
    policy_settings jsonb NOT NULL,
    created_by text NOT NULL,
    created_by_role text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT leave_confirm_snapshots_created_by_role_check CHECK ((created_by_role = ANY (ARRAY['owner'::text, 'admin_prep'::text]))),
    CONSTRAINT leave_confirm_snapshots_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_confirm_snapshots_row_count_check CHECK ((row_count >= 0)),
    CONSTRAINT leave_confirm_snapshots_scope_kind_check CHECK ((scope_kind = ANY (ARRAY['month'::text, 'history'::text]))),
    CONSTRAINT leave_confirm_snapshots_total_hours_check CHECK ((total_hours >= (0)::numeric))
);


--
-- Name: leave_correction_approval_uses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_correction_approval_uses (
    approval_id text NOT NULL,
    correction_op text NOT NULL,
    correction_id text NOT NULL,
    actor text NOT NULL,
    used_at timestamp with time zone NOT NULL,
    CONSTRAINT leave_correction_approval_uses_correction_op_check CHECK (((length(correction_op) >= 8) AND (length(correction_op) <= 200)))
);


--
-- Name: leave_correction_approvals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_correction_approvals (
    id text NOT NULL,
    op_id text NOT NULL,
    settlement_id text NOT NULL,
    emp_id text NOT NULL,
    year integer NOT NULL,
    revision integer NOT NULL,
    base_seq integer NOT NULL,
    request jsonb NOT NULL,
    disposition text NOT NULL,
    hourly numeric NOT NULL,
    reason text NOT NULL,
    basis_ref text NOT NULL,
    ledger_rev text NOT NULL,
    basis_hash text NOT NULL,
    snapshot jsonb NOT NULL,
    approver text NOT NULL,
    approved_at timestamp with time zone NOT NULL,
    CONSTRAINT leave_correction_approvals_base_seq_check CHECK ((base_seq >= 0)),
    CONSTRAINT leave_correction_approvals_basis_ref_check CHECK (((length(btrim(basis_ref)) >= 1) AND (length(btrim(basis_ref)) <= 2000))),
    CONSTRAINT leave_correction_approvals_disposition_check CHECK ((disposition = ANY (ARRAY['cash'::text, 'carry'::text]))),
    CONSTRAINT leave_correction_approvals_hourly_check CHECK ((public.fn_leave_finite(hourly) AND (hourly > (0)::numeric) AND (hourly <= (1000000)::numeric))),
    CONSTRAINT leave_correction_approvals_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_correction_approvals_reason_check CHECK (((length(btrim(reason)) >= 1) AND (length(btrim(reason)) <= 500))),
    CONSTRAINT leave_correction_approvals_revision_check CHECK ((revision > 0))
);


--
-- Name: leave_eligibility_marks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_eligibility_marks (
    employee_id text NOT NULL,
    status text NOT NULL,
    reason text NOT NULL,
    evidence_ref text NOT NULL,
    confirmed_by text,
    confirmed_at timestamp with time zone,
    CONSTRAINT leave_eligibility_marks_status_check CHECK ((status = ANY (ARRAY['confirmed_excluded'::text, 'pending_review'::text])))
);


--
-- Name: leave_finance_notice_reads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_finance_notice_reads (
    kind text NOT NULL,
    source_id text NOT NULL,
    emp_id text NOT NULL,
    settlement_id text,
    correction_id text,
    read_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT leave_finance_notice_reads_check CHECK ((((kind = 'settlement'::text) AND (settlement_id IS NOT NULL) AND (source_id = settlement_id) AND (correction_id IS NULL)) OR ((kind = 'correction'::text) AND (correction_id IS NOT NULL) AND (source_id = correction_id) AND (settlement_id IS NULL)))),
    CONSTRAINT leave_finance_notice_reads_kind_check CHECK ((kind = ANY (ARRAY['settlement'::text, 'correction'::text])))
);


--
-- Name: leave_ledger; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_ledger (
    id text NOT NULL,
    emp_id text NOT NULL,
    source_id text,
    kind text NOT NULL,
    hours numeric NOT NULL,
    line_ref text,
    line_date date,
    line_snapshot jsonb,
    reverses text,
    target_source_id text,
    pending_reason text,
    via text NOT NULL,
    reason text,
    actor_id text,
    op_id text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    ref text,
    batch_op text,
    batch_seq integer,
    CONSTRAINT lled_adjust CHECK (((kind <> ALL (ARRAY['adjust_up'::text, 'adjust_down'::text])) OR ((ref IS NOT NULL) AND (length(btrim(ref)) > 0) AND (reason IS NOT NULL) AND (length(btrim(reason)) > 0)))),
    CONSTRAINT lled_batch_pair CHECK (((batch_op IS NULL) = (batch_seq IS NULL))),
    CONSTRAINT lled_hours CHECK ((public.fn_leave_finite(hours) AND (hours > (0)::numeric) AND (hours = round(hours, 2)))),
    CONSTRAINT lled_kind CHECK ((kind = ANY (ARRAY['reserve'::text, 'release'::text, 'consume'::text, 'unconsume'::text, 'cash_out'::text, 'carry_forward'::text, 'expire'::text, 'adjust_up'::text, 'adjust_down'::text]))),
    CONSTRAINT lled_line CHECK (((kind = ANY (ARRAY['reserve'::text, 'release'::text, 'consume'::text, 'unconsume'::text])) = ((line_ref IS NOT NULL) AND (line_date IS NOT NULL)))),
    CONSTRAINT lled_line_only CHECK (((kind = ANY (ARRAY['reserve'::text, 'release'::text, 'consume'::text, 'unconsume'::text])) OR ((line_ref IS NULL) AND (line_date IS NULL)))),
    CONSTRAINT lled_opid CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT lled_pending CHECK (((source_id IS NULL) = (pending_reason IS NOT NULL))),
    CONSTRAINT lled_ref_only_adjust CHECK (((ref IS NULL) OR (kind = ANY (ARRAY['adjust_up'::text, 'adjust_down'::text])))),
    CONSTRAINT lled_reverses CHECK (((kind = ANY (ARRAY['release'::text, 'consume'::text, 'unconsume'::text])) = (reverses IS NOT NULL))),
    CONSTRAINT lled_source_req CHECK (((source_id IS NOT NULL) OR (kind = ANY (ARRAY['reserve'::text, 'release'::text])))),
    CONSTRAINT lled_target CHECK (((kind = 'carry_forward'::text) = (target_source_id IS NOT NULL))),
    CONSTRAINT lled_via CHECK ((via = ANY (ARRAY['shift_trigger'::text, 'owner'::text, 'settlement'::text, 'migration'::text, 'test'::text])))
);


--
-- Name: leave_ledger_batches; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_ledger_batches (
    op_id text NOT NULL,
    emp_id text NOT NULL,
    via text NOT NULL,
    params_hash text NOT NULL,
    row_count integer NOT NULL,
    actor_id text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT leave_ledger_batches_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_ledger_batches_row_count_check CHECK (((row_count >= 1) AND (row_count <= 200))),
    CONSTRAINT leave_ledger_batches_via_check CHECK ((via = ANY (ARRAY['shift_trigger'::text, 'owner'::text, 'settlement'::text, 'migration'::text, 'test'::text])))
);


--
-- Name: leave_ledger_mode; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_ledger_mode (
    singleton boolean DEFAULT true NOT NULL,
    mode text NOT NULL,
    reason text NOT NULL,
    changed_by text,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT leave_ledger_mode_mode_check CHECK ((mode = ANY (ARRAY['off'::text, 'shadow'::text, 'on'::text]))),
    CONSTRAINT leave_ledger_mode_reason_check CHECK ((length(btrim(reason)) > 0)),
    CONSTRAINT leave_ledger_mode_singleton_check CHECK (singleton)
);


--
-- Name: leave_ledger_mode_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_ledger_mode_log (
    id text NOT NULL,
    op_id text NOT NULL,
    from_mode text NOT NULL,
    to_mode text NOT NULL,
    reason text NOT NULL,
    actor_id text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT leave_ledger_mode_log_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_ledger_mode_log_reason_check CHECK ((length(btrim(reason)) > 0)),
    CONSTRAINT leave_ledger_mode_log_to_mode_check CHECK ((to_mode = ANY (ARRAY['off'::text, 'shadow'::text, 'on'::text])))
);


--
-- Name: leave_ledger_scope; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_ledger_scope (
    emp_id text NOT NULL,
    op_id text NOT NULL,
    reason text NOT NULL,
    actor_id text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT leave_ledger_scope_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_ledger_scope_reason_check CHECK ((length(btrim(reason)) > 0))
);


--
-- Name: leave_ledger_shadow_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_ledger_shadow_log (
    id text NOT NULL,
    emp_id text NOT NULL,
    mode text NOT NULL,
    trigger_kind text NOT NULL,
    status text NOT NULL,
    wrote_rows integer DEFAULT 0 NOT NULL,
    batch_ops text[] DEFAULT '{}'::text[] NOT NULL,
    audit jsonb,
    detail jsonb,
    error_code text,
    error_msg text,
    txid bigint DEFAULT txid_current() NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT leave_ledger_shadow_log_mode_check CHECK ((mode = ANY (ARRAY['off'::text, 'shadow'::text, 'on'::text]))),
    CONSTRAINT leave_ledger_shadow_log_status_check CHECK ((status = ANY (ARRAY['synced'::text, 'noop'::text, 'skipped_off'::text, 'blocked_precision'::text, 'audit_diff'::text, 'error'::text, 'skipped_unmanaged'::text, 'skipped_ineligible'::text]))),
    CONSTRAINT leave_ledger_shadow_log_trigger_kind_check CHECK ((trigger_kind = ANY (ARRAY['shift'::text, 'resync'::text]))),
    CONSTRAINT leave_ledger_shadow_log_wrote_rows_check CHECK ((wrote_rows >= 0))
);


--
-- Name: leave_line_disputes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_line_disputes (
    id text NOT NULL,
    line_ref text NOT NULL,
    emp_id text NOT NULL,
    seq integer NOT NULL,
    kind text NOT NULL,
    reason text NOT NULL,
    actor_id text NOT NULL,
    actor_class text NOT NULL,
    policy_version integer,
    op_id text NOT NULL,
    params_hash text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT ldisp_clear_owner CHECK (((kind <> 'dispute_clear'::text) OR (actor_class = 'owner'::text))),
    CONSTRAINT ldisp_policy CHECK (((kind = 'dispute'::text) = (policy_version IS NOT NULL))),
    CONSTRAINT leave_line_disputes_actor_class_check CHECK ((actor_class = ANY (ARRAY['owner'::text, 'admin'::text]))),
    CONSTRAINT leave_line_disputes_kind_check CHECK ((kind = ANY (ARRAY['dispute'::text, 'dispute_clear'::text]))),
    CONSTRAINT leave_line_disputes_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_line_disputes_reason_check CHECK (((length(btrim(reason)) > 0) AND (length(reason) <= 2000))),
    CONSTRAINT leave_line_disputes_seq_check CHECK ((seq >= 1))
);


--
-- Name: leave_review_policy; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_review_policy (
    version integer NOT NULL,
    op_id text NOT NULL,
    settings jsonb NOT NULL,
    test_fixture boolean NOT NULL,
    reason text NOT NULL,
    actor_id text,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT leave_review_policy_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_review_policy_reason_check CHECK (((length(btrim(reason)) > 0) AND (length(reason) <= 2000))),
    CONSTRAINT leave_review_policy_settings_check CHECK (public.fn_leave_review_policy_valid(settings)),
    CONSTRAINT leave_review_policy_version_check CHECK ((version >= 1)),
    CONSTRAINT lrp_test_label CHECK (((NOT test_fixture) OR (reason ~~ 'TEST FIXTURE%'::text)))
);


--
-- Name: leave_settlement_approvals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_settlement_approvals (
    id text NOT NULL,
    op_id text NOT NULL,
    emp_id text NOT NULL,
    year integer NOT NULL,
    revision integer NOT NULL,
    request jsonb NOT NULL,
    hourly numeric NOT NULL,
    hourly_source text NOT NULL,
    basis_ref text NOT NULL,
    ledger_rev text NOT NULL,
    basis_hash text NOT NULL,
    snapshot jsonb NOT NULL,
    approver text NOT NULL,
    approved_at timestamp with time zone NOT NULL,
    CONSTRAINT leave_settlement_approvals_basis_ref_check CHECK (((length(btrim(basis_ref)) >= 1) AND (length(btrim(basis_ref)) <= 2000))),
    CONSTRAINT leave_settlement_approvals_hourly_check CHECK ((public.fn_leave_finite(hourly) AND (hourly >= (0)::numeric))),
    CONSTRAINT leave_settlement_approvals_hourly_source_check CHECK ((hourly_source = 'owner_documented'::text)),
    CONSTRAINT leave_settlement_approvals_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_settlement_approvals_revision_check CHECK ((revision > 0)),
    CONSTRAINT leave_settlement_approvals_year_check CHECK (((year >= 2026) AND (year <= 9998)))
);


--
-- Name: leave_source_basis_versions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_source_basis_versions (
    id text NOT NULL,
    source_id text NOT NULL,
    emp_id text NOT NULL,
    version integer NOT NULL,
    basis_hourly numeric NOT NULL,
    prev_basis numeric NOT NULL,
    settlement_id text NOT NULL,
    correction_id text NOT NULL,
    approval_id text NOT NULL,
    op_id text NOT NULL,
    actor text NOT NULL,
    created_at timestamp with time zone NOT NULL,
    CONSTRAINT leave_source_basis_versions_basis_hourly_check CHECK ((public.fn_leave_finite(basis_hourly) AND (basis_hourly > (0)::numeric) AND (basis_hourly <= (1000000)::numeric))),
    CONSTRAINT leave_source_basis_versions_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_source_basis_versions_prev_basis_check CHECK ((prev_basis > (0)::numeric)),
    CONSTRAINT leave_source_basis_versions_version_check CHECK ((version >= 1))
);


--
-- Name: leave_source_closures; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_source_closures (
    source_id text NOT NULL,
    emp_id text NOT NULL,
    year integer NOT NULL,
    settlement_id text NOT NULL,
    approval_id text NOT NULL,
    action text NOT NULL,
    remaining numeric NOT NULL,
    closed_at timestamp with time zone NOT NULL,
    CONSTRAINT leave_source_closures_action_check CHECK ((action = ANY (ARRAY['cash'::text, 'carry'::text, 'empty'::text]))),
    CONSTRAINT leave_source_closures_remaining_check CHECK ((public.fn_leave_finite(remaining) AND (remaining >= (0)::numeric)))
);


--
-- Name: leave_source_verifications; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_source_verifications (
    id text NOT NULL,
    source_id text NOT NULL,
    source_year integer NOT NULL,
    basis_hourly numeric NOT NULL,
    evidence_note text NOT NULL,
    entered_by text NOT NULL,
    op_id text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT leave_source_verifications_basis_hourly_check CHECK ((public.fn_leave_finite(basis_hourly) AND (basis_hourly >= (0)::numeric))),
    CONSTRAINT leave_source_verifications_evidence_note_check CHECK ((length(btrim(evidence_note)) > 0)),
    CONSTRAINT leave_source_verifications_op_id_check CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT leave_source_verifications_source_year_check CHECK (((source_year >= 2000) AND (source_year <= 9998)))
);


--
-- Name: leave_sources; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leave_sources (
    id text NOT NULL,
    emp_id text NOT NULL,
    kind text NOT NULL,
    source_year integer,
    granted_hours numeric NOT NULL,
    usable_from date,
    usable_until date,
    origin text NOT NULL,
    origin_ref text,
    basis_hourly numeric,
    basis_status text NOT NULL,
    basis_ref jsonb,
    op_id text NOT NULL,
    actor_id text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT lsrc_basis_status CHECK ((basis_status = ANY (ARRAY['verified'::text, 'pending'::text, 'unknown'::text]))),
    CONSTRAINT lsrc_carried_basis CHECK (((kind <> 'carried'::text) OR ((origin = 'settlement'::text) AND (basis_status = 'verified'::text) AND (basis_hourly IS NOT NULL) AND (basis_hourly >= (0)::numeric) AND (basis_ref IS NOT NULL)))),
    CONSTRAINT lsrc_carried_window CHECK (((kind <> 'carried'::text) OR ((usable_from IS NOT NULL) AND (EXTRACT(year FROM usable_from) = ((source_year + 1))::numeric) AND (EXTRACT(year FROM usable_until) = ((source_year + 1))::numeric)))),
    CONSTRAINT lsrc_earned_basis CHECK (((kind <> 'earned'::text) OR ((basis_status = 'pending'::text) AND (basis_hourly IS NULL)))),
    CONSTRAINT lsrc_earned_window CHECK (((kind <> 'earned'::text) OR ((usable_from IS NOT NULL) AND (EXTRACT(year FROM usable_from) = (source_year)::numeric) AND (EXTRACT(year FROM usable_until) = (source_year)::numeric)))),
    CONSTRAINT lsrc_granted CHECK ((public.fn_leave_finite(granted_hours) AND (granted_hours >= (0)::numeric) AND (granted_hours = round(granted_hours, 2)))),
    CONSTRAINT lsrc_kind CHECK ((kind = ANY (ARRAY['earned'::text, 'carried'::text, 'legacy'::text]))),
    CONSTRAINT lsrc_legacy_basis CHECK (((kind <> 'legacy'::text) OR ((basis_status = 'unknown'::text) AND (basis_hourly IS NULL)))),
    CONSTRAINT lsrc_legacy_window CHECK (((kind <> 'legacy'::text) OR ((usable_from IS NULL) AND (usable_until IS NULL)))),
    CONSTRAINT lsrc_legacy_year CHECK (((kind = 'legacy'::text) = (source_year IS NULL))),
    CONSTRAINT lsrc_opid CHECK (((length(op_id) >= 8) AND (length(op_id) <= 200))),
    CONSTRAINT lsrc_origin CHECK ((origin = ANY (ARRAY['adjust'::text, 'settlement'::text, 'backfill'::text]))),
    CONSTRAINT lsrc_window_pair CHECK ((((usable_from IS NULL) = (usable_until IS NULL)) AND ((usable_from IS NULL) OR (usable_until >= usable_from)))),
    CONSTRAINT lsrc_year_range CHECK (((source_year IS NULL) OR ((source_year >= 2000) AND (source_year <= 9998))))
);


--
-- Name: leave_line_disputes ldisp_seq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_line_disputes
    ADD CONSTRAINT ldisp_seq UNIQUE (line_ref, seq);


--
-- Name: leave_approval_uses leave_approval_uses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_approval_uses
    ADD CONSTRAINT leave_approval_uses_pkey PRIMARY KEY (approval_id);


--
-- Name: leave_approval_uses leave_approval_uses_settlement_op_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_approval_uses
    ADD CONSTRAINT leave_approval_uses_settlement_op_key UNIQUE (settlement_op);


--
-- Name: leave_approvers leave_approvers_employee_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_approvers
    ADD CONSTRAINT leave_approvers_employee_id_key UNIQUE (employee_id);


--
-- Name: leave_approvers leave_approvers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_approvers
    ADD CONSTRAINT leave_approvers_pkey PRIMARY KEY (auth_uid);


--
-- Name: leave_backfill_runs leave_backfill_runs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_backfill_runs
    ADD CONSTRAINT leave_backfill_runs_pkey PRIMARY KEY (run_id);


--
-- Name: leave_choice_cases leave_choice_cases_emp_id_year_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_choice_cases
    ADD CONSTRAINT leave_choice_cases_emp_id_year_key UNIQUE (emp_id, year);


--
-- Name: leave_choice_cases leave_choice_cases_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_choice_cases
    ADD CONSTRAINT leave_choice_cases_pkey PRIMARY KEY (id);


--
-- Name: leave_choice_events leave_choice_events_case_id_sequence_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_choice_events
    ADD CONSTRAINT leave_choice_events_case_id_sequence_key UNIQUE (case_id, sequence);


--
-- Name: leave_choice_events leave_choice_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_choice_events
    ADD CONSTRAINT leave_choice_events_pkey PRIMARY KEY (op_id);


--
-- Name: leave_choice_notifications leave_choice_notifications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_choice_notifications
    ADD CONSTRAINT leave_choice_notifications_pkey PRIMARY KEY (event_op);


--
-- Name: leave_choice_reads leave_choice_reads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_choice_reads
    ADD CONSTRAINT leave_choice_reads_pkey PRIMARY KEY (event_op);


--
-- Name: leave_confirm_batches leave_confirm_batches_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_batches
    ADD CONSTRAINT leave_confirm_batches_op_id_key UNIQUE (op_id);


--
-- Name: leave_confirm_batches leave_confirm_batches_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_batches
    ADD CONSTRAINT leave_confirm_batches_pkey PRIMARY KEY (id);


--
-- Name: leave_confirm_items leave_confirm_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_items
    ADD CONSTRAINT leave_confirm_items_pkey PRIMARY KEY (snapshot_id, line_ref);


--
-- Name: leave_confirm_lines leave_confirm_lines_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_lines
    ADD CONSTRAINT leave_confirm_lines_pkey PRIMARY KEY (batch_id, line_ref);


--
-- Name: leave_confirm_reversals leave_confirm_reversals_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_reversals
    ADD CONSTRAINT leave_confirm_reversals_op_id_key UNIQUE (op_id);


--
-- Name: leave_confirm_reversals leave_confirm_reversals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_reversals
    ADD CONSTRAINT leave_confirm_reversals_pkey PRIMARY KEY (id);


--
-- Name: leave_confirm_snapshots leave_confirm_snapshots_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_snapshots
    ADD CONSTRAINT leave_confirm_snapshots_op_id_key UNIQUE (op_id);


--
-- Name: leave_confirm_snapshots leave_confirm_snapshots_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_snapshots
    ADD CONSTRAINT leave_confirm_snapshots_pkey PRIMARY KEY (id);


--
-- Name: leave_correction_approval_uses leave_correction_approval_uses_correction_op_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_correction_approval_uses
    ADD CONSTRAINT leave_correction_approval_uses_correction_op_key UNIQUE (correction_op);


--
-- Name: leave_correction_approval_uses leave_correction_approval_uses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_correction_approval_uses
    ADD CONSTRAINT leave_correction_approval_uses_pkey PRIMARY KEY (approval_id);


--
-- Name: leave_correction_approvals leave_correction_approvals_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_correction_approvals
    ADD CONSTRAINT leave_correction_approvals_op_id_key UNIQUE (op_id);


--
-- Name: leave_correction_approvals leave_correction_approvals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_correction_approvals
    ADD CONSTRAINT leave_correction_approvals_pkey PRIMARY KEY (id);


--
-- Name: leave_correction_approvals leave_correction_approvals_settlement_id_revision_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_correction_approvals
    ADD CONSTRAINT leave_correction_approvals_settlement_id_revision_key UNIQUE (settlement_id, revision);


--
-- Name: leave_eligibility_marks leave_eligibility_marks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_eligibility_marks
    ADD CONSTRAINT leave_eligibility_marks_pkey PRIMARY KEY (employee_id);


--
-- Name: leave_finance_notice_reads leave_finance_notice_reads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_finance_notice_reads
    ADD CONSTRAINT leave_finance_notice_reads_pkey PRIMARY KEY (kind, source_id, emp_id);


--
-- Name: leave_ledger_batches leave_ledger_batches_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger_batches
    ADD CONSTRAINT leave_ledger_batches_pkey PRIMARY KEY (op_id);


--
-- Name: leave_ledger_mode_log leave_ledger_mode_log_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger_mode_log
    ADD CONSTRAINT leave_ledger_mode_log_op_id_key UNIQUE (op_id);


--
-- Name: leave_ledger_mode_log leave_ledger_mode_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger_mode_log
    ADD CONSTRAINT leave_ledger_mode_log_pkey PRIMARY KEY (id);


--
-- Name: leave_ledger_mode leave_ledger_mode_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger_mode
    ADD CONSTRAINT leave_ledger_mode_pkey PRIMARY KEY (singleton);


--
-- Name: leave_ledger leave_ledger_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger
    ADD CONSTRAINT leave_ledger_pkey PRIMARY KEY (id);


--
-- Name: leave_ledger_scope leave_ledger_scope_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger_scope
    ADD CONSTRAINT leave_ledger_scope_op_id_key UNIQUE (op_id);


--
-- Name: leave_ledger_scope leave_ledger_scope_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger_scope
    ADD CONSTRAINT leave_ledger_scope_pkey PRIMARY KEY (emp_id);


--
-- Name: leave_ledger_shadow_log leave_ledger_shadow_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger_shadow_log
    ADD CONSTRAINT leave_ledger_shadow_log_pkey PRIMARY KEY (id);


--
-- Name: leave_line_disputes leave_line_disputes_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_line_disputes
    ADD CONSTRAINT leave_line_disputes_op_id_key UNIQUE (op_id);


--
-- Name: leave_line_disputes leave_line_disputes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_line_disputes
    ADD CONSTRAINT leave_line_disputes_pkey PRIMARY KEY (id);


--
-- Name: leave_review_policy leave_review_policy_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_review_policy
    ADD CONSTRAINT leave_review_policy_op_id_key UNIQUE (op_id);


--
-- Name: leave_review_policy leave_review_policy_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_review_policy
    ADD CONSTRAINT leave_review_policy_pkey PRIMARY KEY (version);


--
-- Name: leave_settlement_approvals leave_settlement_approvals_emp_id_year_revision_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_settlement_approvals
    ADD CONSTRAINT leave_settlement_approvals_emp_id_year_revision_key UNIQUE (emp_id, year, revision);


--
-- Name: leave_settlement_approvals leave_settlement_approvals_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_settlement_approvals
    ADD CONSTRAINT leave_settlement_approvals_op_id_key UNIQUE (op_id);


--
-- Name: leave_settlement_approvals leave_settlement_approvals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_settlement_approvals
    ADD CONSTRAINT leave_settlement_approvals_pkey PRIMARY KEY (id);


--
-- Name: leave_source_basis_versions leave_source_basis_versions_correction_id_source_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_basis_versions
    ADD CONSTRAINT leave_source_basis_versions_correction_id_source_id_key UNIQUE (correction_id, source_id);


--
-- Name: leave_source_basis_versions leave_source_basis_versions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_basis_versions
    ADD CONSTRAINT leave_source_basis_versions_pkey PRIMARY KEY (id);


--
-- Name: leave_source_basis_versions leave_source_basis_versions_source_id_version_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_basis_versions
    ADD CONSTRAINT leave_source_basis_versions_source_id_version_key UNIQUE (source_id, version);


--
-- Name: leave_source_closures leave_source_closures_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_closures
    ADD CONSTRAINT leave_source_closures_pkey PRIMARY KEY (source_id);


--
-- Name: leave_source_verifications leave_source_verifications_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_verifications
    ADD CONSTRAINT leave_source_verifications_op_id_key UNIQUE (op_id);


--
-- Name: leave_source_verifications leave_source_verifications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_verifications
    ADD CONSTRAINT leave_source_verifications_pkey PRIMARY KEY (id);


--
-- Name: leave_source_verifications leave_source_verifications_source_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_verifications
    ADD CONSTRAINT leave_source_verifications_source_id_key UNIQUE (source_id);


--
-- Name: leave_sources leave_sources_op_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_sources
    ADD CONSTRAINT leave_sources_op_id_key UNIQUE (op_id);


--
-- Name: leave_sources leave_sources_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_sources
    ADD CONSTRAINT leave_sources_pkey PRIMARY KEY (id);


--
-- Name: lbfrun_emp; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lbfrun_emp ON public.leave_backfill_runs USING btree (emp_id, created_at);


--
-- Name: lci_emp; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lci_emp ON public.leave_confirm_items USING btree (emp_id);


--
-- Name: lcl_line; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lcl_line ON public.leave_confirm_lines USING btree (line_ref);


--
-- Name: ldisp_emp; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ldisp_emp ON public.leave_line_disputes USING btree (emp_id);


--
-- Name: leave_ledger_rev; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX leave_ledger_rev ON public.leave_ledger USING btree (reverses);


--
-- Name: leave_ledger_src; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX leave_ledger_src ON public.leave_ledger USING btree (source_id);


--
-- Name: leave_sources_emp_kind_year; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX leave_sources_emp_kind_year ON public.leave_sources USING btree (emp_id, kind, source_year) WHERE (kind <> 'legacy'::text);


--
-- Name: leave_sources_one_legacy; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX leave_sources_one_legacy ON public.leave_sources USING btree (emp_id) WHERE (kind = 'legacy'::text);


--
-- Name: lled_adjust_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX lled_adjust_ref ON public.leave_ledger USING btree (source_id, kind, ref) WHERE (kind = ANY (ARRAY['adjust_up'::text, 'adjust_down'::text]));


--
-- Name: lled_batch; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lled_batch ON public.leave_ledger USING btree (batch_op);


--
-- Name: lled_batch_seq; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX lled_batch_seq ON public.leave_ledger USING btree (batch_op, batch_seq) WHERE (batch_op IS NOT NULL);


--
-- Name: lrev_line; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lrev_line ON public.leave_confirm_reversals USING btree (line_ref);


--
-- Name: lshadow_emp; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lshadow_emp ON public.leave_ledger_shadow_log USING btree (emp_id, created_at);


--
-- Name: leave_finance_notice_reads finance_notice_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER finance_notice_nt BEFORE TRUNCATE ON public.leave_finance_notice_reads FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_finance_notice_reads finance_notice_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER finance_notice_static BEFORE DELETE OR UPDATE ON public.leave_finance_notice_reads FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_choice_notifications fx_choice_notice_immutable; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER fx_choice_notice_immutable BEFORE DELETE OR UPDATE ON public.leave_choice_notifications FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_choice_notifications fx_choice_notice_no_truncate; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER fx_choice_notice_no_truncate BEFORE TRUNCATE ON public.leave_choice_notifications FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_choice_reads fx_choice_read_immutable; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER fx_choice_read_immutable BEFORE DELETE OR UPDATE ON public.leave_choice_reads FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_choice_reads fx_choice_read_no_truncate; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER fx_choice_read_no_truncate BEFORE TRUNCATE ON public.leave_choice_reads FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_approval_uses leave_approval_uses_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_approval_uses_nt BEFORE TRUNCATE ON public.leave_approval_uses FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_approval_uses leave_approval_uses_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_approval_uses_static BEFORE DELETE OR UPDATE ON public.leave_approval_uses FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_settlement_approvals leave_approvals_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_approvals_nt BEFORE TRUNCATE ON public.leave_settlement_approvals FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_settlement_approvals leave_approvals_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_approvals_static BEFORE DELETE OR UPDATE ON public.leave_settlement_approvals FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_source_basis_versions leave_basis_ver_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_basis_ver_nt BEFORE TRUNCATE ON public.leave_source_basis_versions FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_source_basis_versions leave_basis_ver_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_basis_ver_static BEFORE DELETE OR UPDATE ON public.leave_source_basis_versions FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_ledger_batches leave_batches_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_batches_nt BEFORE TRUNCATE ON public.leave_ledger_batches FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_ledger_batches leave_batches_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_batches_static BEFORE DELETE OR UPDATE ON public.leave_ledger_batches FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_backfill_runs leave_bfrun_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_bfrun_nt BEFORE TRUNCATE ON public.leave_backfill_runs FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_backfill_runs leave_bfrun_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_bfrun_static BEFORE DELETE OR UPDATE ON public.leave_backfill_runs FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_confirm_batches leave_cbatch_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_cbatch_nt BEFORE TRUNCATE ON public.leave_confirm_batches FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_confirm_batches leave_cbatch_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_cbatch_static BEFORE DELETE OR UPDATE ON public.leave_confirm_batches FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_choice_events leave_choice_events_immutable; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_choice_events_immutable BEFORE DELETE OR UPDATE ON public.leave_choice_events FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_choice_events leave_choice_events_no_truncate; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_choice_events_no_truncate BEFORE TRUNCATE ON public.leave_choice_events FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_confirm_lines leave_clines_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_clines_nt BEFORE TRUNCATE ON public.leave_confirm_lines FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_confirm_lines leave_clines_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_clines_static BEFORE DELETE OR UPDATE ON public.leave_confirm_lines FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_source_closures leave_closures_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_closures_nt BEFORE TRUNCATE ON public.leave_source_closures FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_source_closures leave_closures_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_closures_static BEFORE DELETE OR UPDATE ON public.leave_source_closures FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_correction_approvals leave_corr_appr_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_corr_appr_nt BEFORE TRUNCATE ON public.leave_correction_approvals FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_correction_approvals leave_corr_appr_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_corr_appr_static BEFORE DELETE OR UPDATE ON public.leave_correction_approvals FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_correction_approval_uses leave_corr_use_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_corr_use_nt BEFORE TRUNCATE ON public.leave_correction_approval_uses FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_correction_approval_uses leave_corr_use_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_corr_use_static BEFORE DELETE OR UPDATE ON public.leave_correction_approval_uses FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_line_disputes leave_disp_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_disp_nt BEFORE TRUNCATE ON public.leave_line_disputes FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_line_disputes leave_disp_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_disp_static BEFORE DELETE OR UPDATE ON public.leave_line_disputes FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_confirm_items leave_items_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_items_nt BEFORE TRUNCATE ON public.leave_confirm_items FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_confirm_items leave_items_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_items_static BEFORE DELETE OR UPDATE ON public.leave_confirm_items FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_ledger leave_ledger_ins; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_ledger_ins BEFORE INSERT ON public.leave_ledger FOR EACH ROW EXECUTE FUNCTION public.fn_leave_ledger_guard();


--
-- Name: leave_ledger leave_ledger_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_ledger_nt BEFORE TRUNCATE ON public.leave_ledger FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_ledger leave_ledger_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_ledger_static BEFORE DELETE OR UPDATE ON public.leave_ledger FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_ledger_mode leave_mode_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_mode_nt BEFORE TRUNCATE ON public.leave_ledger_mode FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_ledger_mode_guard();


--
-- Name: leave_ledger_mode leave_mode_upd; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_mode_upd BEFORE DELETE OR UPDATE ON public.leave_ledger_mode FOR EACH ROW EXECUTE FUNCTION public.fn_leave_ledger_mode_guard();


--
-- Name: leave_ledger_mode_log leave_modelog_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_modelog_nt BEFORE TRUNCATE ON public.leave_ledger_mode_log FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_ledger_mode_log leave_modelog_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_modelog_static BEFORE DELETE OR UPDATE ON public.leave_ledger_mode_log FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_review_policy leave_policy_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_policy_nt BEFORE TRUNCATE ON public.leave_review_policy FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_review_policy leave_policy_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_policy_static BEFORE DELETE OR UPDATE ON public.leave_review_policy FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_confirm_reversals leave_rev_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_rev_nt BEFORE TRUNCATE ON public.leave_confirm_reversals FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_confirm_reversals leave_rev_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_rev_static BEFORE DELETE OR UPDATE ON public.leave_confirm_reversals FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_ledger_scope leave_scope_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_scope_nt BEFORE TRUNCATE ON public.leave_ledger_scope FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_ledger_scope leave_scope_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_scope_static BEFORE DELETE OR UPDATE ON public.leave_ledger_scope FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_ledger_shadow_log leave_shadow_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_shadow_nt BEFORE TRUNCATE ON public.leave_ledger_shadow_log FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_ledger_shadow_log leave_shadow_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_shadow_static BEFORE DELETE OR UPDATE ON public.leave_ledger_shadow_log FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_confirm_snapshots leave_snap_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_snap_nt BEFORE TRUNCATE ON public.leave_confirm_snapshots FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_confirm_snapshots leave_snap_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_snap_static BEFORE DELETE OR UPDATE ON public.leave_confirm_snapshots FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_sources leave_sources_ins; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_sources_ins BEFORE INSERT ON public.leave_sources FOR EACH ROW EXECUTE FUNCTION public.fn_leave_sources_guard();


--
-- Name: leave_sources leave_sources_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_sources_nt BEFORE TRUNCATE ON public.leave_sources FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_sources leave_sources_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_sources_static BEFORE DELETE OR UPDATE ON public.leave_sources FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_source_verifications leave_verif_ins; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_verif_ins BEFORE INSERT ON public.leave_source_verifications FOR EACH ROW EXECUTE FUNCTION public.fn_leave_verif_guard();


--
-- Name: leave_source_verifications leave_verif_nt; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_verif_nt BEFORE TRUNCATE ON public.leave_source_verifications FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_source_verifications leave_verif_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER leave_verif_static BEFORE DELETE OR UPDATE ON public.leave_source_verifications FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_approvers trg_leave_approvers_ins; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_leave_approvers_ins BEFORE INSERT ON public.leave_approvers FOR EACH ROW EXECUTE FUNCTION public.fn_leave_approver_ins_guard();


--
-- Name: leave_approvers trg_leave_approvers_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_leave_approvers_static BEFORE DELETE OR UPDATE ON public.leave_approvers FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_approvers trg_leave_approvers_trunc; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_leave_approvers_trunc BEFORE TRUNCATE ON public.leave_approvers FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: employees trg_leave_map_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_leave_map_guard BEFORE INSERT OR DELETE OR UPDATE ON public.employees FOR EACH ROW EXECUTE FUNCTION public.fn_leave_map_guard();


--
-- Name: employees trg_leave_map_guard_trunc; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_leave_map_guard_trunc BEFORE TRUNCATE ON public.employees FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_map_guard_trunc();


--
-- Name: leave_eligibility_marks trg_leave_marks_static; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_leave_marks_static BEFORE DELETE OR UPDATE ON public.leave_eligibility_marks FOR EACH ROW EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_eligibility_marks trg_leave_marks_trunc; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_leave_marks_trunc BEFORE TRUNCATE ON public.leave_eligibility_marks FOR EACH STATEMENT EXECUTE FUNCTION public.fn_leave_static_guard();


--
-- Name: leave_approval_uses leave_approval_uses_approval_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_approval_uses
    ADD CONSTRAINT leave_approval_uses_approval_id_fkey FOREIGN KEY (approval_id) REFERENCES public.leave_settlement_approvals(id);


--
-- Name: leave_approvers leave_approvers_auth_uid_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_approvers
    ADD CONSTRAINT leave_approvers_auth_uid_fkey FOREIGN KEY (auth_uid) REFERENCES auth.users(id) ON DELETE RESTRICT;


--
-- Name: leave_approvers leave_approvers_employee_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_approvers
    ADD CONSTRAINT leave_approvers_employee_id_fkey FOREIGN KEY (employee_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_backfill_runs leave_backfill_runs_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_backfill_runs
    ADD CONSTRAINT leave_backfill_runs_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_choice_cases leave_choice_cases_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_choice_cases
    ADD CONSTRAINT leave_choice_cases_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_choice_events leave_choice_events_case_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_choice_events
    ADD CONSTRAINT leave_choice_events_case_id_fkey FOREIGN KEY (case_id) REFERENCES public.leave_choice_cases(id);


--
-- Name: leave_choice_notifications leave_choice_notifications_event_op_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_choice_notifications
    ADD CONSTRAINT leave_choice_notifications_event_op_fkey FOREIGN KEY (event_op) REFERENCES public.leave_choice_events(op_id);


--
-- Name: leave_choice_reads leave_choice_reads_event_op_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_choice_reads
    ADD CONSTRAINT leave_choice_reads_event_op_fkey FOREIGN KEY (event_op) REFERENCES public.leave_choice_notifications(event_op);


--
-- Name: leave_confirm_batches leave_confirm_batches_policy_version_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_batches
    ADD CONSTRAINT leave_confirm_batches_policy_version_fkey FOREIGN KEY (policy_version) REFERENCES public.leave_review_policy(version) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_confirm_batches leave_confirm_batches_snapshot_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_batches
    ADD CONSTRAINT leave_confirm_batches_snapshot_id_fkey FOREIGN KEY (snapshot_id) REFERENCES public.leave_confirm_snapshots(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_confirm_items leave_confirm_items_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_items
    ADD CONSTRAINT leave_confirm_items_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_confirm_items leave_confirm_items_snapshot_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_items
    ADD CONSTRAINT leave_confirm_items_snapshot_id_fkey FOREIGN KEY (snapshot_id) REFERENCES public.leave_confirm_snapshots(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_confirm_lines leave_confirm_lines_batch_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_lines
    ADD CONSTRAINT leave_confirm_lines_batch_id_fkey FOREIGN KEY (batch_id) REFERENCES public.leave_confirm_batches(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_confirm_lines leave_confirm_lines_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_lines
    ADD CONSTRAINT leave_confirm_lines_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_confirm_reversals leave_confirm_reversals_confirm_batch_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_reversals
    ADD CONSTRAINT leave_confirm_reversals_confirm_batch_id_fkey FOREIGN KEY (confirm_batch_id) REFERENCES public.leave_confirm_batches(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_confirm_reversals leave_confirm_reversals_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_reversals
    ADD CONSTRAINT leave_confirm_reversals_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_confirm_snapshots leave_confirm_snapshots_policy_version_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_confirm_snapshots
    ADD CONSTRAINT leave_confirm_snapshots_policy_version_fkey FOREIGN KEY (policy_version) REFERENCES public.leave_review_policy(version) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_correction_approval_uses leave_correction_approval_uses_approval_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_correction_approval_uses
    ADD CONSTRAINT leave_correction_approval_uses_approval_id_fkey FOREIGN KEY (approval_id) REFERENCES public.leave_correction_approvals(id);


--
-- Name: leave_correction_approval_uses leave_correction_approval_uses_correction_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_correction_approval_uses
    ADD CONSTRAINT leave_correction_approval_uses_correction_id_fkey FOREIGN KEY (correction_id) REFERENCES public.leave_settlement_corrections(id);


--
-- Name: leave_correction_approvals leave_correction_approvals_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_correction_approvals
    ADD CONSTRAINT leave_correction_approvals_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id);


--
-- Name: leave_correction_approvals leave_correction_approvals_settlement_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_correction_approvals
    ADD CONSTRAINT leave_correction_approvals_settlement_id_fkey FOREIGN KEY (settlement_id) REFERENCES public.leave_settlements(id);


--
-- Name: leave_eligibility_marks leave_eligibility_marks_employee_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_eligibility_marks
    ADD CONSTRAINT leave_eligibility_marks_employee_id_fkey FOREIGN KEY (employee_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_finance_notice_reads leave_finance_notice_reads_correction_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_finance_notice_reads
    ADD CONSTRAINT leave_finance_notice_reads_correction_id_fkey FOREIGN KEY (correction_id) REFERENCES public.leave_settlement_corrections(id);


--
-- Name: leave_finance_notice_reads leave_finance_notice_reads_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_finance_notice_reads
    ADD CONSTRAINT leave_finance_notice_reads_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id);


--
-- Name: leave_finance_notice_reads leave_finance_notice_reads_settlement_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_finance_notice_reads
    ADD CONSTRAINT leave_finance_notice_reads_settlement_id_fkey FOREIGN KEY (settlement_id) REFERENCES public.leave_settlements(id);


--
-- Name: leave_ledger_batches leave_ledger_batches_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger_batches
    ADD CONSTRAINT leave_ledger_batches_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_ledger leave_ledger_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger
    ADD CONSTRAINT leave_ledger_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_ledger leave_ledger_reverses_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger
    ADD CONSTRAINT leave_ledger_reverses_fkey FOREIGN KEY (reverses) REFERENCES public.leave_ledger(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_ledger_scope leave_ledger_scope_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger_scope
    ADD CONSTRAINT leave_ledger_scope_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_ledger_shadow_log leave_ledger_shadow_log_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger_shadow_log
    ADD CONSTRAINT leave_ledger_shadow_log_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_ledger leave_ledger_source_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger
    ADD CONSTRAINT leave_ledger_source_id_fkey FOREIGN KEY (source_id) REFERENCES public.leave_sources(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_ledger leave_ledger_target_source_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger
    ADD CONSTRAINT leave_ledger_target_source_id_fkey FOREIGN KEY (target_source_id) REFERENCES public.leave_sources(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_line_disputes leave_line_disputes_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_line_disputes
    ADD CONSTRAINT leave_line_disputes_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_line_disputes leave_line_disputes_policy_version_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_line_disputes
    ADD CONSTRAINT leave_line_disputes_policy_version_fkey FOREIGN KEY (policy_version) REFERENCES public.leave_review_policy(version) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_settlement_approvals leave_settlement_approvals_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_settlement_approvals
    ADD CONSTRAINT leave_settlement_approvals_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id);


--
-- Name: leave_source_basis_versions leave_source_basis_versions_approval_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_basis_versions
    ADD CONSTRAINT leave_source_basis_versions_approval_id_fkey FOREIGN KEY (approval_id) REFERENCES public.leave_correction_approvals(id);


--
-- Name: leave_source_basis_versions leave_source_basis_versions_correction_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_basis_versions
    ADD CONSTRAINT leave_source_basis_versions_correction_id_fkey FOREIGN KEY (correction_id) REFERENCES public.leave_settlement_corrections(id);


--
-- Name: leave_source_basis_versions leave_source_basis_versions_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_basis_versions
    ADD CONSTRAINT leave_source_basis_versions_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id);


--
-- Name: leave_source_basis_versions leave_source_basis_versions_settlement_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_basis_versions
    ADD CONSTRAINT leave_source_basis_versions_settlement_id_fkey FOREIGN KEY (settlement_id) REFERENCES public.leave_settlements(id);


--
-- Name: leave_source_basis_versions leave_source_basis_versions_source_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_basis_versions
    ADD CONSTRAINT leave_source_basis_versions_source_id_fkey FOREIGN KEY (source_id) REFERENCES public.leave_sources(id);


--
-- Name: leave_source_closures leave_source_closures_approval_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_closures
    ADD CONSTRAINT leave_source_closures_approval_id_fkey FOREIGN KEY (approval_id) REFERENCES public.leave_settlement_approvals(id);


--
-- Name: leave_source_closures leave_source_closures_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_closures
    ADD CONSTRAINT leave_source_closures_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id);


--
-- Name: leave_source_closures leave_source_closures_settlement_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_closures
    ADD CONSTRAINT leave_source_closures_settlement_id_fkey FOREIGN KEY (settlement_id) REFERENCES public.leave_settlements(id);


--
-- Name: leave_source_closures leave_source_closures_source_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_closures
    ADD CONSTRAINT leave_source_closures_source_id_fkey FOREIGN KEY (source_id) REFERENCES public.leave_sources(id);


--
-- Name: leave_source_verifications leave_source_verifications_source_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_source_verifications
    ADD CONSTRAINT leave_source_verifications_source_id_fkey FOREIGN KEY (source_id) REFERENCES public.leave_sources(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_sources leave_sources_emp_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_sources
    ADD CONSTRAINT leave_sources_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.employees(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_ledger lled_batch_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leave_ledger
    ADD CONSTRAINT lled_batch_fk FOREIGN KEY (batch_op) REFERENCES public.leave_ledger_batches(op_id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: leave_approval_uses; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_approval_uses ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_approvers; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_approvers ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_backfill_runs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_backfill_runs ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_choice_cases; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_choice_cases ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_choice_events; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_choice_events ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_choice_notifications; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_choice_notifications ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_choice_reads; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_choice_reads ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_confirm_batches; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_confirm_batches ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_confirm_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_confirm_items ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_confirm_lines; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_confirm_lines ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_confirm_reversals; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_confirm_reversals ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_confirm_snapshots; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_confirm_snapshots ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_correction_approval_uses; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_correction_approval_uses ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_correction_approvals; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_correction_approvals ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_eligibility_marks; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_eligibility_marks ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_finance_notice_reads; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_finance_notice_reads ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_ledger; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_ledger ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_ledger_batches; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_ledger_batches ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_ledger_mode; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_ledger_mode ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_ledger_mode_log; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_ledger_mode_log ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_ledger_scope; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_ledger_scope ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_ledger_shadow_log; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_ledger_shadow_log ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_line_disputes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_line_disputes ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_review_policy; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_review_policy ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_settlement_approvals; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_settlement_approvals ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_source_basis_versions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_source_basis_versions ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_source_closures; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_source_closures ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_source_verifications; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_source_verifications ENABLE ROW LEVEL SECURITY;

--
-- Name: leave_sources; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leave_sources ENABLE ROW LEVEL SECURITY;

--
-- Name: FUNCTION fn_leave_account_guard(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_account_guard() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_adjust(p_op_id text, p_emp_id text, p_carry numeric, p_earned numeric, p_expect jsonb, p_init_year integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_adjust(p_op_id text, p_emp_id text, p_carry numeric, p_earned numeric, p_expect jsonb, p_init_year integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_adjust(p_op_id text, p_emp_id text, p_carry numeric, p_earned numeric, p_expect jsonb, p_init_year integer) TO authenticated;


--
-- Name: FUNCTION fn_leave_adjust_preview(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_adjust_preview(p_emp text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_adjust_preview(p_emp text) TO authenticated;


--
-- Name: FUNCTION fn_leave_adjust_state(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_adjust_state(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_alloc_fp(p_alloc jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_alloc_fp(p_alloc jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_alloc_plan(p_sources jsonb, p_lines jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_alloc_plan(p_sources jsonb, p_lines jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_approval_context_core(p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text, p_clock timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_approval_context_core(p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text, p_clock timestamp with time zone) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_approval_lock(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_approval_lock(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_approval_preview(p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_approval_preview(p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_approval_preview(p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text) TO authenticated;


--
-- Name: FUNCTION fn_leave_approval_take(p_approval text, p_op text, p_expect jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_approval_take(p_approval text, p_op text, p_expect jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_approval_take_core(p_approval text, p_op text, p_expect jsonb, p_clock timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_approval_take_core(p_approval text, p_op text, p_expect jsonb, p_clock timestamp with time zone) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_approve(p_op text, p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text, p_expect jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_approve(p_op text, p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text, p_expect jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_approve(p_op text, p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text, p_expect jsonb) TO authenticated;


--
-- Name: FUNCTION fn_leave_approve_core(p_op text, p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text, p_expect jsonb, p_clock timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_approve_core(p_op text, p_emp text, p_year integer, p_hourly numeric, p_source text, p_ref text, p_expect jsonb, p_clock timestamp with time zone) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_approver_ins_guard(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_approver_ins_guard() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_assert_admin(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_assert_admin() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_assert_ledger_managed(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_assert_ledger_managed(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_backfill_emp(p_run text, p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_backfill_emp(p_run text, p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_choice_action(p_op text, p_case text, p_action text, p_revision integer, p_choice text, p_basis text, p_reason text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_choice_action(p_op text, p_case text, p_action text, p_revision integer, p_choice text, p_basis text, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_choice_action(p_op text, p_case text, p_action text, p_revision integer, p_choice text, p_basis text, p_reason text) TO authenticated;


--
-- Name: FUNCTION fn_leave_choice_admin(p_year integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_choice_admin(p_year integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_choice_admin(p_year integer) TO authenticated;


--
-- Name: FUNCTION fn_leave_choice_history(p_case text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_choice_history(p_case text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_choice_history(p_case text) TO authenticated;


--
-- Name: FUNCTION fn_leave_choice_inbox(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_choice_inbox() FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_choice_inbox() TO authenticated;


--
-- Name: FUNCTION fn_leave_choice_is_owner(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_choice_is_owner() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_choice_offer(p_op text, p_emp text, p_year integer, p_basis text, p_label text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_choice_offer(p_op text, p_emp text, p_year integer, p_basis text, p_label text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_choice_offer(p_op text, p_emp text, p_year integer, p_basis text, p_label text) TO authenticated;


--
-- Name: FUNCTION fn_leave_choice_read(p_event text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_choice_read(p_event text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_choice_read(p_event text) TO authenticated;


--
-- Name: FUNCTION fn_leave_choice_self(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_choice_self() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_confirmed_guard(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_confirmed_guard(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_correct(p_op_id text, p_settlement_id text, p_disposition text, p_hourly numeric, p_reason text, p_expect jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_correct(p_op_id text, p_settlement_id text, p_disposition text, p_hourly numeric, p_reason text, p_expect jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_correct(p_op_id text, p_settlement_id text, p_disposition text, p_hourly numeric, p_reason text, p_expect jsonb) TO authenticated;


--
-- Name: FUNCTION fn_leave_correct_apply_core(p_op text, p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text, p_basis jsonb, p_clock timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_correct_apply_core(p_op text, p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text, p_basis jsonb, p_clock timestamp with time zone) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_correction_approval_preview(p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_correction_approval_preview(p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_correction_approval_preview(p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text) TO authenticated;


--
-- Name: FUNCTION fn_leave_correction_approval_verify_core(p_approval text, p_expect jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_correction_approval_verify_core(p_approval text, p_expect jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_correction_approve(p_op text, p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text, p_expect jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_correction_approve(p_op text, p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text, p_expect jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_correction_approve(p_op text, p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text, p_expect jsonb) TO authenticated;


--
-- Name: FUNCTION fn_leave_correction_approve_core(p_op text, p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text, p_expect jsonb, p_clock timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_correction_approve_core(p_op text, p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text, p_expect jsonb, p_clock timestamp with time zone) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_correction_context_core(p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_correction_context_core(p_settlement text, p_disposition text, p_hourly numeric, p_reason text, p_ref text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_correction_preview(p_settlement text, p_disposition text, p_hourly numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_correction_preview(p_settlement text, p_disposition text, p_hourly numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_correction_preview(p_settlement text, p_disposition text, p_hourly numeric) TO authenticated;


--
-- Name: FUNCTION fn_leave_correction_quote(p_year integer, p_snapshot jsonb, p_disposition text, p_hourly numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_correction_quote(p_year integer, p_snapshot jsonb, p_disposition text, p_hourly numeric) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_data_ready(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_data_ready(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_earned_for_year(p_stored numeric, p_hire date, p_resign date, p_year integer, p_today date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_earned_for_year(p_stored numeric, p_hire date, p_resign date, p_year integer, p_today date) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_emp_eligible(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_emp_eligible(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_evidence_guard(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_evidence_guard() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_finance_employee_state(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_finance_employee_state(p_emp text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_finance_employee_state(p_emp text) TO authenticated;


--
-- Name: FUNCTION fn_leave_finance_inbox(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_finance_inbox() FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_finance_inbox() TO authenticated;


--
-- Name: FUNCTION fn_leave_finance_notice_read(p_kind text, p_source_id text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_finance_notice_read(p_kind text, p_source_id text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_finance_notice_read(p_kind text, p_source_id text) TO authenticated;


--
-- Name: FUNCTION fn_leave_financial_lock(p_op text, p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_financial_lock(p_op text, p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_finite(p numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_finite(p numeric) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_flags_fp(p_flags jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_flags_fp(p_flags jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_hours_ok(p numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_hours_ok(p numeric) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_audit(p_emp text, p_lines jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_audit(p_emp text, p_lines jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_gate(p_emp text, p_lines jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_gate(p_emp text, p_lines jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_guard(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_guard() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_hook(p_emp text, p_kind text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_hook(p_emp text, p_kind text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_managed(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_managed(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_mode_get(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_mode_get() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_mode_guard(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_mode_guard() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_mode_set(p_op text, p_mode text, p_reason text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_mode_set(p_op text, p_mode text, p_reason text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_post(p_op text, p_emp text, p_kind text, p_source text, p_hours numeric, p_line_ref text, p_line_date date, p_reverses text, p_reason text, p_basis_hourly numeric, p_origin_ref text, p_pending_reason text, p_via text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_post(p_op text, p_emp text, p_kind text, p_source text, p_hours numeric, p_line_ref text, p_line_date date, p_reverses text, p_reason text, p_basis_hourly numeric, p_origin_ref text, p_pending_reason text, p_via text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_post_batch(p_op text, p_emp text, p_via text, p_reason text, p_rows jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_post_batch(p_op text, p_emp text, p_via text, p_reason text, p_rows jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_resync(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_resync(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_scope_add(p_op text, p_emp text, p_reason text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_scope_add(p_op text, p_emp text, p_reason text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_sync(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_sync(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_ledger_sync_via(p_emp text, p_via text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_ledger_sync_via(p_emp text, p_via text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_line_alloc(p_line text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_alloc(p_line text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_line_blockers(p_line text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_blockers(p_line text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_line_confirm_epoch(p_line text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_confirm_epoch(p_line text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_line_confirmed(p_line_ref text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_confirmed(p_line_ref text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_line_dispute(p_op text, p_line text, p_reason text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_dispute(p_op text, p_line text, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_line_dispute(p_op text, p_line text, p_reason text) TO authenticated;


--
-- Name: FUNCTION fn_leave_line_dispute_apply(p_kind text, p_op text, p_line text, p_reason text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_dispute_apply(p_kind text, p_op text, p_line text, p_reason text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_line_dispute_clear(p_op text, p_line text, p_reason text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_dispute_clear(p_op text, p_line text, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_line_dispute_clear(p_op text, p_line text, p_reason text) TO authenticated;


--
-- Name: FUNCTION fn_leave_line_dispute_state(p_line text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_dispute_state(p_line text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_line_flags(p_emp text, p_date date, p_line text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_flags(p_emp text, p_date date, p_line text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_line_fp(p_emp text, p_date date, p_type text, p_hours numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_fp(p_emp text, p_date date, p_type text, p_hours numeric) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_line_reverse(p_op text, p_line text, p_expect jsonb, p_reason text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_line_reverse(p_op text, p_line text, p_expect jsonb, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_line_reverse(p_op text, p_line text, p_expect jsonb, p_reason text) TO authenticated;


--
-- Name: FUNCTION fn_leave_lock_actors(p_target text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_lock_actors(p_target text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_lock_emp(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_lock_emp(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_lock_op(p_op text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_lock_op(p_op text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_map_guard(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_map_guard() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_map_guard_trunc(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_map_guard_trunc() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_my_choice(p_year integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_my_choice(p_year integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_my_choice(p_year integer) TO authenticated;


--
-- Name: FUNCTION fn_leave_normemp(p text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_normemp(p text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_open_year(p_settled integer, p_account_year integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_open_year(p_settled integer, p_account_year integer) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_precision_precheck(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_precision_precheck(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_review_caller(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_caller() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_review_confirm(p_op text, p_snapshot text, p_hash text, p_lines text[], p_ack jsonb, p_note text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_confirm(p_op text, p_snapshot text, p_hash text, p_lines text[], p_ack jsonb, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_review_confirm(p_op text, p_snapshot text, p_hash text, p_lines text[], p_ack jsonb, p_note text) TO authenticated;


--
-- Name: FUNCTION fn_leave_review_confirm_core(p_op text, p_snapshot text, p_hash text, p_lines text[], p_ack jsonb, p_note text, p_clock timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_confirm_core(p_op text, p_snapshot text, p_hash text, p_lines text[], p_ack jsonb, p_note text, p_clock timestamp with time zone) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_review_hash(p_kind text, p_key text, p_through date, p_policy_version integer, p_header_core jsonb, p_items jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_hash(p_kind text, p_key text, p_through date, p_policy_version integer, p_header_core jsonb, p_items jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_review_hash_stored(p_id text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_hash_stored(p_id text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_review_policy_get(p_need_month boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_policy_get(p_need_month boolean) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_review_policy_need(p_keys text[]); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_policy_need(p_keys text[]) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_review_policy_set(p_op text, p_settings jsonb, p_reason text, p_test_fixture boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_policy_set(p_op text, p_settings jsonb, p_reason text, p_test_fixture boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_review_policy_set(p_op text, p_settings jsonb, p_reason text, p_test_fixture boolean) TO authenticated;


--
-- Name: FUNCTION fn_leave_review_policy_valid(s jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_policy_valid(s jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_review_preview(p_op text, p_scope jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_preview(p_op text, p_scope jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_review_preview(p_op text, p_scope jsonb) TO authenticated;


--
-- Name: FUNCTION fn_leave_review_preview_core(p_op text, p_scope jsonb, p_clock date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_preview_core(p_op text, p_scope jsonb, p_clock date) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_review_view(p_snapshot text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_view(p_snapshot text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_review_view(p_snapshot text) TO authenticated;


--
-- Name: FUNCTION fn_leave_review_view_core(p_id text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_review_view_core(p_id text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_settle(p_op_id text, p_emp_id text, p_year integer, p_disposition text, p_hourly numeric, p_hourly_source text, p_basis jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_settle(p_op_id text, p_emp_id text, p_year integer, p_disposition text, p_hourly numeric, p_hourly_source text, p_basis jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_settle(p_op_id text, p_emp_id text, p_year integer, p_disposition text, p_hourly numeric, p_hourly_source text, p_basis jsonb) TO authenticated;


--
-- Name: FUNCTION fn_leave_settle_v2_core(p_op_id text, p_emp_id text, p_year integer, p_disposition text, p_hourly numeric, p_hourly_source text, p_basis jsonb, p_clock timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_settle_v2_core(p_op_id text, p_emp_id text, p_year integer, p_disposition text, p_hourly numeric, p_hourly_source text, p_basis jsonb, p_clock timestamp with time zone) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_shift_apply(p_pairs text[]); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_shift_apply(p_pairs text[]) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_shift_guard_del(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_shift_guard_del() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_shift_guard_ins(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_shift_guard_ins() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_shift_guard_trunc(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_shift_guard_trunc() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_shift_guard_upd(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_shift_guard_upd() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_source_balance(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_source_balance(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_source_basis_effective(p_source text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_source_basis_effective(p_source text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_source_basis_version(p_source text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_source_basis_version(p_source text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_source_closed(p_source text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_source_closed(p_source text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_source_view(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_source_view(p_emp text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_leave_source_view(p_emp text) TO authenticated;


--
-- Name: FUNCTION fn_leave_sources_guard(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_sources_guard() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_src_available(p_source text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_src_available(p_source text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_src_check(p_emp text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_src_check(p_emp text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_src_create(p_op text, p_emp text, p_kind text, p_year integer, p_hours numeric, p_origin text, p_origin_ref text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_src_create(p_op text, p_emp text, p_kind text, p_year integer, p_hours numeric, p_origin text, p_origin_ref text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_src_create_hist(p_op text, p_emp text, p_kind text, p_year integer, p_hours numeric, p_run text, p_note jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_src_create_hist(p_op text, p_emp text, p_kind text, p_year integer, p_hours numeric, p_run text, p_note jsonb) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_src_total(p_source text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_src_total(p_source text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_src_window(p_source text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_src_window(p_source text) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_static_guard(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_static_guard() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_statutory_days(p_hire date, p_today date); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_statutory_days(p_hire date, p_today date) FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_today(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_today() FROM PUBLIC;


--
-- Name: FUNCTION fn_leave_verif_guard(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.fn_leave_verif_guard() FROM PUBLIC;


--
-- Name: TABLE leave_approvers; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.leave_approvers TO service_role;


--
-- Name: TABLE leave_choice_cases; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.leave_choice_cases TO service_role;


--
-- Name: TABLE leave_choice_events; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.leave_choice_events TO service_role;


--
-- Name: TABLE leave_choice_notifications; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.leave_choice_notifications TO service_role;


--
-- Name: TABLE leave_choice_reads; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.leave_choice_reads TO service_role;


--
-- Name: TABLE leave_eligibility_marks; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.leave_eligibility_marks TO service_role;


--
-- Name: TABLE leave_ledger; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.leave_ledger TO service_role;


--
-- Name: TABLE leave_ledger_batches; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.leave_ledger_batches TO service_role;


--
-- Name: TABLE leave_ledger_mode; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.leave_ledger_mode TO service_role;


--
-- Name: TABLE leave_ledger_mode_log; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.leave_ledger_mode_log TO service_role;


--
-- Name: TABLE leave_source_verifications; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.leave_source_verifications TO service_role;


--
-- Name: TABLE leave_sources; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.leave_sources TO service_role;


--
-- PostgreSQL database dump complete
--



-- Exact API ACL; never inherit wider production default grants.
REVOKE ALL ON FUNCTION public.fn_leave_account_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_adjust(text,text,numeric,numeric,jsonb,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_adjust(text,text,numeric,numeric,jsonb,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_adjust_preview(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_adjust_preview(text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_adjust_state(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_alloc_fp(jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_alloc_plan(jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_approval_context_core(text,integer,numeric,text,text,timestamp with time zone) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_approval_lock(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_approval_preview(text,integer,numeric,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_approval_preview(text,integer,numeric,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_approval_take(text,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_approval_take_core(text,text,jsonb,timestamp with time zone) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_approve(text,text,integer,numeric,text,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_approve(text,text,integer,numeric,text,text,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_approve_core(text,text,integer,numeric,text,text,jsonb,timestamp with time zone) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_approver_ins_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_assert_admin() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_assert_ledger_managed(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_backfill_emp(text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_choice_action(text,text,text,integer,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_choice_action(text,text,text,integer,text,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_choice_admin(integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_choice_admin(integer) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_choice_history(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_choice_history(text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_choice_inbox() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_choice_inbox() TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_choice_is_owner() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_choice_offer(text,text,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_choice_offer(text,text,integer,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_choice_read(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_choice_read(text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_choice_self() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_confirmed_guard(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_correct(text,text,text,numeric,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_correct(text,text,text,numeric,text,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_correct_apply_core(text,text,text,numeric,text,text,jsonb,timestamp with time zone) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_correction_approval_preview(text,text,numeric,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_correction_approval_preview(text,text,numeric,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_correction_approval_verify_core(text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_correction_approve(text,text,text,numeric,text,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_correction_approve(text,text,text,numeric,text,text,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_correction_approve_core(text,text,text,numeric,text,text,jsonb,timestamp with time zone) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_correction_context_core(text,text,numeric,text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_correction_preview(text,text,numeric) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_correction_preview(text,text,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_correction_quote(integer,jsonb,text,numeric) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_data_ready(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_earned_for_year(numeric,date,date,integer,date) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_emp_eligible(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_evidence_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_finance_employee_state(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_finance_employee_state(text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_finance_inbox() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_finance_inbox() TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_finance_notice_read(text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_finance_notice_read(text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_financial_lock(text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_finite(numeric) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_flags_fp(jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_hours_ok(numeric) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_audit(text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_gate(text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_hook(text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_managed(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_mode_get() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_mode_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_mode_set(text,text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_post(text,text,text,text,numeric,text,date,text,text,numeric,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_post_batch(text,text,text,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_resync(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_scope_add(text,text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_sync(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_ledger_sync_via(text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_line_alloc(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_line_blockers(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_line_confirm_epoch(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_line_confirmed(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_line_dispute(text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_line_dispute(text,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_line_dispute_apply(text,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_line_dispute_clear(text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_line_dispute_clear(text,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_line_dispute_state(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_line_flags(text,date,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_line_fp(text,date,text,numeric) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_line_reverse(text,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_line_reverse(text,text,jsonb,text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_lock_actors(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_lock_emp(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_lock_op(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_map_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_map_guard_trunc() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_my_choice(integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_my_choice(integer) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_normemp(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_open_year(integer,integer) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_precision_precheck(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_review_caller() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_review_confirm(text,text,text,text[],jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_review_confirm(text,text,text,text[],jsonb,text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_review_confirm_core(text,text,text,text[],jsonb,text,timestamp with time zone) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_review_hash(text,text,date,integer,jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_review_hash_stored(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_review_policy_get(boolean) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_review_policy_need(text[]) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_review_policy_set(text,jsonb,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_review_policy_set(text,jsonb,text,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_review_policy_valid(jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_review_preview(text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_review_preview(text,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_review_preview_core(text,jsonb,date) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_review_view(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_review_view(text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_review_view_core(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_settle(text,text,integer,text,numeric,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_settle(text,text,integer,text,numeric,text,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_settle_v2_core(text,text,integer,text,numeric,text,jsonb,timestamp with time zone) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_shift_apply(text[]) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_shift_guard_del() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_shift_guard_ins() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_shift_guard_trunc() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_shift_guard_upd() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_source_balance(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_source_basis_effective(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_source_basis_version(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_source_closed(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_source_view(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.fn_leave_source_view(text) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_leave_sources_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_src_available(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_src_check(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_src_create(text,text,text,integer,numeric,text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_src_create_hist(text,text,text,integer,numeric,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_src_total(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_src_window(text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_static_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_statutory_days(date,date) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_today() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.fn_leave_verif_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_approval_uses FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_approvers FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_backfill_runs FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_choice_cases FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_choice_events FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_choice_notifications FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_choice_reads FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_confirm_batches FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_confirm_items FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_confirm_lines FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_confirm_reversals FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_confirm_snapshots FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_correction_approval_uses FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_correction_approvals FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_eligibility_marks FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_finance_notice_reads FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_ledger FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_ledger_batches FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_ledger_mode FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_ledger_mode_log FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_ledger_scope FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_ledger_shadow_log FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_line_disputes FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_review_policy FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_settlement_approvals FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_source_basis_versions FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_source_closures FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_source_verifications FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON TABLE public.leave_sources FROM PUBLIC,anon,authenticated,service_role;
GRANT DELETE ON TABLE public.leave_approvers TO service_role;
GRANT INSERT ON TABLE public.leave_approvers TO service_role;
GRANT MAINTAIN ON TABLE public.leave_approvers TO service_role;
GRANT REFERENCES ON TABLE public.leave_approvers TO service_role;
GRANT SELECT ON TABLE public.leave_approvers TO service_role;
GRANT TRIGGER ON TABLE public.leave_approvers TO service_role;
GRANT TRUNCATE ON TABLE public.leave_approvers TO service_role;
GRANT UPDATE ON TABLE public.leave_approvers TO service_role;
GRANT SELECT ON TABLE public.leave_choice_cases TO service_role;
GRANT SELECT ON TABLE public.leave_choice_events TO service_role;
GRANT SELECT ON TABLE public.leave_choice_notifications TO service_role;
GRANT SELECT ON TABLE public.leave_choice_reads TO service_role;
GRANT DELETE ON TABLE public.leave_eligibility_marks TO service_role;
GRANT INSERT ON TABLE public.leave_eligibility_marks TO service_role;
GRANT MAINTAIN ON TABLE public.leave_eligibility_marks TO service_role;
GRANT REFERENCES ON TABLE public.leave_eligibility_marks TO service_role;
GRANT SELECT ON TABLE public.leave_eligibility_marks TO service_role;
GRANT TRIGGER ON TABLE public.leave_eligibility_marks TO service_role;
GRANT TRUNCATE ON TABLE public.leave_eligibility_marks TO service_role;
GRANT UPDATE ON TABLE public.leave_eligibility_marks TO service_role;
GRANT SELECT ON TABLE public.leave_ledger TO service_role;
GRANT SELECT ON TABLE public.leave_ledger_batches TO service_role;
GRANT SELECT ON TABLE public.leave_ledger_mode TO service_role;
GRANT SELECT ON TABLE public.leave_ledger_mode_log TO service_role;
GRANT SELECT ON TABLE public.leave_source_verifications TO service_role;
GRANT SELECT ON TABLE public.leave_sources TO service_role;

INSERT INTO public.leave_ledger_mode(singleton,mode,reason) VALUES(true,'off','Initial controlled release; not enabled');
DO $verify$ BEGIN IF (select mode from public.leave_ledger_mode) IS DISTINCT FROM 'off' OR EXISTS(select 1 from public.leave_approvers) THEN RAISE EXCEPTION 'INITIAL_STATE_INVALID'; END IF; END $verify$;
DO $post$ BEGIN
IF (select count(*) from public.employees)<>14 OR (select md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' order by id collate "C"),'')) from public.employees t)<>'92d432ef3b0293e31726f2cf85b6a7de' THEN RAISE EXCEPTION 'BASELINE_CHANGED: employees';END IF;
IF (select count(*) from public.shifts)<>658 OR (select md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' order by id collate "C"),'')) from public.shifts t)<>'9eee2e4d9a06544463761b7d09e54308' THEN RAISE EXCEPTION 'BASELINE_CHANGED: shifts';END IF;
IF (select count(*) from public.leave_settlements)<>0 OR (select md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' order by id collate "C"),'')) from public.leave_settlements t)<>'d41d8cd98f00b204e9800998ecf8427e' THEN RAISE EXCEPTION 'BASELINE_CHANGED: leave_settlements';END IF;
IF (select count(*) from public.leave_account_audit)<>0 OR (select md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' order by id collate "C"),'')) from public.leave_account_audit t)<>'d41d8cd98f00b204e9800998ecf8427e' THEN RAISE EXCEPTION 'BASELINE_CHANGED: leave_account_audit';END IF;
IF (select count(*) from public.leave_settlement_corrections)<>0 OR (select md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' order by id collate "C"),'')) from public.leave_settlement_corrections t)<>'d41d8cd98f00b204e9800998ecf8427e' THEN RAISE EXCEPTION 'BASELINE_CHANGED: leave_settlement_corrections';END IF;
END $post$;
COMMIT;
