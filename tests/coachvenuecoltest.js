/* 2026-12-21 教練手機一日改成場地分欄（m-v2）——Dot 12/21 審 PR #5 的意見：
   ① 沒有 venue_unit 的舊預約顯示「場地未記錄」，不自動塞進某台訓練架；
   ② 店長仍是教練＋店長權限，不先抓營收再藏；
   ⑥ 桌機保留原版，不能只靠畫面寬度判斷（Windows 縮放、窄視窗、手機橫拿）。
   這支從 index.html 抽出真正的原始碼檢查；實際版面另用 Chromium 在 375／390／430、
   橫拿 844×390、桌機窄視窗 500px、Windows 125%／150% 縮放點驗過（見 PR 說明）。 */
const fs=require('fs');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const grabFn=n=>{const i=src.indexOf('function '+n+'(');if(i<0)return'';let d=0;for(let k=src.indexOf('{',i);k<src.length;k++){if(src[k]==='{')d++;else if(src[k]==='}'){d--;if(!d)return src.slice(i,k+1);}}return'';};

console.log('開關：只在觸控手機');
const mv=grabFn('mobileV2On');
ok('★★ 總開關 MOBILE_V2 存在', /const MOBILE_V2=true;/.test(src));
ok('★★ mobileV2On＝isMobileLayout() 而且主要輸入是觸控（hover:none、pointer:coarse）',
   /isMobileLayout\(\)/.test(mv) && /\(hover: none\) and \(pointer: coarse\)/.test(mv) && /if\(!MOBILE_V2\) return false;/.test(mv));
{ // 實際跑一次：四種裝置
  const isMobileLayout=()=>CTX.mobile;
  let CTX={}; const window={matchMedia:q=>({matches:CTX.coarse&&q==='(hover: none) and (pointer: coarse)'})};
  const MOBILE_V2=true;
  const f=new Function('isMobileLayout','window','MOBILE_V2','return ('+mv+')')(isMobileLayout,window,MOBILE_V2);
  const run=(mobile,coarse)=>{CTX={mobile,coarse};return f();};
  ok('　　手機直拿／橫拿（觸控）→ 開', run(true,true)===true);
  ok('　　桌機拉窄視窗（isMobileLayout 成立、滑鼠）→ 關', run(true,false)===false);
  ok('　　桌機一般寬度 → 關', run(false,false)===false);
  const f2=new Function('isMobileLayout','window','MOBILE_V2','return ('+mv+')')(isMobileLayout,window,false);
  CTX={mobile:true,coarse:true};
  ok('　　總開關關掉 → 手機也回舊版', f2()===false);
}
ok('★ #app-screen.m-v2 跟 desktop-wide／coach-wide 同處切換（登入兩處＋轉向一處）',
   (src.match(/app\.classList\.toggle\('m-v2', mobileV2On\(\)\);/g)||[]).length===3);

console.log('\n一日場地分欄');
const ag=grabFn('renderCoachAgenda');
ok('★★ 只有教練帳號（含店長）且 mobileV2On 才分場地', /const _vcolOn = !!\(SESSION && SESSION\.role==='coach'\) && mobileV2On\(\);/.test(ag));
ok('★★ 欄位：訓練架 1／2／3、教室（照 venue_unit）',
   /\[\['multi_1','訓練架 1'\],\['multi_2','訓練架 2'\],\['multi_3','訓練架 3'\],\['group_1','教室'\]\]/.test(ag));
ok('★★ 教練端不放跑步機', /const _dayV=dayBkAll\.filter\(b=>!_vu\(b\)\.startsWith\('treadmill'\)\);/.test(ag));
ok('★★ 沒有／認不得 venue_unit → 「場地未記錄」一欄，不塞進訓練架',
   /const _unrec=_dayV\.filter\(b=>!_vKnown\.has\(_vu\(b\)\)\);/.test(ag) && /\{k:'',l:'場地未記錄',list:_unrec,unrec:true\}/.test(ag));
ok('★ 課卡沿用同一支 renderCard（點自己的課照舊、別人的課照舊不能點）',
   /renderCard\(b, isMineBk\(b\)\?'mine':\(isGroupBk\(b\)\?'group':'other'\)/.test(ag));
const vcolLine=(ag.match(/_cols\.map\(c=>`<div class="cag-wk-col cag-col-venue[^\n]*/)||[''])[0];
ok('★ 場地欄空白處不掛點擊', vcolLine && !/onclick/.test(vcolLine), vcolLine.slice(0,120));
ok('★ 原本兩欄（mine 4 : rest 6）還在，非 m-v2 照舊', /cag-col-mine" data-date="\$\{ds\}" style="height:\$\{gridH\}px;flex:\$\{CAG_MINE_F\} 1 0;" onclick="cagColClick/.test(ag));

console.log('\n店長：不多讀資料');
const vblock=ag.slice(ag.indexOf('if(_vcolOn){'), ag.indexOf('if(_vcolOn){')+2500);
ok('★★ 場地分欄這段不呼叫任何資料查詢（沿用同一份 dayBkAll）',
   vblock.length>100 && !/dbGetAll|dbGet\(|dbBookings|sb\.rpc|sb\.from/.test(vblock));

console.log('\n樣式只在 .m-v2 底下');
ok('★ 表頭與場地欄的樣式都帶 .m-v2', /\.m-v2 \.cag-vhead\{/.test(src) && /\.m-v2 \.cag-weekgrid\.cag-venue \.cag-wk-col\.cag-col-venue\{/.test(src)
   && !/\n\.cag-vhead\{/.test(src));

console.log('\n'+(fail?'✗ ':'✓ ')+pass+' 通過 / '+fail+' 失敗');
process.exit(fail?1:0);
