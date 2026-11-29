/* 產生「環境守門檔」：apply_<ENV>.sql／rollback_<ENV>.sql（只在本機離線產生；不連任何資料庫）。
   用法：node gen_guarded.js --env TESTDB|PROD|LOCAL --pre pre.json [--post post.json] [--baseline base.json] [--out dir]
     base.json ＝ 任何暫裝之前（原狀）的快照；產生 baseline_check_<ENV>.sql，清理完成後執行以確認回到原狀
     pre.json  ＝ 套用前在目標環境執行 snapshot_readonly.sql 的結果（用於 apply 守門）
     post.json ＝ 套用後同一份查詢的結果（用於 rollback 守門：被刪除的函式必須與當時完全相同）
   沒有快照時，守門檔仍會產生，但守門會「失敗即關閉」（一律中止並說明），不會放行。
   守門內容（逐項比對，各自有錯誤訊息）：① 叢集識別（資料庫、system_identifier、專案代號、auth.instances）＋員工名單指紋，並與 env_pins.json 釘住的專案代號核對
            ② 欄位（型別／預設值／NOT NULL）與 enum ③ 觸發器完整定義＋啟用狀態 ④ 依賴函式與觸發器函式本體＋owner＋ACL＋config
            ⑤ 新表 RLS／政策／權限。只看名稱不算數。 */
const fs=require('fs'), path=require('path');
const here=__dirname, root=path.join(here,'..','..','..');
const SNAP_SQL=fs.readFileSync(path.join(here,'snapshot_readonly.sql'),'utf8').replace(/--[^\n]*\n/g,'').trim().replace(/;\s*$/,'').replace(/ as snapshot$/,'');
// 陣列項目差異（用在錯誤訊息：列出與快照不同的項目名）
const diffNames=(k)=>`(select string_agg(distinct coalesce(e->>'sig', (e->>'t')||coalesce('.'||(e->>'n'),'')), ', ') from (
    select e from jsonb_array_elements(v->'${k}') e where not (x->'${k}') @> jsonb_build_array(e)
    union all select e from jsonb_array_elements(x->'${k}') e where not (v->'${k}') @> jsonb_build_array(e)) d)`;
function guard(env, snap, label){
  const lit=snap?"'"+JSON.stringify(snap).replace(/'/g,"''")+"'::jsonb":'null';
  return `-- ═══ 環境守門（${env}／${label}；由 gen_guarded.js 產生；失敗即關閉）═══
do $envguard$
declare v jsonb; x jsonb := ${lit};
begin
  if x is null then
    raise exception 'GUARD(${env}) 尚未填入環境快照：請先唯讀執行 snapshot_readonly.sql，再用 gen_guarded.js 重新產生本檔（沒有任何變更）';
  end if;
  select ${SNAP_SQL.replace(/^select /i,'')} into v;
  if v->'cluster' is distinct from x->'cluster' then
    raise exception 'GUARD(${env}) 這個資料庫不是 ${env}（叢集識別不符：預期 % ，實際 % ）— 已中止，沒有任何變更', x->'cluster', v->'cluster';
  end if;
  if v->>'emp_hash' <> x->>'emp_hash' then
    raise exception 'GUARD(${env}) 這個資料庫不是 ${env}（員工名單指紋不符）— 已中止，沒有任何變更';
  end if;
  if v->>'cols_hash' <> x->>'cols_hash' then
    raise exception 'GUARD(${env}) 相關資料表欄位（型別／預設值／NOT NULL）與快照不同 — 已中止';
  end if;
  if v->>'enums_hash' <> x->>'enums_hash' then
    raise exception 'GUARD(${env}) enum 型別內容與快照不同 — 已中止';
  end if;
  if v->'triggers' is distinct from x->'triggers' then
    raise exception 'GUARD(${env}) 相關資料表的觸發器（含完整定義與啟用狀態）與快照不同：% — 已中止', ${diffNames('triggers')};
  end if;
  if v->'objects' is distinct from x->'objects' then
    raise exception 'GUARD(${env}) 既有函式（簽章／定義本體／ACL／擁有者／search_path）與快照不同：% — 不可取代或刪除與預期不符的物件，已中止', ${diffNames('objects')};
  end if;
  if v->'new_tables' is distinct from x->'new_tables' then
    raise exception 'GUARD(${env}) 新表的 RLS／政策／權限／欄位與快照不同：% — 已中止', ${diffNames('new_tables')};
  end if;
end $envguard$;
`;
}
const PINS=JSON.parse(fs.readFileSync(path.join(here,'env_pins.json'),'utf8'));
function checkPin(env,snap,label){
  if(!snap||env==='LOCAL') return;
  const pin=PINS[env]||{}, c=snap.cluster||{};
  if(!pin.sysid) throw new Error(`拒絕產生：${env} 尚未釘選 system_identifier（env_pins.json）；請在授權的唯讀檢查取得後填入——沒有釘選就不產生守門檔`);
  if(!c.sysid||String(c.sysid)!==String(pin.sysid)) throw new Error(`拒絕產生：${label}快照的 system_identifier（${c.sysid}）與 ${env} 的釘選值（${pin.sysid}）不符或缺漏`);
  if(c.db!==pin.db) throw new Error(`拒絕產生：${label}快照的資料庫名稱（${c.db}）與 ${env} 的釘選值（${pin.db}）不符`);
  // 選用識別：快照有讀到就必須與釘選值相符（讀不到不當作通過的依據，也不當作失敗；system_identifier 才是必備）
  if(c.project_ref!=null&&pin.project_ref&&c.project_ref!==pin.project_ref) throw new Error(`拒絕產生：${label}快照的專案代號（${c.project_ref}）與 ${env} 的釘選值（${pin.project_ref}）不符`);
}
function build(env, preSnap, postSnap){
  checkPin(env,preSnap,'套用前'); checkPin(env,postSnap,'回復前');
  const mig=fs.readFileSync(path.join(root,'docs/migrations/20261128_voucher_hold_checkout.sql'),'utf8');
  const rb=fs.readFileSync(path.join(root,'docs/migrations/20261128_voucher_hold_checkout_rollback.sql'),'utf8');
  const put=(txt,g)=>{ const i=txt.search(/^begin;/m); if(i<0) throw new Error('找不到 begin;'); const j=txt.indexOf('\n',i)+1; return txt.slice(0,j)+g+txt.slice(j); };
  return { apply: put(mig, guard(env, preSnap, '套用前')), rollback: put(rb, guard(env, postSnap, '回復前')) };
}
// 清理後「回到基準」檢查：把清理前保存的基準快照當預期值，只讀比對（失敗＝還有東西沒清乾淨或被動過）
function buildBaselineCheck(env, baseSnap){ checkPin(env,baseSnap,'基準'); return `-- 回到基準的檢查（${env}；只讀；任何差異即報錯並列出差異項）\nbegin;\n`+guard(env, baseSnap, '清理後比對基準')+'rollback;\n'; }
module.exports={build,guard,buildBaselineCheck};
if(require.main===module){
  const a=process.argv.slice(2); const get=k=>{ const i=a.indexOf(k); return i>=0?a[i+1]:null; };
  const env=get('--env'); if(!['TESTDB','PROD','LOCAL'].includes(env)){ console.error('--env 必須是 TESTDB|PROD|LOCAL'); process.exit(2); }
  const rd=f=>f?JSON.parse(fs.readFileSync(f,'utf8')):null;
  const out=get('--out')||here; const r=build(env, rd(get('--pre')), rd(get('--post')));
  if(get('--baseline')) fs.writeFileSync(path.join(out,'baseline_check_'+env+'.sql'), buildBaselineCheck(env, rd(get('--baseline'))));
  fs.writeFileSync(path.join(out,'apply_'+env+'.sql'), r.apply); fs.writeFileSync(path.join(out,'rollback_'+env+'.sql'), r.rollback);
  console.log('產生', path.join(out,'apply_'+env+'.sql'), '與', path.join(out,'rollback_'+env+'.sql'), (get('--pre')?'':'（apply 無快照：失敗即關閉）'), (get('--post')?'':'（rollback 無快照：失敗即關閉）'));
}
