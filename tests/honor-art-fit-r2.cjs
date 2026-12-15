// Exact original-sparrow fitting of approved honor concept revisions. No production calls.
const {chromium}=require('playwright'),fs=require('node:fs'),http=require('node:http'),path=require('node:path'),assert=require('node:assert/strict');
const root=process.cwd(),src=JSON.parse(fs.readFileSync('docs/honor-art/2026-12-15-rev2-source.json','utf8'));
const old=Object.fromEntries([1,2,3].flatMap(i=>JSON.parse(fs.readFileSync('docs/honor-art/2026-12-15-batch-'+i+'.json','utf8'))).map(x=>[x.id,x.art]));
const server=http.createServer((req,res)=>{const file=path.resolve(root,'.'+(req.url.split('?')[0]==='/'?'/index.html':req.url.split('?')[0]));if(!file.startsWith(root+path.sep)||!fs.existsSync(file)){res.writeHead(404);return res.end()}res.setHeader('Content-Type',file.endsWith('.js')?'application/javascript; charset=utf-8':'text/html; charset=utf-8');fs.createReadStream(file).pipe(res)});
const items=[['honor_overall_crown','hat','Crown'],['honor_missions_pin','acc','Codex medal'],['honor_wins_mantle','clothes','Wing mantle'],['honor_collection_feather','color','Treasure feathers']];
(async()=>{await new Promise(r=>server.listen(0,'127.0.0.1',r));const url='http://127.0.0.1:'+server.address().port;const browser=await chromium.launch({headless:true});try{
const page=await browser.newPage({viewport:{width:1440,height:1100},deviceScaleFactor:1});
await page.route('**/*',r=>r.request().url().startsWith(url+'/')||r.request().url().startsWith('data:')?r.continue():r.fulfill({status:200,contentType:'application/json',body:'{"ok":false,"code":"qa_blocked"}'}));
await page.goto(url);await page.waitForFunction(()=>typeof bird==='function'&&typeof prepareAvatarColorMasks==='function');
const revisions=await page.evaluate(async({src,old})=>{
 const load=async u=>{const i=new Image();i.src=u;await i.decode();return i};
 const canvas=(w,h)=>{const c=document.createElement('canvas');c.width=w;c.height=h;return c};
 const art=(image,pos)=>({image,pos,enabled:true});
 const base=await load(document.getElementById('art-plain-plain-normal').getAttribute('href'));
 if(base.naturalWidth!==400||base.naturalHeight!==400)throw Error('original avatar dimensions changed');
 const bc=canvas(400,400),bctx=bc.getContext('2d',{willReadFrequently:true});bctx.drawImage(base,0,0);
 const basePixels=bctx.getImageData(0,0,400,400),bp=basePixels.data;
 const tex=await load(src.feather_texture),tc=canvas(400,400),tx=tc.getContext('2d',{willReadFrequently:true});tx.drawImage(tex,0,0,400,400);const tp=tx.getImageData(0,0,400,400).data;
 const fc=canvas(400,400),fx=fc.getContext('2d'),out=fx.createImageData(400,400),o=out.data;
 const smooth=(a,b,x)=>{const t=Math.max(0,Math.min(1,(x-a)/(b-a)));return t*t*(3-2*t)};
 let covered=0,face=0,outside=0;
 for(let y=0;y<400;y++)for(let x=0;x<400;x++){
  const i=(y*400+x)*4,r=bp[i],g=bp[i+1],b=bp[i+2],a=bp[i+3];
  if(!a)continue;
  const brown=smooth(116,155,r)*(1-smooth(169,191,g))*smooth(15,33,r-g)*smooth(8,22,g-b)*(1-smooth(229,242,r));
  const head=brown*(1-smooth(143,155,y));
  const wing=brown*smooth(210,224,y)*(1-smooth(309,323,y))*Math.max(1-smooth(105,130,x),smooth(270,295,x));
  const cream=smooth(185,218,r)*smooth(145,179,g)*smooth(105,141,b)*(1-smooth(50,72,r-g));
  const belly=cream*smooth(238,251,y)*(1-smooth(344,355,y))*smooth(82,98,x)*(1-smooth(302,318,x));
  const w=Math.max(head,wing,belly);
  if(w<.015)continue;
  const t=[tp[i],tp[i+1],tp[i+2]],sat=Math.max(...t)-Math.min(...t),isFlat= t[0]===203&&t[1]===146&&t[2]===90;
  const shade=Math.max(.66,Math.min(1.12,(r+g+b)/(head||wing?410:630)));
  const mix=Math.max(.25,Math.min(1,(sat-12)/43));
  const color=belly>=Math.max(head,wing)?[225-80*smooth(260,350,y),205+5*smooth(260,350,y),135+63*smooth(260,350,y)]:[231,172,68];
  const use=isFlat?0:.83*mix;
  for(let j=0;j<3;j++)o[i+j]=Math.round(Math.max(0,Math.min(255,t[j]*use+color[j]*shade*(1-use))));
  o[i+3]=Math.round(a*Math.min(1,w*1.08));if(o[i+3])covered++;
  if(x>88&&x<310&&y>=155&&y<=222&&o[i+3])face++;
  if(o[i+3]>a)outside++;
 }
 if(outside||face||covered<16000)throw Error('feather mask invariant '+JSON.stringify({outside,face,covered}));
 fx.putImageData(out,0,0);
 // Medal is a readable large book pendant, suspended from a slender green/gold collar ribbon.
 const mc=canvas(624,624),m=mc.getContext('2d');m.scale(4,4);
 const ribbon=new Path2D('M 39 85 C 47 94 61 101 78 109 C 95 101 109 94 117 85');
 m.lineCap='round';m.lineJoin='round';m.strokeStyle='#946023';m.lineWidth=4.5;m.stroke(ribbon);
 const gold=m.createLinearGradient(0,83,0,111);gold.addColorStop(0,'#fff0a1');gold.addColorStop(.48,'#e0a234');gold.addColorStop(1,'#f8d575');m.strokeStyle=gold;m.lineWidth=3.7;m.stroke(ribbon);m.strokeStyle='#225a42';m.lineWidth=1.65;m.stroke(ribbon);
 const pendant=await load(src.medal);const pw=47,ph=pw*pendant.naturalHeight/pendant.naturalWidth;m.drawImage(pendant,78-pw/2,106,pw,ph);
 const crown=await load(src.crown),cw=100,ch=cw*crown.naturalHeight/crown.naturalWidth;
 const cape=await load(src.cape_front),fw=120,fh=fw*cape.naturalHeight/cape.naturalWidth;
 const rows=[
 {id:'honor_overall_crown',art:{front:art(src.crown,[28,-27,100,+ch.toFixed(3)]),back:null}},
 {id:'honor_missions_pin',name:'지혜의 도감 메달',art:{front:art(mc.toDataURL('image/webp',.90),[0,0,156,156]),back:null}},
 {id:'honor_wins_mantle',art:{front:art(src.cape_front,[18,79,120,+fh.toFixed(3)]),back:old.honor_wins_mantle.back}},
 {id:'honor_collection_feather',art:{front:art(fc.toDataURL('image/webp',.92),[0,0,156,156]),back:null}}];
 for(const row of rows){if(!safeArt(row.art))throw Error('invalid '+row.id);for(const l of Object.values(row.art)){if(!l)continue;await load(l.image);if(l.image.length>280000)throw Error('oversize '+row.id)}}
 return {rows,stats:{covered,face,outside,baseWidth:base.naturalWidth,baseHeight:base.naturalHeight}};
},{src,old});
console.log('HONOR_R2_MASK '+JSON.stringify(revisions.stats));
const arts={...old,...Object.fromEntries(revisions.rows.map(r=>[r.id,r.art]))};
const allLook={hat:'honor_overall_crown',acc:'honor_missions_pin',clothes:'honor_wins_mantle',eyes:'honor_score_eyes',color:'honor_collection_feather',bg:'honor_play_grove'};
const looks=[['Original',{}],...items.map(([id,slot,label])=>[label,{[slot]:id}]),['All revised',allLook]];
for(const w of [320,360,375,390,412,430,768,1024,1440,1920]){
 await page.setViewportSize({width:w,height:w<768?844:1050});
 const info=await page.evaluate(async({arts,looks,w})=>{
  const root=document.createElement('div');root.id='honor-r2';root.style.cssText='position:fixed;inset:0;z-index:9999999;overflow:auto;background:#f7f0e4;padding:12px;display:grid;align-content:start;justify-items:center;grid-template-columns:repeat('+ (w<600?2:3) +', minmax(0,1fr));gap:12px;color:#49311f;font-family:sans-serif';
  const existing=document.getElementById('honor-r2');if(existing)existing.remove();document.body.append(root);
  const saved=new Map(artOverrides);
  try{Object.entries(arts).forEach(([id,a])=>artOverrides.set(id,a));for(const [label,look] of looks){const cell=document.createElement('div');cell.style.cssText='width:100%;text-align:center;min-width:0';const title=document.createElement('div');title.textContent=label;title.style.cssText='font-weight:bold;font-size:14px;margin-bottom:6px';const holder=document.createElement('div');holder.innerHTML=bird(look,w<600?132:240);cell.append(title,holder);root.append(cell);applySceneBackground(holder,look.bg,arts[look.bg]);}}
  finally{artOverrides.clear();for(const [id,a] of saved)artOverrides.set(id,a)}
  await Promise.all([...root.querySelectorAll('svg image')].map(async e=>{const im=new Image();im.src=e.getAttribute('href');await im.decode()}));
  const boxes=[...root.querySelectorAll('.jj-portrait-card')].map(c=>{const s=c.querySelector('svg'),a=c.getBoundingClientRect(),b=s.getBoundingClientRect();return {fit:b.left>=a.left-1&&b.right<=a.right+1&&b.top>=a.top-1&&b.bottom<=a.bottom+1,card:[a.width,a.height]}});
  return {count:boxes.length,fit:boxes.every(x=>x.fit),overflow:root.scrollWidth-root.clientWidth,boxes};
 },{arts,looks,w});
 assert.equal(info.count,6);assert.equal(info.fit,true);assert.ok(info.overflow<=1);console.log('HONOR_R2_VIEW '+w+' '+JSON.stringify(info));
 if(w===390||w===1440){for(let i=0;i<looks.length;i++){const shot=await page.locator('#honor-r2 .jj-portrait-card').nth(i).screenshot({type:'jpeg',quality:87});console.log('HONOR_R2_SCREEN_'+w+'_'+i+' '+shot.toString('base64'))}}
}
// Output bounded base64 chunks for exact transfer from test, only generated art.
for(const row of revisions.rows){const data=Buffer.from(JSON.stringify(row),'utf8').toString('base64');const parts=data.match(/.{1,16000}/g);for(let i=0;i<parts.length;i++)console.log('HONOR_R2_PAYLOAD '+row.id+' '+(i+1)+'/'+parts.length+' '+parts[i]);}
console.log('HONOR_R2_DONE');
}finally{await browser.close();server.close()}})().catch(e=>{console.error(e);server.close();process.exitCode=1});
