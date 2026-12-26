const f=JSON.parse(JSON.stringify(require('./fx-noti.js'))); f.notifications.forEach(n=>{ if(n.recipient_type==='member'&&n.recipient_id==='M-1') n.read=true; }); module.exports=f;
