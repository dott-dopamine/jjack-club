// Responsive layout-only QA of latest checkout. No production API calls or credentials.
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
const items=Array.from({length:42},(_,i)=>({id:'qa_art_'+i,name:'검수용 상품 '+String(i).padStart(2,'0'),slot:slots[i%6],cost:50+i,rarity:i%2?'희귀':'일반',available:i<32,special:i>=32}));
Object.assign(items[1],{id:'glasses',name:'안경',slot:'acc'});
Object.assign(items[32],{id:'newbie_sparrow_badge',name:'새내기 새싹 머리띠',slot:'hat',rarity:'특별',cost:0,available:false,special:true,target:5,progress:0,condition:'온라인 대전 5회 정상 완료'});
for(let i=33;i<items.length;i++)Object.assign(items[i],{rarity:'특별',target:30,progress:7,condition:'온라인 대전 30회 정상 완료'});
const art=Object.fromEntries(items.map((item,i)=>[item.id,{front:{image:png(i),pos:item.slot==='bg'?[-5,-38,166,194]:[67,5,32,32],enabled:true},back:null}]));
const worn={hat:items[0].id,acc:items[1].id,bg:items[3].id},owned=[...Object.values(worn),items[6].id];
const profile={ok:true,items,inventory:owned,equipped:worn,balance:123,nickname:'QA 반응형 검수',is_test:true};
const categories=Object.fromEntries(['overall','wins','score','play','missions','collection'].map(k=>[k,{top:[{rank:1,nickname:'검수용 참새친구',score:120,look:{}}]}]));
const missions=Array.from({length:8},(_,i)=>({id:'qa_mission_'+i,name:'친구들과 함께하는 도감 검수 '+(i+1),description:'정상 완료한 대전 횟수를 기준으로 보상을 받을 수 있어요.',category:['play','win','yaku','dress'][i%4],progress:i,target:10,reward:30,completed:false,claimed:false,secret:false}));
const records={...profile,stats:{practice:{games:5,wins:2,best:10},online:{games:10,wins:3,best:22,losses:5,draws:2,earned:150}},history:[{kind:'online',mode:'base',outcome:'win',score:10,win_type:'론',reward:20,finished_at:'2026-12-16T03:00:00Z'}],missions};
const viewports=[{width:320,height:568},{width:360,height:800},{width:375,height:667},{width:390,height:844},{width:412,height:915},{width:430,height:932},{width:844,height:390},{width:768,height:1024},{width:1024,height:768},{width:1440,height:900}];
const results=[];fs.mkdirSync(path.join(root,'qa-responsive-results'),{recursive:true});
async function testViewport(browser,v){
 const label=v.width+'x'+v.height, mobile=v.width<600||v.height<600, tablet=!mobile&&v.width<=1024;
 const ctx=await browser.newContext({viewport:v,hasTouch:mobile||tablet,isMobile:engine!=='firefox'&&(mobile||tablet),deviceScaleFactor:1,serviceWorkers:'block',locale:'ko-KR'});
 const page=await ctx.newPage();page.setDefaultTimeout(16000);
 const errors=[],blocked=[],report={engine,viewport:label,checks:[],errors,blocked};
 page.on('pageerror',e=>errors.push(e.message));page.on('dialog',d=>d.message().includes('로그아웃할까요?')?d.accept():d.dismiss());
 const local='http://127.0.0.1:'+server.address().port;
 await ctx.route('**/*',async r=>{
  const req=r.request(),u=req.url(),method=req.method(),headers={'access-control-allow-origin':'*','access-control-allow-headers':'apikey,authorization,content-type','access-control-allow-methods':'POST,OPTIONS'};
  if(u.startsWith(local+'/')&&['GET','HEAD'].includes(method))return r.continue();
  if(u.startsWith('data:'))return r.continue();
  const send=(d,status=200)=>r.fulfill({status,contentType:'application/json',headers,body:JSON.stringify(d)});
  if(method==='OPTIONS')return r.fulfill({status:204,headers});
  if(method!=='POST'||!u.startsWith('https://rblwvzokyblnmmdscvsd.supabase.co/functions/v1/'))return r.abort();
  const endpoint=new URL(u).pathname.split('/').at(-1);let b={};try{b=req.postDataJSON()||{}}catch{}
  if(endpoint==='jjack-member-portal'){
   if(b.action==='status')return send({open:true});
   if(b.action==='login')return send({...profile,token:'a'.repeat(64)});
   if(b.action==='me')return send(profile);
   if(b.action==='logout')return send({ok:true});
  }
  if(endpoint==='jjack-economy-portal'&&b.action==='catalog')return send(profile);
  if(endpoint==='jjack-drop-portal'&&b.action==='list')return send({...profile,drop:null,announcements:[]});
  if(endpoint==='jjack-rooms-portal'&&b.action==='list')return send({ok:true,rooms:[],room:null});
  if(endpoint==='jjack-records-portal'&&b.action==='list')return send(records);
  if(endpoint==='jjack-honor-portal')return send(b.period==='history'?{ok:true,period:'history',months:[]}:{ok:true,period:b.period||'monthly',month:'2026-12',categories,art:{},test:true});
  if(endpoint==='jjack-art-member-batch')return send({ok:true,art:Object.fromEntries((b.items||[]).map(id=>[id,art[id]??null])),failed:[]});
  if(endpoint==='jjack-art-portal'&&b.action==='member')return send({ok:true,art:art[b.item]??null});
  blocked.push(endpoint+' '+String(b.action||b.period||''));return send({ok:false,code:'qa_blocked'},403);
 });
 const measure=async(name,selector)=>{
  await page.locator(selector).waitFor({state:'visible'});await page.evaluate(()=>window.scrollTo(0,0));
  // Wait for two paint frames so reflow after page navigation is included.
  await page.evaluate(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r))));
  const m=await page.evaluate(sel=>{
   const root=document.querySelector(sel),limit=document.documentElement.clientWidth,r=root.getBoundingClientRect();
   const visible=e=>{const k=e.getBoundingClientRect(),s=getComputedStyle(e);return k.width>0&&k.height>0&&s.visibility!=='hidden'&&s.display!=='none'};
   const scrollable=e=>{for(let p=e.parentElement;p&&p!==root;p=p.parentElement){const s=getComputedStyle(p);if(/auto|scroll/.test(s.overflowX)&&p.scrollWidth>p.clientWidth+2)return true}return false};
   const outside=[...root.querySelectorAll('button:not([hidden]),input:not([type=hidden]),select,a[href]')].filter(e=>visible(e)&&!scrollable(e)).filter(e=>{const p=e.getBoundingClientRect();return p.left< -3||p.right>limit+3}).slice(0,8).map(e=>({id:e.id||'',label:(e.innerText||e.getAttribute('aria-label')||e.getAttribute('placeholder')||'').trim().slice(0,45),left:Math.round(e.getBoundingClientRect().left),right:Math.round(e.getBoundingClientRect().right)}));
   return {layoutWidth:limit,viewportWidth:innerWidth,documentOverflow:Math.max(0,document.documentElement.scrollWidth-limit),sectionOverflow:Math.max(0,root.scrollWidth-root.clientWidth),left:Math.round(r.left),right:Math.round(r.right),outside};
  },selector);
  const pass=m.documentOverflow<=3&&m.sectionOverflow<=3&&m.left>=-3&&m.right<=m.layoutWidth+3&&m.outside.length===0;
  report.checks.push({name,pass,...m});
  if(!pass)await page.screenshot({path:path.join(root,'qa-responsive-results',engine+'-'+label+'-'+name+'.png'),fullPage:false}).catch(()=>{});
 };
 const go=async name=>{await page.locator('#jj-nav [data-jj-page="'+name+'"]').click();await page.waitForFunction(p=>jjPage===p,name)};
 const tab=async label=>page.locator('#jj-shop-tabs').getByRole('button',{name:label,exact:false}).click();
 const choose=async id=>page.locator('[data-jj-art-item="'+id+'"]').locator('..').locator('.jj-fitting-button').click();
 const ready=()=>page.waitForFunction(()=>economyItems.length===42&&!economyBusy);
 try{
  await page.goto(local+'/',{waitUntil:'domcontentloaded'});
  await page.locator('#m-name').waitFor({state:'visible'});
  await page.waitForFunction(()=>!document.getElementById('m-name').disabled);
  await measure('member_login','#entry');
  await page.locator('#signup-tab').click();await page.locator('#m-nick').waitFor({state:'visible'});await measure('member_signup','#entry');
  await page.locator('#login-tab').click();await page.locator('#owner-tab').click();await page.locator('#owner-panel').waitFor({state:'visible'});await measure('management_login','#entry');
  await page.locator('#member-tab').click();await page.locator('#m-name').fill('QA 반응형 검수');await page.locator('#m-pass').fill('Q4TEST');await page.locator('#member-submit').click();
  await page.waitForFunction(()=>document.querySelector('#jj-greeting')?.textContent==='QA 반응형 검수');await ready();
  await measure('plaza','#jj-home');
  await go('profile');await page.waitForFunction(()=>!!recordsData&&!recordsBusy);await measure('profile','#jj-profile');
  await go('shop');await ready();await page.waitForFunction(()=>document.querySelectorAll('#economy-items .economy-item').length===32);
  await measure('normal_shop','#jj-shop');
  await tab('특별 아이템');await page.waitForFunction(()=>document.querySelectorAll('#economy-items .economy-item').length===10);
  const head=page.locator('[data-jj-art-item="newbie_sparrow_badge"]').locator('..');
  assert.ok((await head.innerText()).includes('새내기 새싹 머리띠'));assert.ok((await head.innerText()).includes('0/5'));
  await measure('special_shop','#jj-shop');
  await choose('newbie_sparrow_badge');await page.waitForFunction(()=>jjPreviewLook().hat==='newbie_sparrow_badge'&&jjPreviewLook().acc==='glasses');await measure('combined_preview','#jj-shop');
  await page.getByText('원래대로!',{exact:true}).click();assert.deepEqual(await page.evaluate(()=>economyEquipped),worn);
  await go('closet');await page.waitForFunction(()=>document.querySelectorAll('#economy-items .economy-item').length===4);await measure('closet','#jj-shop');
  await go('rank');await page.waitForFunction(()=>!!jjHonorData&&!jjHonorBusy);await measure('honor','#jj-rank');
  await go('achieve');await page.waitForFunction(()=>!recordsBusy&&document.querySelectorAll('#record-missions article').length>0);await measure('missions','#jj-achieve');
  await go('rules');await measure('rules','#jj-rules');
  await go('home');await page.locator('#jj-header-logout').click();await page.locator('#m-name').waitFor({state:'visible'});await measure('logged_out','#entry');
  assert.equal(blocked.length,0,'Unexpected post requests '+blocked.join(','));
 } catch(e){report.exception=String(e.message).slice(0,500);await page.screenshot({path:path.join(root,'qa-responsive-results',engine+'-'+label+'-exception.png'),fullPage:false}).catch(()=>{});}
 finally {report.pass=!report.exception&&!errors.length&&!blocked.length&&report.checks.length===13&&report.checks.every(x=>x.pass);results.push(report);console.log('QA_RESPONSIVE '+JSON.stringify(report));await ctx.close();}
}
(async()=>{await new Promise(r=>server.listen(0,'127.0.0.1',r));const browser=await browserType.launch({headless:true});try{for(const v of viewports)await testViewport(browser,v)}finally{await browser.close();server.close();fs.writeFileSync(path.join(root,'qa-responsive-results',engine+'.json'),JSON.stringify(results,null,2));} const pass=results.filter(x=>x.pass).length;console.log('QA_MATRIX '+JSON.stringify({engine,pass,total:results.length,checks:results.reduce((n,r)=>n+r.checks.length,0),failed:results.filter(r=>!r.pass).map(r=>({viewport:r.viewport,exception:r.exception,errors:r.errors,blocked:r.blocked,layout:r.checks.filter(c=>!c.pass)}))}));if(pass!==viewports.length)process.exitCode=1;})().catch(e=>{console.error(e);server.close();process.exitCode=1});
