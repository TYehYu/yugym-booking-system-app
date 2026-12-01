'use strict';
const fs=require('fs'),vm=require('vm'),assert=require('assert/strict');
const s=fs.readFileSync(require('path').join(__dirname,'../index.html'),'utf8');
const a=s.indexOf('function dbFriendlyError('),b=s.indexOf('\nasync function dbGet(',a);
const c={DB_LABEL:{shifts:'排班',coaches:'員工'},tbl:x=>x,console:{error(){}}};vm.createContext(c);vm.runInContext(s.slice(a,b),c);
for(const code of ['LEAVE.YEAR_CLOSED','LEAVE.EVIDENCE_PROTECTED']){
 const e=c.dbFriendlyError({code:'P0001',message:code+': internal fixture id'},'shifts','儲存');
 assert.equal(e.code,code);assert(!e.message.includes('internal fixture id'));assert(!e.message.includes('再試一次'));
 assert(e.rawMessage.includes(code));assert.match(e.message,code.endsWith('YEAR_CLOSED')?/結算封存/:/不能永久刪除/);
}
const unknown=c.dbFriendlyError({code:'P0001',message:'unrelated failure'},'shifts','儲存');assert.match(unknown.message,/操作未完成/);
console.log('PASS：封存排班與結算證據保護提示；未知錯誤維持原處理');
