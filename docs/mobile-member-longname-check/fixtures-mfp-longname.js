/* 長姓名核對（2026-12-25 15:30）：沿用 fixtures-mfp，只把 E-C1 名字拉長到 10 字、團課教練 E-C2 拉長到 8 字，看會員首頁課卡會不會切字。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-mfp.js')));
const a=f.employees.find(e=>e.id==='E-C1'); a.name='歐陽詠琳・亞歷山大'; a.nickname='Maximilian Alexander';
const b=f.employees.find(e=>e.id==='E-C2'); b.name='司徒雅婷・瑪格麗特';
module.exports=f;
