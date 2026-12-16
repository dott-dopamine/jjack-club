// Isolated fitting-room regression: no production traffic or actual purchases.
const {chromium}=require('playwright');
const assert=require('node:assert/strict'),fs=require('node:fs'),http=require('node:http'),path=require('node:path');
const root=process.cwd(),server=http.createServer((req,res)=>{const f=path.resolve(root,'.'+(req.url.split('?')[0]==='/'?'/index.html':req.url.split('?')[0]));if(!f.startsWith(root+path.sep)||!fs.existsSync(f)||!fs.statSync(f).isFile()){res.writeHead(404);return res.end()}res.setHeader('Content-Type',f.endsWith('.js')?'application/javascript; charset=utf-8':'text/html; charset=utf-8');fs.createReadStream(f).pipe(res)});
const image='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=';
const item=(id,name,slot,extra={})=>({id,name,slot,rarity:'일반',cost:20,available:true,special:false,...extra});
const items=[item('qa_hat','테스트 모자','hat'),item('qa_hat2','다른 모자','hat'),item('qa_coat','테스트 의상','clothes'),item('qa_special','테스트 특별 장식','acc',{special:true,available:false,rarity:'특별',honor:true}),item('qa_base','기존 모자','hat')];

const staffFixture=JSON.parse(fs.readFileSync(path.join(root,'docs/special-items/elder-sparrow-staff-violet-held-v3.json'),'utf8')).draft;
async function verifyStaffGrip(page){
 const result=await page.evaluate(async staff=>{
  const assert=(ok,msg)=>{if(!ok)throw Error(msg);};
  const source=staff.front.image;assert(staffGripMatches(source),'approved staff mask mismatch');
  const pixels=async uri=>{const img=await artLoadImage(uri),c=staffGripCanvas(112,248);c.drawImage(img,0,0);return c.getImageData(0,0,112,248).data};
  const original=await pixels(source),summary={};
  async function inspect(uri,label){
   assert(uri!==source,label+' recolor not applied');const p=await pixels(uri);let changed=0;
   for(let i=0;i<112*248;i++){const k=i*4;assert(p[k+3]===original[k+3],label+' alpha changed '+i);if(staffGripPixel(i)){if(p[k]!==original[k]||p[k+1]!==original[k+1]||p[k+2]!==original[k+2])changed++;}else if(original[k+3]===255){assert(p[k]===original[k]&&p[k+1]===original[k+1]&&p[k+2]===original[k+2],label+' non-hand pixel changed '+i);}}
   assert(changed>500,label+' too few recolored hand pixels');summary[label]=changed;return uri;
  }
  artOverrides.set('elder_sparrow_staff',staff);
  assert(bird({acc:'elder_sparrow_staff'},96).includes(source),'base brown design changed');
  const mount=document.createElement('div');mount.style.cssText='position:fixed;left:-10000px;top:0';document.body.append(mount);
  const variant=async look=>{mount.innerHTML=bird(look,96);const el=mount.querySelector('svg image[data-staff-grip]');if(el){const job=staffGripJobs.get(el.getAttribute('data-staff-grip'));assert(job,'missing color job');await job;assert(!el.hasAttribute('visibility'),'pending hand remained hidden');return el.getAttribute('href');}return mount.querySelector('svg image:last-of-type')?.getAttribute('href');};
  try{
   for(const color of ['pink','cream','blue','gold'])await inspect(await variant({acc:'elder_sparrow_staff',color}),color);
   const blue=document.getElementById('art-plain-blue-normal').getAttribute('href');
   artOverrides.set('qa_staff_custom',{front:{image:blue,pos:[0,0,156,156],enabled:true},back:null});
   await prepareAvatarColorMasks();
   await inspect(await variant({acc:'elder_sparrow_staff',color:'qa_staff_custom',clothes:'overalls'}),'custom+clothes');
   const originalVariant=await staffGripMakeVariant(source,'blue',null),customVariant=await staffGripMakeVariant(source,'plain',{image:blue,pos:[0,0,156,156],enabled:true});
   const bp=await pixels(originalVariant),cp=await pixels(customVariant);let diff=0;for(let i=0;i<bp.length;i++)diff+=Math.abs(bp[i]-cp[i]);assert(diff<3000,'custom source differs from equivalent builtin');
   assert(!bird({color:'pink'},96).includes(source),'unequipped staff left behind');
   return summary;
  }finally{mount.remove();artOverrides.delete('elder_sparrow_staff');artOverrides.delete('qa_staff_custom');}
 },staffFixture);
 console.log('staff grip: '+JSON.stringify(result));
}

const equipped={hat:'qa_base'},catalog={ok:true,items,inventory:['qa_base'],equipped,balance:999};
const drop={id:'qa_drop',item:'qa_bg',name:'테스트 한정 배경',slot:'bg',rarity:'전설',cost:50,quantity:2,remaining:2,ends_at:'2099-12-31T00:00:00Z'};
(async()=>{await new Promise(r=>server.listen(0,'127.0.0.1',r));const url='http://127.0.0.1:'+server.address().port,browser=await chromium.launch({headless:true,...(process.env.JJ_QA_CHROMIUM_PATH?{executablePath:process.env.JJ_QA_CHROMIUM_PATH,args:['--no-sandbox']}: {})});
try{for(const [width,height] of [[320,568],[360,800],[375,667],[390,844],[412,915],[430,932],[768,1024],[1024,768],[1440,900]]){
 const page=await browser.newPage({viewport:{width,height},hasTouch:width<1100,deviceScaleFactor:1});const errors=[],mutations=[];let remaining=2,dropReads=0;
 const staggered=width===390,activeCatalog=staggered?{...catalog,items:[...items,...Array.from({length:10},(_,i)=>item('qa_wave_'+i,'일괄 검수 '+i,'hat'))]}:catalog;
 page.on('pageerror',e=>errors.push(e.message));
 await page.route('**/*',route=>{const u=route.request().url();if(u.startsWith(url+'/')||u.startsWith('data:'))return route.continue();
 let body={};try{body=route.request().postDataJSON()||{}}catch{};let out={ok:false,code:'qa_blocked'};
 if(u.includes('jjack-economy-portal')){if(body.action==='catalog')out=activeCatalog;else mutations.push(body.action);}
 if(u.includes('jjack-drop-portal')){if(body.action==='list'){dropReads++;out={ok:true,drop:{...drop,remaining},announcements:[]}}else mutations.push(body.action);}
 if(u.includes('jjack-art-member-batch')){if(staggered&&body.items.some(id=>id.startsWith('qa_wave_'))){const slow=body.items.includes('qa_wave_9');return new Promise(resolve=>setTimeout(()=>resolve(route.fulfill({status:200,contentType:'application/json',body:JSON.stringify({ok:true,art:Object.fromEntries(body.items.map(id=>[id,{front:{image,pos:[0,0,156,156]},back:null}]))})})),slow?900:100));}out={ok:true,art:Object.fromEntries((body.items||[]).map(id=>[id,{front:{image,pos:[0,0,156,156]},back:null}]))};}
 if(u.includes('jjack-art-portal'))out={ok:true,art:{front:{image,pos:body.item==='qa_bg'?[-5,-38,166,194]:[0,0,156,156]},back:null}};
 return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify(out)});
 });
 await page.goto(url);await page.waitForFunction(()=>typeof jjPreviewLook==='function');
 await verifyStaffGrip(page);
 await page.evaluate(()=>{
  for(const look of [{},{bg:'sacred_tree_legendary_forest'},{bg:'night',color:'pink'}]){
   const host=document.createElement('div');host.innerHTML=bird(look,96);
   const svg=host.querySelector('svg.bird'),shadows=[...svg.querySelectorAll('.jj-ground-shadow')];
   if(shadows.length!==3||shadows.some((e,i)=>e!==svg.children[i]))throw Error('contact shadow layer order');
   if(shadows.some(e=>Math.abs(Number(e.getAttribute('cy'))-146)>1||Number(e.getAttribute('opacity'))<=0||Number(e.getAttribute('opacity'))>.25))throw Error('contact shadow geometry/opacity');
   const base=svg.querySelector('use');if(!base||base.getAttribute('width')!=='156'||base.getAttribute('height')!=='156')throw Error('base avatar geometry changed');
  }
 });

 await page.evaluate(()=>{memberToken='qa-only';rememberMemberSession(memberToken);memberEpoch++;document.getElementById('member-home').classList.remove('hidden');document.getElementById('entry').classList.add('hidden');jjGo('shop',true)});
 await page.waitForFunction(n=>economyItems.length===n&&!economyBusy,activeCatalog.items.length);
 if(staggered){
  await page.waitForFunction(()=>memberArtResolved.has('qa_wave_0')&&!memberArtResolved.has('qa_wave_9'));
  assert.equal(await page.locator('[data-jj-art-item="qa_wave_0"] .jj-art-pending').count(),0,'first viewport batch must not wait for offscreen art');
  assert.equal(await page.locator('[data-jj-art-item="qa_wave_0"] svg.bird').count(),1,'first viewport exact art displayed');
  await page.waitForFunction(()=>!memberCatalogArtJob&&memberArtResolved.has('qa_wave_9'));
  assert.equal(await page.locator('[data-jj-art-item^="qa_wave_"] .jj-art-pending').count(),0);
  assert.equal(await page.locator('[data-jj-art-item^="qa_wave_"] svg.bird').count(),10);
  assert.ok(await page.evaluate(()=>{const preview=document.querySelector('[data-jj-art-item="qa_wave_0"]'),bird=preview.querySelector('svg');renderEconomy();return document.querySelector('[data-jj-art-item="qa_wave_0"]')===preview&&preview.querySelector('svg')===bird;}),'refresh should keep the decoded preview node');
  const stats=await page.evaluate(async()=>{const first=document.querySelector('[data-jj-art-item="qa_wave_0"]'),bird=first.querySelector('svg');await jjGo('home',true);const nest=document.querySelector('#jj-home-room-panel h3 svg');await jjGo('closet',true);await jjGo('shop',true);return {nest:!!nest,preview:document.querySelector('[data-jj-art-item="qa_wave_0"]')===first&&first.querySelector('svg')===bird};});
  assert.deepEqual(stats,{nest:true,preview:true},'existing nest vector and reusable preview DOM');
  console.log('390px priority viewport reveal and stable image refresh passed');
 }
 const fit=()=>page.evaluate(()=>jjPreviewLook()), expectFit=async x=>assert.deepEqual(await fit(),x);
 const tryItem=async name=>page.locator('#economy-items .economy-item').filter({has:page.getByText(name,{exact:true})}).getByRole('button',{name:'미리보기',exact:true}).click();
 await tryItem('테스트 모자');await tryItem('테스트 의상');await expectFit({hat:'qa_hat',clothes:'qa_coat'});
 await tryItem('다른 모자');await expectFit({hat:'qa_hat2',clothes:'qa_coat'});
 await page.locator('#jj-shop-tabs').getByRole('button',{name:'특별 아이템',exact:false}).click();await page.waitForFunction(()=>!economyBusy);await tryItem('테스트 특별 장식');await expectFit({hat:'qa_hat2',clothes:'qa_coat',acc:'qa_special'});
 await page.locator('#jj-shop-tabs').getByRole('button',{name:'비밀 한정판'}).click();await page.waitForFunction(()=>jjDropPreviewAvailable(dropState?.drop));await page.locator('#drop-live').getByRole('button',{name:'미리보기',exact:true}).click();await expectFit({hat:'qa_hat2',clothes:'qa_coat',acc:'qa_special',bg:'qa_bg'});
 await page.waitForFunction(()=>document.getElementById('jj-shop-avatar').querySelector('.jj-portrait-card')?.style.backgroundImage.includes('data:image'));
 assert.equal(await page.evaluate(()=>document.getElementById('jj-shop-avatar').querySelectorAll('svg image').length>=3),true,'combined preview layers');
 remaining=0;const prev=dropReads;await page.evaluate(()=>refreshDrops());await page.waitForFunction(()=>dropState?.drop?.remaining===0&&!dropBusy);assert.ok(dropReads>prev);await expectFit({hat:'qa_hat2',clothes:'qa_coat',acc:'qa_special'});assert.equal(await page.locator('#drop-live').getByRole('button',{name:'미리보기',exact:true}).count(),0);
 await page.getByRole('button',{name:'한번에 벗기',exact:true}).click();await expectFit({});
 await page.getByRole('button',{name:'원래대로!',exact:true}).click();await expectFit(equipped);
 assert.deepEqual(await page.evaluate(()=>economyEquipped),equipped);assert.deepEqual(await page.evaluate(()=>economyOwned),['qa_base']);assert.equal(await page.evaluate(()=>economyBalance),999);assert.deepEqual(mutations,[]);
 assert.ok(await page.evaluate(()=>{const p=document.getElementById('jj-shop');return p.scrollWidth-p.clientWidth<=2}),'shop horizontal overflow '+width);
 assert.deepEqual(errors,[],'page errors '+width);console.log(width+'x'+height+' fitting room passed');await page.close();
 }}finally{await browser.close();server.close()}})().catch(e=>{console.error(e);server.close();process.exitCode=1});
