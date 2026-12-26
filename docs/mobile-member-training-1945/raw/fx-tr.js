/* 訓練紀錄單頁候選補驗：本週有練（12/23、12/25）、很長的動作名、1V2 同行（slot=2）。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fx-pp-recs.js')));
const ts=d=>new Date(Date.parse('2026-12-26T02:00:00Z')+d*86400000).toISOString();
const mk=(id,bk,name,d,slot,sets)=>Object.assign({id,booking_id:bk,member_id:'M-1',coach_id:'E-C1',exercise_name:name,body_part:'',posture:'',tool:'啞鈴',reps:sets[0].reps,sets:sets.length,created_at:ts(d),sets_detail:JSON.stringify(sets)},slot?{slot}:{});
f.training_logs=f.training_logs.concat([
  mk('TR-L1','BK-5','啞鈴單腳羅馬尼亞硬舉（對側手持、慢速離心）',-3,0,[{weight:10,reps:10},{weight:10,reps:10}]),
  mk('TR-L2','BK-5','壺鈴土耳其起立（分段練習到跪姿）',-3,0,[{weight:8,reps:3}]),
  mk('TR-L3','BK-5','彈力帶側向走加臀中肌啟動',-3,0,[{weight:0,reps:15}]),
  mk('TR-L4','BK-5','滑盤登山者',-3,0,[{weight:0,reps:30}]),
  mk('TR-P1','BK-7','深蹲',-1,0,[{weight:40,reps:8}]),
  mk('TR-P2','BK-7','肩推',-1,0,[{weight:12,reps:10}]),
  mk('TR-P3','BK-7','高腳杯深蹲',-1,2,[{weight:12,reps:10}]),
  mk('TR-P4','BK-7','划船',-1,2,[{weight:10,reps:12}])
]);
const t=f.member_tickets.find(x=>x.id==='TK-1PT'); if(t){ t.partner_id='M-2'; }
module.exports=f;
