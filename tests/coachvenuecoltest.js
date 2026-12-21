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
ok('★★ mobileV2On＝isMobileLayout()＋主要輸入是觸控＋螢幕短邊 ≤ 520（首版只給手機，Dot 12/21 複驗）',
   /isMobileLayout\(\)/.test(mv) && /\(hover: none\) and \(pointer: coarse\)/.test(mv) && /if\(!MOBILE_V2\) return false;/.test(mv)
   && /shortSide>0 && shortSide<=520/.test(mv));
{ // 實際跑一次：四種裝置
  const isMobileLayout=()=>CTX.mobile;
  let CTX={}; const window={matchMedia:q=>({matches:CTX.coarse&&q==='(hover: none) and (pointer: coarse)'}),
    get screen(){ return {width:CTX.sw, height:CTX.sh}; }};
  const MOBILE_V2=true;
  const f=new Function('isMobileLayout','window','MOBILE_V2','return ('+mv+')')(isMobileLayout,window,MOBILE_V2);
  const run=(mobile,coarse,sw,sh)=>{CTX={mobile,coarse,sw,sh};return f();};
  ok('　　手機直拿 390×844 → 開', run(true,true,390,844)===true);
  ok('　　手機橫拿 844×390 → 開', run(true,true,844,390)===true);
  ok('　　iPad 直拿 820×1180（觸控、isMobileLayout 成立）→ 關', run(true,true,820,1180)===false);
  ok('　　iPad mini 直拿 744×1133 → 關', run(true,true,744,1133)===false);
  ok('　　觸控 Windows 拉窄視窗（螢幕 1920×1080）→ 關', run(true,true,1920,1080)===false);
  ok('　　桌機拉窄視窗（滑鼠）→ 關', run(true,false,1920,1080)===false);
  ok('　　桌機一般寬度 → 關', run(false,false,1920,1080)===false);
  const f2=new Function('isMobileLayout','window','MOBILE_V2','return ('+mv+')')(isMobileLayout,window,false);
  CTX={mobile:true,coarse:true,sw:390,sh:844};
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

ok('★★ 同一堂占兩架：同行卡（同類型、不同台）在它那一台畫「同堂」佔位，不可點',
   /const _sibs=\(bookings\|\|\[\]\)\.filter\(b=>b && b\.sibling_of/.test(ag) && /class="cag-sibocc"/.test(ag)
   && /\.m-v2 \.cag-venue \.cag-sibocc\{[^}]*pointer-events:none;\}/.test(src));
ok('★ 佔位跟主卡同時段同高', /style="top:\$\{yOf\(st\)\}px;height:\$\{Math\.max\(du\/60\*HOUR_H-2,16\)\}px;"/.test(ag));

ok('★ 場地分欄不畫「教室／額滿」提示帶（會蓋在訓練架 1 上，魚太太 12/21）',
   /colsHtml=`<div class="cag-fullbg\$\{isToday\?' col-today':''\}" style="height:\$\{gridH\}px;">\$\{hourSlots\}\$\{pastMask\}\$\{nowLine\}<\/div>`\n        \+_cols\.map/.test(ag));
ok('★ 時間刻度放左邊窄欄（52px），不壓在課卡上', /\.m-v2 \.cag-weekgrid\.cag-venue\{padding-left:52px;\}/.test(src)
   && /\.m-v2 \.cag-vhead\{padding-left:52px;\}/.test(src) && /\.m-v2 \.cag-weekgrid\.cag-venue \.cag-gtop \.cag-gline-label\{left:0;transform:translate\(0,-50%\);\}/.test(src));

console.log('\n店長：不多讀資料');
const vblock=ag.slice(ag.indexOf('if(_vcolOn){'), ag.indexOf('if(_vcolOn){')+2500);
ok('★★ 場地分欄這段不呼叫任何資料查詢（沿用同一份 dayBkAll）',
   vblock.length>100 && !/dbGetAll|dbGet\(|dbBookings|sb\.rpc|sb\.from/.test(vblock));

console.log('\n樣式只在 .m-v2 底下');
ok('★ 表頭與場地欄的樣式都帶 .m-v2', /\.m-v2 \.cag-vhead\{/.test(src) && /\.m-v2 \.cag-weekgrid\.cag-venue \.cag-wk-col\.cag-col-venue\{/.test(src)
   && !/\n\.cag-vhead\{/.test(src));

console.log('\n'+(fail?'✗ ':'✓ ')+pass+' 通過 / '+fail+' 失敗');
process.exit(fail?1:0);
