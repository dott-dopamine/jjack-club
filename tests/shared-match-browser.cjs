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
const sizes=[[320,568],[360,800],[375,667],[390,844],[412,915],[430,932],[667,375],[844,390],[768,1024],[1024,768],[1180,820],[1440,900]];
(async()=>{
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const url='http://127.0.0.1:'+server.address().port;
 const browser=await chromium.launch({headless:true});
 try{
  for(const [width,height] of sizes){
   const page=await browser.newPage({viewport:{width,height},hasTouch:width<1300,deviceScaleFactor:1});
   const errors=[],calls=[];
   page.on('pageerror',e=>errors.push(e.message));
   await page.route('**/*',route=>{
    if(route.request().url().startsWith(url+'/')||route.request().url().startsWith('data:'))return route.continue();
    calls.push(route.request().url());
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
   const onlineGeom=await geom();
   await checkResponseLayout(page,'online '+width+'x'+height);
   for(const id of ['engine-players','engine-status','engine-hand','engine-draw','engine-discard','engine-ron','engine-tsumo','jj-emoji-toggle']){
    assert.ok(Math.abs(practiceGeom[id][2]-onlineGeom[id][2])<=4,id+' width differs at '+width+'x'+height);
   }
   assert.deepEqual(errors,[],'page errors at '+width+'x'+height);
   console.log(width+'x'+height+' shared view and isolated commands OK',JSON.stringify({practice:practiceGeom,online:onlineGeom}));
   await page.close();
  }
 }finally{await browser.close();server.close();}
})().catch(e=>{console.error(e);server.close();process.exitCode=1;});
