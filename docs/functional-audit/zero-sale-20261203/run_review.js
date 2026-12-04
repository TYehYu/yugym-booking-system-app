/* 審核頁（openGrantApprove）合約金額標題列：0 元不被換成定價。真實函式（惰性載入）＋合成讀取邊界；不寫入、不發券。 */
const assert=require('assert');const {mk,NEWS,OLD}=require('./loader.js');
async function probe(src,deal,{listPrice=1200,withDeal=true}={}){
  const payload={member_id:'m1',plan_id:'pl',plan:{name:'TEST FIXTURE',ticket_type_id:'tt'},listPrice,sessions:12,total:12,method:'cash',installCount:1,isInstall:false,paidAmount:0,voucherN:0,voucherAmt:0,creditUse:0};
  if(withDeal)payload.dealAmount=deal;
  const m=mk(src,{get:()=>[]});const modals=[],writes=[];
  Object.assign(m.base,{
    isDeskLike:()=>true,showModal:h=>{modals.push(h);},showToast:()=>{},adoptNoticeFill:()=>{},
    dbGet:async(t,id)=>t==='ticket_grant_requests'?{id:'req1',status:'pending',contract_id:'c1',member_id:'m1',member_name:'TEST FIXTURE',plan_name:'TEST FIXTURE',sessions:12,payload}
      :t==='contracts'?{id:'c1',signed_at:'2026-12-03T00:00:00Z',sign_type:'paper',amount:0}:null,
    dbPut:async(t,r)=>{writes.push({t,r});},dbDel:async()=>{writes.push('del');},
    SESSION:{id:'synthetic-actor',role:'admin'},sb:null,CLOUD:false});
  await m.ctx.openGrantApprove('req1');
  return {html:modals.join('\n'),writes};
}
const head=h=>{const m=/合約金額 \$([\d,]+)(（定價 \$([\d,]+)）)?/.exec(h);return m?{amt:m[1],list:m[3]||null}:null;};
(async()=>{
  const cases=[[0,'0',null],['0','0',null],[0.0,'0',null],['0.00','0',null],[900,'900',null],['900','900',null],
    ['',  '1,200',null],['   ','1,200',null],[null,'1,200',null],[undefined,'1,200',null],[-5,'1,200',null],['abc','1,200',null],[NaN,'1,200',null]];
  // 修正前：證明缺陷（0 與 "0" 被換成定價）
  const b0=head((await probe(OLD,0)).html),bs=head((await probe(OLD,'0')).html);
  assert.strictEqual(b0.amt,'1,200','old source must reproduce 0 -> list price');assert.strictEqual(bs.amt,'1,200','old "0" too');
  for(const [v,expAmt] of cases.map(c=>[c[0],c[1]])){
    const r=await probe(NEWS,v);const h=head(r.html);
    assert(h,'title line present for '+JSON.stringify(v));
    assert.strictEqual(h.amt,expAmt,'amount '+JSON.stringify(v)+' => '+JSON.stringify(h));
    assert.strictEqual(r.writes.length,0,'viewing must not write');
    if(expAmt==='0')assert.strictEqual(h.list,'1,200','zero deal still shows list price note');
    if(expAmt==='900')assert.strictEqual(h.list,'1,200','discount shows list note');
    if(expAmt==='1,200')assert.strictEqual(h.list,null,'fallback to list shows no duplicate note');
  }
  // 欄位完全缺（舊 payload）→ 沿用定價
  const miss=head((await probe(NEWS,undefined,{withDeal:false})).html);assert.strictEqual(miss.amt,'1,200');
  // listPrice 也沒有且 deal 為 0：仍為 0，不出現定價註記
  const z=head((await probe(NEWS,0,{listPrice:0})).html);assert.strictEqual(z.amt,'0');assert.strictEqual(z.list,null);
  // 非 0 金額輸出前後逐字相同
  for(const v of [900,'900','',null]){assert.strictEqual((await probe(OLD,v)).html,(await probe(NEWS,v)).html,'unchanged for '+JSON.stringify(v));}
  // 隱藏欄 gr-amt 對 0 保留 0（既有行為，未改）
  const hid=/id="gr-amt" value="([^"]*)"/.exec((await probe(NEWS,0)).html);assert.strictEqual(hid&&hid[1],'0');
  console.log('PASS review header: old counterexample(0/"0"); 13 input shapes; missing field; zero list; nonzero identical to old; hidden gr-amt keeps 0; no writes');
})().catch(e=>{console.error(e);process.exitCode=1;});
