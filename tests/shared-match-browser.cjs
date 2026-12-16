// Browser regression using real markup and CSS, synthetic member + server snapshots.
// No credentials, no production network access. Run: node tests/shared-match-browser.cjs
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const http=require('node:http');
const path=require('node:path');
const root=process.cwd();
const server=http.createServer((req,res)=>{
 const file=path.join(root,req.url.split('?')[0]==='/'?'index.html':req.url.split('?')[0]);
 if(!file.startsWith(root)||!fs.existsSync(file)){res.writeHead(404);return res.end();}
 res.setHeader('Content-Type',file.endsWith('.js')?'application/javascript; charset=utf-8':'text/html; charset=utf-8');
 fs.createReadStream(file).pipe(res);
});
// Exercise response transitions without touching real match state or sending RPCs.
async function checkResponseLayout(page,label){
 const measure=()=>page.evaluate(()=>{const e=id=>document.getElementById(id),rail=e('engine-draw').parentElement,area=rail.closest('.engine-area'),rect=x=>{const r=x.getBoundingClientRect();return [r.x,r.y,r.width,r.height].map(Math.round)};return {rail:rect(rail),hand:rect(e('engine-hand')),status:rect(e('engine-status')),area:rect(area),scroll:area.scrollHeight,card:rect(e('engine-players').querySelector('[data-position="self"]'))};});
 const before=await measure();
 await page.evaluate(()=>{const g=jjViewMatch(),next={...g,phase:'response',can_pass:true,controls:{...g.controls,can_ron:true,claims:[{kind:'chi',tiles:[4,8,12]},{kind:'chi',tiles:[8,12,16]},{kind:'chi',tiles:[12,16,20]},{kind:'pong',tiles:[12,13,14]}]}};if(jjPracticeState)jjPracticeState=next;else liveMatch=next;renderMatchView();});
 assert.equal(await page.locator('#engine-claims button').count(),4,label+' all claim options');
 assert.equal(await page.locator('#engine-claims').evaluate(e=>e.parentElement.classList.contains('jj-fixed-actions')),true,label+' shared rail');
 const after=await measure();
 for(const key of ['rail','hand','status','area','card'])for(let i=0;i<4;i++)assert.ok(Math.abs(before[key][i]-after[key][i])<=2,label+' '+key+' moved: '+JSON.stringify({before,after}));
 assert.ok(after.scroll<=before.scroll+2,label+' new vertical overflow');
 await page.evaluate(()=>{const g=jjViewMatch();jjEmojiLocal={match:g.id,reaction:{id:1,until:new Date(Date.now()+3000).toISOString()},deadline:performance.now()+3000};jjRenderEmoji();});
 assert.equal(await page.locator('#engine-players [data-position="self"] .jj-emoji-bubble').evaluate(e=>e.parentElement===e.closest('.engine-person').firstElementChild),true,label+' emoji portrait anchor');
 assert.equal(await page.locator('#jj-emoji-toggle').evaluate(e=>{const b=e.getBoundingClientRect(),c=e.parentElement.getBoundingClientRect();return Math.abs(c.top-b.top)<=6&&Math.abs(c.right-b.right)<=6}),true,label+' card corner control');
 await page.evaluate(()=>{jjEmojiLocal=null;const g=jjViewMatch(),next={...g,phase:'draw',can_pass:false,controls:{...g.controls,can_ron:false,claims:[]}};if(jjPracticeState)jjPracticeState=next;else liveMatch=next;renderMatchView();});
 const restored=await measure();
 assert.ok(Math.abs(restored.rail[1]-before.rail[1])<=2,label+' rail did not restore');
}
// Measure every seat, not just the self card, through draw/select/discard.
async function checkHandLayout(page,label){
 const measure=()=>page.evaluate(()=>{const rect=e=>{const r=e.getBoundingClientRect();return [r.x,r.y,r.width,r.height].map(n=>Math.round(n*10)/10)};const h=document.getElementById('engine-hand');return {hand:rect(h),table:rect(document.querySelector('.jj-match-table')),status:rect(document.getElementById('engine-status')),middle:rect(document.querySelector('.jj-match-center>.engine-middle')),last:rect(document.querySelector('#engine-last>span:last-child')),seats:[...document.querySelectorAll('#engine-players .engine-person')].map(rect),tiles:[...h.querySelectorAll('.engine-pick')].map(rect),scroll:h.scrollHeight,client:h.clientHeight,notice:document.getElementById('live-match-msg').textContent,gridRows:getComputedStyle(document.querySelector('.jj-match-table')).gridTemplateRows};});
 const fixed=(a,b,phase)=>{assert.equal(a.notice,'',label+' '+phase+' unexpected baseline notice');assert.equal(b.notice,'',label+' '+phase+' unexpected connection notice');for(const k of ['hand','table','status','middle','last'])for(let i=0;i<4;i++)assert.ok(Math.abs(a[k][i]-b[k][i])<=1,label+' '+phase+' '+k+' moved '+JSON.stringify({a,b}));for(let n=0;n<a.seats.length;n++)for(let i=0;i<4;i++)assert.ok(Math.abs(a.seats[n][i]-b.seats[n][i])<=1,label+' '+phase+' seat '+n+' moved '+JSON.stringify({a,b}));};
 const original=await page.evaluate(()=>structuredClone(jjViewMatch()));
 const drawId=await page.evaluate(()=>{const g=jjViewMatch();return Array.from({length:48},(_,i)=>i).find(i=>!g.hand.some(t=>t.id===i)&&i!==g.dora.id)});
 const set=async (phase,lastId=drawId)=>page.evaluate(({g,drawId,phase,lastId})=>{const next=structuredClone(g);if(phase==='discard'){next.phase='discard';next.drawn=drawId;next.hand.push({id:drawId});next.players.find(p=>p.seat===next.self).count++;next.wall_count--;}else if(phase==='after'){next.phase='response';next.can_pass=false;next.last={id:lastId,seat:next.self};next.players.find(p=>p.seat===next.self).discards.push({id:lastId});next.wall_count--;}if(jjPracticeState){jjPracticeState=next;jjPracticeSelected=null;}else{liveMatch=next;liveSelected=null;}renderMatchView();},{g:original,drawId,phase,lastId});
 await set('draw');const before=await measure();
 await set('discard');const drawn=await measure();fixed(before,drawn,'draw');
 const picks=page.locator('#engine-hand .engine-pick');
 for(const index of [0,drawn.tiles.length-1]){
  await picks.nth(index).click();const selected=await measure();fixed(drawn,selected,'select');
  const a=drawn.tiles[index],b=selected.tiles[index],h=selected.hand;
  assert.ok(Math.abs(a[2]-b[2])<=1&&Math.abs(a[3]-b[3])<=1,label+' selected tile resized');
  assert.ok(a[1]-b[1]>=3,label+' selected tile did not rise');
  assert.ok(b[1]>=h[1]&&b[1]+b[3]<=h[1]+h[3]+1,label+' selected tile clipped '+JSON.stringify({b,h}));
  assert.ok(selected.scroll<=selected.client+1,label+' vertical hand overflow');
  for(let j=0;j<drawn.tiles.length;j++)if(j!==index)for(let i=0;i<4;i++)assert.ok(Math.abs(drawn.tiles[j][i]-selected.tiles[j][i])<=1,label+' unselected tile moved');
  await set('discard');
 }
 for(const tile of new Set([drawId,4,44,47])){await set('after',tile);fixed(before,await measure(),'discard tile '+tile);}
 await set('draw');
}
const sizes=[[320,568],[360,800],[375,667],[390,844],[412,915],[430,932],[667,375],[844,390],[768,1024],[1024,768],[1180,820],[1440,900]];
(async()=>{
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const url='http://127.0.0.1:'+server.address().port;
 const browser=await chromium.launch({headless:true});
 try{
  for(const [width,height] of sizes){
   const page=await browser.newPage({viewport:{width,height},hasTouch:width<1300,deviceScaleFactor:1});
   const errors=[],calls=[],matchActions=[];
   let matchFixture=null,geometryPolls=0;
   page.on('pageerror',e=>errors.push(e.message));
   await page.route('**/*',route=>{
    if(route.request().url().startsWith(url+'/')||route.request().url().startsWith('data:'))return route.continue();
    calls.push(route.request().url());
    if(route.request().url().includes('jjack-match-portal')){
     const body=route.request().postDataJSON();
     if(matchFixture){
      matchActions.push(body.action);
      return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify({ok:true,match:matchFixture})});
     }
     // The geometry phase directly supplies controlled snapshots. A background
     // list poll must not inject a synthetic connection error or overwrite them.
     // The later five-seat recovery phase still returns real fixture snapshots.
     if(body.action==='list'){geometryPolls++;return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify({ok:true})});}
    }
    return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify({ok:false,code:'qa_blocked'})});
   });
   await page.goto(url);await page.waitForFunction(()=>typeof showPractice==='function'&&typeof jjViewMatch==='function');
   await page.evaluate(()=>{memberToken='qa-only';roomDemo=false;document.getElementById('member-home').classList.remove('hidden');showPractice({mode:'member',nickname:'QA 참새',look:{},art:{}});});
   const frame=page.frameLocator('#practice-frame-wrap iframe');
   await frame.getByRole('button',{name:'게임 시작하기 →'}).click();
   await page.waitForFunction(()=>jjPracticeState?.phase==='draw'&&document.getElementById('engine-dialog').open);
   assert.equal(await page.evaluate(()=>liveMatch),null);
   assert.equal(await page.locator('#engine-players .engine-person').count(),4);
   assert.equal(await page.locator('#engine-title').textContent(),'🪺 연습 둥지');
   const sample=await page.evaluate(()=>structuredClone(jjPracticeState));
   const geom=async()=>page.evaluate(()=>{const out={};for(const id of ['engine-players','engine-status','engine-hand','engine-draw','engine-discard','engine-ron','engine-tsumo','jj-emoji-toggle']){const el=document.getElementById(id),r=el.getBoundingClientRect();out[id]=[Math.round(r.x),Math.round(r.y),Math.round(r.width),Math.round(r.height)];}return out;});
   const practiceGeom=await geom();
   await checkResponseLayout(page,'practice '+width+'x'+height);
   await checkHandLayout(page,'practice '+width+'x'+height);
   assert.ok(practiceGeom['engine-hand'][2]>0);
   assert.equal(await page.locator('#engine-draw').isEnabled(),true);
   await page.locator('#engine-draw').click();
   await page.waitForFunction(()=>jjPracticeState?.phase==='discard');
   await page.locator('#engine-hand .engine-pick').first().click();
   assert.equal(await page.locator('#engine-discard').isEnabled(),true);
   await page.locator('#engine-discard').click();
   await page.waitForFunction(()=>jjPracticeState?.players[0].discards.length===1||jjPracticeState?.phase==='ended');
   const engine=page.frames().find(f=>f.parentFrame()===page.mainFrame());
   assert.ok(engine);
   await engine.evaluate(()=>{if(!game.ended)finish(-1,'무승부',null)});
   await page.waitForFunction(()=>jjPracticeState?.series?.intermission===true);
   assert.equal(await page.locator('#engine-pass').textContent(),'다시 한 판');
   await page.locator('#jj-round-details-button').click();assert.equal(await page.locator('#jj-round-details').evaluate(e=>e.open),true);
   await page.locator('#jj-round-details button').first().click();
   const old=await page.evaluate(()=>jjPracticeState.id);
   await page.locator('#engine-pass').click();
   await page.waitForFunction(id=>jjPracticeState?.id!==id&&jjPracticeState?.phase==='draw',old);
   assert.equal(calls.filter(x=>x.includes('jjack-match-portal')).length,0,'practice sent match RPC');
   await page.evaluate(g=>{closePractice(true);liveApply({...g,id:'00000000-0000-4000-8000-000000000001',server_time:new Date().toISOString(),series:{...g.series,hand_no:1,hand_total:16,rotations:4},players:g.players.map(p=>({...p,connection:'online',cpu:false}))});},sample);
   await page.waitForFunction(()=>liveMatch&&document.getElementById('engine-dialog').open);
   assert.equal(await page.evaluate(()=>jjPracticeState),null);
   assert.equal(await page.locator('#engine-players .engine-person').count(),4);
   await page.waitForFunction(()=>!liveBusy);
   await page.evaluate(()=>liveRequest('list'));
   assert.ok(geometryPolls>0,'geometry poll reached controlled snapshot fixture');
   assert.equal(await page.locator('#live-match-msg').textContent(),'','normal poll must not show a connection error');
   const onlineGeom=await geom();
   await checkResponseLayout(page,'online '+width+'x'+height);
   await checkHandLayout(page,'online '+width+'x'+height);
   for(const id of ['engine-players','engine-status','engine-hand','engine-draw','engine-discard','engine-ron','engine-tsumo','jj-emoji-toggle']){
    assert.ok(Math.abs(practiceGeom[id][2]-onlineGeom[id][2])<=4,id+' width differs at '+width+'x'+height);
   }
   // Five-seat mixed match: synthetic server snapshot only, never real accounts or rewards.
   const five=await page.evaluate(()=>{const g=structuredClone(liveMatch);const other=g.players.filter(p=>p.seat!==g.self);const seat=Math.max(...g.players.map(p=>p.seat))+1;
    g.players.push({...other[0],seat,nickname:'QA CPU 2',cpu:true,connection:'online',discards:[],open:[]});
    other[0].cpu=true;other[0].nickname='QA CPU 1';other[0].connection='online';
    g.mode='large';g.phase='draw';g.turn=g.self;g.series={...g.series,hand_total:20,rotations:4};g.revision+=10;g.server_time=new Date().toISOString();
    liveApply(g);return g;});
   matchFixture=five;
   const seats=page.locator('#engine-players .engine-person');
   assert.equal(await seats.count(),5,'five seats');
   assert.deepEqual((await seats.evaluateAll(es=>es.map(e=>e.dataset.position))).sort(),['left','right','self','top1','top2'],'five seat positions');
   assert.equal(await seats.locator('.jj-player-connection').filter({hasText:'CPU'}).count(),2,'mixed CPU labels');
   assert.equal(await page.locator('#engine-draw').isEnabled(),true,'human turn');
   // Offline must retain the match, disable controls, and not replay a mutation on recovery.
   await page.evaluate(()=>window.dispatchEvent(new Event('offline')));
   assert.equal(await page.locator('#engine-draw').isDisabled(),true,'offline draw blocked');
   await page.evaluate(()=>liveRequest('draw'));
   assert.equal(matchActions.filter(a=>a!=='list').length,0,'offline mutation blocked');
   const recovered=structuredClone(five);recovered.revision+=1;recovered.wall_count-=1;recovered.server_time=new Date().toISOString();
   matchFixture=recovered;
   await page.evaluate(()=>window.dispatchEvent(new Event('online')));
   await page.waitForFunction(revision=>liveMatch?.revision===revision&&!v15TransportLost&&!liveBusy,recovered.revision);
   assert.equal(await page.locator('#engine-draw').isEnabled(),true,'recovered controls');
   assert.equal(await seats.count(),5,'recovered seats');
   assert.equal(await page.evaluate(()=>liveMatch.wall_count),recovered.wall_count,'latest server state');
   await page.evaluate(old=>liveApply(old),five);
   assert.equal(await page.evaluate(()=>liveMatch.revision),recovered.revision,'stale snapshot ignored');
   assert.ok(matchActions.includes('list'),'reconnection queried server');
   assert.equal(matchActions.filter(a=>a!=='list').length,0,'no action replay or penalty on recovery');
   console.log(width+'x'+height+' five-seat CPU mixed and reconnect checks OK');
   assert.deepEqual(errors,[],'page errors at '+width+'x'+height);
   console.log(width+'x'+height+' shared view and isolated commands OK',JSON.stringify({practice:practiceGeom,online:onlineGeom}));
   await page.close();
  }
 }finally{await browser.close();server.close();}
})().catch(e=>{console.error(e);server.close();process.exitCode=1;});
