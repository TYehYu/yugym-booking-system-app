/* Synthetic edges only. Shared by Node checks and the browser rendering fixture. */
(function(root){
  function extract(src,name){
    const m=new RegExp('^(?:async\\s+)?function\\s+'+name+'\\s*\\(','m').exec(src);
    if(!m)throw Error('Missing function '+name);
    let code='';for(const line of src.slice(m.index).split('\n')){code+=(code?'\n':'')+line;try{new Function(code);return code;}catch{}}
    throw Error('Cannot parse '+name);
  }
  function createScenario(fn,cfg={},ui={}){
    const clone=x=>JSON.parse(JSON.stringify(x));
    const id=cfg.rpc?'TK-OP12345678':'SYN-LEGACY';
    const state={id,events:[],toasts:[],errors:[],closed:false,
      ticket:{id,member_id:'SYN-MEMBER',status:'usable',sessions_total:6,sessions_remaining:6,amount_paid:1000,created_at:'2026-12-04T00:00:00Z'},
      purchases:[{id:'SYN-P1',ticket_id:id,deal_amount:500,note:cfg.voucher?'折抵券×1':''},{id:'SYN-P2',ticket_id:id,deal_amount:500},{id:'SYN-OTHER',ticket_id:'OTHER-TICKET',deal_amount:200}],
      contracts:[{id:'SYN-C1',ticket_id:id}],requests:[{id:'SYN-R1',ticket_id:id,status:'issued'}]};
    function step(tag,apply){
      state.events.push(tag);
      if(cfg.failAt===tag&&!cfg.applyThenFail)throw Error('TEST injected '+tag);
      const result=apply&&apply();
      if(cfg.failAt===tag)throw Error('TEST response lost after '+tag);
      return result;
    }
    const edges={
      SESSION:{id:'SYN-ACTOR'},TODAY:new Date('2026-12-04T00:00:00Z'),CUR_PAGE:'members',
      cxBusy:()=>{state.events.push('busy');if(ui.busy)ui.busy();return ()=>{state.events.push('done');if(ui.done)ui.done();};},
      saleUndoOk:()=>cfg.sameDay!==false,ymd:()=> '2026-12-04',
      dbGet:async(table,key)=>step('read:'+table,()=>{if(table==='member_tickets')return cfg.missingTicket?null:clone(state.ticket);if(table==='purchases')return clone(state.purchases.find(p=>p.id===key));throw Error('Unexpected table '+table);}),
      dbGetAll:async table=>step('readAll:'+table,()=>{if(cfg.malformed===table)return null;return clone(table==='purchases'?state.purchases:table==='contracts'?state.contracts:table==='ticket_grant_requests'?state.requests:(()=>{throw Error('Unexpected table '+table);})());}),
      dbDel:async(table,key)=>step('delete:'+table+':'+key,()=>{if(table==='purchases')state.purchases=state.purchases.filter(p=>p.id!==key);else if(table==='contracts')state.contracts=state.contracts.filter(c=>c.id!==key);else throw Error('Unexpected delete '+table);}),
      dbPut:async(table,row)=>step('put:'+table,()=>{if(table==='member_tickets')state.ticket=clone(row);else if(table==='ticket_grant_requests')state.requests=state.requests.map(r=>r.id===row.id?clone(row):r);else throw Error('Unexpected put '+table);}),
      logTicket:async()=>step('log:ticket'),dbCacheClear:tables=>state.events.push('cache:'+tables.join(',')),
      invVoidForPurchase:async key=>step('invoice:'+key),
      closeModal:()=>{state.closed=true;state.events.push('close');if(ui.close)ui.close();},
      navTo:()=>state.events.push('navigate'),ppRefreshIfOpen:async()=>{state.events.push('refresh');return true;},
      showToast:(msg,ms)=>{state.toasts.push(msg);if(ui.toast)ui.toast(msg,ms);},
      console:{error:(...args)=>state.errors.push(args.map(String).join(' '))},
      gopId:key=>'SYN-UNDO-'+key,gopClear:key=>state.events.push('clearOp:'+key),
      grpc:async(name,args)=>{state.events.push('rpc:'+name);state.rpcArgs=clone(args);if(cfg.rpc==='missing')throw Object.assign(Error('No op'),{code:'GRANT.NO_OP'});if(cfg.rpc==='error')throw Error('TEST RPC failure');return {replayed:cfg.rpc==='replay'};}
    };
    const run=new Function(...Object.keys(edges),fn+'\nreturn _doSaleUndo;')(...Object.values(edges));
    return {state,run:()=>run(cfg.kind||'tk',cfg.kind==='pur'?'SYN-P1':id)};
  }
  const api={extract,createScenario};if(typeof module!=='undefined'&&module.exports)module.exports=api;else root.UndoFixture=api;
})(typeof window!=='undefined'?window:null);
