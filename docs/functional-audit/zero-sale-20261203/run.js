const fs=require('fs'),vm=require('vm'),assert=require('assert'),cp=require('child_process'),path=require('path');
const repo=path.resolve(__dirname,'../../..');
const current=fs.readFileSync(path.join(repo,'index.html'),'utf8');
const old=cp.execFileSync('git',['show','4d549fd8885798e878044409c8bf6c6bcbcd73b8:index.html'],{cwd:repo,maxBuffer:20000000}).toString();
function def(src,name){
  const m=new RegExp('^(?:async\\s+)?function\\s+'+name+'\\s*\\(','m').exec(src);
  assert(m,'missing '+name);let acc='';
  for(const line of src.slice(m.index).split('\n')){acc+=(acc?'\n':'')+line;try{new vm.Script(acc);return acc;}catch{}}
  throw Error('cannot parse '+name);
}
async function probe(src,{amount='0',install=1,vouchers=0,credit=0,contract=false}={}){
  const fields={
    'gt-member':{value:'synthetic-member'},'gt-plan':{value:'synthetic-plan'},
    'gt-amount':{value:amount},'gt-method':{value:'cash'},'gt-install':{value:String(install)},
    'gt-note':{value:''},'gt-pay':{value:'paid'},'gt-voucher':{value:String(vouchers)},
    'gt-credit':{value:String(credit)},'gt-credit-hint':{textContent:''},'gt-voucher-calc':{innerHTML:''}
  };
  const confirmations=[],writes=[],toasts=[];
  const plan={id:'synthetic-plan',name:'TEST FIXTURE',ticket_type_id:'synthetic-type',sessions_base:12,sessions_bonus:0,unit_price:100,list_price:1200,installment:true};
  const ctx=vm.createContext({
    window:{_grantSalesActive:contract?{coach_id:'synthetic-coach'}:null,_ctBody:contract?'TEST FIXTURE ONLY':null,_gtVoucherMax:3,_gtCreditMax:500},
    document:{getElementById:id=>fields[id]||null},TODAY:new Date('2026-12-03T04:00:00Z'),SESSION:{id:'synthetic-actor'},
    dbGet:async table=>table==='course_plans'?plan:{id:'synthetic-member',name:'TEST FIXTURE'},
    dbGetAll:async()=>[],ymd:()=> '2026-12-03',confirm:()=>{throw Error('unexpected duplicate confirmation');},
    gtNeedsContract:()=>contract,invReadFields:()=>({}),invCheckFields:()=>null,invSummaryHTML:()=>'',escH:s=>String(s),
    bkAskOverlay:async(html,yes,no)=>{confirmations.push({html,yes,no});return false;},
    dbPut:async(table,row)=>{writes.push({table,row});throw Error('TEST STOP before persistence');},
    showToast:msg=>toasts.push(msg),dbFriendlyError:e=>e.message,uid:()=> 'synthetic-contract'
  });
  for(const name of ['splitSessions','splitAmount','voucherCapOf','gtCreditHint','gtVoucherCalc','submitGrant'])vm.runInContext(def(src,name),ctx);
  await ctx.gtCreditHint();await ctx.gtVoucherCalc();await ctx.submitGrant();
  return {confirmations,writes,toasts,fields};
}
(async()=>{
  const before=await probe(old);
  assert(before.confirmations[0].html.includes('$1,200'),'old source must reproduce zero becoming list price');
  const zero=await probe(current);
  assert.strictEqual(zero.confirmations.length,1,'zero still requires confirmation');
  assert(zero.confirmations[0].html.includes('gr-amt-v">$0</span>'),'explicit zero must stay zero');
  assert.strictEqual(zero.confirmations[0].yes,before.confirmations[0].yes,'confirm action preserved');
  assert.strictEqual(zero.confirmations[0].no,before.confirmations[0].no,'return action preserved');
  assert.strictEqual(zero.writes.length,0,'cancelling confirmation must not persist');
  assert(zero.fields['gt-voucher-calc'].innerHTML.includes('$0'),'preview stays zero');
  for(const amount of ['','   ','1200','900','0.00','-0']){
    const result=await probe(current,{amount});
    const expected=['0.00','-0'].includes(amount)?0:(amount.trim()===''?1200:Number(amount));
    assert(result.confirmations[0].html.includes('gr-amt-v">$'+expected.toLocaleString()+'</span>'),'amount '+JSON.stringify(amount));
    assert.strictEqual(result.writes.length,0);
  }
  const installments=await probe(current,{amount:'0',install:3});
  assert(installments.confirmations[0].html.includes('總額 $0'),'installment total stays zero');
  assert(installments.confirmations[0].html.includes('gr-amt-v">$0</span>'),'first installment stays zero');
  const offsets=await probe(current,{amount:'0',vouchers:3,credit:500});
  assert(offsets.confirmations[0].html.includes('gr-amt-v">$0</span>'),'offsets cannot inflate zero');
  const contract=await probe(current,{amount:'0',contract:true});
  assert.strictEqual(contract.writes.length,1,'contract payload observed at stubbed boundary');
  assert.strictEqual(contract.writes[0].table,'contracts');
  assert.strictEqual(contract.writes[0].row.amount,0,'contract amount stays zero');
  assert.strictEqual(contract.writes[0].row.signed_at,null,'zero must not imply signed contract');
  const nonzero=await probe(current,{amount:'900'}),oldNonzero=await probe(old,{amount:'900'});
  assert.deepStrictEqual(nonzero.confirmations,oldNonzero.confirmations,'nonzero confirmation unchanged');
  console.log('PASS old counterexample; zero confirmation/cancel; preview; 6 input boundaries; installment; offsets; contract payload; nonzero output equality');
})().catch(e=>{console.error(e);process.exitCode=1;});
