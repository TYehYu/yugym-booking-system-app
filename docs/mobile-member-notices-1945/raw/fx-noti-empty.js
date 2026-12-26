const f=JSON.parse(JSON.stringify(require('./fx-tr.js'))); f.notifications=f.notifications.filter(n=>!(n.recipient_type==='member'&&n.recipient_id==='M-1')); module.exports=f;
