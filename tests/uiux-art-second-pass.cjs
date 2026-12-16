// UI/UX second pass. Exact checkout, isolated HTTP fixtures only; never forwards real requests.
const {chromium,firefox,webkit}=require('playwright');
const assert=require('node:assert/strict'),http=require('node:http'),fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto'),zlib=require('node:zlib');
const root=path.resolve(__dirname,'..'),engine=process.env.QA_BROWSER||'chromium',browserType={chromium,firefox,webkit}[engine];
const wait=ms=>new Promise(r=>setTimeout(r,ms));
const html=fs.readFileSync(path.join(root,'index.html')),js=fs.readFileSync(path.join(root,'economy-admin-pages.js'));
const server=http.createServer((req,res)=>{if(!['GET','HEAD'].includes(req.method)){res.writeHead(405);return res.end()}const p=new URL(req.url,'http://localhost').pathname;if(p==='/'){res.setHeader('content-type','text/html; charset=utf-8');return res.end(html)}if(p==='/economy-admin-pages.js'){res.setHeader('content-type','application/javascript; charset=utf-8');return res.end(js)}res.writeHead(404);res.end()});
function crc(b){let c=0xffffffff;for(const v of b){c^=v;for(let i=0;i<8;i++)c=(c>>>1)^((c&1)?0xedb88320:0)}return (c^0xffffffff)>>>0}
function chunk(name,b){const n=Buffer.alloc(4);n.writeUInt32BE(b.length);const data=Buffer.concat([Buffer.from(name),b]),c=Buffer.alloc(4);c.writeUInt32BE(crc(data));return Buffer.concat([n,data,c])}
function png(i){const w=32,h=32,head=Buffer.alloc(13);head.writeUInt32BE(w,0);head.writeUInt32BE(h,4);head[8]=8;head[9]=6;
 const pixels=Buffer.alloc(h*(1+w*4));for(let y=0;y<h;y++)for(let x=0;x<w;x++){const k=y*(1+w*4)+1+x*4;pixels[k]=(i*37+x*13+y*3)%256;pixels[k+1]=(i*73+x*7+y*19)%256;pixels[k+2]=(i*101+x*11+y*17)%256;pixels[k+3]=255}
 return 'data:image/png;base64,'+Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),chunk('IHDR',head),chunk('IDAT',zlib.deflateSync(pixels)),chunk('IEND',Buffer.alloc(0))]).toString('base64')}
const slots=['hat','acc','clothes','bg','eyes','color'];
const items=Array.from({length:43},(_,i)=>({id:'qa_art_'+i,name:'QA art '+String(i).padStart(2,'0'),slot:slots[i%6],cost:10,rarity:'일반',available:i<32,special:i>=32}));
const art=Object.fromEntries(items.map((item,i)=>[item.id,{front:{image:png(i),pos:item.slot==='bg'?[-5,-38,166,194]:[67,5,32,32],enabled:true},back:null}]));
const worn={hat:items[0].id,acc:items[1].id,bg:items[3].id},owned=[...Object.values(worn),items[6].id],normal=items.slice(0,32).map(i=>i.id),special=items.slice(32).map(i=>i.id),failId=items[32].id;
const codes={cold:'c',wear:'w'};
async function fixture(browser,viewport,delay){
 const ctx=await browser.newContext({viewport,hasTouch:viewport.width<1200,deviceScaleFactor:1,serviceWorkers:'block',locale:'ko-KR'}),page=await ctx.newPage();
 const events=[],errors=[],blocked=[];let loginCount=0,account='cold',token='',fail=false;
 const profile=()=>({ok:true,items,inventory:account==='wear'?owned:[],equipped:account==='wear'?worn:{},balance:123,nickname:'QA '+account,is_test:true});
 page.on('pageerror',e=>errors.push(e.message));page.on('dialog',d=>d.accept());const local='http://127.0.0.1:'+server.address().port;
 await ctx.route('**/*',async r=>{
  const req=r.request(),u=req.url(),method=req.method(),headers={'access-control-allow-origin':'*','access-control-allow-headers':'apikey,authorization,content-type','access-control-allow-methods':'POST,OPTIONS'};
  if(u.startsWith(local+'/')&&['GET','HEAD'].includes(method))return r.continue();
  if(u.startsWith('data:'))return r.continue();
  const send=(d,status=200)=>r.fulfill({status,contentType:'application/json',headers,body:JSON.stringify(d)});
  if(method==='OPTIONS')return r.fulfill({status:204,headers});
  if(method!=='POST'||!u.startsWith('https://rblwvzokyblnmmdscvsd.supabase.co/functions/v1/')){blocked.push(method+' '+new URL(u).pathname);return r.abort()}
  const endpoint=new URL(u).pathname.split('/').at(-1);let b={};try{b=req.postDataJSON()||{}}catch{}
  if(endpoint==='jjack-member-portal'){
   if(b.action==='status')return send({ok:true,open:true});
   if(b.action==='login'){account=b.name.endsWith('wear')?'wear':'cold';token=(codes[account]+String(++loginCount)).padEnd(64,'0');return send({...profile(),token})}
   if(b.action==='me')return send(profile());
   if(b.action==='logout'){events.push({type:'logout'});return send({ok:true})}
  }
  if(endpoint==='jjack-economy-portal'&&b.action==='catalog')return send(profile());
  if(endpoint==='jjack-drop-portal'&&(!b.action||['list','status'].includes(b.action)))return send({ok:true,drop:null,announcements:[]});
  if(endpoint==='jjack-rooms-portal'&&b.action==='list')return send({ok:true,rooms:[],room:null});
  if(endpoint==='jjack-records-portal'&&b.action==='list')return send({ok:true,records:[],missions:[],achievements:[]});
  if(endpoint==='jjack-art-member-batch'){
   const ids=b.items||[];const bad=fail&&ids.includes(failId);events.push({type:'batch',ids,bad,at:Date.now()});
   await wait(delay);return send({ok:true,art:Object.fromEntries(ids.filter(id=>!bad||id!==failId).map(id=>[id,art[id]??null]))});
  }
  if(endpoint==='jjack-art-portal'&&b.action==='member'){const bad=fail&&b.item===failId;events.push({type:'single',ids:[b.item],bad,at:Date.now()});await wait(delay);return bad?send({ok:false,code:'unavailable'},503):send({ok:true,art:art[b.item]??null})}
  if(['catalog','list','status','me','rankings','records'].includes(b.action))return send({ok:true});
  blocked.push(endpoint+' '+b.action);return send({ok:false,code:'qa_blocked'});
 });
 const login=async name=>{await page.locator('#m-name').waitFor({state:'visible'});await page.locator('#m-name').fill('QA '+name);await page.locator('#m-pass').fill('Q4TEST');await page.locator('#member-submit').click();await page.waitForFunction(n=>document.querySelector('#jj-greeting')?.textContent===n,'QA '+name);await page.waitForFunction(()=>economyItems.length===43&&!economyBusy)};
 const logout=async()=>{await page.locator('#jj-header-logout').click();await page.locator('#m-name').waitFor({state:'visible'});await page.waitForFunction(()=>!memberToken&&memberArtResolved.size===0&&economyOwned.length===0)};
 const go=async name=>{await page.locator('#jj-nav [data-jj-page="'+name+'"]').click();await page.waitForFunction(p=>jjPage===p,name)};
 const tab=async label=>page.locator('#jj-shop-tabs').getByRole('button',{name:label,exact:false}).click();
 const choose=async id=>page.locator('[data-jj-art-item="'+id+'"]').locator('..').locator('.jj-fitting-button').click();
 const artRequests=()=>events.filter(e=>e.type==='batch'||e.type==='single');
 const assertPortrait=async(selector,look)=>page.waitForFunction(({selector,look,art})=>{const el=document.querySelector(selector);if(!el?.querySelector('svg.bird use')||el.querySelector('[data-art-label]'))return false;const hrefs=[...el.querySelectorAll('svg image')].map(i=>i.getAttribute('href'));return Object.entries(look).every(([slot,id])=>slot==='bg'?el.querySelector('.jj-portrait-card')?.style.backgroundImage.includes(art[id].front.image):hrefs.includes(art[id].front.image))},{selector,look,art},{timeout:20000});
 const loaded=async(ids)=>page.waitForFunction(({ids,art,rows})=>ids.every(id=>{if(!memberArtResolved.has(id))return false;const el=document.querySelector('[data-jj-art-item="'+id+'"]');if(!el||el.querySelector('[data-art-label]')||!el.querySelector('svg.bird use'))return false;return rows[id]==='bg'?el.querySelector('.jj-portrait-card')?.style.backgroundImage.includes(art[id].front.image):[...el.querySelectorAll('svg image')].some(i=>i.getAttribute('href')===art[id].front.image)}),{ids,art,rows:Object.fromEntries(items.map(i=>[i.id,i.slot]))},{timeout:30000});
 const waitCatalog=()=>page.waitForFunction(()=>!economyBusy&&memberCatalogArtJob===null);
 async function framesStart(){await page.evaluate(art=>{
  window.qaFrames={n:0,missing:0,pending:0,examples:[],running:true};
  const step=()=>{const f=window.qaFrames;if(!f.running)return;
   if(memberToken&&['shop','closet','home','profile'].includes(jjPage)){
    const root=document.getElementById(jjPage==='home'?'jj-home-avatar':jjPage==='profile'?'account-avatar':'jj-shop-avatar');
    const look=['shop','closet'].includes(jjPage)?jjPreviewLook():economyEquipped;
    const card=root?.querySelector('.jj-portrait-card'),svg=card?.querySelector('svg.bird'),hrefs=[...(svg?.querySelectorAll('image')||[])].map(e=>e.getAttribute('href'));
    const missing=[];if(!svg?.querySelector('use'))missing.push('base');
    for(const [slot,id] of Object.entries(look)){if(!memberArtResolved.has(id)||!artOverrides.has(id)){f.pending++;continue}if(slot==='bg'?!card?.style.backgroundImage.includes(art[id].front.image):!hrefs.includes(art[id].front.image))missing.push(slot+':'+id)}
    f.n++;if(missing.length){f.missing++;if(f.examples.length<8)f.examples.push({page:jjPage,missing})}
   }requestAnimationFrame(step)
  };requestAnimationFrame(step)
 },art)}
 const framesEnd=()=>page.evaluate(()=>{window.qaFrames.running=false;return window.qaFrames});
 const checkOverflow=async()=>{const n=await page.evaluate(()=>document.getElementById('jj-shop').scrollWidth-document.getElementById('jj-shop').clientWidth);assert.ok(n<=2,'horizontal overflow '+n)};
 try{
  await page.goto(local+'/',{waitUntil:'domcontentloaded'});await login('cold');assert.equal(artRequests().length,0,'home eagerly loaded artwork');
  const scope=await page.evaluate(()=>memberArtScope());assert.ok(scope);assert.equal(await page.evaluate(()=>memberArtResolved.size),0);
  let t=Date.now();await go('shop');await page.waitForFunction(()=>document.querySelectorAll('#economy-items .economy-item').length===32);
  const loading=await page.evaluate(()=>({pending:document.querySelectorAll('#economy-items [data-art-label="이미지 확인 중"]').length,base:[...document.querySelectorAll('#economy-items [data-jj-art-item]')].every(e=>!!e.querySelector('svg.bird use'))}));
  assert.ok(loading.base);if(delay>1000)assert.ok(loading.pending>0,'slow loading placeholder missing');
  await loaded(normal);await waitCatalog();const coldMs=Date.now()-t;
  assert.equal(artRequests().filter(e=>e.type==='batch').length,4);assert.equal(artRequests().flatMap(e=>e.ids).length,32);await checkOverflow();
  // Independently verify synthetic source binary decoding (not just href strings).
  assert.equal(await page.evaluate(async a=>{const result=await Promise.all(Object.values(a).map(v=>new Promise(r=>{const i=new Image();i.onload=()=>r(i.naturalWidth===32);i.onerror=()=>r(false);i.src=v.front.image})));return result.every(Boolean)},art),true);
  const beforeWarm=artRequests().length;await go('home');t=Date.now();await go('shop');await loaded(normal);await waitCatalog();const warmMs=Date.now()-t;assert.equal(artRequests().length,beforeWarm);
  // Same-session reload: fresh JS state, existing IndexedDB scope only.
  t=Date.now();await page.reload({waitUntil:'domcontentloaded'});await page.waitForFunction(()=>jjPage==='shop'&&!!memberToken);await loaded(normal);await waitCatalog();const reloadMs=Date.now()-t;assert.equal(await page.evaluate(()=>memberArtScope()),scope);assert.equal(artRequests().length,beforeWarm);
  // Slow special item: partial success, fallback to individual endpoint fails, then automatic retry.
  fail=true;await tab('특별 아이템');await page.waitForFunction(()=>document.querySelectorAll('#economy-items .economy-item').length===11);
  await page.waitForFunction(id=>document.querySelector('[data-jj-art-item="'+id+'"] [data-art-label="이미지 재확인 필요"]'),failId,{timeout:20000});
  const failure=await page.evaluate(id=>{const e=document.querySelector('[data-jj-art-item="'+id+'"]');return {base:!!e?.querySelector('svg.bird use'),label:e?.querySelector('[data-art-label]')?.getAttribute('data-art-label')}},failId);
  assert.equal(failure.base,true);assert.equal(failure.label,'이미지 재확인 필요');await loaded(special.filter(id=>id!==failId));
  assert.ok(artRequests().some(e=>e.type==='single'&&e.bad&&e.ids.includes(failId)),'individual fallback not visited');
  t=Date.now();fail=false;await loaded(special);const recoveryMs=Date.now()-t;assert.ok(artRequests().some(e=>!e.bad&&e.ids.includes(failId)),'no recovered request');
  await checkOverflow();
  // New session, pre-existing inventory and outfit from fixture; no equip/buy writes.
  await logout();const marker=artRequests().length;await login('wear');assert.notEqual(await page.evaluate(()=>memberArtScope()),scope);
  await assertPortrait('#jj-home-avatar',worn);assert.deepEqual(await page.evaluate(()=>economyOwned),owned);assert.deepEqual(await page.evaluate(()=>economyEquipped),worn);
  await go('closet');await loaded(owned);await waitCatalog();await assertPortrait('#jj-shop-avatar',worn);
  assert.equal(await page.locator('#economy-items .economy-item button').filter({hasText:'착용 해제'}).count(),3);
  assert.ok(artRequests().slice(marker).flatMap(e=>e.ids).includes(worn.hat),'old account cache was reused');
  // Continuous requestAnimationFrame DOM-layer sampling, not a pixel-level flicker claim.
  await framesStart();await choose(items[6].id);await assertPortrait('#jj-shop-avatar',{...worn,hat:items[6].id});await wait(150);
  await page.getByText('원래대로!',{exact:true}).click();await assertPortrait('#jj-shop-avatar',worn);await wait(150);
  await go('home');await assertPortrait('#jj-home-avatar',worn);await wait(150);
  await go('profile');await assertPortrait('#account-avatar',worn);await wait(150);
  await go('closet');await loaded(owned);await assertPortrait('#jj-shop-avatar',worn);await wait(150);await checkOverflow();
  if(viewport.width===768){await page.setViewportSize({width:1024,height:768});await assertPortrait('#jj-shop-avatar',worn);await checkOverflow();await wait(200);await page.setViewportSize(viewport)}
  const frames=await framesEnd();assert.ok(frames.n>15,'insufficient frames');assert.equal(frames.missing,0,'resolved art disappeared: '+JSON.stringify(frames.examples));
  const oldScope=await page.evaluate(()=>memberArtScope());await logout();const beforeRelog=artRequests().length;await login('wear');assert.notEqual(await page.evaluate(()=>memberArtScope()),oldScope);await assertPortrait('#jj-home-avatar',worn);
  await go('closet');await loaded(owned);await assertPortrait('#jj-shop-avatar',worn);assert.deepEqual(await page.evaluate(()=>economyOwned),owned);assert.deepEqual(await page.evaluate(()=>economyEquipped),worn);assert.equal(await page.evaluate(()=>economyBalance),123);
  assert.ok(artRequests().slice(beforeRelog).flatMap(e=>e.ids).includes(worn.hat),'no fresh authorization after relogin');
  assert.deepEqual(blocked,[],'unexpected outbound or mutating action');assert.deepEqual(errors,[],'page errors');
  console.log('QA_RESULT '+JSON.stringify({engine,viewport:viewport.width+'x'+viewport.height,delay,coldMs,warmMs,reloadMs,initialPending:loading.pending,coldRequests:4,coldCards:32,specialCards:11,failedFallback:failure.label,recoveryMs,frameSamples:frames.n,missingResolvedFrames:frames.missing,reloginOwned:owned.length,reloginEquipped:Object.keys(worn).length,unexpectedApi:blocked.length,productionRequests:0}));
 }finally{await ctx.close()}
}
(async()=>{await new Promise(r=>server.listen(0,'127.0.0.1',r));const browser=await browserType.launch({headless:true});try{
 console.log('CHECKOUT_SHA256 '+crypto.createHash('sha256').update(html).digest('hex'));
 for(const [width,height,delay] of [[1440,900,100],[390,844,1800],[768,1024,1800]])await fixture(browser,{width,height},delay);
 }finally{await browser.close();server.close()}})().catch(e=>{console.error(e);server.close();process.exitCode=1});