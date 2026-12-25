/* G6 點驗（2026-12-25）：今天張教練（E-C1）06:00 開班、櫃檯 07:00 開班，都還沒上班打卡，看「N 人還沒打卡」提醒卡。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const a=f.shifts.find(s=>s.id==='SH-20'); if(a){ a.start_time='06:00'; }
const b=f.shifts.find(s=>s.id==='SH-19'); if(b){ b.start_time='07:00'; }
module.exports=f;
