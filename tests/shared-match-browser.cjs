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
async function checkPrivateEstimate(page){
 const result=await page.evaluate(()=>{
  const g=jjViewMatch(),practice=!!jjPracticeState;
  const set=x=>{if(practice)jjPracticeState=x;else liveMatch=x;renderMatchView()};
  const test={...structuredClone(g),mode:'base',phase:'discard',turn:g.self,drawn:25,hand:[5,9,13,16,21,25].map(id=>({id})),dora:{id:10},last:null,controls:{},assist:false};
  const rect=e=>{const r=e.getBoundingClientRect();return [r.x,r.y,r.width,r.height].map(Math.round)};
  const geometry=()=>[...document.querySelectorAll('.jj-match-table,.engine-person,#engine-hand,#engine-draw,#engine-status')].map(rect);
  const text=()=>{
   const b=document.querySelector('#engine-hint .jj-estimate');
   if(b?.clientWidth&&b.scrollHeight>b.clientHeight+1)throw Error('score overflow '+innerWidth+' '+b.textContent+' '+b.clientHeight+'/'+b.scrollHeight);
   return b?.textContent.replace(/\s/g,'');
  };
  set(test);const off=text(),before=geometry();
  test.assist=true;renderMatchView();const initial=text();
  jjViewSelect(25);const selected=text(),after=geometry();
  document.querySelector('.jj-estimate').click();const detail=jjEstimateBody.textContent;
  jjEstimateToggle.click();const disabled=text();document.querySelector('.jj-estimate').click();
  const restored=text();
  test.controls={tsumo_score:{points:9,parts:[['몸통',2],['도라',7]]}};renderMatchView();const win=text();
  test.controls={win_locked:true};renderMatchView();const locked=text();
  if(practice)jjPracticeSelected=null;else liveSelected=null;
  set(g);return {off,before,initial,selected,after,detail,disabled,restored,win,locked};
 });
 assert.ok(!result.off&&!result.locked);
 assert.match(result.initial,/순쯔2점\+적패1점\+도라1점=4점미달/);
 assert.match(result.selected,/4점미달→버리면예상3점/);
 assert.deepEqual(await page.evaluate(()=>[
 jjEstimateHand({mode:'base',dora:{id:10}},[5,9,13,16,21],[]).formula,
 jjEstimateHand({mode:'large',dora:{id:25}},[5,13],[24,26,27]).formula
 ]),['순쯔 1점 + 적패 1점 + 도라 1점 = 3점','커쯔 2점 + 적패 1점 + 도라 3점 − 치·퐁 1점 = 5점']);
 assert.deepEqual(await page.evaluate(()=>{
  const score=(ids,mode='large',open=[])=>jjEstimateHand({mode,dora:{id:41}},ids,open).text;
  return [score([13,17,18,24,25]),score([13,17,18,24,25,14]),score([13,17,18,24,25,12]),score([5,6,7,9,13]),score([5,9],'large',[12,13,14]),score([5,6,9,17,25,33,41],'small')];
 }),['보너스 1점','5점','6점','커쯔 2점','예상 2점','예상 3점']);
 assert.match(result.detail,/선택한 패를 버리면 예상 3점.*적패 1점.*도라 1점/);
 assert.deepEqual(await page.evaluate(()=>{
  const g={mode:'large',dora:{id:25}};
  const score=(h,o=[])=>jjEstimateHand(g,h,o).text;
  const base=[5,13,21,33];
  return [score([...base,24]),score(base),score([...base,26]),score([5,13],[24,26,27]),score([...base,47]),score([...base,40])];
 }),['보너스 2점','완성된 족보 없음','보너스 1점','예상 5점','보너스 1점','완성된 족보 없음']);
 assert.match(result.disabled,/켜기/);
 assert.equal(result.restored,result.selected);
 assert.match(result.win,/쯔모·몸통2점\+도라7점=9점/);
 assert.deepEqual(result.before,result.after);
}
async function checkHandLayout(page,label){
 const measure=()=>page.evaluate(()=>{const rect=e=>{const r=e.getBoundingClientRect();return [r.x,r.y,r.width,r.height].map(n=>Math.round(n*10)/10)};const h=document.getElementById('engine-hand');return {hand:rect(h),table:rect(document.querySelector('.jj-match-table')),status:rect(document.getElementById('engine-status')),middle:rect(document.querySelector('.jj-match-center>.engine-middle')),last:rect(document.querySelector('#engine-last>span:last-child')),seats:[...document.querySelectorAll('#engine-players .engine-person')].map(rect),tiles:[...h.querySelectorAll('button.engine-pick')].map(rect),scroll:h.scrollHeight,client:h.clientHeight,notice:document.getElementById('live-match-msg').textContent,gridRows:getComputedStyle(document.querySelector('.jj-match-table')).gridTemplateRows};});
 const fixed=(a,b,phase)=>{assert.equal(a.notice,'',label+' '+phase+' unexpected baseline notice');assert.equal(b.notice,'',label+' '+phase+' unexpected connection notice');for(const k of ['hand','table','status','middle','last'])for(let i=0;i<4;i++)assert.ok(Math.abs(a[k][i]-b[k][i])<=1,label+' '+phase+' '+k+' moved '+JSON.stringify({a,b}));for(let n=0;n<a.seats.length;n++)for(let i=0;i<4;i++)assert.ok(Math.abs(a.seats[n][i]-b.seats[n][i])<=1,label+' '+phase+' seat '+n+' moved '+JSON.stringify({a,b}));};
 const original=await page.evaluate(()=>structuredClone(jjViewMatch()));
 const drawId=await page.evaluate(()=>{const g=jjViewMatch();return Array.from({length:48},(_,i)=>i).find(i=>!g.hand.some(t=>t.id===i)&&i!==g.dora.id)});
 const set=async (phase,lastId=drawId)=>page.evaluate(({g,drawId,phase,lastId})=>{const next=structuredClone(g);if(phase==='discard'){next.phase='discard';next.drawn=drawId;next.hand.push({id:drawId});next.players.find(p=>p.seat===next.self).count++;next.wall_count--;}else if(phase==='after'){next.phase='response';next.can_pass=false;next.last={id:lastId,seat:next.self};next.players.find(p=>p.seat===next.self).discards.push({id:lastId});next.wall_count--;}if(jjPracticeState){jjPracticeState=next;jjPracticeSelected=null;}else{liveMatch=next;liveSelected=null;}renderMatchView();},{g:original,drawId,phase,lastId});
 await set('draw');const before=await measure();
 await set('discard');const drawn=await measure();fixed(before,drawn,'draw');
 assert.equal(drawn.tiles.length,before.tiles.length+1);
 const samePositions=(a,b)=>a.tiles.forEach((r,j)=>r.forEach((v,i)=>assert.ok(Math.abs(v-b.tiles[j][i])<=1,label+' tile moved '+JSON.stringify({a:a.tiles,b:b.tiles}))));
 const desktop=await page.evaluate(()=>!!document.querySelector('.engine-area .jj-match-center>.jj-fixed-actions'));
 if(desktop){
  const offset=m=>((m.tiles[0][0]+m.tiles.at(-1)[0]+m.tiles.at(-1)[2])-2*m.hand[0]-m.hand[2])/2;
  assert.ok(Math.abs(offset(before))<=1&&Math.abs(offset(drawn))<=1,label+' visible hand off center '+JSON.stringify([offset(before),offset(drawn)]));
  assert.ok(drawn.tiles[0][0]<before.tiles[0][0]-1,label+' hand should shift left for the draw');
  assert.ok(await page.locator('#engine-hand button.engine-pick').last().evaluate(e=>e.classList.contains('drawn')),label+' draw on right');
 }else samePositions(before,drawn);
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
 for(const tile of new Set([drawId,4,44,47])){await set('after',tile);const after=await measure();fixed(before,after,'discard tile '+tile);samePositions(before,after);}
 await set('draw');
}
// Reproduce an unusual claim order and the reported short laptop board.
async function checkPublicMeldAndBoard(page,label){
 const before=await page.evaluate(()=>structuredClone(jjViewMatch()));
 const inspect=()=>page.evaluate(()=>{
  const dialog=document.getElementById('engine-dialog'),main=dialog.querySelector('.jj-online-main'),area=main.querySelector('.engine-area'),table=area.querySelector('.jj-match-table');
  const rect=e=>{const r=e.getBoundingClientRect();return {top:r.top,bottom:r.bottom,left:r.left,right:r.right,width:r.width,height:r.height}};
  const scroll=e=>({client:e.clientHeight,scroll:e.scrollHeight,top:e.scrollTop});
  const cards=[...table.querySelectorAll('.engine-person')];
  return {checkFit:innerWidth>=1181&&innerHeight>=601&&!!table.querySelector('.jj-match-center>.jj-fixed-actions'),viewH:innerHeight,main:scroll(main),area:scroll(area),table:scroll(table),mainRect:rect(main),tableRect:rect(table),cards:cards.map(e=>({position:e.dataset.position,box:rect(e),portrait:rect(e.querySelector('.jj-portrait-card')),discards:rect(e.querySelector('.jj-player-discard')),children:[...e.children].filter(c=>c.getBoundingClientRect().height>0).map(c=>({name:c.className,box:rect(c)}))})),hand:rect(document.getElementById('engine-hand')),button:rect(document.getElementById('engine-draw'))};
 });
 const verifyFit=(m,phase)=>{
  if(!m.checkFit)return;
  for(const k of ['main','area','table'])assert.ok(m[k].scroll<=m[k].client+2&&m[k].top<=1,label+' '+phase+' '+k+' vertical overflow '+JSON.stringify(m[k]));
  for(const card of m.cards){
   assert.ok(card.box.top>=m.tableRect.top-2&&card.box.bottom<=m.tableRect.bottom+2&&card.box.bottom<=m.viewH+1,label+' '+phase+' clipped card '+JSON.stringify({card,table:m.tableRect}));
   assert.ok(card.portrait.height>0&&card.portrait.bottom<=card.discards.top,label+' '+phase+' portrait overlaps discard strip '+JSON.stringify(card));
   for(const child of card.children)assert.ok(child.box.top>=card.box.top-2&&child.box.bottom<=card.box.bottom+2,label+' '+phase+' clipped card content '+JSON.stringify({card:card.box,child}));
  }
  for(const k of ['hand','button'])assert.ok(m[k].top>=m.mainRect.top-2&&m[k].bottom<=m.mainRect.bottom+2&&m[k].bottom<=m.viewH+1,label+' '+phase+' clipped '+k+' '+JSON.stringify(m[k]));
 };
 verifyFit(await inspect(),'initial');
 await page.evaluate(()=>{
  const g=structuredClone(jjViewMatch()),others=g.players.filter(p=>p.seat!==g.self);
  others[0].open=[{id:13},{id:20},{id:17}];others[0].count=2;
  others[0].discards=[{id:30},{id:9},{id:18}];
  if(others[1]){others[1].open=[{id:26},{id:24},{id:25}];others[1].count=2;}
  const own=g.players.find(p=>p.seat===g.self);own.open=[{id:33},{id:25},{id:29}];own.count=2;g.hand=g.hand.slice(0,2);
  if(jjPracticeState)jjPracticeState=g;else liveMatch=g;renderMatchView();
 });
 const actual=await page.evaluate(()=>{
  const g=jjViewMatch(),other=g.players.find(p=>p.seat!==g.self),second=g.players.filter(p=>p.seat!==g.self)[1],own=g.players.find(p=>p.seat===g.self);
  const meld=p=>[...document.querySelectorAll('.jj-name-melds[data-seat="'+p.seat+'"] .engine-tile')].map(e=>({v:e.textContent.trim(),red:e.classList.contains('red')}));
  const discard=[...document.querySelectorAll('.jj-player-discard[data-seat="'+other.seat+'"] .engine-tile')].map(e=>e.textContent.trim());
  const multiple=[{id:33},{id:25},{id:29},{id:13},{id:20},{id:17}];
  return {chi:meld(other),pon:meld(second),self:meld(own),input:other.open.map(t=>t.id),multiple:jjDisplayOpenTiles(multiple).map(t=>t.id),original:multiple.map(t=>t.id),discard};
 });
 assert.deepEqual(actual.chi,[{v:'3',red:false},{v:'4',red:false},{v:'5',red:true}],label+' chi sorted only in display');
 assert.deepEqual(actual.pon,[{v:'6',red:true},{v:'6',red:false},{v:'6',red:false}],label+' pon sorted, red retained');
 assert.deepEqual(actual.self.map(t=>t.v),['6','7','8'],label+' self chi sorted');
 assert.deepEqual(actual.input,[13,20,17],label+' server claim order unchanged');
 assert.deepEqual(actual.multiple,[25,29,33,13,17,20],label+' preserve meld group order');
 assert.deepEqual(actual.original,[33,25,29,13,20,17],label+' source array unchanged');
 assert.deepEqual(actual.discard,['7','2','4'],label+' discard chronology unchanged');
 verifyFit(await inspect(),'after meld');
 await page.evaluate(g=>{if(jjPracticeState)jjPracticeState=g;else liveMatch=g;renderMatchView();},before);
 verifyFit(await inspect(),'restored');
 console.log(label+' ordered melds & board fit OK');
}
const sizes=[[320,568],[360,800],[375,667],[390,844],[412,915],[430,932],[667,375],[844,390],[768,1024],[1024,768],[1180,820],[1280,720,false],[1366,650,false],[1536,800,false],[1440,900],[1920,1000,false]];
(async()=>{
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const url='http://127.0.0.1:'+server.address().port;
 const browser=await chromium.launch({headless:true});
 try{
  for(const [width,height,touch=width<1300] of sizes){
   const page=await browser.newPage({viewport:{width,height},hasTouch:touch,deviceScaleFactor:1});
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
   await checkPrivateEstimate(page);
   await checkHandLayout(page,'practice '+width+'x'+height);
   assert.ok(practiceGeom['engine-hand'][2]>0);
   assert.equal(await page.locator('#engine-draw').isEnabled(),true);
   await page.locator('#engine-draw').click();
   await page.waitForFunction(()=>jjPracticeState?.phase==='discard');
   await page.locator('#engine-hand .engine-pick').first().click();
   assert.equal(await page.locator('#engine-discard').isEnabled(),true);
   assert.equal(await page.evaluate(()=>jjPracticeState.players.some(p=>'final_hand' in p)),false);
   await page.locator('#engine-discard').click();
   await page.waitForFunction(()=>jjPracticeState?.players[0].discards.length===1||jjPracticeState?.phase==='ended');
   const engine=page.frames().find(f=>f.parentFrame()===page.mainFrame());
   assert.ok(engine);
   assert.equal(await page.evaluate(()=>jjPracticeState.players.every(p=>('final_hand' in p)===(jjPracticeState.phase==='ended'))),true);
   await engine.evaluate(()=>{if(!game.ended)finish(-1,'무승부',null)});
   await page.waitForFunction(()=>jjPracticeState?.series?.intermission===true);
   assert.equal(await page.locator('#engine-pass').textContent(),'다시 한 판');
   await page.locator('#jj-round-details-button').click();assert.equal(await page.locator('#jj-round-details').evaluate(e=>e.open),true);
   assert.equal(await page.locator('#jj-round-details .jj-final-seat').count(),await page.evaluate(()=>jjPracticeState.players.length));
   assert.ok(await page.locator('#jj-round-details .jj-final-tiles').first().isVisible());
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
   // A slow list poll must yield to the user's command, with no duplicate writes or error flash.
   const probe=await page.evaluate(async()=>{
    const original=window.fetch,base=structuredClone(liveMatch),sent=[];
    let cancelled=0;
    try {
     window.fetch=(url,options)=>{
      const body=JSON.parse(options.body);
      if(body.action==='list')return new Promise((resolve,reject)=>options.signal.addEventListener('abort',()=>{cancelled++;reject(new DOMException('cancel','AbortError'))}));
      sent.push([body.action,body.revision,body.tile]);
      return Promise.resolve({json:async()=>({ok:true,match:structuredClone(base)})});
     };
     for(const action of ['draw','discard']){
      const pending=liveRequest('list');
      const extra=action==='discard'?{tile:base.hand[0].id}:{};
      void liveRequest(action,extra);void liveRequest(action,extra);
      if(document.getElementById('live-match-msg').textContent)throw Error('queue added layout text');
      await pending;
     }
     return {sent,cancelled,rev:base.revision,tile:base.hand[0].id,lost:v15TransportLost,busy:liveBusy,waiting:jjMatchPollInterval({...base,phase:'draw',turn:-1})};
    }finally{window.fetch=original;}
   });
   assert.equal(probe.cancelled,2);assert.equal(probe.busy,false);assert.equal(probe.lost,false);
   assert.deepEqual(probe.sent,[['draw',probe.rev,undefined],['discard',probe.rev,probe.tile]]);
   assert.equal(probe.waiting,650);
   const onlineGeom=await geom();
   await page.locator('#jj-emoji-toggle').click();
   const picker=page.locator('#jj-emoji-picker');
   assert.equal(await picker.locator('button').count(),19);
   assert.ok(await picker.evaluate(el=>{const r=el.getBoundingClientRect();return r.left>=0&&r.top>=0&&r.bottom<=innerHeight+1&&r.right<=innerWidth+1&&el.scrollWidth<=el.clientWidth+1}));
   const reaction=await page.evaluate(async()=>{
    const original=window.fetch,g=liveMatch,other=g.players.find(p=>p.seat!==g.self);
    const hand=()=>document.getElementById('engine-hand').getBoundingClientRect().top;
    const before=hand();let sent;
    try{
     window.fetch=async(url,o)=>{sent=JSON.parse(o.body);return {json:async()=>({ok:true,reaction:{id:sent.emoji,until:new Date(Date.now()+4000).toISOString()},server_time:new Date().toISOString()})}};
     jjEmojiPicker.querySelectorAll('button')[14].click();await Promise.resolve();await Promise.resolve();
     const now=Date.now();v15Clock({server_time:new Date(now).toISOString()});
     other.reaction={id:10,until:new Date(now+4000).toISOString()};jjRenderEmoji();
     const labels=[...document.querySelectorAll('.jj-emoji-bubble.jj-phrase')].map(e=>e.textContent).sort();
     const after=hand();delete other.reaction;jjEmojiLocal=null;jjRenderEmoji();
     return {labels,action:sent?.action,id:sent?.emoji,before,after,expired:jjEmojiDuration({id:18,until:new Date(now-1).toISOString()},now),invalid:jjEmojiDuration({id:19,until:new Date(now+1000).toISOString()},now)};
    }finally{window.fetch=original}
   });
   assert.deepEqual(reaction.labels,['누구야?','빨리해'].sort());assert.equal(reaction.id,14);assert.equal(reaction.action,'react');
   assert.equal(reaction.before,reaction.after);assert.equal(reaction.expired+reaction.invalid,0);
   await checkResponseLayout(page,'online '+width+'x'+height);
   await checkPrivateEstimate(page);
   await checkHandLayout(page,'online '+width+'x'+height);
   await checkPublicMeldAndBoard(page,'online 4 seats '+width+'x'+height);
   for(const id of ['engine-players','engine-status','engine-hand','engine-draw','engine-discard','engine-ron','engine-tsumo','jj-emoji-toggle']){
    assert.ok(Math.abs(practiceGeom[id][2]-onlineGeom[id][2])<=4,id+' width differs at '+width+'x'+height);
   }
   // Five-seat mixed match: synthetic server snapshot only, never real accounts or rewards.
   const five=await page.evaluate(()=>{const g=structuredClone(liveMatch);const other=g.players.filter(p=>p.seat!==g.self);const seat=Math.max(...g.players.map(p=>p.seat))+1;
    g.players.push({...other[0],seat,nickname:'QA CPU 2',cpu:true,connection:'online',discards:[],open:[]});
    other[0].cpu=true;other[0].nickname='QA CPU 1';other[0].connection='online';
    g.mode='large';g.phase='draw';g.turn=g.self;g.series={...g.series,hand_total:20,rotations:4};g.revision+=10;g.server_time=new Date().toISOString();
    liveApply(g);return g;});
   await checkPublicMeldAndBoard(page,'online 5 seats '+width+'x'+height);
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
   await page.evaluate(async()=>{
    const old=window.fetch,auth=ensureOwnerToken;
    let data=[{id:10,text:'빨리해'}],seq=18;
    try{
     ensureOwnerToken=async()=>'mock';
     window.fetch=async(u,o)=>{
      if(!String(u).includes('jjack_phrase_'))return old(u,o);
      if(u.endsWith('save')){
       if(o.headers.Authorization!=='Bearer mock')throw Error();
       const {p_id,p_text}=JSON.parse(o.body);
       const entry={id:++seq,text:p_text};
       if(p_id===null)data.push(entry);else data=data.map(x=>x.id===p_id?entry:x);
      }
      return {ok:true,json:async()=>data};
     };
     jjAdminBox.open=true;await new Promise(resolve=>jjAdminBox.addEventListener('toggle',resolve,{once:true}));
     await new Promise(f=>setTimeout(f,10));
     for(const [i,t] of [[0,'짹짹!'],[1,'느긋하게']]){
      const form=jjRows.children[i];form.querySelector('input').value=t;form.querySelector('button').click();
      await new Promise(f=>setTimeout(f,10));
     }
     await jjRefreshPhrases();
     if([...jjPhraseGrid.children].map(b=>b.textContent).join('/')!=='느긋하게/짹짹!')throw Error('phrase save');
    }finally{window.fetch=old;ensureOwnerToken=auth}
   });
   await page.close();
  }
 }finally{await browser.close();server.close();}
})().catch(e=>{console.error(e);server.close();process.exitCode=1;});
