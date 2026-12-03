begin;set local lock_timeout='5s';set local statement_timeout='30s';
do $$begin if (select system_identifier::text from pg_control_system())<>'7637215626725903220' or current_user<>'postgres' or (select mode from leave_ledger_mode)<>'off' then raise exception 'IDENTITY_OR_MODE';end if;if md5(pg_get_functiondef('public.fn_leave_backfill_emp(text,text)'::regprocedure))<>'ed2ef31ced85c281772e91ccd49c623c' then raise exception 'BODY_VERSION_CHANGED';end if;end$$;
CREATE OR REPLACE FUNCTION public.fn_leave_backfill_emp(p_run text, p_emp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
end $function$;

do $$begin if has_function_privilege('authenticated','public.fn_leave_backfill_emp(text,text)','execute') or has_function_privilege('anon','public.fn_leave_backfill_emp(text,text)','execute') or has_function_privilege('service_role','public.fn_leave_backfill_emp(text,text)','execute') then raise exception 'PRIVATE_ACL_CHANGED';end if;end$$;commit;
