// Isolated fitting-room regression: no production traffic or actual purchases.
const {chromium}=require('playwright');
const assert=require('node:assert/strict'),fs=require('node:fs'),http=require('node:http'),path=require('node:path');
const root=process.cwd(),server=http.createServer((req,res)=>{const f=path.resolve(root,'.'+(req.url.split('?')[0]==='/'?'/index.html':req.url.split('?')[0]));if(!f.startsWith(root+path.sep)||!fs.existsSync(f)||!fs.statSync(f).isFile()){res.writeHead(404);return res.end()}res.setHeader('Content-Type',f.endsWith('.js')?'application/javascript; charset=utf-8':'text/html; charset=utf-8');fs.createReadStream(f).pipe(res)});
const image='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=';
const item=(id,name,slot,extra={})=>({id,name,slot,rarity:'일반',cost:20,available:true,special:false,...extra});
const items=[item('qa_hat','테스트 모자','hat'),item('qa_hat2','다른 모자','hat'),item('qa_coat','테스트 의상','clothes'),item('qa_special','테스트 특별 장식','acc',{special:true,available:false,rarity:'특별',honor:true}),item('qa_base','기존 모자','hat')];
const equipped={hat:'qa_base'},catalog={ok:true,items,inventory:['qa_base'],equipped,balance:999};
const drop={id:'qa_drop',item:'qa_bg',name:'테스트 한정 배경',slot:'bg',rarity:'전설',cost:50,quantity:2,remaining:2,ends_at:'2099-12-31T00:00:00Z'};
(async()=>{await new Promise(r=>server.listen(0,'127.0.0.1',r));const url='http://127.0.0.1:'+server.address().port,browser=await chromium.launch({headless:true});
try{for(const [width,height] of [[320,568],[360,800],[375,667],[390,844],[412,915],[430,932],[768,1024],[1024,768],[1440,900]]){
 const page=await browser.newPage({viewport:{width,height},hasTouch:width<1100,deviceScaleFactor:1});const errors=[],mutations=[];let remaining=2,dropReads=0;
 page.on('pageerror',e=>errors.push(e.message));
 await page.route('**/*',route=>{const u=route.request().url();if(u.startsWith(url+'/')||u.startsWith('data:'))return route.continue();
 let body={};try{body=route.request().postDataJSON()||{}}catch{};let out={ok:false,code:'qa_blocked'};
 if(u.includes('jjack-economy-portal')){if(body.action==='catalog')out=catalog;else mutations.push(body.action);}
 if(u.includes('jjack-drop-portal')){if(body.action==='list'){dropReads++;out={ok:true,drop:{...drop,remaining},announcements:[]}}else mutations.push(body.action);}
 if(u.includes('jjack-art-portal'))out={ok:true,art:{front:{image,pos:body.item==='qa_bg'?[-5,-38,166,194]:[0,0,156,156]},back:null}};
 return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify(out)});
 });
 await page.goto(url);await page.waitForFunction(()=>typeof jjPreviewLook==='function');
 await page.evaluate(()=>{memberToken='qa-only';rememberMemberSession(memberToken);memberEpoch++;document.getElementById('member-home').classList.remove('hidden');document.getElementById('entry').classList.add('hidden');jjGo('shop',true)});
 await page.waitForFunction(()=>economyItems.length===5&&!economyBusy);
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
