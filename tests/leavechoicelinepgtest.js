/* 特休確認單的 LINE 通知：在本機真的 Postgres 套 release.sql，再跑真的 Edge Function 原始碼（LINE 換成假的）。
   不連任何線上資料庫，也不會送出任何 LINE。
   需要：環境變數 LEAVE_LINE_PG（本機空資料庫的 psql 連線字串，例 "host=/tmp/pg port=5544 dbname=t user=postgres"）。
   沒有就標示「未執行」並以 0 結束。年度窗口只在 12 月開，所以 12 月以外也標示未執行。 */
const fs=require('fs'),path=require('path'),{spawn}=require('child_process');
const PG=process.env.LEAVE_LINE_PG;
if(!PG||!/host=(\/|127\.0\.0\.1|localhost)/.test(PG)){ console.log('未執行：沒有本機 Postgres（LEAVE_LINE_PG）'); process.exit(0); }
const tw=new Date(Date.now()+8*3600e3), YEAR=tw.getUTCFullYear();
if(tw.getUTCMonth()!==11){ console.log('未執行：不在 12 月的選擇期間'); process.exit(0); }
const root=process.env.INDEX_PATH?path.dirname(process.env.INDEX_PATH):path.join(__dirname,'..');
const REL=path.join(root,'docs/prod-release/leave-line-notify-20261226');
let pass=0,fail=0; const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
function sql(text){ return new Promise(res=>{ const p=spawn('psql',[PG,'-X','-q','-A','-t','-v','ON_ERROR_STOP=1']); let o='',e='';
  p.stdout.on('data',d=>o+=d); p.stderr.on('data',d=>e+=d); p.on('close',c=>res({ok:c===0,out:o.trim(),err:e.trim()})); p.stdin.end(text); }); }
const lit=v=>v==null?'null':"'"+String(v).replace(/'/g,"''")+"'";
const U={boss:'00000000-0000-0000-0000-0000000000a1',boss2:'00000000-0000-0000-0000-0000000000a2',admin:'00000000-0000-0000-0000-0000000000a3',mgr:'00000000-0000-0000-0000-0000000000a4',c1:'00000000-0000-0000-0000-0000000000b1',c4:'00000000-0000-0000-0000-0000000000b4'};
async function rpc(who,name,args){
  const role=who==='service'?'service_role':who==='anon'?'anon':'authenticated', claims=JSON.stringify(who==='service'||who==='anon'?{role}:{sub:U[who],role});
  const a=Object.entries(args||{}).map(([k,v])=>`${k}=>${typeof v==='number'?v:lit(v)}`).join(',');
  const r=await sql(`set request.jwt.claims=${lit(claims)}; set role ${role}; select public.${name}(${a});`);
  return r.ok?{data:r.out?JSON.parse(r.out):null,error:null}:{data:null,error:{message:r.err}};
}
const code=r=>r.error?(r.error.message.match(/(LEAVE|HR08)\.[A-Z_]+|permission denied/)||[r.error.message])[0]:null;
/* 真的 Edge Function：轉成 JS、換掉 import、注入假的 LINE 與接到本機庫的 createClient */
function edge({line,token='tok'}){
  const ts=require(process.env.TS_LIB||'typescript');
  let src=fs.readFileSync(path.join(root,'supabase/functions/line-leave-choice-notify/index.ts'),'utf8').replace(/^import .*$/m,'');
  const js=ts.transpileModule(src,{compilerOptions:{target:'ES2022',module:'None'}}).outputText;
  let handler; const env={SUPABASE_URL:'http://local',SUPABASE_SERVICE_ROLE_KEY:'svc',SUPABASE_ANON_KEY:'anon',LINE_CHANNEL_ACCESS_TOKEN:token};
  const Deno={env:{get:k=>env[k]},serve:f=>{handler=f;}};
  const createClient=(url,key,o)=>({rpc:(n,a)=>rpc(key==='svc'?'service':((o.global.headers.Authorization.match(/user-(\w+)/)||[])[1]||'anon'),n,a)});
  new Function('Deno','createClient','fetch','console',js)(Deno,createClient,line,{error(){}});
  return async(who,body)=>{ const r=await handler(new Request('http://x',{method:'POST',headers:{Authorization:'Bearer user-'+who,apikey:'anon','Content-Type':'application/json'},body:JSON.stringify(body)})); const t=await r.text(); return Object.assign(JSON.parse(t),{raw:t}); };
}
const lineFake=(script)=>{ const calls=[],accepted=new Set(); const f=async(u,o)=>{ const b=JSON.parse(o.body),k=o.headers['X-Line-Retry-Key']; const step=script.length>1?script.shift():script[0]; calls.push({k,to:b.to,text:b.messages[0].text});
    if(step==='timeout-accepted'){ accepted.add(k); throw new Error('timeout'); }
    if(step==='timeout') throw new Error('timeout');
    if(step===200){ if(accepted.has(k)) return new Response('{}',{status:409}); accepted.add(k); return new Response('{}',{status:200}); }
    return new Response('{"message":"x"}',{status:step}); };
  f.calls=calls; f.accepted=accepted; return f; };
const one=async q=>(await sql(q)).out;
(async()=>{
  let r=await sql(fs.readFileSync(path.join(root,'docs/testdb/leave-line-notify/local_stub.sql'),'utf8')); if(!r.ok){ console.log('stub 失敗',r.err); process.exit(1); }
  console.log('① 套用與權限');
  r=await sql(fs.readFileSync(path.join(REL,'release.sql'),'utf8')); ok('release.sql 套得上',r.ok,r.err);
  r=await sql(fs.readFileSync(path.join(REL,'release.sql'),'utf8')); ok('重複套用會中止，不覆蓋',!r.ok&&/RELEASE 中止/.test(r.err),r.err);
  await sql(`insert into leave_choice_cases(id,emp_id,year,basis_revision) values('k1','zz-c1',${YEAR},'b'),('k2','zz-c2',${YEAR},'b'),('k3','zz-c3',${YEAR},'b'),('k4','zz-c4',${YEAR},'b'),('k5','zz-c5',${YEAR+1},'b'),('kb','zz-boss',${YEAR},'b');`);
  for(const w of ['anon','c1','boss','service']){ const role={anon:'anon',service:'service_role'}[w]||'authenticated'; const x=await sql(`set role ${role}; insert into leave_choice_line_sends(case_id,case_revision,send_day,status,message,recipient_fp,requested_by) values('k1',0,current_date,'sent','x','x','zz-boss');`); ok(`${role} 不能直接寫發送紀錄`,!x.ok&&/permission denied/.test(x.err),x.err); }
  ok('登入的人不能直接讀發送紀錄',!(await sql('set role authenticated; select * from leave_choice_line_sends;')).ok);
  for(const w of ['anon','c1','mgr','boss']){ ok(`${w} 拿不到收件人代碼（payload）`,code(await rpc(w,'fn_leave_choice_line_payload',{p_send:'00000000-0000-0000-0000-000000000000'}))==='permission denied'); ok(`${w} 不能改發送結果（finish）`,code(await rpc(w,'fn_leave_choice_line_finish',{p_send:'00000000-0000-0000-0000-000000000000',p_result:'sent',p_http:200}))==='permission denied'); }
  ok('文字函式不對外',code(await rpc('boss','fn_leave_choice_line_text',{p_name:'x',p_year:YEAR,p_status:'pending'}))==='permission denied');

  console.log('\n② 誰能發');
  ok('未登入：擋',code(await rpc('anon','fn_leave_choice_line_claim',{p_case:'k1',p_revision:0}))==='permission denied');
  for(const w of ['c1','mgr','admin']) ok(`${w}：擋`,code(await rpc(w,'fn_leave_choice_line_claim',{p_case:'k1',p_revision:0}))==='LEAVE.FORBIDDEN');
  ok('不是老闆的人查不存在的單，也只看到沒權限',code(await rpc('c1','fn_leave_choice_line_claim',{p_case:'nope',p_revision:0}))==='LEAVE.FORBIDDEN');
  ok('老闆不能發給自己',code(await rpc('boss','fn_leave_choice_line_claim',{p_case:'kb',p_revision:0}))==='LEAVE.SELF_APPROVAL');
  await sql(`update employees set blocked=true where id='zz-boss'`); ok('留停中的老闆：擋',code(await rpc('boss','fn_leave_choice_line_claim',{p_case:'k1',p_revision:0}))==='HR08.SUSPENDED'); await sql(`update employees set blocked=false`);
  ok('沒綁 LINE：擋',code(await rpc('boss','fn_leave_choice_line_claim',{p_case:'k2',p_revision:0}))==='LEAVE.LINE_NOT_BOUND');
  ok('關閉通知：擋',code(await rpc('boss','fn_leave_choice_line_claim',{p_case:'k3',p_revision:0}))==='LEAVE.LINE_NOTIFY_OFF');
  ok('不在選擇期間：擋',code(await rpc('boss','fn_leave_choice_line_claim',{p_case:'k5',p_revision:0}))==='LEAVE.WINDOW_CLOSED');
  ok('版次舊了：擋',code(await rpc('boss','fn_leave_choice_line_claim',{p_case:'k1',p_revision:3}))==='LEAVE.STALE');
  await sql(`update employees set employment_type='contractor' where id='zz-c1'`); ok('不適用特休：擋',code(await rpc('boss','fn_leave_choice_line_claim',{p_case:'k1',p_revision:0}))==='LEAVE.NOT_APPLICABLE'); await sql(`update employees set employment_type='full_time' where id='zz-c1'`);
  ok('以上都沒留下任何發送紀錄',await one('select count(*) from leave_choice_line_sends')==='0');

  console.log('\n③ 狀態清單');
  let st=(await rpc('boss','fn_leave_choice_line_status',{p_year:YEAR})).data, by=o=>Object.fromEntries(o.items.map(x=>[x.caseId,x]));
  ok('可以發、沒綁、關閉、自己 四種都分得出來',by(st).k1.block===null&&by(st).k2.block==='not_bound'&&by(st).k3.block==='notify_off'&&by(st).kb.block==='self',st);
  ok('狀態裡沒有 LINE 代碼',!/Uc1|Uboss|line_user_id/.test(JSON.stringify(st)));
  const pv=by(st).k1.preview; ok('預覽沒有時數、金額、折薪、結轉',!/小時|時數|元|\$|折薪|結轉/.test(pv),pv);
  ok('連結正確，網址裡沒有姓名或單號',/\/\?go=leave-choice&openExternalBrowser=1#staff$/m.test(pv)&&!/k1|zz-/.test(pv));
  st=(await rpc('admin','fn_leave_choice_line_status',{p_year:YEAR})).data; ok('一般管理員看得到狀態、看不到內容預覽',st.isOwner===false&&st.items.every(x=>x.preview===null));
  for(const w of ['c1','mgr']) ok(`${w} 看不到狀態清單`,code(await rpc(w,'fn_leave_choice_line_status',{p_year:YEAR}))==='LEAVE.FORBIDDEN');

  console.log('\n④ 發送：真的 Edge Function 原始碼＋假 LINE');
  let L=lineFake([200]), go=edge({line:L});
  let a=await go('c1',{caseId:'k1',revision:0}); ok('員工自己打 API：擋，LINE 沒被呼叫',a.ok===false&&a.code==='LEAVE.FORBIDDEN'&&L.calls.length===0,a);
  a=await edge({line:L,token:''})('boss',{caseId:'k1',revision:0}); ok('沒有 LINE 金鑰：先擋，不佔用今天的額度',a.code==='NO_TOKEN'&&await one('select count(*) from leave_choice_line_sends')==='0');
  a=await go('boss',{caseId:'k1',revision:0,to:'Uevil',text:'evil'}); ok('老闆發送成功',a.ok===true,a);
  ok('收件人和文字由資料庫決定，外面塞的不理',L.calls.length===1&&L.calls[0].to==='Uc1'&&L.calls[0].text===pv);
  ok('回給瀏覽器的內容沒有 LINE 代碼',!/Uc1/.test(a.raw),a.raw);
  a=await go('boss',{caseId:'k1',revision:0}); ok('同一天再按：擋',a.code==='LEAVE.LINE_ALREADY_SENT'&&L.calls.length===1,a);
  a=await go('boss2',{caseId:'k1',revision:0}); ok('換另一位老闆按：也擋',a.code==='LEAVE.LINE_ALREADY_SENT'&&L.calls.length===1,a);
  st=(await rpc('boss','fn_leave_choice_line_status',{p_year:YEAR})).data; ok('清單顯示今天已送出',by(st).k1.block==='sent_today'&&by(st).k1.last.status==='sent');
  await sql(`update leave_choice_line_sends set send_day=send_day-1, created_at=created_at-interval '1 day'`);
  st=(await rpc('boss','fn_leave_choice_line_status',{p_year:YEAR})).data; ok('隔天可以再提醒',by(st).k1.block===null&&by(st).k1.last.status==='sent');
  a=await go('boss',{caseId:'k1',revision:0}); ok('隔天再發成功，用新的一筆',a.ok&&L.calls.length===2&&L.calls[0].k!==L.calls[1].k,a);
  await sql(`update leave_choice_cases set status='submitted',effective_choice='cash',revision=1 where id='k1'`);
  a=await go('boss',{caseId:'k1',revision:1}); ok('已經選好的單：不發',a.code==='LEAVE.LINE_NOT_NEEDED'&&L.calls.length===2,a);
  st=(await rpc('boss','fn_leave_choice_line_status',{p_year:YEAR})).data; ok('已經選好的單：清單標成不用發',by(st).k1.block==='done');
  await sql(`update leave_choice_cases set status='returned',effective_choice=null,revision=2 where id='k1'`);
  a=await go('boss',{caseId:'k1',revision:2}); ok('退回後同一天可以發，文字換成退回版',a.ok&&/已退回/.test(L.calls[2].text)&&!/小時|折薪|結轉/.test(L.calls[2].text),L.calls[2]);

  console.log('\n⑤ 連線中斷與重送');
  L=lineFake(['timeout-accepted',200]); go=edge({line:L});
  a=await go('boss',{caseId:'k4',revision:0}); ok('LINE 收下了但回應掉了 → 自動用同一把鑰匙確認，結果是已送出，實際只有一則',a.ok&&L.calls.length===2&&L.calls[0].k===L.calls[1].k&&L.accepted.size===1,a);
  await sql(`delete from leave_choice_line_sends where case_id='k4'`);
  L=lineFake(['timeout-accepted','timeout',200]); go=edge({line:L});
  a=await go('boss',{caseId:'k4',revision:0}); ok('兩次都沒回應 → 說結果不明，不說成功',a.ok===false&&a.code==='LINE_UNKNOWN',a);
  st=(await rpc('boss','fn_leave_choice_line_status',{p_year:YEAR})).data; ok('清單顯示不明、可以再按',by(st).k4.block===null&&by(st).k4.last.status==='unknown');
  a=await go('boss',{caseId:'k4',revision:0}); ok('再按一次：同一把鑰匙，LINE 回 409，記成已送出，仍然只有一則',a.ok&&a.http===409&&new Set(L.calls.map(c=>c.k)).size===1&&L.accepted.size===1,a);
  await sql(`delete from leave_choice_line_sends where case_id='k4'`);
  L=lineFake(['timeout','timeout',200]); go=edge({line:L}); await go('boss',{caseId:'k4',revision:0}); await sql(`update employees set line_user_id='Uc4new' where id='zz-c4'`);
  a=await go('boss',{caseId:'k4',revision:0}); ok('不明之後換綁 LINE：開新的一筆，不拿舊鑰匙送給新的人',a.ok&&L.calls[2].to==='Uc4new'&&L.calls[2].k!==L.calls[0].k,a);
  await sql(`delete from leave_choice_line_sends where case_id='k4'`);
  L=lineFake([429,200]); go=edge({line:L}); a=await go('boss',{caseId:'k4',revision:0}); ok('LINE 明確拒收（429）：記失敗、不自動重打',a.code==='LINE_REJECTED'&&L.calls.length===1,a);
  a=await go('boss',{caseId:'k4',revision:0}); ok('失敗後同一天可以重發',a.ok&&L.calls.length===2,a);

  console.log('\n⑥ 同時按');
  await sql(`delete from leave_choice_line_sends where case_id='k4'`);
  L=lineFake([200]); go=edge({line:L});
  const many=await Promise.all(Array.from({length:8},(_,i)=>go(i%2?'boss':'boss2',{caseId:'k4',revision:0})));
  ok('兩位老闆同時按 8 次：只有一則送出',many.filter(x=>x.ok).length===1&&L.calls.length===1,many.map(x=>x.code));
  await sql(`delete from leave_choice_line_sends where case_id='k4'`);
  const c1=await rpc('boss','fn_leave_choice_line_claim',{p_case:'k4',p_revision:0}); await sql(`update leave_choice_cases set status='submitted',effective_choice='carry',revision=1 where id='k4'`);
  ok('搶到之後、送出之前員工剛好選好了：不送',(await rpc('service','fn_leave_choice_line_payload',{p_send:c1.data.sendId})).data.go===false);
  await rpc('service','fn_leave_choice_line_finish',{p_send:c1.data.sendId,p_result:'sent',p_http:200}); await rpc('service','fn_leave_choice_line_finish',{p_send:c1.data.sendId,p_result:'failed',p_http:null});
  ok('已送出的紀錄不會被晚到的失敗蓋掉',await one(`select status from leave_choice_line_sends where id='${c1.data.sendId}'`)==='sent');

  console.log('\n⑦ 退回');
  r=await sql(fs.readFileSync(path.join(REL,'rollback.sql'),'utf8')); ok('rollback.sql 跑得完',r.ok,r.err);
  ok('新增的東西都清掉，確認單還在',await one(`select (to_regclass('public.leave_choice_line_sends') is null)::text||(select count(*) from pg_proc where proname like 'fn\\_leave\\_choice\\_line\\_%')||(select count(*) from leave_choice_cases)`)==='true06');
  r=await sql(fs.readFileSync(path.join(REL,'release.sql'),'utf8')); ok('退回後可以再套一次',r.ok,r.err);
  console.log(`\n${pass} 通過 / ${fail} 失敗`); process.exit(fail?1:0);
})();
