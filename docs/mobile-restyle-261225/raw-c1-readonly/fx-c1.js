/* C 類第一小批：出勤紀錄多幾天（含一天下班沒打）。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures.js')));
const add=(emp,name,d,i,o)=>f.attendance.push({id:`AT-X-${emp}-${d}`,emp_id:emp,emp_name:name,date:d,clock_in:i,clock_out:o,created_at:d+'T02:00:00.000Z'});
for(let d=1;d<=19;d++){ const ds='2026-12-'+String(d).padStart(2,'0'); const dow=new Date(ds).getDay(); if(dow===0) continue;
  add('E-C1','張教練',ds,'08:5'+(d%10),d===11?null:(d%3?'17:0'+(d%7):'13:02'));
  if(d%2) add('E-DESK','林櫃台',ds,'12:5'+(d%9),'21:0'+(d%5)); }
module.exports=f;
