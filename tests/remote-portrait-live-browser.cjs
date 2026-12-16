// Live deployed frontend + isolated API fixtures. No real login, account, game, or write request.
const assert=require('node:assert/strict'), fs=require('node:fs'), path=require('node:path'), crypto=require('node:crypto');
const pw=require('playwright'),engine=process.env.QA_BROWSER||'chromium';
assert.ok(['chromium','firefox','webkit'].includes(engine));
const root=path.resolve(__dirname,'..'),url='https://dott-dopamine.github.io/jjack-club';
const read=n=>JSON.parse(fs.readFileSync(path.join(root,'docs/honor-art',n),'utf8'));
const final=read('2026-12-15-final-set-drafts.json'),cross=read('2026-12-15-crossbag-draft.json');
const archives=new Map([...['2026-12-15-batch-1.json','2026-12-15-batch-2.json','2026-12-15-batch-3.json','2026-12-15-revision-2.json'].flatMap(read),...final.items.map(i=>({id:i.item_id,art:i.draft})),{id:cross.item_id,art:cross.draft}].map(x=>[x.id,x.art]));
const ids={hat:'honor_overall_crown',acc:'honor_missions_pin',bg:'honor_play_grove',clothes:'honor_wins_mantle',color:'honor_collection_feather',eyes:'honor_score_eyes'};
const art=Object.fromEntries(Object.values(ids).map(id=>[id,archives.get(id)]));for(const id of Object.values(ids))assert.ok(art[id]?.front,id);
const items=[...Object.entries(ids).map(([slot,id])=>({id,name:id,slot,cost:0,rarity:'특별',available:false,special:true,honor:true})),{id:'qa_hidden_art',name:'숨은 상품',slot:'hat',cost:10,rarity:'일반',available:true,special:false},{id:'overalls',name:'멜빵',slot:'clothes',rarity:'일반',cost:10,available:true,special:false}];
const tokenA='a'.repeat(64), tokenB='b'.repeat(64),pause=ms=>new Promise(r=>setTimeout(r,ms));
const sha=b=>crypto.createHash('sha256').update(b).digest('hex');
const looks=[{}, {hat:ids.hat,acc:ids.acc,bg:ids.bg}, {hat:ids.hat,clothes:ids.clothes}, {color:ids.color,clothes:'overalls'},{}];
const players=looks.map((look,i)=>({seat:i+1,nickname:'QA '+(i+1),look,points:40,count:5,open:[],discards:[],cpu:i===4,connection:i===4?'cpu':'online'}));
const room={id:'00000000-0000-4000-8000-000000000123',title:'격리 검수 둥지',mode:'large',rotations:1,capacity:5,assist:true,can_start:false,seats:players.map((p,i)=>({...p,self:i===0,host:i===0,ready:true}))};
const makeMatch=()=>({id:'00000000-0000-4000-8000-000000000456',mode:'large',capacity:5,assist:true,revision:10,self:1,turn:1,phase:'draw',wall_count:18,dora:{id:47},hand:[4,8,12,16,20].map(id=>({id})),drawn:null,last:null,can_pass:false,players:players.map((p,i)=>({...p,look:i===4?{eyes:ids.eyes}:p.look})),controls:{can_ron:false,can_tsumo:false,claims:[]},events:[],result:null,server_time:new Date().toISOString(),series:{cpu_mixed:true,cpu_reward_percent:50,hand_no:1,hand_total:5,round:1,rotations:1,dealer:1,intermission:false,ready:0,self_ready:false,finished:false,standings:players.map(p=>({seat:p.seat,points:40,rank:1}))}});
const expectedRoom=[ids.hat,ids.acc,ids.bg,ids.clothes,ids.color,'overalls'];
async function checkLayers(page,selector,look,mask=false){
 const ok=await page.locator(selector).evaluate((node,{look,art,mask})=>{
  const svg=node.querySelector('svg.bird');if(!svg)return false;
  const images=[...svg.querySelectorAll('image')].map(x=>x.getAttribute('href'));
  for(const [slot,id] of Object.entries(look)){
   if(!art[id])continue;
   if(slot==='bg'){if(!node.querySelector('.jj-portrait-card')?.style.backgroundImage.includes(art[id].front.image))return false;}
   else for(const layer of [art[id].front,art[id].back].filter(l=>l&&l.enabled!==false))if(!images.includes(layer.image))return false;
  }
  return !mask||!!svg.querySelector('image[data-color-mask="overalls"]');
 },{look,art,mask});assert.ok(ok,selector+' artwork or color mask missing');
}
async function run(browser,width,height){
 const ctx=await browser.newContext({viewport:{width,height},deviceScaleFactor:1,hasTouch:width<1000,serviceWorkers:'block',locale:'ko-KR'}),page=await ctx.newPage();
 const errors=[],batches=[],single=[],blocked=[],actions=[],logs=[];let stage='home',account='A',match=makeMatch(),loginCount=0;
 const catalog=()=>({ok:true,items,inventory:[],equipped:{},balance:300,nickname:'QA 가상 회원 '+account,is_test:true});
 page.on('pageerror',e=>errors.push(e.message));page.on('dialog',d=>d.accept());
 await ctx.route('**/*',async r=>{
  const req=r.request(),u=req.url(),method=req.method();
  if((u.startsWith(url+'/')||u.startsWith('data:'))&&['GET','HEAD'].includes(method))return r.continue();
  const send=(body,status=200)=>r.fulfill({status,contentType:'application/json',headers:{'access-control-allow-origin':'*','access-control-allow-headers':'apikey,authorization,content-type','access-control-allow-methods':'POST,OPTIONS'},body:JSON.stringify(body)});
  if(method==='OPTIONS')return r.fulfill({status:204,headers:{'access-control-allow-origin':'*','access-control-allow-headers':'apikey,authorization,content-type','access-control-allow-methods':'POST,OPTIONS'}});
  if(method!=='POST'||!u.startsWith('https://rblwvzokyblnmmdscvsd.supabase.co/functions/v1/')){blocked.push(method+' '+new URL(u).pathname);return r.abort();}
  let b={};try{b=req.postDataJSON()||{}}catch{}
  if(u.endsWith('jjack-member-portal')){
   if(b.action==='status')return send({ok:true,open:true});
   if(b.action==='login'){loginCount++;account=b.name.endsWith('B')?'B':'A';return send({...catalog(),token:account==='A'?tokenA:tokenB});}
   if(b.action==='me')return send(catalog());
   if(b.action==='logout'){logs.push('logout');return send({ok:true});}
  }
  if(u.endsWith('jjack-economy-portal')&&b.action==='catalog')return send(catalog());
  if(u.endsWith('jjack-drop-portal')&&(!b.action||b.action==='list'||b.action==='status'))return send({ok:true,drop:null,announcements:[]});
  if(u.endsWith('jjack-rooms-portal')&&b.action==='list')return send(stage==='match'?{ok:true,match}:stage==='room'?{ok:true,rooms:[],room}:{ok:true,rooms:[],room:null});
  if(u.endsWith('jjack-match-portal')&&b.action==='list'){actions.push(b.action);return send({ok:true,match});}
  if(u.endsWith('jjack-art-member-batch')){
   const idList=b.items||[];batches.push({account,items:idList});const who=b.token===tokenA?'A':'B';await pause(250);
   return send({ok:true,art:Object.fromEntries(idList.map(id=>[id,who==='B'?null:art[id]??null]))});
  }
  if(u.endsWith('jjack-art-portal')&&b.action==='member'){single.push(b.item);return send({ok:true,art:b.token===tokenA?art[b.item]??null:null});}
  // Never forward unknown actions to production. Record unexpected mutating calls.
  if(['catalog','list','status','me','rankings','records'].includes(b.action))return send({ok:true});
  blocked.push(new URL(u).pathname+' '+b.action);return send({ok:false,code:'qa_blocked'});
 });
 const login=async name=>{await page.locator('#m-name').waitFor({state:'visible'});await page.locator('#m-name').fill(name);await page.locator('#m-pass').fill('Q4TEST');await page.locator('#member-submit').click();await page.waitForFunction(n=>document.querySelector('#jj-greeting')?.textContent===n,'QA 가상 회원 '+account,{timeout:20000});};
 const allRequested=who=>batches.filter(x=>x.account===who).flatMap(x=>x.items);
 const waitResolved=async arr=>page.waitForFunction(a=>a.every(x=>memberArtResolved.has(x)),arr,{timeout:20000});
 try{
  const res=await page.goto(url+'/',{waitUntil:'domcontentloaded'});assert.ok(res?.ok());const deployed=sha(await res.body());console.log('deployed='+deployed+' checkout_match='+String(deployed===sha(fs.readFileSync(path.join(root,'index.html')))));
  await login('QA 가상 회원 A');await page.waitForFunction(()=>economyItems.length>0);await pause(800);assert.deepEqual(allRequested('A'),[],'hidden home catalog');
  stage='room';await page.locator('#jj-room-list-open').click();await page.waitForFunction(()=>document.querySelectorAll('#room-seats .room-seat:not(.empty)').length===5);
  await waitResolved(expectedRoom);
  const seat2='#room-seats .room-seat:nth-child(2)',seat3='#room-seats .room-seat:nth-child(3)',seat4='#room-seats .room-seat:nth-child(4)';
  await page.waitForFunction(({sel,source})=>document.querySelector(sel)?.querySelector('svg image[data-color-mask="overalls"]')?.getAttribute('href')===source,{sel:seat4,source:art[ids.color].front.image},{timeout:20000});
  await checkLayers(page,seat2,looks[1]);await checkLayers(page,seat3,looks[2]);await checkLayers(page,seat4,looks[3],true);
  assert.deepEqual([...allRequested('A')].sort(),[...expectedRoom].sort(),'room should fetch each distinct worn ID once');
  assert.deepEqual(single,[],'no unexpected compatibility fallback');
  // The same room is polled again: new avatar DOM, same artwork, no new request.
  await page.evaluate(()=>roomRequest('list'));await checkLayers(page,seat2,looks[1]);assert.equal(allRequested('A').length,expectedRoom.length);
  stage='match';await page.evaluate(()=>roomRequest('list'));await page.waitForFunction(()=>document.getElementById('engine-dialog').open&&liveMatch?.revision===10);
  await waitResolved([ids.eyes]);await page.waitForFunction(src=>[...document.querySelectorAll('#engine-players svg image')].some(e=>e.getAttribute('href')===src),art[ids.eyes].front.image);
  const cards=page.locator('#engine-players .engine-person');assert.equal(await cards.count(),5);assert.equal(await cards.locator('.jj-player-connection').filter({hasText:'CPU'}).count(),1);
  for(const [n,l] of [[2,looks[1]],[3,looks[2]],[4,looks[3]],[5,{eyes:ids.eyes}]]){
   const position=await cards.filter({hasText:'QA '+n}).getAttribute('data-position');assert.ok(position);
   await checkLayers(page,'#engine-players [data-position="'+position+'"]',l,n===4);
  }
  assert.deepEqual([...allRequested('A')].sort(),[...expectedRoom,ids.eyes].sort(),'match only missing artwork');
  assert.ok(await page.locator('#engine-draw').isEnabled(),'portrait loading must not block draw');
  await page.evaluate(()=>liveRequest('list'));assert.ok(actions.includes('list'));assert.equal(allRequested('A').length,expectedRoom.length+1);
  // Browser context network-offline mode, then resume the exact match fixture.
  await ctx.setOffline(true);await page.waitForFunction(()=>navigator.onLine===false&&document.getElementById('engine-draw').disabled);
  await page.evaluate(()=>liveRequest('draw'));
  match={...match,revision:11,server_time:new Date().toISOString()};await ctx.setOffline(false);
  await page.waitForFunction(()=>navigator.onLine===true&&liveMatch?.revision===11&&!v15TransportLost&&!liveBusy,{},{timeout:20000});
  assert.ok(await page.locator('#engine-draw').isEnabled());assert.equal(allRequested('A').length,expectedRoom.length+1);assert.deepEqual([...new Set(actions)],['list']);
  // Explicitly discard the synthetic game in memory; no leave/ack RPC.
  stage='home';await page.evaluate(()=>{liveMatch=null;liveGen++;engineDialog.close();resetRoomLobby();});
  await page.locator('#jj-header-logout').click();await page.locator('#m-name').waitFor({state:'visible'});
  account='B';await login('QA 가상 회원 B');await page.waitForFunction(()=>economyItems.length>0);stage='room';await page.locator('#jj-room-list-open').click();await waitResolved(expectedRoom);
  assert.deepEqual([...allRequested('B')].sort(),[...expectedRoom].sort(),'new session cannot use old authorized art cache');
  assert.equal(await page.locator(seat2).evaluate((node,src)=>[...node.querySelectorAll('svg image')].some(e=>e.getAttribute('href')===src),art[ids.hat].front.image),false,'mock-denied artwork leaked from prior session');
  assert.deepEqual(errors,[],'page errors');assert.deepEqual(blocked,[],'unexpected API calls');assert.deepEqual(single,[]);assert.equal(loginCount,2);
  console.log(JSON.stringify({engine,viewport:width+'x'+height,homeRequests:0,roomUnique:expectedRoom.length,gameAdditional:1,remoteLayerCheck:true,customClothingMask:true,roomPollNoDuplicate:true,networkResume:true,sessionIsolation:true,unexpectedApi:blocked.length,mutatingProductionRequests:0}));
 }finally{await ctx.close()}
}
(async()=>{const browser=await pw[engine].launch({headless:true});try{for(const [w,h] of [[390,844],[1440,900]])await run(browser,w,h)}finally{await browser.close()}})().catch(e=>{console.error(e);process.exitCode=1});
