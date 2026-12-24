/* 教練手機課卡點驗用（2026-12-24）：以 fixtures-dense 為底，
   ①吳大明改成四字長姓名「歐陽佳蓉」②小班肌力團課 BK-16 改由張教練（E-C1）帶，讓教練首頁有團課卡。
   只改顯示用的假資料，其餘照舊。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-dense.js')));
const m=f.members.find(x=>x.id==='M-2'); if(m) m.name='歐陽佳蓉';
const g=f.bookings.find(x=>x.id==='BK-16'); if(g) g.coach_id='E-C1';
module.exports=f;
