const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const source = fs.readFileSync(process.argv[2] || path.join(__dirname, '..', 'index.html'), 'utf8');
const start = source.indexOf('function bkBindCardBackdrop(');
const end = source.indexOf('function _bkOutsideClose(', start);
assert.ok(start >= 0 && end > start);

function setup(options = {}) {
  const listeners = {};
  const actions = [];
  const backdrop = {style:{}, addEventListener: (type, listener) => { listeners[type] = listener; }};
  const host = {querySelector: () => backdrop};
  const card = {
    isConnected: true,
    dataset: {bkpOpen: options.same ? 'A' : 'B'},
    contains: el => el === control,
    click: () => actions.push('open B')
  };
  const control = {};
  const doc = {
    getElementById: id => id === 'modal-bg' ? options.modal : options.stale ? null : host,
    elementFromPoint: () => {
      assert.equal(backdrop.style.pointerEvents, 'none');
      return {closest: selector => selector === '[data-bkp-open]' ? (options.card ? card : null) : options.nested ? control : null};
    }
  };
  new Function('document', 'bkUserClose', source.slice(start, end) + '\nbkBindCardBackdrop(arguments[2], "A");')(
    doc, () => actions.push('close A'), host
  );
  function send(type, fields = {}) {
    let prevented = false;
    let stopped = false;
    listeners[type]({isPrimary:true,button:0,buttons:1,pointerType:'touch',pointerId:1,clientX:20,clientY:30,
      preventDefault: () => { prevented = true; }, stopPropagation: () => { stopped = true; }, ...fields});
    if(type === 'click') assert.ok(prevented && stopped);
  }
  return {actions, send, backdrop};
}
function verify(name, options, sequence, expected) {
  const {actions, send, backdrop} = setup(options);
  for (const [type, fields] of sequence) send(type, fields);
  assert.deepEqual(actions, expected, name);
  assert.ok(!backdrop.style.pointerEvents);
  console.log('PASS ' + name);
}
const tap = [['pointerdown'],['pointerup'],['click']];
verify('點另一張課卡先關再由原入口開啟', {card:true}, tap, ['close A','open B']);
verify('點同一張課卡只關閉', {card:true,same:true}, tap, ['close A']);
verify('點空白或一般背景功能只關閉', {}, tap, ['close A']);
verify('點背景課卡內的其他功能只關閉', {card:true,nested:true}, tap, ['close A']);
verify('有確認窗不得關卡或切卡', {card:true,modal:true}, tap, []);
verify('舊遮罩事件不得改動新課卡', {card:true,stale:true}, tap, []);
verify('滑動移出再移回也不當作點擊', {card:true}, [['pointerdown'],['pointermove',{clientY:45}],['pointermove'],['pointerup'],['click']], []);
verify('瀏覽器取消手勢後不得關卡', {card:true}, [['pointerdown'],['pointercancel'],['click']], []);
verify('由視窗內起手的點擊不得開背景卡', {card:true}, [['click']], []);
verify('次要觸點不得開背景卡', {card:true}, [['pointerdown',{isPrimary:false}],['click']], []);
