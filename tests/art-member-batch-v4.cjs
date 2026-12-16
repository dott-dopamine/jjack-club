const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),{createHash,webcrypto}=require('node:crypto'),{stripTypeScriptTypes}=require('node:module');
const make=(idx,rev=0)=>{
 const bytes=Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),Buffer.from('synthetic artwork '+idx)]);
 const path=createHash('sha256').update(bytes).digest('hex')+'.png',image='data:image/png;base64,'+bytes.toString('base64');
 const reference={version:3,files:{[path]:bytes.length},art:{front:{image:'storage:'+path,pos:[0,0,100+rev,100],enabled:true},back:null},legacy_hash:'a'.repeat(32),legacy_valid:true};
 return {id:'x'+idx,bytes,path,image,reference,raw:JSON.stringify(reference)};
};
const records=Array.from({length:8},(_,i)=>make(i)),token='a'.repeat(64);
const pause=ms=>new Promise(r=>setTimeout(r,ms));
function harness(source,opts={}){
 let handle,auth=0,storage=0,single=0,batch=0,concurrent=0,maxConcurrent=0;
 const data=new Map(records.map(r=>[r.id,r])),byPath=new Map(records.map(r=>[r.path,r]));
 function decode(ref,images){
  const r=JSON.parse(ref);const [p]=Object.keys(r.files);
  const record=byPath.get(p);if(!record||images[p]!==record.image||opts.failCodec===p)throw Error('bad image');
  return JSON.stringify({...r.art,front:{...r.art.front,image:images[p]}});
 }
 async function mockFetch(url,o){
  if(url.includes('/storage/')){
   const p=url.split('/').at(-1);storage++;maxConcurrent=Math.max(maxConcurrent,++concurrent);
   await pause(12);concurrent--;const r=byPath.get(p);
   return r?new Response(opts.failStorage===p?Buffer.alloc(r.bytes.length):r.bytes):new Response(null,{status:404});
  }
  const name=url.split('/').at(-1),body=JSON.parse(o.body);
  if(name==='jjack_art_member_batch_exact'||name==='jjack_honor_portal_exact'){
   auth++;if(body.p_token!==token)return Response.json({ok:false,code:'session_invalid'});
   return Response.json({ok:true,...(body.p_period?{period:body.p_period,month:'2026-12',categories:{}}:{}),art:Object.fromEntries((body.p_items||[...data.keys()]).filter(id=>data.has(id)||id==='builtin').map(id=>[id,id==='builtin'?null:data.get(id).raw]))});
  }
  if(name==='jjack_art_reference_v3_unpack_text'){
   single++;await pause(8);try{return Response.json(decode(body.p_ref_text,body.p_images))}catch{return new Response(null,{status:400})}
  }
  if(name==='jjack_art_reference_v3_unpack_batch'){
   batch++;assert.ok(body.p_entries.length<=8);await pause(8);if(opts.noBatch)return new Response(null,{status:404});
   return Response.json(body.p_entries.map(x=>{try{return decode(x.ref_text,x.images)}catch{return null}}));
  }
  throw Error('unexpected URL '+name);
 }
 const ctx={Deno:{env:{get:()=> 'https://fixture.invalid'},serve:f=>handle=f},fetch:mockFetch,Request,Response,AbortSignal,TextDecoder,TextEncoder,Uint8Array,crypto:webcrypto,btoa,console};
 vm.createContext(ctx);vm.runInContext(stripTypeScriptTypes(source),ctx);
 return {data,request:async (ids=records.map(r=>r.id),t=token,extra={})=>{const resp=await handle(new Request('https://fixture.invalid/fn',{method:'POST',body:JSON.stringify({token:t,items:ids,...extra})}));return {status:resp.status,data:await resp.json()}},stats:()=>({auth,storage,single,batch,maxConcurrent})};
}
(async()=>{
 const newer=fs.readFileSync(process.argv[2]||require('node:path').resolve(__dirname,'../supabase/functions/jjack-art-member-batch/index.ts'),'utf8');
 const oldSource=process.argv[3]?fs.readFileSync(process.argv[3],'utf8'):null;
 let oldResult;
 if(oldSource){const old=harness(oldSource);oldResult=await old.request();assert.deepEqual(old.stats(),{auth:1,storage:8,single:8,batch:0,maxConcurrent:4});}
 const h=harness(newer);const fresh=await h.request();assert.equal(fresh.status,200);assert.equal(Object.keys(fresh.data.art).length,8);assert.deepEqual(fresh.data.failed,[]);
 if(oldResult)assert.deepEqual(fresh.data.art,oldResult.data.art);
 assert.deepEqual(h.stats(),{auth:1,storage:8,single:0,batch:1,maxConcurrent:4});
 const warm=await h.request();assert.deepEqual(warm.data,fresh.data);assert.deepEqual(h.stats(),{auth:2,storage:8,single:0,batch:1,maxConcurrent:4});
 const invalid=await h.request(['x0'],'b'.repeat(64));assert.equal(invalid.status,401);assert.equal(h.stats().storage,8);assert.equal(h.stats().batch,1);
 h.data.set('x1',make(1,1));const edited=await h.request(['x1']);assert.equal(edited.data.art.x1.front.pos[2],101);assert.equal(h.stats().batch,2);
 const failure=harness(newer,{failCodec:records[2].path});const partial=await failure.request();assert.deepEqual(partial.data.failed,['x2']);assert.equal(Object.keys(partial.data.art).length,7);await failure.request(['x2']);assert.equal(failure.stats().storage,9);
 const storageFailure=harness(newer,{failStorage:records[3].path});const partial2=await storageFailure.request();assert.deepEqual(partial2.data.failed,['x3']);assert.equal(Object.keys(partial2.data.art).length,7);
 const fallback=harness(newer,{noBatch:true});const legacy=await fallback.request();assert.deepEqual(legacy.data.art,fresh.data.art);assert.deepEqual(fallback.stats(),{auth:1,storage:8,single:8,batch:1,maxConcurrent:4});
 const shared=harness(newer);const both=await Promise.all([shared.request(['x0','x1']),shared.request(['x1','x2'])]);assert.equal(both[0].data.art.x1.front.image,both[1].data.art.x1.front.image);assert.equal(shared.stats().auth,2);assert.equal(shared.stats().storage,3);
 const missing=harness(newer);const hidden=await missing.request(['not-visible','builtin']);assert.deepEqual(hidden.data.failed,['not-visible']);assert.equal(hidden.data.art.builtin,null);assert.equal(missing.stats().batch,0);assert.equal(missing.stats().storage,0);
 const compact=harness(newer);const ready=await compact.request(undefined,token,{known:{}});assert.equal(Object.keys(ready.data.versions).length,8);
 const reused=await compact.request(undefined,token,{known:ready.data.versions});assert.equal(Object.keys(reused.data.art).length,0);assert.equal(Object.keys(reused.data.reuse).length,8);assert.equal(compact.stats().auth,2);assert.equal(compact.stats().storage,8);
 compact.data.set('x1',make(1,1));const changed=await compact.request(['x1'],token,{known:ready.data.versions});assert.equal(changed.data.art.x1.front.pos[2],101);assert.notEqual(changed.data.versions.x1,ready.data.versions.x1);
 const noAuth=await compact.request(['x0'],'b'.repeat(64),{known:ready.data.versions});assert.equal(noAuth.status,401);assert.equal(noAuth.data.reuse,undefined);
 const hidden2=await compact.request(['not-visible'],token,{known:{'not-visible':'a'.repeat(64)}});assert.deepEqual(hidden2.data.failed,['not-visible']);assert.equal(Object.keys(hidden2.data.reuse).length,0);
 const honor=harness(fs.readFileSync(require('node:path').resolve(__dirname,'../supabase/functions/jjack-honor-portal/index.ts'),'utf8'));
 const header=await honor.request(undefined,token,{period:'monthly',summary:true});assert.equal(header.data.art_pending,true);assert.equal(Object.keys(header.data.art).length,0);assert.equal(honor.stats().storage,0);assert.equal(honor.stats().batch,0);assert.deepEqual(header.data.versions,ready.data.versions);
 const full=await honor.request(undefined,token,{period:'monthly',known:{x0:header.data.versions.x0}});assert.equal(Object.keys(full.data.art).length,7);assert.equal(full.data.reuse.x0,header.data.versions.x0);assert.equal(honor.stats().storage,7);assert.equal(honor.stats().batch,1);
 const onlyKnown=await honor.request(undefined,token,{period:'monthly',known:header.data.versions});assert.equal(Object.keys(onlyKnown.data.art).length,0);assert.equal(honor.stats().storage,7);
 const rankDenied=await honor.request(undefined,'b'.repeat(64),{period:'monthly',summary:true});assert.equal(rankDenied.status,401);assert.equal(rankDenied.data.versions,undefined);
 console.log('Verified summary without Storage reads; revision-matched reuse across authorized endpoints; changed art and invalid session isolation.');
 console.log(JSON.stringify({fresh:{...{auth:1,storage:8,single:0,batch:1,maxConcurrent:4}},warm:h.stats(),fallback:fallback.stats(),partialVerified:Object.keys(partial.data.art).length,concurrent:shared.stats(),passed:['exact old/new output (when baseline supplied)','authorization before cache','changed ref misses','codec row failure isolated','storage hash mismatch isolated','fallback with no repeat download','concurrent in-flight dedup','hidden and builtin no storage']},null,2));
})().catch(e=>{console.error(e);process.exit(1)});
