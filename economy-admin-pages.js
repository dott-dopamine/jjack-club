/* Owner-only economy settings. All writes are authorized and audited by the server. */
(()=>{
const ranges={'일반':[100,300],'희귀':[400,650],'영웅':[1000,1500],'전설':[2500,3500]};
const labels={signup_seeds:'가입 지급',online_completion:'완주 보상 기준값 (10국)',daily_first_win:'일일 첫 승리',practice_win:'구형 연습 승리 (미사용)',practice_daily_cap:'구형 연습 일일 한도 (미사용)'};
const dlg=document.createElement('section');dlg.id='jj-economy-admin';dlg.className='card hidden';dlg.setAttribute('aria-labelledby','jj-econ-title');
dlg.innerHTML="<div class=\"between\"><h2 id=\"jj-econ-title\">🌾 씨앗 경제 관리</h2><button type=\"button\" class=\"outline\" data-econ=\"close\">회원 관리</button></div><p class=\"small\">대표 관리자 전용 · 정상 완주 보상은 기준값−10+국 수(기준값 0이면 미지급), 점수 보상은 1~4바퀴 50/70/85/100% 적용. 회원 연습 둥지는 씨앗 지급 없음.</p><div class=\"row\"><button type=\"button\" class=\"outline\" data-econ=\"reload\">새로고침</button><span class=\"small\" data-econ=\"status\" role=\"status\" aria-live=\"polite\"></span></div><div class=\"ec-shell\"><aside class=\"ec-left\"><section class=\"ec-panel\"><h3>게임 보상</h3><div data-econ=\"rewards\" class=\"jj-econ-grid\"></div><details><summary>점수별 승리 보상</summary><div data-econ=\"tiers\" class=\"jj-econ-grid\"></div></details></section><details class=\"ec-panel\"><summary>최근 변경 내역</summary><div data-econ=\"history\"></div></details></aside><section class=\"ec-panel ec-prices\"><div class=\"between\"><h3>상품 판매 가격</h3><span class=\"small\" data-econ=\"count\" aria-live=\"polite\"></span></div><div class=\"ec-filters\"><input type=\"search\" data-econ=\"search\" placeholder=\"상품명 또는 ID 검색\" aria-label=\"상품 검색\"><select data-econ=\"filter\" aria-label=\"상품 등급\"><option value=\"all\">전체 등급</option><option>일반</option><option>희귀</option><option>영웅</option><option>전설</option></select><select data-econ=\"sale-filter\" aria-label=\"판매 상태\"><option value=\"all\">판매 상태 전체</option><option value=\"approved\">판매 승인</option><option value=\"pending\">미판매</option></select></div><p class=\"small\">판매 승인 및 입고 방식은 변경되지 않습니다. 이미 시작·예약된 한정판은 입고 당시 가격을 유지합니다.</p><div data-econ=\"prices\" class=\"jj-econ-grid\"></div><p data-econ=\"empty\" class=\"small\" hidden>해당 상품이 없어요.</p></section></div>";
$('portal-main').append(dlg);
const css=document.createElement('style');css.textContent='#jj-economy-admin{box-sizing:border-box;width:100%;max-width:100%;min-width:0;border:1px solid var(--line);border-radius:18px;padding:20px;background:var(--paper);color:var(--ink);overscroll-behavior:contain}#jj-economy-admin h2{font-size:20px}#jj-economy-admin h3{font-size:16px;margin:18px 0 6px}#jj-economy-admin summary{cursor:pointer;font-weight:650;padding:10px 0}#jj-economy-admin .jj-econ-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px;margin:8px 0}#jj-economy-admin .jj-econ-row{display:grid;grid-template-columns:minmax(0,1fr) minmax(68px,94px) auto;gap:6px;align-items:center;padding:8px;border:1px solid var(--line);border-radius:11px;min-width:0;background:#fffdf7}#jj-economy-admin .jj-econ-row label{margin:0;min-width:0;font-size:13px;overflow-wrap:anywhere;line-height:1.4}#jj-economy-admin .jj-econ-row small{display:block;color:var(--muted);font-size:11px}#jj-economy-admin input,#jj-economy-admin select{font:inherit;min-width:0;max-width:100%;border:1px solid var(--line);padding:7px 6px;border-radius:8px;background:white;color:var(--ink)}#jj-economy-admin .jj-econ-row input{width:100%;font-size:16px}#jj-economy-admin button{min-height:40px;padding:7px 10px;font-size:12px;white-space:nowrap}#jj-economy-admin [data-econ=status]{overflow-wrap:anywhere}#jj-economy-admin .jj-econ-log{padding:8px 0;border-bottom:1px solid var(--line);font-size:12px;overflow-wrap:anywhere}#jj-economy-admin .jj-econ-log p{margin:2px 0}@media(max-width:600px){#jj-economy-admin{padding:12px;width:100%}#jj-economy-admin .jj-econ-grid{grid-template-columns:minmax(0,1fr)}#jj-economy-admin .jj-econ-row{grid-template-columns:minmax(0,1fr) 82px auto;padding:6px}#jj-economy-admin button{min-height:44px}}@media(max-width:350px){#jj-economy-admin .jj-econ-row{grid-template-columns:minmax(0,1fr) 70px auto;gap:4px}#jj-economy-admin button{padding:6px 8px}}';
css.textContent+="\n#jj-economy-admin .ec-shell{display:grid;grid-template-columns:minmax(0,1fr);gap:12px;align-items:start;margin-top:12px}\n#jj-economy-admin .ec-shell>*{min-width:0}\n#jj-economy-admin .ec-panel{min-width:0;border:1px solid var(--line);background:var(--paper);border-radius:14px;padding:12px;margin:0 0 10px}\n#jj-economy-admin .ec-panel h3{margin:0 0 8px}\n#jj-economy-admin .ec-panel .jj-econ-grid{grid-template-columns:minmax(0,1fr)}\n#jj-economy-admin .jj-econ-row{height:auto;min-height:54px;max-height:none;overflow:visible;align-items:center;grid-template-columns:minmax(0,1fr) minmax(70px,96px) auto}\n#jj-economy-admin .jj-econ-row[hidden],#jj-economy-admin [data-econ=empty][hidden]{display:none!important}\n#jj-economy-admin .jj-econ-row label,#jj-economy-admin .jj-econ-row small{white-space:normal;overflow:visible;word-break:keep-all;overflow-wrap:anywhere}\n#jj-economy-admin .ec-filters{display:grid;grid-template-columns:minmax(0,1fr) auto auto;gap:6px}\n#jj-economy-admin .ec-filters>*{width:100%;min-width:0;max-width:100%;min-height:40px}\n#jj-economy-admin [data-econ=prices]{align-content:start}\n#jj-economy-admin [data-econ=history]{max-height:360px;overflow-y:auto;scrollbar-width:thin}\n@media(min-width:1000px){\n #jj-economy-admin .ec-shell{grid-template-columns:minmax(300px,340px) minmax(0,1fr)}\n #jj-economy-admin [data-econ=prices]{max-height:min(66vh,680px);max-height:min(66dvh,680px);overflow-y:auto;overflow-x:hidden;scrollbar-width:thin;padding:2px 4px}\n}\n@media(min-width:1500px){#jj-economy-admin .ec-prices [data-econ=prices]{grid-template-columns:repeat(2,minmax(0,1fr))}}\n@media(max-width:600px){\n #jj-economy-admin .ec-filters{grid-template-columns:repeat(2,minmax(0,1fr))}\n #jj-economy-admin .ec-filters input{grid-column:1/-1}\n #jj-economy-admin .ec-filters>*{min-height:44px}\n #jj-economy-admin .jj-econ-row{grid-template-columns:minmax(0,1fr) 76px auto}\n}\n@media(max-width:350px){#jj-economy-admin .ec-panel{padding:8px}#jj-economy-admin .jj-econ-row{grid-template-columns:minmax(0,1fr) 64px auto;gap:4px}}\n";
document.head.append(css);
const at=k=>dlg.querySelector('[data-econ="'+k+'"]');
const node=(tag,text,cls)=>{const e=document.createElement(tag);if(text!==undefined)e.textContent=text;if(cls)e.className=cls;return e;};
let state=null,busy=false,generation=0;
const status=t=>at('status').textContent=t;
const fmt=n=>Number(n).toLocaleString('ko-KR')+'씨앗';
const owner=()=>!!token&&!$('dashboard').classList.contains('hidden');
async function call(action,payload={}){
 const auth=await ensureOwnerToken();
 const res=await fetch(BASE+'/functions/v1/jjack-economy-admin',{method:'POST',headers:{apikey:KEY,Authorization:'Bearer '+auth,'Content-Type':'application/json'},body:JSON.stringify({action,...payload}),cache:'no-store',signal:AbortSignal.timeout(15000)});
 const d=await res.json().catch(()=>({ok:false,code:'unavailable'}));
 if(!res.ok||!d.ok)throw Object.assign(new Error(d.code==='changed'?'다른 곳에서 변경되었습니다. 새 가격을 확인해 주세요.':d.code==='range'?'등급 허용 범위: '+d.min+'~'+d.max+'씨앗':d.code==='forbidden'||d.code==='unauthorized'?'대표 관리자 로그인 권한을 확인해 주세요.':'서버 요청을 처리하지 못했어요.'),{code:d.code});
 return d;
}
function disabled(on){busy=on;for(const e of dlg.querySelectorAll('input,button,select'))if(e!==at('close'))e.disabled=on;}
function field(root,action,key,label,value,min,max,sub){
 const form=node('form',undefined,'jj-econ-row'), lab=node('label',label), input=document.createElement('input'),btn=node('button','저장','primary');
 input.type='number';input.inputMode='numeric';input.required=true;input.min=String(min);input.max=String(max);input.step='1';input.value=String(value);input.id='jj-econ-'+action+'-'+key;lab.htmlFor=input.id;
 if(sub)lab.append(node('small',sub));
 btn.type='submit';form.append(lab,input,btn);root.append(form);
 form.onsubmit=async e=>{e.preventDefault();if(busy||!owner()||!form.reportValidity())return;const v=Number(input.value);if(!Number.isSafeInteger(v)||v<min||v>max)return;
 if(v===value){status('변경된 값이 없어요.');return;}
 if(!confirm(label+' · '+fmt(value)+' → '+fmt(v)+'로 변경할까요?'))return;
 const g=generation;disabled(true);status('저장 중…');
 try{await call(action,{key,value:v,expected:Number(value)});if(g!==generation||!owner())return;state=await call('list');if(g!==generation||!owner())return;render();status('서버 저장 완료 · 변경 내역에 기록했어요.');}
 catch(err){if(g===generation){status(err.message);if(err.code==='changed'){try{const fresh=await call('list');if(g===generation){state=fresh;render();}}catch{}}}}
 finally{if(g===generation)disabled(false);}
 };
}
function applyPriceFilters(){
 const q=at('search').value.trim().toLocaleLowerCase('ko-KR'),grade=at('filter').value,sale=at('sale-filter').value,forms=[...at('prices').querySelectorAll('form')];let count=0;
 for(const form of forms){const d=form.dataset;form.hidden=!!((grade!=='all'&&d.rarity!==grade)||(sale!=='all'&&d.sale!==sale)||(q&&!d.search.includes(q)));if(!form.hidden)count++}
 at('count').textContent=count+' / '+forms.length+'개';at('empty').hidden=count!==0;
}
function prices(){const root=at('prices');root.replaceChildren();
 for(const item of state?.items||[]){const range=ranges[item.rarity];if(!range)continue;field(root,'price',item.item_id,item.name,item.price,range[0],range[1],item.rarity+' · '+(item.approved?'판매 승인':'미판매')+' · '+range[0]+'~'+range[1]);const form=root.lastElementChild;form.dataset.rarity=item.rarity;form.dataset.sale=item.approved?'approved':'pending';form.dataset.search=[item.name,item.item_id].join(' ').toLocaleLowerCase('ko-KR');}
 applyPriceFilters();
}
function render(){at('rewards').replaceChildren();at('tiers').replaceChildren();
 for(const [k,label] of Object.entries(labels))if(Number.isInteger(state?.settings?.[k]))field(at('rewards'),'reward',k,label,state.settings[k],0,1000000);
 for(const tier of state?.tiers||[])field(at('tiers'),'tier',String(tier.min_score),tier.min_score+'점 이상',tier.seeds,0,1000000);
 prices();const h=at('history');h.replaceChildren();
 for(const entry of state?.history||[]){const d=entry.detail||{},box=node('div',undefined,'jj-econ-log');let date='';try{date=new Date(entry.created_at).toLocaleString('ko-KR',{timeZone:'Asia/Seoul'});}catch{}
 if(entry.action==='economy_policy_migration'){const detail=node('details');detail.append(node('summary',date+' · 총괄 승인 경제 정책 반영'));
 for(const p of d.prices||[])detail.append(node('p',(state.items.find(x=>x.item_id===p.item_id)?.name||p.item_id)+' '+fmt(p.old_price)+' → '+fmt(p.new_price)));
 if(d.reward)detail.append(node('p','온라인 완료 보상 '+fmt(d.reward.before)+' → '+fmt(d.reward.after)));box.append(detail);}
 else{const name=entry.action==='economy_repeat_guard'?'비정상 반복 완료 보상 제한':entry.action==='economy_price'?(state.items.find(x=>x.item_id===d.key)?.name||d.key):entry.action==='economy_tier'?d.key+'점 이상':labels[d.key]||d.key;box.append(node('p',date+' · '+name),node('p',fmt(d.before)+' → '+fmt(d.after)));}
 h.append(box);}
 if(!h.childElementCount)h.append(node('p','아직 변경 내역이 없어요.','small'));
}
async function load(){if(busy||!owner())return;const g=generation;disabled(true);status('서버 불러오는 중…');try{const d=await call('list');if(g!==generation||!owner())return;state=d;render();status('최신 서버 설정');}catch(e){if(g===generation)status(e.message)}finally{if(g===generation)disabled(false);}}
function close(){generation++;busy=false;state=null;for(const k of ['rewards','tiers','prices','history'])at(k).replaceChildren();status('');at('count').textContent='';at('empty').hidden=true;dlg.classList.add('hidden');}
function open(){if(!owner())return;generation++;busy=false;dlg.classList.remove('hidden');load();}
at('close').onclick=()=>jjOwnerNavigate('admin');at('reload').onclick=load;at('filter').onchange=applyPriceFilters;at('sale-filter').onchange=applyPriceFilters;at('search').oninput=applyPriceFilters;
const b=node('button',undefined,'jj-owner-tool');b.type='button';b.dataset.jjPage='economy';b.dataset.ownerOnly='true';b.hidden=true;b.setAttribute('aria-label','씨앗 경제 관리');b.append(node('span','🌾 씨앗 경제 관리','jj-owner-full'),node('span','🌾 씨앗 경제','jj-owner-short'));b.onclick=()=>jjOwnerNavigate('economy');jjNav.append(b);jjOwnerEconomy={open,close,isBusy:()=>busy};
new MutationObserver(()=>{if(!owner()&&!dlg.classList.contains('hidden'))close()}).observe($('dashboard'),{attributes:true,attributeFilter:['class']});jjUpdateNav();
})();

/* Owner-only honor rule preparation. Live payout remains locked. */
(()=>{
 const dashboard=$('dashboard'), panel=document.createElement('section');
 panel.id='jj-honor-admin';panel.className='card hidden';panel.setAttribute('aria-labelledby','jj-honor-admin-title');
 panel.innerHTML='<div class="jj-ha-heading"><div><h2 id="jj-honor-admin-title">🌳 명예의 나무 관리</h2><p>명예 상품 승인과 착용권 운영을 한곳에서 관리해요.</p></div><div class="jj-ha-header-actions"><button type="button" class="outline" data-ha="reload">새로고침</button><button type="button" class="outline" data-ha="close">회원 관리</button></div></div><div class="jj-ha-status small" data-ha="status" role="status" aria-live="polite">최신 서버 정보를 확인해요.</div><div class="jj-ha-tabs" role="group" aria-label="명예 관리 구역"><button type="button" data-ha-tab="connections">상품 연결·승인</button><button type="button" data-ha-tab="overview">운영 현황</button><button type="button" data-ha-tab="history">변경 및 월별 기록</button></div><div data-ha="body"></div>';
 $('portal-main').append(panel);
 const style=document.createElement('style');
 style.textContent='#jj-honor-admin{box-sizing:border-box;margin:12px 0;width:100%;min-width:0;max-width:100%;padding:20px;border:1px solid var(--line);border-radius:18px;background:var(--paper);color:var(--ink);overflow-wrap:anywhere}#jj-honor-admin.hidden{display:none!important}#jj-honor-admin .jj-ha-heading{gap:8px;flex-wrap:wrap}#jj-honor-admin .jj-ha-heading h2{font-size:20px;margin:0}#jj-honor-admin .jj-ha-heading button{flex-shrink:0}#jj-honor-admin [data-ha=body]{margin-top:10px}#jj-honor-admin>.small{margin:8px 0}@media(max-width:600px){#jj-honor-admin{padding:12px}#jj-honor-admin .jj-ha-heading h2{font-size:18px}}#jj-honor-admin .jj-ha-tools{display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap}#jj-honor-admin button{min-height:44px}#jj-honor-admin .jj-ha-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px;margin:8px 0}#jj-honor-admin .jj-ha-block{min-width:0;border:1px solid var(--line);background:var(--paper);border-radius:12px;padding:10px;margin:8px 0}#jj-honor-admin .jj-ha-block h3{font-size:15px;margin:0 0 6px}#jj-honor-admin .jj-ha-line{padding:5px 0;border-bottom:1px solid var(--line);font-size:13px;line-height:1.45;overflow-wrap:anywhere}#jj-honor-admin .jj-ha-scroll{max-height:320px;overflow:auto;overscroll-behavior:contain}#jj-honor-admin .jj-ha-filter{width:100%;max-width:240px;font-size:16px;margin:6px 0;min-height:44px}@media(max-width:600px){#jj-honor-admin .jj-ha-grid{grid-template-columns:minmax(0,1fr)}#jj-honor-admin .jj-ha-block{padding:8px}}';
 style.textContent+='#jj-honor-admin .jj-ha-rule-grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:8px;margin:8px 0}#jj-honor-admin .jj-ha-rule-grid label{display:block;min-width:0;margin:0;font-size:13px}#jj-honor-admin .jj-ha-rule-grid select{width:100%;min-width:0;max-width:100%;min-height:44px;font-size:16px;margin-top:4px}#jj-honor-admin .jj-ha-tools button{white-space:normal;max-width:100%}@media(max-width:600px){#jj-honor-admin .jj-ha-rule-grid{grid-template-columns:minmax(0,1fr)}}';
 style.textContent+=`
@media(min-width:1000px){
 #jj-honor-admin [data-ha="body"]{display:grid;grid-template-columns:repeat(12,minmax(0,1fr));gap:10px;align-items:start}
 #jj-honor-admin [data-ha="body"]>p{grid-column:1/-1;margin:2px 0}
 #jj-honor-admin [data-ha="body"]>.jj-ha-block,#jj-honor-admin [data-ha="body"]>.jj-ha-grid{margin:0;min-width:0}
 #jj-honor-admin [data-ha="body"]>.jj-ha-block{padding:12px}
 #jj-honor-admin .jj-ha-grid>.jj-ha-block{margin:0;padding:12px}
 #jj-honor-admin [data-ha="body"]>.jj-ha-grid{grid-column:1/-1;gap:10px}
 #jj-honor-admin [data-ha="body"].jj-ha-has-run>.jj-ha-grid{grid-column:5/-1;grid-row:2}
 #jj-honor-admin [data-ha-section="automation"]{grid-column:1/5;grid-row:2}
 #jj-honor-admin [data-ha-section="connections"]{grid-column:1/6}
 #jj-honor-admin [data-ha-section="editor"]{grid-column:6/-1}
 #jj-honor-admin [data-ha-section="holders"]{grid-column:1/7;grid-row:auto}
 #jj-honor-admin [data-ha-section="preview"]{grid-column:7/-1}
 #jj-honor-admin [data-ha-section="rule-history"]{grid-column:1/7}
 #jj-honor-admin [data-ha-section="payout-history"]{grid-column:7/-1}
 #jj-honor-admin [data-ha-section="archives"]{grid-column:1/-1}
 #jj-honor-admin .jj-ha-block h3{font-size:14px;margin:0 0 8px}
 #jj-honor-admin .jj-ha-block p.small{margin:6px 0;line-height:1.5}
 #jj-honor-admin .jj-ha-line{padding:5px 0;line-height:1.4}
 #jj-honor-admin .jj-ha-scroll{max-height:220px;scrollbar-gutter:stable}
 #jj-honor-admin [data-ha-section="connections"] .jj-ha-scroll{max-height:230px}
 #jj-honor-admin [data-ha-section="editor"] .jj-ha-rule-grid{grid-template-columns:minmax(0,.8fr) minmax(0,1fr) minmax(0,1.5fr);gap:8px;margin:10px 0}
 #jj-honor-admin .jj-ha-rule-grid select,#jj-honor-admin .jj-ha-filter{font-size:14px;min-height:36px}
 #jj-honor-admin .jj-ha-filter{width:auto;min-width:120px;max-width:100%;margin:0 0 8px}
 #jj-honor-admin [data-ha-section="editor"] .jj-ha-tools{justify-content:flex-start;gap:8px}
 #jj-honor-admin button{min-height:38px}
}
`;
 style.textContent+=`
#jj-honor-admin{background:#fbf9f1;padding:22px;font-size:15px;line-height:1.5}
#jj-honor-admin .jj-ha-heading{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap}
#jj-honor-admin .jj-ha-heading h2{font-size:24px;font-weight:800;color:var(--ink)}
#jj-honor-admin .jj-ha-heading p{margin:4px 0 0;color:var(--muted);font-size:14px}
#jj-honor-admin .jj-ha-header-actions{display:flex;gap:6px;flex-wrap:wrap}
#jj-honor-admin .jj-ha-header-actions button{padding:7px 13px}
#jj-honor-admin .jj-ha-status{margin:10px 0;color:var(--muted);font-size:13px}
#jj-honor-admin .jj-ha-tabs{display:flex;gap:6px;flex-wrap:wrap;margin:14px 0 12px;border-bottom:1px solid var(--line);padding-bottom:10px}
#jj-honor-admin .jj-ha-tabs button{background:#eeeade;border:1px solid #e5dccb;border-radius:10px;padding:8px 16px;font-size:14px;color:#776c58}
#jj-honor-admin .jj-ha-tabs button[aria-pressed=true]{background:#dce7c4;color:#51633e;border-color:#cbd8b0;font-weight:800}
#jj-honor-admin [data-ha=body]{display:grid;grid-template-columns:minmax(0,1fr);gap:12px;align-items:stretch;margin-top:0}
#jj-honor-admin [data-ha=body]>[hidden]{display:none!important}
#jj-honor-admin [data-ha=body]>*,#jj-honor-admin .jj-ha-grid>*{min-width:0;margin:0}
#jj-honor-admin .jj-ha-metrics{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:8px}
#jj-honor-admin .jj-ha-metric{background:#f0f2e4;border:1px solid #dde3cd;padding:12px 14px;border-radius:12px}
#jj-honor-admin .jj-ha-metric span{display:block;color:#62704f;font-size:13px;font-weight:650}
#jj-honor-admin .jj-ha-metric strong{display:block;font-size:20px;color:#4c6039;margin-top:4px;line-height:1.3}
#jj-honor-admin .jj-ha-block{background:#fffdf7;border-radius:14px;padding:16px;box-shadow:0 2px 8px #6e583509}
#jj-honor-admin .jj-ha-block h3{font-size:17px;font-weight:800;color:var(--ink);margin:0 0 12px}
#jj-honor-admin .jj-ha-line{font-size:14px;padding:8px 0;line-height:1.5}
#jj-honor-admin .jj-ha-block p.small{font-size:14px;line-height:1.55;color:var(--muted);margin:8px 0}
#jj-honor-admin .jj-ha-scroll{max-height:340px;overflow:auto}
#jj-honor-admin .jj-ha-scroll>p:only-child{padding:12px;background:#f5f2e8;border-radius:8px}
#jj-honor-admin .jj-ha-rule-grid{gap:10px}
#jj-honor-admin .jj-ha-rule-grid label{font-size:14px;font-weight:650}
#jj-honor-admin .jj-ha-rule-grid select,#jj-honor-admin .jj-ha-filter{font:inherit;border:1px solid #d8cfbd;border-radius:9px;background:#fffdf7;color:var(--ink);padding:8px;min-height:42px}
#jj-honor-admin .jj-ha-tools button{border-radius:9px;padding:8px 14px}
#jj-honor-admin .jj-ha-loading{background:#fffdf7;border:1px solid var(--line);padding:22px;border-radius:14px;color:var(--muted)}
#jj-honor-admin .jj-ha-connection{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:4px 10px;align-items:center;padding:9px 0;border-bottom:1px solid var(--line)}
#jj-honor-admin .jj-ha-connection b{font-size:14px;overflow-wrap:anywhere}
#jj-honor-admin .jj-ha-connection small{display:block;font-size:12px;color:var(--muted);grid-column:1/-1}
#jj-honor-admin .jj-ha-chip{font-size:12px;border-radius:7px;padding:4px 7px;background:#f0eadc;color:#806d50;white-space:nowrap}
#jj-honor-admin .jj-ha-chip.ready{background:#e3e9cf;color:#51633e}
@media(min-width:1000px){
 #jj-honor-admin [data-ha=body]{grid-template-columns:repeat(12,minmax(0,1fr))}
 #jj-honor-admin [data-ha=body]>.jj-ha-metrics,#jj-honor-admin [data-ha=body]>.jj-ha-loading{grid-column:1/-1}
 #jj-honor-admin [data-ha=body]>.jj-ha-block{padding:16px;grid-row:auto}
 #jj-honor-admin [data-ha=body].jj-ha-has-run>.jj-ha-grid{grid-column:5/-1;grid-row:2}
 #jj-honor-admin [data-ha-section=automation]{grid-column:1/5;grid-row:2!important}
 #jj-honor-admin [data-ha-section=connections]{grid-column:1/7}
 #jj-honor-admin [data-ha-section=editor]{grid-column:7/-1}
 #jj-honor-admin [data-ha-section=connections] .jj-ha-scroll{max-height:420px}
 #jj-honor-admin [data-ha-section=editor] .jj-ha-rule-grid{grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:12px}
 #jj-honor-admin [data-ha-section=editor] .jj-ha-rule-grid label:last-child{grid-column:1/-1}
 #jj-honor-admin .jj-ha-grid>.jj-ha-block{padding:16px}
}
@media(max-width:999px){#jj-honor-admin .jj-ha-block{padding:12px}#jj-honor-admin .jj-ha-rule-grid{grid-template-columns:minmax(0,1fr)}}
@media(max-width:600px){#jj-honor-admin{padding:12px}#jj-honor-admin .jj-ha-heading h2{font-size:20px}#jj-honor-admin .jj-ha-tabs{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:4px}#jj-honor-admin .jj-ha-tabs button{font-size:12px;padding:6px 2px;min-height:44px}#jj-honor-admin .jj-ha-metric{padding:9px 7px}#jj-honor-admin .jj-ha-metric span{font-size:11px}#jj-honor-admin .jj-ha-metric strong{font-size:15px}#jj-honor-admin .jj-ha-rule-grid select,#jj-honor-admin .jj-ha-filter{font-size:16px}}
`;
 style.textContent+=`
/* Keep the Honor workspace frame stationary as differently sized tabs replace content. */
html:has(body.jj-owner[data-jj-owner-page="honor"]){overflow-anchor:none}
#jj-honor-admin{overflow-anchor:none}
#jj-honor-admin .jj-ha-tabs button{font-weight:700}
#jj-honor-admin .jj-ha-tabs button[aria-pressed=true]{font-weight:700}
@media(min-width:851px){
 html:has(body.jj-owner[data-jj-owner-page="honor"]){overflow-y:scroll;scrollbar-gutter:stable}
 #jj-honor-admin{min-height:calc(100vh - 160px)}
 #jj-honor-admin .jj-ha-tabs{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));width:min(100%,540px)}
 #jj-honor-admin .jj-ha-tabs button{min-width:0;white-space:nowrap;padding-inline:12px}
}
`;
 document.head.append(style);
 const at=k=>panel.querySelector('[data-ha="'+k+'"]'),root=at('body');
 const labels={overall:'종합왕',wins:'승리왕',score:'화료왕',play:'꾸준함',missions:'도감왕',collection:'수집왕'}, periods={monthly:'월간',all:'역대'}, actions={grant:'지급',keep:'유지',revoke:'회수'};
 const el=(tag,t,cls)=>{const n=document.createElement(tag);if(t!==undefined)n.textContent=t;if(cls)n.className=cls;return n;};
 const date=v=>v?new Date(v).toLocaleString('ko-KR',{timeZone:'Asia/Seoul'}):'—';
 const owner=()=>!!token&&!dashboard.classList.contains('hidden');
 const active=()=>owner()&&jjOwnerPage==='honor'&&!panel.classList.contains('hidden');
 let generation=0,writeBusy=false,tab='connections',snapshot=null,pending=null,warmKey=null;
 const tabSections={connections:['connections','editor'],overview:['automation','rankings','holders','preview'],history:['rule-history','payout-history','archives']};
 function applyTab(){for(const b of panel.querySelectorAll('[data-ha-tab]'))b.setAttribute('aria-pressed',String(b.dataset.haTab===tab));for(const n of root.children){const section=n.dataset.haSection;n.hidden=!!section&&!tabSections[tab].includes(section);}}
 function switchTab(next){
  if(next===tab||!Object.hasOwn(tabSections,next))return;
  const bar=panel.querySelector('.jj-ha-tabs'),top=bar.getBoundingClientRect().top;
  tab=next;applyTab();
  // Compensate only a real layout displacement; never navigate or reload the page.
  const delta=bar.getBoundingClientRect().top-top;
  if(Math.abs(delta)>1)window.scrollBy({top:delta,left:0,behavior:'instant'});
 }
 for(const b of panel.querySelectorAll('[data-ha-tab]'))b.onclick=()=>switchTab(b.dataset.haTab);
 function resetCache(){pending?.controller.abort();pending=null;snapshot=null;warmKey=null;}
 function close(){generation++;writeBusy=false;root.replaceChildren();at('status').textContent='최신 서버 정보를 확인해요.';at('reload').disabled=false;panel.classList.add('hidden');if(!owner())resetCache();}
 function open(){if(!owner()||jjOwnerPage!=='honor')return;panel.classList.remove('hidden');applyTab();load();}
 function requestSnapshot(force=false){
  if(!owner())return Promise.reject(new Error('관리자 로그인을 확인해 주세요.'));
  if(force){pending?.controller.abort();pending=null;snapshot=null;}
  if(pending&&pending.key===token)return pending.promise;
  pending?.controller.abort();const request={key:token,controller:new AbortController(),promise:null};pending=request;
  request.promise=(async()=>{const timer=setTimeout(()=>request.controller.abort(),15000);try{
   const auth=await ensureOwnerToken();if(!owner()||request.controller.signal.aborted||token!==auth)throw new Error('관리자 로그인을 확인해 주세요.');request.key=auth;
   const res=await fetch(BASE+'/functions/v1/jjack-honor-admin',{method:'POST',headers:{apikey:KEY,Authorization:'Bearer '+auth,'Content-Type':'application/json'},body:'{}',cache:'no-store',signal:request.controller.signal});
   const d=await res.json();if(!owner()||token!==auth||request.controller.signal.aborted||pending!==request)throw new Error('조회가 취소됐어요.');
   if(!res.ok||!d.ok)throw new Error(res.status===401||res.status===403?'대표 관리자 권한을 확인해 주세요.':'서버 정보를 불러오지 못했어요.');
   snapshot={key:auth,data:d,at:Date.now()};warmKey=auth;return snapshot;
  }finally{clearTimeout(timer);if(pending===request)pending=null;}})();return request.promise;
 }
 function warm(){if(!owner()){resetCache();return;}if(active()||warmKey===token||pending)return;warmKey=token;requestSnapshot().catch(()=>{});}
 function loading(){root.replaceChildren(el('div','명예 관리 정보를 불러오는 중이에요…','jj-ha-loading'));applyTab();}
 function block(parent,title,rows,empty,section){const box=el('section',undefined,'jj-ha-block');if(section)box.dataset.haSection=section;box.append(el('h3',title));const list=el('div',undefined,'jj-ha-scroll');for(const row of rows)list.append(el('div',row,'jj-ha-line'));if(!rows.length)list.append(el('p',empty,'small'));box.append(list);parent.append(box);return box;}
 function render(d,fresh=true){
  root.replaceChildren();
  const winners=Array.isArray(d.winners)?d.winners:[],rules=Array.isArray(d.rules)?d.rules:[],holders=Array.isArray(d.holders)?d.holders:[],preview=Array.isArray(d.preview)?d.preview:[],history=Array.isArray(d.history)?d.history:[],archives=Array.isArray(d.archives)?d.archives:[];
  const grouped=new Map();for(const r of rules){const key=r.period+':'+r.category;const list=grouped.get(key)||[];list.push(r);grouped.set(key,list);}const primaryRules=[...grouped.values()].map(list=>list.find(r=>r.enabled)||list[0]);const extraRules=rules.filter(r=>!primaryRules.includes(r));
  const summary=el('div',undefined,'jj-ha-metrics');for(const [label,value] of [['자동 지급',d.enabled?'운영 중':'잠금 상태'],['연결 승인',primaryRules.filter(r=>r.enabled&&r.design_ready).length+' / '+primaryRules.length+'건'],['현재 착용권',holders.length+'건']]){const cell=el('div',undefined,'jj-ha-metric');cell.append(el('span',label),el('strong',value));summary.append(cell);}root.append(summary);
  const run=d.automation;root.classList.toggle('jj-ha-has-run',!!run);
  if(run){
   const labelsRun={not_run:'실행 전',disabled:'지급 잠금 · 변경 없음',busy:'다른 작업 진행 중',idle:'변경 없음 · 집계 생략',waiting_archive:'월간 마감 확정 대기',complete:'정상 처리',failed:'실패 · 다음 주기 재시도'};
   const outcome=run.last_result||{},count=Number(run.consecutive_failures)||0,stamp=Date.parse(run.last_run_at),stale=Number.isFinite(stamp)&&Date.now()-stamp>4*60*1000;
   block(root,'자동 실행 상태 (기록 변경 시)',[
    '최근 변경 확인 · '+date(run.last_run_at)+' · '+(labelsRun[outcome.status]||'확인 필요'),
    '최근 실제 집계 · '+date(run.last_success_at),
    '연속 실패 '+count+'회'+(run.last_failure_at?' · 마지막 실패 '+date(run.last_failure_at):''),
    ...(outcome.status==='complete'?['지급 '+(outcome.granted||0)+'건 · 회수 '+(outcome.revoked||0)+'건 · 착용 해제 '+(outcome.unequipped||0)+'건']:[]),
    ...(count>0&&run.last_error_code?['오류 코드 · '+run.last_error_code]:[]),
    ...(stale?['최근 4분 동안 실행 기록이 없어요. 서버 스케줄 확인이 필요해요.']:[])
   ],'자동 실행 기록 없음','automation');
  }
  const grid=el('div',undefined,'jj-ha-grid');grid.dataset.haSection='rankings';
  for(const p of ['monthly','all']){const rows=Object.keys(labels).map(k=>{const group=winners.filter(w=>w.period===p&&w.category===k);return labels[k]+' · '+(group.length?group.map(w=>w.nickname+' ('+w.score+'점)').join(', '):'수상자 없음');});block(grid,p==='monthly'?'이번 달 경쟁 순위 1위':'역대 실시간 1위 · 착용권 기준',rows,'수상자 없음');}const champions=Array.isArray(d.champions)?d.champions:[];const championBlock=block(grid,(d.champion_month||'전월')+' 확정 챔피언 · 이번 달 착용권 기준',Object.keys(labels).map(k=>{const group=champions.filter(w=>w.category===k);return labels[k]+' · '+(group.length?group.map(w=>w.nickname+' ('+w.score+'점)').join(', '):'수상자 없음');}),'확정 챔피언 없음');championBlock.style.gridColumn='1/-1';root.append(grid);
  const connections=el('section',undefined,'jj-ha-block');connections.dataset.haSection='connections';connections.append(el('h3','명예 상품 연결 상태'));const connectionList=el('div',undefined,'jj-ha-scroll');for(const r of [...primaryRules].sort((a,b)=>['monthly','all'].indexOf(a.period)-['monthly','all'].indexOf(b.period)||Object.keys(labels).indexOf(a.category)-Object.keys(labels).indexOf(b.category))){const line=el('div',undefined,'jj-ha-connection'),ready=r.enabled&&r.design_ready;line.append(el('b',periods[r.period]+' · '+labels[r.category]),el('span',ready?'승인 완료':r.enabled?'재승인 필요':'미승인','jj-ha-chip'+(ready?' ready':'')),el('small',r.name+(r.approved_at?' · '+date(r.approved_at):'')));connectionList.append(line);}if(!rules.length)connectionList.append(el('p','아직 연결된 명예 상품이 없어요.','small'));connections.append(connectionList);if(extraRules.length){const warning=el('p','중복 미승인 연결 '+extraRules.length+'건 · '+extraRules.map(r=>periods[r.period]+' '+labels[r.category]+' / '+r.name).join(', ')+' (지급 제외, 별도 정리 필요)','small');connections.append(warning);}root.append(connections);
  const candidates=Array.isArray(d.candidates)?d.candidates:[];
  const editor=el('section',undefined,'jj-ha-block');editor.dataset.haSection='editor';editor.append(el('h3','명예 상품 연결 및 승인'));
  editor.append(el('p','작업실에서 디자인을 공개한 무료 특별 상품만 연결 승인할 수 있어요. 월간은 전월 최종 챔피언이 이번 달 착용하고, 역대는 현재 1위가 착용합니다. 명예 상품은 판매하지 않으며, 연결 승인은 자동 지급을 시작하지 않습니다.','small'));
  root.append(editor);
  if(d.enabled){editor.append(el('p','실제 지급 운영 중에는 연결 변경이 잠겨 있어요.','small'));}
  else if(!candidates.length){editor.append(el('p','연결 가능한 명예 상품이 아직 없어요. 작업실에 명예 전용 상품을 등록하면 이곳에 표시됩니다. 새내기 참새 배지는 제외됩니다.','small'));}
  else{
   const form=el('div',undefined,'jj-ha-rule-grid');
   function field(label,values){const wrap=el('label',label),sel=el('select');sel.setAttribute('aria-label',label);for(const [value,title] of values){const opt=el('option',title);opt.value=value;sel.append(opt);}wrap.append(sel);form.append(wrap);return sel;}
   const period=field('순위 기간',Object.entries(periods)),category=field('부문',Object.entries(labels)),item=field('명예 상품',candidates.map(c=>[c.item_id,c.name]));
   const detail=el('p','','small'),buttons=el('div',undefined,'jj-ha-tools'),approve=el('button','연결 승인','primary'),disable=el('button','미승인 상태 저장','outline');approve.type=disable.type='button';
   buttons.append(approve,disable);editor.append(form,detail,buttons);
   let saving=false;
   function selected(){return {candidate:candidates.find(c=>c.item_id===item.value),rule:rules.find(r=>r.period===period.value&&r.category===category.value&&r.item_id===item.value)};}
   function sync(){const {candidate:c,rule:r}=selected();detail.textContent=(r?(r.enabled?'연결 승인됨':'미승인 연결'):'미연결')+' · '+(c?.has_draft?'작업실 미공개 수정 있음':c?.art_hash?'공개 디자인 확인됨':'공개 디자인 필요')+(r?.enabled&&!r.design_ready?' · 재승인 필요':'');approve.disabled=!fresh||saving||!c?.art_hash||c?.has_draft||!!(r?.enabled&&r.design_ready);disable.disabled=!fresh||saving||!c||!!(r&&!r.enabled);disable.textContent=r?.enabled?'연결 승인 취소':'미승인 상태 저장';for(const sel of [period,category])sel.disabled=!fresh||saving;item.disabled=!fresh||saving||grouped.has(period.value+':'+category.value);}
   async function save(enabled){const {candidate:c,rule:r}=selected();if(!fresh||saving||!c||!active()||d.enabled)return;
    if(!confirm(periods[period.value]+' · '+labels[category.value]+' · '+c.name+'\n'+(enabled?'작업실에 공개된 디자인을 확인하고 명예 착용권 연결을 승인할까요?':'미승인 상태로 저장할까요?')+'\n실제 지급은 계속 잠겨 있어요.'))return;
    const payload={action:'save_rule',period:period.value,category:category.value,item_id:c.item_id,enabled,expected:r?{enabled:r.enabled,approved_art_hash:r.approved_art_hash??null}:null,art_hash:enabled?c.art_hash:null};
    const g=generation;saving=true;writeBusy=true;snapshot=null;sync();at('reload').disabled=true;at('status').textContent='연결 상태 저장 중…';
    try{const auth=await ensureOwnerToken();if(g!==generation||!active())return;const res=await fetch(BASE+'/functions/v1/jjack-honor-admin',{method:'POST',headers:{apikey:KEY,Authorization:'Bearer '+auth,'Content-Type':'application/json'},body:JSON.stringify(payload),cache:'no-store',signal:AbortSignal.timeout(15000)});const out=await res.json();if(g!==generation||!active())return;if(!res.ok||!out.ok){const messages={design_required:'공개 디자인이 변경됐거나 승인할 수 없어요. 새로고침 후 작업실을 확인해 주세요.',conflict:'다른 곳에서 연결이 변경됐어요. 새로고침해 주세요.',busy:'서버 작업 중이에요. 잠시 후 다시 시도해 주세요.',live_locked:'자동 지급 운영 중에는 연결을 바꿀 수 없어요.',invalid_item:'명예 상품으로 연결할 수 없어요.',duplicate_category:'이미 해당 기간과 부문에 연결된 상품이 있어요. 중복 연결은 불가능해요.'};throw new Error(messages[out.code]||'연결을 저장하지 못했어요.');}await load(true);}
    catch(err){if(g===generation&&active())at('status').textContent=err.message||'저장 결과 확인을 위해 새로고침해 주세요.';}finally{if(g===generation){saving=false;writeBusy=false;sync();at('reload').disabled=false;}}}
   function syncCategory(){const r=primaryRules.find(r=>r.period===period.value&&r.category===category.value);const previous=item.value;item.replaceChildren();const options=r?candidates.filter(c=>c.item_id===r.item_id):candidates;for(const c of options){const o=el('option',c.name);o.value=c.item_id;item.append(o);}if(r)item.value=r.item_id;else if(options.some(c=>c.item_id===previous))item.value=previous;sync();}period.onchange=category.onchange=syncCategory;item.onchange=sync;approve.onclick=()=>save(true);disable.onclick=()=>save(false);syncCategory();
  }
  const ruleHistory=Array.isArray(d.rule_history)?d.rule_history:[];

  block(root,'현재 착용권 보유자',holders.map(h=>h.nickname+' · '+h.name+' · '+(h.equipped?'착용 중':'미착용')+' · '+date(h.granted_at)),'현재 지급된 명예 아이템이 없어요.','holders');
  block(root,'다음 지급·회수 예정',preview.map(x=>actions[x.transition]+' · '+x.nickname+' · '+x.name),'현재 예정된 변경이 없어요.','preview');
  block(root,'최근 연결 승인 변경 (최대 50건)',ruleHistory.map(h=>{const x=h.detail||{};return date(h.created_at)+' · '+(periods[x.period]||x.period)+' · '+(labels[x.category]||x.category)+' · '+(candidates.find(c=>c.item_id===x.item_id)?.name||x.item_id)+' · '+(x.after?.enabled?'연결 승인':'미승인');}),'연결 변경 기록이 없어요.','rule-history');
  const log=el('section',undefined,'jj-ha-block');log.dataset.haSection='payout-history';log.append(el('h3','최근 지급·회수 이력 (최대 100건)'));const filter=el('select',undefined,'jj-ha-filter');filter.setAttribute('aria-label','명예 지급 회수 이력 필터');for(const [v,t] of [['all','전체 이력'],['grant','지급'],['revoke','회수']]){const opt=el('option',t);opt.value=v;filter.append(opt);}const list=el('div',undefined,'jj-ha-scroll');function logs(){list.replaceChildren();for(const h of history.filter(x=>filter.value==='all'||x.action===filter.value))list.append(el('div',date(h.created_at)+' · '+actions[h.action]+' · '+h.nickname+' · '+h.name+(h.unequipped?' · 착용 해제':'')+(h.permanent_owned?' · 영구 소장 유지':''),'jj-ha-line'));if(!list.childElementCount)list.append(el('p','해당 이력이 없어요.','small'));}filter.onchange=logs;log.append(filter,list);root.append(log);logs();
  block(root,'확정 월별 명예 기록 (최근 12개월)',archives.flatMap(a=>[a.month_start.slice(0,7)+' · 확정 '+date(a.closed_at),...Object.keys(labels).map(k=>labels[k]+' · '+(a.winners.filter(w=>w.category===k).map(w=>w.nickname+' ('+w.score+'점)').join(', ')||'수상자 없음'))]),'아직 확정된 월별 기록이 없어요.','archives');
  applyTab();
 }
 async function load(force=false){if(!active())return;const g=++generation;at('reload').disabled=true;
  const cached=!force&&snapshot?.key===token&&Date.now()-snapshot.at<300000?snapshot:null;
  if(cached){render(cached.data,false);at('status').textContent='직전 조회 · '+date(cached.at)+' · 최신 정보 확인 중 (저장 잠금)';}else{loading();at('status').textContent='서버 불러오는 중…';}
  try{const result=await requestSnapshot(force);if(g!==generation||!active()||result.key!==token)return;render(result.data,true);at('status').textContent='최신 서버 정보 · '+date(result.at);}
  catch(e){if(g===generation&&active()){at('status').textContent=(e.name==='AbortError'?'연결 시간이 초과됐어요.':e.message||'불러오기 실패')+' 다시 새로고침해 주세요.';if(!cached)root.replaceChildren(el('div','최신 정보를 불러오지 못했어요. 새로고침해 주세요.','jj-ha-loading'));}}
  finally{if(g===generation){writeBusy=false;at('reload').disabled=false;}}
 }
 at('close').onclick=()=>jjOwnerNavigate('admin');at('reload').onclick=()=>{if(!writeBusy)load(true);};
 const nav=el('button',undefined,'jj-owner-tool');nav.type='button';nav.dataset.jjPage='honor';nav.dataset.ownerOnly='true';nav.hidden=true;nav.setAttribute('aria-label','명예의 나무 관리');nav.append(el('span','🌳 명예의 나무 관리','jj-owner-full'),el('span','🌳 명예 관리','jj-owner-short'));nav.onclick=()=>jjOwnerNavigate('honor');jjNav.append(nav);
 jjOwnerHonor={open,close,isBusy:()=>writeBusy};
 new MutationObserver(()=>{if(!active()&&!panel.classList.contains('hidden'))close();}).observe(document.body,{attributes:true,attributeFilter:['data-jj-owner-page']});
 new MutationObserver(()=>{if(!owner()){close();resetCache();}else warm();}).observe(dashboard,{attributes:true,attributeFilter:['class']});
 jjUpdateNav();warm();
})();


/* Workshop V3 controlled rollout: explicit first save for newly created items only.
   Existing workshop/legacy save and all member interfaces remain unchanged. */
(()=>{
 const panel=$('art-v3-pilot'),normal=$('art-save');
 if(!panel||!normal||document.getElementById('art-v3-save-new'))return;
 const button=document.createElement('button');button.id='art-v3-save-new';button.type='button';button.className='outline';button.textContent='신규 상품 V3 임시 저장';button.hidden=true;
 button.style.cssText='display:none;max-width:100%;min-height:44px;white-space:normal';
 const note=document.createElement('p');note.className='small';note.textContent='신규 등록 상품에만 실제 V3 임시 저장을 허용해요. 판매 상태는 바뀌지 않아요.';note.hidden=true;note.style.display='none';
 panel.append(note,button);
 let state=null;
 const current=()=>state&&state.g===artGeneration&&state.id===artItem?.id;
 const eligible=()=>!!(current()&&state.eligible);
 const compact=()=>!!(current()&&state.compact);
 function sync(){
  const show=!artDemo&&artLoaded&&eligible()&&!compact()&&artRevision===0&&!artItem?.sale_approved&&!artItem?.draft&&!artItem?.published;
  for(const node of [button,note]){node.hidden=!show;node.style.display=show?'':'none'}
  button.disabled=!show||artBusy||!safeArt(artDraft);
 }
 const previousApi=artApi;
 artApi=async function(action,extra={}){
  const g=artGeneration,id=extra.item;
  const d=await previousApi(action,extra);
  if(g===artGeneration&&id===artItem?.id){
   if(action==='get')state={g,id,eligible:d.storage_v3_eligible===true,compact:d.storage_v3_current===true};
   else if(action==='save'&&current()&&!compact())state.eligible=false;
  }
  return d;
 };
 async function saveV3(first){
  if(artDemo||artBusy||!artLoaded||!artItem||!safeArt(artDraft)||(!compact()&&!(first&&eligible()&&artRevision===0&&!artItem.sale_approved&&!artItem.draft&&!artItem.published)))return;
  const g=artGeneration,id=artItem.id,revision=artRevision,copy=cloneArt(artDraft);
  artBusy=true;redrawArt();msgArt('이미지 원본 및 백업 검증 중…');
  try{
   const auth=await ensureOwnerToken();
   if(g!==artGeneration)return;
   const controller=new AbortController(),timer=setTimeout(()=>controller.abort(),90000);
   let r,d;
   try{
    r=await fetch(BASE+'/functions/v1/jjack-art-write-v3',{method:'POST',headers:{apikey:KEY,Authorization:'Bearer '+auth,'Content-Type':'application/json'},body:JSON.stringify({action:'save',storage_v3_write:true,test_only:false,commit_new:true,item:id,payload:copy,revision}),cache:'no-store',signal:controller.signal});
    d=await r.json().catch(()=>({}));
   }finally{clearTimeout(timer)}
   const trace=typeof d.request_id==='string'&&/^[a-f0-9-]{36}$/.test(d.request_id)?' · 확인번호 '+d.request_id:'';
   if(!r.ok||d.ok!==true||d.storage_v3!==true||d.revision!==revision+1)throw Error((({v3_not_eligible:'V3 저장 대상이 아니거나 상품 상태가 변경됐어요. 다시 불러와 주세요.',backup_required:'백업 검증 실패로 저장하지 않았어요.',conflict:'상품이 변경됐어요. 다시 불러와 주세요.',save_outcome_unknown:'저장 결과가 불확실해요. 다시 불러와 확인해 주세요.',invalid_art:'이미지 또는 좌표를 확인해 주세요.',legacy_item:'기존 저장 상품은 V3 전환 대상이 아니에요.'})[d.code]||(r.status===401?'관리자 로그인을 확인해 주세요.':'V3 저장 결과를 확인하지 못했어요. 다시 불러와 주세요.'))+trace);
   if(g!==artGeneration)return;
   state={g,id,eligible:true,compact:true};artRevision=d.revision;artSaved=copy;artItem.draft=true;fillArtSelect();artHistoryReset();
   msgArt('V3 임시 저장 완료 · 이미지 이중 백업 확인 · 판매 상태 유지');
  }catch(e){if(g===artGeneration)msgArt(e?.name==='AbortError'?'저장 응답 시간이 초과됐어요. 다시 저장하기 전에 상품을 불러와 주세요.':e.message||'V3 저장 실패. 기존 방식으로 자동 전환하지 않아요.')}
  finally{if(g===artGeneration){artBusy=false;redrawArt()}}
 }
 const previousSave=normal.onclick;
 normal.onclick=function(e){if(compact())return saveV3(false);return previousSave?.call(this,e)};
 button.onclick=()=>{if(!button.disabled&&eligible()&&confirm('이 신규 상품을 실제 V3 방식으로 임시 저장할까요? 이미지 원본과 백업을 확인하며 판매 상태는 유지합니다.'))return saveV3(true)};
 const previousRedraw=redrawArt;redrawArt=function(){previousRedraw();sync()};
 sync();
})();
