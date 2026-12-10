/* Owner-only economy settings. All writes are authorized and audited by the server. */
(()=>{
const ranges={'일반':[100,300],'희귀':[400,650],'영웅':[1000,1500],'전설':[2500,3500]};
const labels={signup_seeds:'가입 지급',online_completion:'온라인 대전 완료',daily_first_win:'일일 첫 승리',practice_win:'연습 승리',practice_daily_cap:'연습 일일 한도'};
const dlg=document.createElement('dialog');dlg.id='jj-economy-admin';dlg.setAttribute('aria-labelledby','jj-econ-title');
dlg.innerHTML='<div class="between"><h2 id="jj-econ-title">🌾 씨앗 경제 관리</h2><button type="button" class="outline" data-econ="close">닫기</button></div><p class="small">대표 관리자 전용 · 저장 즉시 신규 구매와 보상에 적용됩니다.</p><div class="row"><button type="button" class="outline" data-econ="reload">새로고침</button><span class="small" data-econ="status" role="status" aria-live="polite"></span></div><h3>게임 보상</h3><div data-econ="rewards" class="jj-econ-grid"></div><details><summary>점수별 승리 보상</summary><div data-econ="tiers" class="jj-econ-grid"></div></details><div class="between"><h3>상품 판매 가격</h3><select data-econ="filter" aria-label="상품 등급"><option value="all">전체 등급</option><option>일반</option><option>희귀</option><option>영웅</option><option>전설</option></select></div><p class="small">판매 승인 및 입고 방식은 변경되지 않습니다. 이미 시작·예약된 한정판은 입고 당시 가격을 유지합니다.</p><div data-econ="prices" class="jj-econ-grid"></div><details><summary>최근 변경 내역</summary><div data-econ="history"></div></details>';
document.body.append(dlg);
const css=document.createElement('style');css.textContent='#jj-economy-admin{box-sizing:border-box;width:min(820px,calc(100% - 24px));max-width:100%;max-height:calc(100dvh - 24px);overflow:auto;border:1px solid var(--line);border-radius:18px;padding:20px;background:var(--paper);color:var(--ink);overscroll-behavior:contain}#jj-economy-admin::backdrop{background:#3e372b88}#jj-economy-admin h2{font-size:20px}#jj-economy-admin h3{font-size:16px;margin:18px 0 6px}#jj-economy-admin summary{cursor:pointer;font-weight:650;padding:10px 0}#jj-economy-admin .jj-econ-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px;margin:8px 0}#jj-economy-admin .jj-econ-row{display:grid;grid-template-columns:minmax(0,1fr) minmax(68px,94px) auto;gap:6px;align-items:center;padding:8px;border:1px solid var(--line);border-radius:11px;min-width:0;background:#fffdf7}#jj-economy-admin .jj-econ-row label{margin:0;min-width:0;font-size:13px;overflow-wrap:anywhere;line-height:1.4}#jj-economy-admin .jj-econ-row small{display:block;color:var(--muted);font-size:11px}#jj-economy-admin input,#jj-economy-admin select{font:inherit;min-width:0;max-width:100%;border:1px solid var(--line);padding:7px 6px;border-radius:8px;background:white;color:var(--ink)}#jj-economy-admin .jj-econ-row input{width:100%;font-size:16px}#jj-economy-admin button{min-height:40px;padding:7px 10px;font-size:12px;white-space:nowrap}#jj-economy-admin [data-econ=status]{overflow-wrap:anywhere}#jj-economy-admin .jj-econ-log{padding:8px 0;border-bottom:1px solid var(--line);font-size:12px;overflow-wrap:anywhere}#jj-economy-admin .jj-econ-log p{margin:2px 0}@media(max-width:600px){#jj-economy-admin{padding:12px;max-height:calc(100dvh - 16px);width:calc(100% - 16px)}#jj-economy-admin .jj-econ-grid{grid-template-columns:minmax(0,1fr)}#jj-economy-admin .jj-econ-row{grid-template-columns:minmax(0,1fr) 82px auto;padding:6px}#jj-economy-admin button{min-height:44px}}@media(max-width:350px){#jj-economy-admin .jj-econ-row{grid-template-columns:minmax(0,1fr) 70px auto;gap:4px}#jj-economy-admin button{padding:6px 8px}}';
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
function prices(){const root=at('prices');root.replaceChildren();const filter=at('filter').value;
 for(const item of state?.items||[]){if(filter!=='all'&&item.rarity!==filter)continue;const range=ranges[item.rarity];if(!range)continue;field(root,'price',item.item_id,item.name,item.price,range[0],range[1],item.rarity+' · '+(item.approved?'판매 승인':'미판매')+' · '+range[0]+'~'+range[1]);}
 if(!root.childElementCount)root.append(node('p','해당 상품이 없어요.','small'));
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
function close(){generation++;busy=false;state=null;for(const k of ['rewards','tiers','prices','history'])at(k).replaceChildren();status('');if(dlg.open)dlg.close();}
function open(){if(!owner())return;generation++;busy=false;if(!dlg.open)dlg.showModal();load();}
at('close').onclick=close;at('reload').onclick=load;at('filter').onchange=prices;dlg.addEventListener('cancel',e=>{e.preventDefault();close();});
const b=node('button',undefined,'jj-owner-tool');b.type='button';b.dataset.jjPage='economy';b.dataset.ownerOnly='true';b.hidden=true;b.setAttribute('aria-label','씨앗 경제 관리');b.append(node('span','🌾 씨앗 경제 관리','jj-owner-full'),node('span','🌾 씨앗 경제','jj-owner-short'));b.onclick=open;jjNav.append(b);
new MutationObserver(()=>{if(!owner()&&dlg.open)close()}).observe($('dashboard'),{attributes:true,attributeFilter:['class']});jjUpdateNav();
})();