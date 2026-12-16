const {chromium}=require('playwright'),assert=require('node:assert/strict'),fs=require('node:fs'),http=require('node:http'),path=require('node:path');
const html=fs.readFileSync(path.join(__dirname,'../index.html')),server=http.createServer((req,res)=>{if(req.url.split('?')[0]!=='/'){res.writeHead(404);return res.end()}res.setHeader('Content-Type','text/html; charset=utf-8');res.end(html)});
const items=Array.from({length:31},(_,i)=>({id:'catalog_'+i,name:'정상 상품 '+i,slot:'hat',available:true,rarity:'일반',cost:10,special:false}));
const me={ok:true,nickname:'격리 회원',inventory:['catalog_0'],equipped:{},balance:80};
const catalog={...me,items},delay=ms=>new Promise(r=>setTimeout(r,ms));
(async()=>{await new Promise(r=>server.listen(0,'127.0.0.1',r));const origin='http://127.0.0.1:'+server.address().port,browser=await chromium.launch({headless:true,...(process.env.JJ_QA_CHROMIUM_PATH?{executablePath:process.env.JJ_QA_CHROMIUM_PATH,args:['--no-sandbox']}: {})});
try{
 for(const width of [390,1440]){
 const page=await browser.newPage({viewport:{width,height:844}}),errors=[];let reads=0,first=true;
 page.on('pageerror',e=>errors.push(e.message));
 await page.route('**/*',async route=>{
 const u=route.request().url();if(u.startsWith(origin)||u.startsWith('data:'))return route.continue();let b={};try{b=route.request().postDataJSON()||{}}catch{};let out={ok:false,code:'fixture_blocked'};
 if(u.includes('jjack-member-portal'))out=b.action==='me'?me:{ok:true,open:true};
 if(u.includes('jjack-economy-portal')&&b.action==='catalog'){
  reads++;assert.match(route.request().headers()['content-type'],/^text\/plain/i);assert.equal(route.request().headers()['apikey'],undefined);await delay(first?1300:100);
  if(first){first=false;out={ok:false,code:'unavailable'}}else out=catalog;
 }
 if(u.includes('jjack-drop-portal')&&b.action==='list')out={ok:true,announcements:[],drop:null};
 if(u.includes('jjack-art-member-batch'))out={ok:true,art:Object.fromEntries((b.items||[]).map(id=>[id,null]))};
 return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify(out)});
 });
 await page.goto(origin);await page.waitForFunction(()=>typeof jjGo==='function');
 await page.evaluate(async me=>{memberToken='isolated-catalog-test';memberEpoch++;rememberMemberSession(memberToken);await jjBindMemberCache(memberToken);profile(me);await jjGo('shop',true)},me);
 const root=page.locator('#economy-items');
 await root.getByText('방앗간 상품을 불러오는 중이에요…').waitFor();assert.equal(await root.getByText('표시할 상품이 없어요.').count(),0);
 await page.evaluate(()=>jjGo('closet',true));await root.getByText('옷장을 불러오는 중이에요…').waitFor();
 await page.evaluate(()=>jjGo('shop',true));assert.equal(reads,1,'initial concurrent requests coalesced');
 await root.getByRole('button',{name:'다시 불러오기'}).waitFor();assert.equal(await root.getByText('표시할 상품이 없어요.').count(),0);
 await root.getByRole('button',{name:'다시 불러오기'}).click();await root.locator('.economy-item').last().waitFor();
 assert.equal(await root.locator('.economy-item').count(),31);assert.equal(await root.getByText('정상 상품 30').count(),1);
 await page.evaluate(()=>jjGo('closet',true));assert.equal(await root.locator('.economy-item').count(),1);
 await page.evaluate(()=>jjGo('shop',true));assert.equal(await root.locator('.economy-item').count(),31);assert.equal(reads,2);assert.deepEqual(errors,[]);
 console.log(width+'px delayed/failed catalog: loading state, retry, 31 restored, closet and rapid return passed');await page.close();
 }
}finally{await browser.close();server.close()}})().catch(e=>{console.error(e);server.close();process.exit(1)});
