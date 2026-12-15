// Test production helper in isolation with real WebCrypto and mocked HTTP. No production traffic.
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const {webcrypto,createHash}=require('node:crypto');
const html=fs.readFileSync('index.html','utf8');
function oneLine(name){const marker='function '+name+'(',lines=html.split('\n').filter(l=>l.startsWith(marker));assert.equal(lines.length,1,name);return lines[0]}
const start=html.indexOf('async function fetchJjackArt('),end=html.indexOf('async function artApi(',start);
assert.ok(start>=0&&end>start);
const helper=html.slice(start,end),layerCheck=oneLine('safeLayer'),artCheck=oneLine('safeArt'),enabled=oneLine('artEnabled');
const base='https://qa.example.test',image='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',bytes=Buffer.from(image.split(',')[1],'base64'),path=createHash('sha256').update(bytes).digest('hex')+'.png';
const layer={image,pos:[-5,-38,166,194],enabled:true,placement:'standard'},art={front:layer,back:null,removed:{back:true}},signed='/storage/v1/object/sign/jjack-art-private/'+path+'?token=fixture';
const stored={...layer,storage:{path,signed,bytes:bytes.length}};delete stored.image;
const manifest={front:stored,back:null,removed:{back:true}};
const json=(d,status=200)=>new Response(JSON.stringify(d),{status,headers:{'Content-Type':'application/json'}});
async function run(name,mode,action='member'){
 const calls=[],payload={action,item:'qa',token:'qa-only'},legacy=action==='member'?{art}:action==='save'?{revision:2}:{draft:art,published:art};
 const ctx={BASE:base,crypto:webcrypto,URL,AbortController,Response,Uint8Array,btoa:s=>Buffer.from(s,'binary').toString('base64'),setTimeout,clearTimeout,
  fetch:async(u,opts)=>{calls.push({u,opts});assert.ok(u.startsWith(base+'/'),'unexpected host '+u);
   if(u.includes('/functions/v1/')){
    const p=JSON.parse(opts.body);assert.equal(p.action,action);
    if(!p.storage||mode==='legacy')return json({ok:true,...legacy});
    if(mode==='denied')return json({ok:false,code:'session_invalid'},401);
    if(mode==='missing')return json({ok:true,storage_v1:{}});
    let m=structuredClone(manifest);
    if(mode==='foreign')m.front.storage.signed='https://evil.invalid'+signed;
    if(mode==='badcoord')m.front.pos=[1,2,9999,20];
    if(mode==='two')m.back={...m.front,pos:[2,3,20,30],enabled:false};
    if(mode==='null')m=null;
    return json({ok:true,storage_v1:action==='member'?{art:m}:{draft:m,published:m}});
   }
   assert.equal(u,base+signed);
   assert.equal(opts.credentials,'omit');assert.equal(opts.referrerPolicy,'no-referrer');
   if(mode==='expired')return json({error:'expired'},403);
   const bin=Buffer.from(bytes);if(mode==='corrupt')bin[10]^=255;
   return new Response(bin,{status:200});
  }};
 const context=vm.createContext(ctx);
 vm.runInContext([enabled,layerCheck,artCheck,helper].join('\n'),context);
 const r=await vm.runInContext('fetchJjackArt',context)(payload,{'Content-Type':'application/json'});
 const requests=calls.filter(x=>x.u.includes('/functions/v1/')),downloads=calls.filter(x=>x.u.includes('/object/sign/'));
 const count=n=>assert.equal(requests.length,n,name+' portal calls');
 const output=JSON.parse(JSON.stringify(r.d));
 if(mode==='denied'){count(1);assert.equal(output.ok,false);assert.equal(downloads.length,0);}
 else if(mode==='null'){count(1);assert.equal(output.art,null);assert.equal(downloads.length,0);}
 else if(action==='save'){count(1);assert.equal(JSON.parse(requests[0].opts.body).storage,undefined);assert.equal(downloads.length,0);assert.equal(output.revision,2);}
 else if(mode==='two'){count(1);assert.equal(downloads.length,1);assert.deepEqual(output.art.front,layer);assert.deepEqual(output.art.back,{...layer,pos:[2,3,20,30],enabled:false});}
 else if(action==='get'){count(1);assert.equal(downloads.length,1);assert.deepEqual(output.draft,art);assert.deepEqual(output.published,art);}
 else {assert.deepEqual(output.art,art);if(['corrupt','expired','foreign','missing','badcoord'].includes(mode)){count(2);assert.equal(JSON.parse(requests[1].opts.body).storage,undefined);}else count(1);if(['foreign','missing','legacy'].includes(mode))assert.equal(downloads.length,0);}
 assert.equal(Object.hasOwn(output,'storage_v1'),false);
 console.log(name+' passed');
}
(async()=>{for(const [n,m,a] of [['signed image','ok'],['legacy compatibility','legacy'],['expired signed URL','expired'],['checksum mismatch','corrupt'],['foreign URL','foreign'],['missing manifest key','missing'],['invalid coordinates','badcoord'],['two layers deduplicated','two'],['empty art','null'],['invalid session','denied'],['admin draft and published','ok','get'],['save remains legacy','legacy','save']])await run(n,m,a);console.log('12 storage regression cases passed')})().catch(e=>{console.error(e);process.exitCode=1});
