// Production HTML/JS with isolated synthetic member API traffic; no production mutation or actual login.
const {chromium}=require('playwright'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const root=path.resolve(__dirname,'..'),crypto=require('node:crypto');
const readDraft=n=>JSON.parse(fs.readFileSync(path.join(root,'docs/honor-art',n),'utf8'));
const final=readDraft('2026-12-15-final-set-drafts.json'),cross=readDraft('2026-12-15-crossbag-draft.json');
const archives=new Map([...['2026-12-15-batch-1.json','2026-12-15-batch-2.json','2026-12-15-batch-3.json','2026-12-15-revision-2.json'].flatMap(readDraft),...final.items.map(i=>({id:i.item_id,art:i.draft})),{id:cross.item_id,art:cross.draft}].map(x=>[x.id,x.art]));
// Current approved coordinates and checksums, independently read from production DB.
// Image bytes come only from existing repository archives; no private Storage data or credentials are committed.
const approved=[
  {
    "id": "honor_missions_pin",
    "name": "지혜의 마법 도감",
    "slot": "acc",
    "rarity": "특별",
    "revision": 11,
    "art": {
      "back": {
        "pos": [
          39.54,
          87.04,
          40.93,
          31.65
        ],
        "image": "storage:32f496d9bbc4d759d8467edcb05218c10c81fc42121f432df51515c770cb5435.webp",
        "enabled": true
      },
      "front": {
        "pos": [
          73.42,
          107.11,
          51.91,
          31.9
        ],
        "image": "storage:302761bcd7dbd2a9a299fb01e31ed1df4178f14658e87d74e1a1d8a231effa81.webp",
        "enabled": true
      }
    },
    "files": {
      "302761bcd7dbd2a9a299fb01e31ed1df4178f14658e87d74e1a1d8a231effa81.webp": 44992,
      "32f496d9bbc4d759d8467edcb05218c10c81fc42121f432df51515c770cb5435.webp": 19796
    }
  },
  {
    "id": "honor_play_grove",
    "name": "사계절 명예의 나무",
    "slot": "bg",
    "rarity": "특별",
    "revision": 2,
    "art": {
      "back": null,
      "front": {
        "pos": [
          -5,
          -38,
          166,
          194
        ],
        "image": "storage:5eeefdd261789fc3a557730276b27d4e082f39ae146333e2f89a96fe8a81a0f6.webp",
        "enabled": true
      }
    },
    "files": {
      "5eeefdd261789fc3a557730276b27d4e082f39ae146333e2f89a96fe8a81a0f6.webp": 69664
    }
  },
  {
    "id": "honor_wins_mantle",
    "name": "승리의 월계 날개망토",
    "slot": "clothes",
    "rarity": "특별",
    "revision": 4,
    "art": {
      "back": {
        "pos": [
          -4,
          32,
          164,
          111.651
        ],
        "image": "storage:7c7df0162914460e6175292c39a3664f93916d8b4df5ea099cfbd1d8ff65b86f.webp",
        "enabled": true
      },
      "front": {
        "pos": [
          20.98,
          77.43,
          110.7,
          51.96
        ],
        "image": "storage:ee7a125070cbac01097cf38c6930205d679d4973973d985b91aa00cb6cc9fc25.webp",
        "enabled": true
      }
    },
    "files": {
      "7c7df0162914460e6175292c39a3664f93916d8b4df5ea099cfbd1d8ff65b86f.webp": 58162,
      "ee7a125070cbac01097cf38c6930205d679d4973973d985b91aa00cb6cc9fc25.webp": 33256
    }
  },
  {
    "id": "honor_collection_feather",
    "name": "보물빛 깃털",
    "slot": "color",
    "rarity": "특별",
    "revision": 9,
    "art": {
      "back": null,
      "front": {
        "pos": [
          0,
          0,
          156,
          156
        ],
        "image": "storage:b33ca316c964f5a70aca4f41c671f0b13f332e8243b5ed8d694b7f4d22120583.webp",
        "enabled": true
      }
    },
    "files": {
      "b33ca316c964f5a70aca4f41c671f0b13f332e8243b5ed8d694b7f4d22120583.webp": 74804
    }
  },
  {
    "id": "honor_score_eyes",
    "name": "화료의 황금빛 기운",
    "slot": "eyes",
    "rarity": "특별",
    "revision": 4,
    "art": {
      "back": {
        "pos": [
          -5,
          92.334,
          166,
          63.666
        ],
        "image": "storage:7aa041640e91b827a85462a1ac831ec8bb150663ad37222dc6f2562e8c093a9b.webp",
        "enabled": true
      },
      "front": {
        "pos": [
          -5,
          92.334,
          166,
          63.666
        ],
        "image": "storage:5b404ce2b5eac87728f5843b693a795599c6990e581903818649efc2d16c69e0.webp",
        "enabled": true
      }
    },
    "files": {
      "5b404ce2b5eac87728f5843b693a795599c6990e581903818649efc2d16c69e0.webp": 68064,
      "7aa041640e91b827a85462a1ac831ec8bb150663ad37222dc6f2562e8c093a9b.webp": 79438
    }
  },
  {
    "id": "honor_overall_crown",
    "name": "명예의 황금 왕관",
    "slot": "hat",
    "rarity": "특별",
    "revision": 4,
    "art": {
      "back": null,
      "front": {
        "pos": [
          28,
          -11,
          100,
          63.86
        ],
        "image": "storage:f8937f66d0b6ec2d5645034c61f86022a254a2b925f6b64d1089721f0ee74090.webp",
        "enabled": true
      }
    },
    "files": {
      "f8937f66d0b6ec2d5645034c61f86022a254a2b925f6b64d1089721f0ee74090.webp": 48826
    }
  }
];
const category={hat:'overall',clothes:'wins',eyes:'score',bg:'play',acc:'missions',color:'collection'};
const hash=b=>crypto.createHash('sha256').update(b).digest('hex');
const fixture=approved.map(row=>{
 const art=structuredClone(row.art);
 for(const key of ['front','back']){
  const layer=art[key];if(!layer)continue;
  const filename=layer.image.replace('storage:','');
  const source=archives.get(row.id)[key].image;
  const bytes=Buffer.from(source.split(',')[1],'base64');
  assert.equal(bytes.length,row.files[filename],row.id+' '+key+' byte size');
  assert.equal(hash(bytes),filename.replace('.webp',''),row.id+' '+key+' production checksum');
  layer.image=source;
 }
 return {id:row.id,name:row.name,slot:row.slot,rarity:row.rarity,cost:0,available:false,special:true,honor:true,honor_rules:['monthly','all'].map(period=>({period,category:category[row.slot]})),art};
});
console.log('6 approved designs / 9 artwork file checksums match production metadata');
const artifactDir=path.join(root,'qa-honor-output');fs.mkdirSync(artifactDir,{recursive:true});
const artifacts=Object.fromEntries(fixture.map(i=>[i.id,i.art]));
const items=[{id:'pink',slot:'color',name:'기본 분홍 깃털',rarity:'일반',cost:10,available:true,special:false},...fixture.map(({art,...i})=>i)];
const all=fixture.map(i=>i.id), expected=Object.fromEntries(fixture.map(i=>[i.slot,i.id]));
const baseLook={color:'pink'};
const pause=ms=>new Promise(r=>setTimeout(r,ms));
const ownCard=(page,item)=>page.locator('#economy-items .economy-item').filter({has:page.getByText(item.name,{exact:true})});
async function run(browser,url,width,height,ownedAll,failArt=false,offline=false){
 const ctx=await browser.newContext({viewport:{width,height},deviceScaleFactor:1,hasTouch:width<1000,isMobile:width<600,reducedMotion:'reduce',serviceWorkers:'block'});
 const page=await ctx.newPage(),pageErrors=[],mutations=[],artRequests={},meCalls=[];let loginCalls=0,failCrown=failArt,meOffline=false,artFailures=0;
 page.on('pageerror',e=>pageErrors.push(e.message));
 await page.addInitScript(()=>{window.qaLoginVisible=false;window.qaSamples=0;const track=()=>{const e=document.querySelector('#entry');if(e){window.qaSamples++;if(e.getBoundingClientRect().height>0&&getComputedStyle(e).visibility!=='hidden'&&!e.classList.contains('hidden'))window.qaLoginVisible=true;}requestAnimationFrame(track);};requestAnimationFrame(track);});
 const inventory=['pink',...(ownedAll?all:all.slice(0,2))], catalog={ok:true,items,inventory,equipped:baseLook,balance:876,nickname:'QA 가상 회원',is_test:true};
 function readArt(id){artRequests[id]=(artRequests[id]||0)+1;if(failCrown&&id==='honor_overall_crown'){artFailures++;return {failed:true};}return {art:artifacts[id]??null}}
 await page.route('**/*',async route=>{
   const req=route.request(),u=req.url();if(u.startsWith(url+'/')||u.startsWith('data:'))return route.continue();
   if(req.method()==='OPTIONS')return route.fulfill({status:204,headers:{'access-control-allow-origin':'*','access-control-allow-methods':'POST,OPTIONS','access-control-allow-headers':'apikey,content-type'}});
   let b={};try{b=req.postDataJSON()||{}}catch{}
   const send=(out,status=200)=>route.fulfill({status,contentType:'application/json',headers:{'access-control-allow-origin':'*'},body:JSON.stringify(out)});
   if(u.includes('jjack-member-portal')){
      if(b.action==='status')return send({ok:true,open:true});
      if(b.action==='login'){assert.equal(b.name,'QA 가상 회원');assert.equal(b.password,'Q4TEST');loginCalls++;return send({ok:true,token:'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',nickname:catalog.nickname,balance:catalog.balance})}
      if(b.action==='me'){meCalls.push(b.token);assert.equal(b.token,'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');if(meOffline)return route.abort('internetdisconnected');await pause(350);return send(catalog)}
      if(b.action==='logout'){mutations.push('logout');return send({ok:true})}
   }
   if(u.includes('jjack-economy-portal')){if(b.action==='catalog')return send(catalog);mutations.push(b.action);return send({ok:false,code:'qa_mutation_blocked'})}
   if(u.includes('jjack-art-member-batch')){await pause(150);const art={};for(const id of b.items||[]){const r=readArt(id);if(!r.failed)art[id]=r.art}return send({ok:true,art})}
   if(u.includes('jjack-art-portal')){const r=readArt(b.item);if(r.failed)return send({ok:false,code:'unavailable'},503);return send({ok:true,art:r.art})}
   if(u.includes('jjack-drop-portal'))return send({ok:true,drop:null,announcements:[]});
   if(u.includes('jjack-rooms-portal'))return send({ok:true,rooms:[],room:null});
   return send({ok:false,code:'qa_blocked'});
 });
 try{
  const response=await page.goto(url+'/');assert.ok(response?.ok(),'live site HTTP');const deployed=hash(await response.body());console.log('live HTML sha256 '+deployed+' checkout_match='+String(deployed===hash(fs.readFileSync(path.join(root,'index.html')))));await page.locator('#m-name').waitFor({state:'visible'});await page.locator('#m-name').fill('QA 가상 회원');await page.locator('#m-pass').fill('Q4TEST');await page.locator('#member-submit').click();
  await page.locator('#jj-greeting').waitFor({state:'visible'});await page.waitForFunction(()=>document.querySelector('#jj-greeting').textContent==='QA 가상 회원');assert.equal(loginCalls,1);
  await page.locator('#jj-nav [data-jj-page="shop"]').click();await page.locator('#jj-shop-tabs').getByRole('button',{name:/특별 아이템/}).click();
  await page.waitForFunction(()=>document.querySelectorAll('#economy-items .economy-item').length===6);
  assert.equal(await page.locator('#economy-items .economy-item').count(),6);
  for(const i of fixture){
    const c=ownCard(page,i);assert.equal(await c.count(),1);
    const right=c.getByRole('button',{name:inventory.includes(i.id)?'명예 착용권 보유':'명예 조건 달성 시 지급',exact:true});assert.equal(await right.count(),1,i.name+' entitlement label');assert.equal(await right.isDisabled(),true,i.name+' no purchase');
  }
  if(failArt){
    const crown=fixture.find(x=>x.id==='honor_overall_crown');
    await ownCard(page,crown).locator('[data-art-label="이미지 재확인 필요"]').waitFor({state:'visible',timeout:15000});
    failCrown=false;
    await ownCard(page,crown).locator('[data-art-label="이미지 재확인 필요"]').waitFor({state:'detached',timeout:18000});
    assert.ok(artFailures>=1,'simulated crown failure missing');
  }
  await page.waitForFunction(ids=>ids.every(id=>memberArtResolved.has(id)),all,{timeout:18000});
  for(const i of fixture){await ownCard(page,i).getByRole('button',{name:'미리보기',exact:true}).click();}
  await page.waitForFunction(()=>document.querySelector('#jj-shop-tag').textContent.includes('6종'));
  const mounted=await page.locator('#jj-shop-avatar').evaluate((node,arts)=>{
    const svg=node.querySelector('svg.bird'),children=[...svg.children];
    const layers=children.filter(e=>e.tagName.toLowerCase()==='image').map(e=>e.getAttribute('href'));
    const bg=node.querySelector('.jj-portrait-card').style.backgroundImage;
    const exp=[arts.honor_score_eyes.back.image,arts.honor_wins_mantle.back.image,arts.honor_collection_feather.front.image,arts.honor_missions_pin.back.image,arts.honor_wins_mantle.front.image,arts.honor_missions_pin.front.image,arts.honor_overall_crown.front.image,arts.honor_score_eyes.front.image];
    return {count:layers.length,order:layers.length===exp.length&&layers.every((v,i)=>v===exp[i]),bg:bg.includes(arts.honor_play_grove.front.image),base:children.findIndex(e=>e.tagName.toLowerCase()==='use'),pending:!!node.querySelector('.jj-art-pending')};
  },artifacts);
  assert.deepEqual(mounted,{count:8,order:true,bg:true,base:5,pending:false},'actual approved layers/background');
  assert.deepEqual(await page.evaluate(()=>jjPreviewLook()),expected);
  assert.equal(await page.locator('#jj-shop').evaluate(e=>e.scrollWidth-e.clientWidth<=2),true,'horizontal overflow');
  if(width===1440||width===390)await page.locator('#jj-shop-avatar').screenshot({path:path.join(artifactDir,'preview-'+width+'.png')});
  const c=fixture.find(x=>x.slot==='hat');await page.getByRole('button',{name:c.name+' 미리보기 해제',exact:true}).click();assert.equal(await page.locator('#jj-shop-tag').textContent(),'착용 미리보기 · 5종');
  await page.getByRole('button',{name:'한번에 벗기',exact:true}).click();assert.deepEqual(await page.evaluate(()=>jjPreviewLook()),{});
  await page.getByRole('button',{name:'원래대로!',exact:true}).click();assert.deepEqual(await page.evaluate(()=>jjPreviewLook()),baseLook);
  await page.locator('#jj-nav [data-jj-page="closet"]').click();await page.waitForFunction(n=>document.querySelectorAll('#economy-items .economy-item').length===n,inventory.length);
  for(const i of fixture)assert.equal(await ownCard(page,i).count(),inventory.includes(i.id)?1:0,i.name+' closet entitlement');
  assert.deepEqual(await page.evaluate(()=>economyEquipped),baseLook);assert.equal(await page.evaluate(()=>economyBalance),876);assert.deepEqual(mutations,[]);
  // Reload through existing local fixture session and confirm closet restore, no login flash.
  await page.reload({waitUntil:'domcontentloaded'});await page.waitForFunction(()=>jjPage==='closet'&&document.querySelector('#jj-title').textContent==='참새 옷장'&&document.body.classList.contains('jj-member-shell'),null,{timeout:15000});
  assert.equal(await page.evaluate(()=>window.qaLoginVisible),false,'login flash during saved session reload');
  assert.equal(loginCalls,1);assert.ok(meCalls.length>=2);
  if(offline){
    meOffline=true;await page.reload({waitUntil:'domcontentloaded'});await page.locator('#session-loading-retry').waitFor({state:'visible',timeout:15000});assert.equal(await page.locator('#entry').isVisible(),false,'offline login form should stay hidden');meOffline=false;await page.locator('#session-loading-retry').click();await page.waitForFunction(()=>jjPage==='closet'&&document.body.classList.contains('jj-member-shell'));assert.equal(loginCalls,1);assert.equal(await page.evaluate(()=>window.qaLoginVisible),false);
  }
  assert.deepEqual(pageErrors,[]);assert.deepEqual(mutations,[]);
  console.log(JSON.stringify({viewport:width+'x'+height,rights:inventory.length-1,actualLayers:mounted.count+1,preview:'pass',restore:'pass',reload:'pass',offlineRestore:offline?'pass':'not run',artRetry:failArt?'pass':'not run',requests:artRequests,mutations:mutations.length}));
 }finally{await ctx.close()}
}
(async()=>{const url='https://dott-dopamine.github.io/jjack-club',browser=await chromium.launch({headless:true});try{for(const [w,h,a,f,o] of [[390,844,true,true,true],[320,568,false,false,false],[844,390,true,false,false],[768,1024,false,false,false],[1440,900,true,false,false]])await run(browser,url,w,h,a,f,o)}finally{await browser.close()}})().catch(e=>{console.error(e);process.exitCode=1});
