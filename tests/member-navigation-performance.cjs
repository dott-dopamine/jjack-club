// Isolated: exact member-session cache binding, first-viewport priority, nonblocking catalog refresh.
const {chromium}=require('playwright'),assert=require('node:assert/strict'),fs=require('node:fs'),http=require('node:http'),path=require('node:path');
const html=fs.readFileSync(path.join(__dirname,'../index.html'));
const baseline=process.env.JJ_QA_BASELINE?fs.readFileSync(process.env.JJ_QA_BASELINE):null;
const server=http.createServer((req,res)=>{if(!['/','/baseline'].includes(req.url.split('?')[0])){res.writeHead(404);return res.end()}res.setHeader('Content-Type','text/html; charset=utf-8');res.end(req.url.startsWith('/baseline')&&baseline?baseline:html)});
const image='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=';
const items=Array.from({length:32},(_,i)=>({id:'qa_perf_'+i,name:'속도 검수 '+i,slot:'hat',available:true,rarity:'일반',cost:10}));
const catalog={ok:true,nickname:'속도 검수',items,inventory:['qa_perf_0'],equipped:{},balance:80};
const delay=ms=>new Promise(r=>setTimeout(r,ms));
(async()=>{await new Promise(r=>server.listen(0,'127.0.0.1',r));const origin='http://127.0.0.1:'+server.address().port;
 const browser=await chromium.launch({headless:true,...(process.env.JJ_QA_CHROMIUM_PATH?{executablePath:process.env.JJ_QA_CHROMIUM_PATH,args:['--no-sandbox']}: {})});
 try{
  async function fixture(url,withCacheTests){
   const ctx=await browser.newContext({viewport:{width:390,height:844}});const log=[],errors=[];let catalogReads=0,changed=false;
   await ctx.route('**/*',async route=>{
    const u=route.request().url();if(u.startsWith(origin)||u.startsWith('data:'))return route.continue();
    let b={};try{b=route.request().postDataJSON()||{}}catch{};let out={ok:false,code:'fixture_blocked'};
    if(u.includes('jjack-member-portal'))out=b.action==='me'?catalog:{ok:true,open:true};
    if(u.includes('jjack-economy-portal')&&b.action==='catalog'){catalogReads++;await delay(80);out=catalog}
    if(u.includes('jjack-drop-portal')&&b.action==='list')out={ok:true,drop:null,announcements:[]};
    if(u.includes('jjack-art-member-batch')){
     const art={},versions={},reuse={};for(const id of b.items||[]){const version=(changed&&id==='qa_perf_0'?'b':'a').repeat(64);versions[id]=version;if(b.known?.[id]===version)reuse[id]=version;else art[id]={front:{image,pos:[changed&&id==='qa_perf_0'?1:0,0,156,156]},back:null}}
     log.push({ids:b.items,known:Object.keys(b.known||{}).length,bytes:Object.keys(art).length,reused:Object.keys(reuse).length});
     await delay(b.items.includes('qa_perf_0')?250:1100);out={ok:true,art,versions,reuse}
    }
    return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify(out)});
   });
   const bind=async page=>{page.on('pageerror',e=>errors.push(e.message));await page.goto(url);await page.waitForFunction(()=>typeof jjGo==='function');await page.evaluate(async cat=>{
    if(!memberToken){memberToken='isolated-speed-fixture';memberEpoch++;rememberMemberSession(memberToken);await jjBindMemberCache(memberToken);jjSelectRole('member',true);profile(cat);}
   },catalog);await page.waitForFunction(()=>!!memberToken&&!document.getElementById('member-home').classList.contains('hidden'));};
   const page=await ctx.newPage();await bind(page);
   const started=Date.now();await page.evaluate(()=>jjGo('shop',true));await page.waitForFunction(()=>Array.from({length:8},(_,i)=>document.querySelector('[data-jj-art-item="qa_perf_'+i+'"] svg.bird')).every(Boolean));
   const firstMs=Date.now()-started,atFirst=log.length;await page.waitForFunction(()=>!memberCatalogArtJob&&memberArtResolved.size>=32);const completeMs=Date.now()-started;
   assert.equal(log.flatMap(x=>x.ids).length,32,'each image requested once');
   if(withCacheTests){
    const before=catalogReads;
    const same=await page.evaluate(async()=>{const svg=document.querySelector('[data-jj-art-item="qa_perf_0"] svg');await jjGo('closet',true);await jjGo('shop',true);return svg===document.querySelector('[data-jj-art-item="qa_perf_0"] svg')});
    assert.equal(same,true);assert.equal(catalogReads,before,'rapid view switching must not request catalog again');const reentryReads=catalogReads-before;
    const other=await ctx.newPage();await bind(other);const beforeWarm=log.length;await other.evaluate(()=>jjGo('shop',true));await other.waitForFunction(()=>!memberCatalogArtJob&&memberArtResolved.size>=32);assert.equal(log.length,beforeWarm,'same authenticated session new tab reuses disk art');
    // Expired local entries are only reused after exact server version confirmation.
    await other.evaluate(async()=>{const db=await memberArtDb(),scope=memberArtScope();await new Promise((resolve,reject)=>{const tx=db.transaction('art','readwrite'),req=tx.objectStore('art').openCursor();tx.oncomplete=resolve;tx.onerror=reject;req.onsuccess=()=>{const c=req.result;if(!c)return;if(c.value.scope===scope)c.update({...c.value,at:Date.now()-11*60*1000});c.continue()}})});
    changed=true;const third=await ctx.newPage();const beforeStale=log.length;await bind(third);await third.evaluate(()=>jjGo('shop',true));await third.waitForFunction(()=>!memberCatalogArtJob&&memberArtResolved.size>=32);
    const stale=log.slice(beforeStale);assert.equal(stale.reduce((n,x)=>n+x.known,0),32);assert.equal(stale.reduce((n,x)=>n+x.reused,0),31);assert.equal(stale.reduce((n,x)=>n+x.bytes,0),1);
    assert.equal(await third.evaluate(()=>artOverrides.get('qa_perf_0').front.pos[0]),1,'changed version replaces old bytes');
    const scope=await third.evaluate(()=>memberArtScope());await third.evaluate(()=>clearMember());assert.equal(await third.evaluate(()=>{const p=JSON.parse(localStorage.getItem(JJ_ART_SHARED_SCOPE)||'null');return !!p}),false,'logout clears shared scope');
    console.log(JSON.stringify({firstMs,completeMs,atFirst,catalogReentryRequests:reentryReads,firstTwoTabsExtraArtBatches:log.length-beforeWarm-stale.length,staleVersionReuse:31,changedVersionDownloaded:1,scopeCleared:!!scope}));
   }else console.log(JSON.stringify({baselineFirstMs:firstMs,baselineCompleteMs:completeMs,atFirst}));
   assert.deepEqual(errors,[]);await ctx.close();return firstMs;
  }
  const old=baseline?await fixture(origin+'/baseline',false):null;const fresh=await fixture(origin+'/',true);if(old!==null)console.log('simulated first image-group improvement '+old+'ms -> '+fresh+'ms');
 }finally{await browser.close();server.close()}
})().catch(e=>{console.error(e);server.close();process.exit(1)});
