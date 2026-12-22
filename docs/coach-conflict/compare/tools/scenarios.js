const G=(id,date,coach,extra)=>Object.assign({id,date,start_time:'19:00',duration:60,status:'booked',category:'小班肌力',coach_id:coach,substitute_coach_id:null,venue_unit:'group_1',recurring:true,member_ids:['m1','m2','m3']},extra||{});
const P=(id,date,st,coach,unit,extra)=>Object.assign({id,date,start_time:st,duration:60,status:'booked',category:'私人教練',coach_id:coach,substitute_coach_id:null,venue_unit:unit},extra||{});
const S5=()=>[G('g1','2027-01-04','A'),G('g2','2027-01-11','A'),G('g3','2027-01-18','A'),G('g4','2027-01-25','A'),G('g5','2027-02-01','A'),P('x','2027-01-11','19:30','C','multi_1')];
module.exports=[
 {k:'1-picker', t:'① 團課選教練：主責 Mango、代課小曾', d:'候選：主責不給點；代課可以點（點了就改成主責、代課清掉）。舊版把代課當成「目前」不能點、主責反而可點。',
  db:[G('g1','2027-01-04','A',{substitute_coach_id:'B'})], run:"await grpCoachPick('g1');"},
 {k:'2-pick-sub', t:'② 在選擇器點代課小曾（只有這一堂）', d:'候選：小曾變主責、代課清掉，只改兩個教練欄位。舊版點不到小曾。',
  db:[G('g1','2027-01-04','A',{substitute_coach_id:'B'})], run:"await grpCoachSet('g1','B');"},
 {k:'3-series-ask', t:'③ 連續 5 堂換成 Barry：先問要不要連後面一起換', d:'兩版都保留「只換這一堂／連後續一起換」。候選多一句「撞到或被改過的那幾堂不會動，做完逐堂列給你看」。',
  db:S5(), run:"await grpCoachSet('g1','C');"},
 {k:'4-series-result', t:'④ 連續 5 堂的結果：1/11 Barry 已有教練課、1/18 開窗後被改、1/25 送出後沒回覆', d:'候選：逐堂列 成功／失敗／待確認／尚未送出；1/25 沒回覆之後不再送，2/1 列「尚未送出」。舊版不查撞課、照寫，只跳「成功幾堂、失敗幾堂」。',
  db:S5(), mode:{netFail:['g4'],putFail:['g4']}, run:"await grpCoachSet('g1','C'); __DB.g3.start_time='19:30'; await grpCoachRunLater();"},
 {k:'5-dayfail', t:'⑤ 只換這一堂，但讀不到當天課表', d:'候選：停下來講「讀不到當天課表，無法確認」，不送出。舊版不讀課表，直接換。',
  db:[G('g1','2027-01-04','A')], mode:{dayFail:true}, run:"await grpCoachSet('g1','C');"},
 {k:'6-clearsub', t:'⑥ 取消代課：課回到主責 Mango，但 Mango 那時段已有教練課（不同場地）', d:'候選：擋下、講明原因。舊版取消代課不檢查，直接清掉。',
  db:[G('g1','2027-01-04','A',{substitute_coach_id:'B'}),P('y','2027-01-04','19:00','A','multi_2')], run:"await bkOrbitSubSet('g1','');"},
 {k:'7-noshow', t:'⑦ 改由 Rocky 代課：Rocky 同時段那堂已標未到課', d:'未到課仍占用原時段：兩版都擋（舊版本來就把未到課算占用，候選照舊）。',
  db:[G('g1','2027-01-04','A'),P('z','2027-01-04','19:30','D','multi_3',{status:'no_show'})], run:"await bkOrbitSubSet('g1','D');"},
 {k:'8-netfail-sub', t:'⑧ 改由 Barry 代課，送出後沒有回覆', d:'候選：講「結果待確認，請先核對課卡（沒有自動重送）」。舊版整筆寫入失敗時畫面沒有任何提示（程式丟出錯誤就停了）。',
  db:[G('g1','2027-01-04','A')], mode:{netFail:['g1'],putFail:['g1']}, run:"await bkOrbitSubSet('g1','C');"},
];
