const {chromium}=require('playwright'),assert=require('node:assert/strict'),fs=require('node:fs'),http=require('node:http'),path=require('node:path');
const html=fs.readFileSync(path.join(__dirname,'../index.html'));
const server=http.createServer((req,res)=>{if(req.url.startsWith('/economy-admin-pages.js')){setTimeout(()=>{res.writeHead(200,{'Content-Type':'application/javascript'});res.end('/* delayed owner fixture */')},4500);return}if(req.url.split('?')[0]!=='/'){res.writeHead(404);return res.end()}res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'});res.end(html)});
const wait=ms=>new Promise(r=>setTimeout(r,ms));
(async()=>{await new Promise(r=>server.listen(0,'127.0.0.1',r));const origin='http://127.0.0.1:'+server.address().port;const browser=await chromium.launch({headless:true,...(process.env.JJ_QA_CHROMIUM_PATH?{executablePath:process.env.JJ_QA_CHROMIUM_PATH,args:['--no-sandbox']}: {})});
try{
 for(const width of [390,1440]){
  const page=await browser.newPage({viewport:{width,height:844}}),errors=[],actions=[];page.on('pageerror',e=>errors.push(e.message));let closed=false;
  await page.route('**/*',async route=>{const u=route.request().url();if(u.startsWith(origin)||u.startsWith('data:'))return route.continue();let b={};try{b=route.request().postDataJSON()||{}}catch{};if(u.includes('jjack-member-portal')){actions.push(b.action);if(b.action==='status'){assert.match(route.request().headers()['content-type'],/^text\/plain/i);assert.equal(route.request().headers()['apikey'],undefined);await wait(1800);return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify({open:!closed})})}if(b.action==='login')return route.fulfill({status:closed?503:200,contentType:'application/json',body:JSON.stringify({ok:false,code:closed?'closed':'invalid_login'})})}return route.fulfill({status:200,contentType:'application/json',body:'{"ok":false,"code":"fixture_blocked"}'})});
  await page.goto(origin,{waitUntil:'commit'});
  await page.waitForFunction(()=>document.querySelector('#entry')?.hasAttribute('data-jj-login-ready')&&!document.querySelector('#member-submit').disabled);
  assert.equal(await page.evaluate(()=>document.readyState),'loading','login cannot wait for unrelated admin script');
  assert.equal(await page.locator('#member-submit').textContent(),'로그인');
  await page.locator('#signup-tab').click();assert.equal(await page.locator('#member-submit').isDisabled(),true,'signup must await status');await page.locator('#login-tab').click();
  await page.locator('#m-name').fill('격리검수');await page.locator('#m-pass').fill('test123');await page.locator('#member-submit').click();await page.waitForFunction(()=>!memberBusy);
  assert.ok(actions.includes('login'),'login request must be sent while status unknown');
  await page.waitForLoadState('domcontentloaded');assert.deepEqual(errors,[]);
  // Explicit server closure still blocks login; the client cannot open service on its own.
  closed=true;await page.evaluate(()=>checkMemberStatus());await page.waitForFunction(()=>memberOpen===false);assert.equal(await page.locator('#member-submit').isDisabled(),true);assert.equal(await page.locator('#member-submit').textContent(),'로그인 중단');
  console.log(width+'px login active before delayed owner script and status; signup/closure protections passed');await page.close();
 }
 const p=await browser.newPage({viewport:{width:390,height:844}}),fake='a'.repeat(64);
 await p.addInitScript(token=>{localStorage.setItem('jjack_member_session_v1',token);localStorage.setItem('jjack_last_role_v1','member')},fake);
 await p.route('**/*',async route=>{const u=route.request().url();if(u.startsWith(origin)||u.startsWith('data:'))return route.continue();return route.fulfill({status:503,contentType:'application/json',body:'{"ok":false,"code":"unavailable"}'})});
 await p.goto(origin,{waitUntil:'commit'});await p.waitForFunction(()=>document.querySelector('#entry')?.hasAttribute('data-jj-login-ready')&&!document.querySelector('#member-submit').disabled);
 assert.equal(await p.locator('#member-submit').textContent(),'로그인');assert.ok(await p.locator('#check-status').isVisible());assert.equal(await p.evaluate(()=>!!readMemberSession()),true);
 console.log('saved-session connection failure restores usable login and preserves local session/retry');await p.close();
}finally{await browser.close();server.close()}})().catch(e=>{console.error(e);server.close();process.exit(1)});
