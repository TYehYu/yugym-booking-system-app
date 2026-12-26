/* 會員通知頁單頁候選：未讀＋已讀、五種類型、長內文。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fx-tr.js')));
const N=(id,type,title,body,read,h)=>({id,recipient_type:'member',recipient_id:'M-1',type,title,body,read,created_at:new Date(Date.parse('2026-12-26T01:00:00Z')-h*3600000).toISOString()});
f.notifications=f.notifications.concat([
  N('N-M2','cancel','課程已取消','12/20（日）10:00 教練課已取消，堂數已退回您的票券。',false,5),
  N('N-M3','announce','元旦營業時間','1/1（四）營業到下午 3 點，1/2 起恢復正常。祝大家新年快樂、訓練順利，有任何問題歡迎直接在現場問櫃檯或您的教練。',false,20),
  N('N-M4','payment','付款提醒','教練課 24 堂第 2 期款項請在 1/5 前完成。',true,48),
  N('N-M5','cancel_review','取消申請已審核','您 12/18 的取消申請已通過。',true,80),
  N('N-M6','booking','預約成功','12/19（六）10:00 教練課（張教練）',true,170)
]);
module.exports=f;
