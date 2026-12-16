// Private V3 read adapter. Call only after the existing authorized RPC succeeds.
// Never accept an image path or reference envelope directly from request input.
function artReferenceReader(base:string,service:string){
 const headers={apikey:service,Authorization:"Bearer "+service};
 const downloads=new Map<string,Promise<{image:string,bytes:number}>>();
 async function rpc(name:string,body:Record<string,unknown>){
  const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",headers:{...headers,"Content-Type":"application/json"},body:JSON.stringify(body),signal:AbortSignal.timeout(8000)});
  if(!r.ok)throw Error("codec_unavailable");
  return await r.json();
 }
 async function download(path:string,expected:number){
  if(!/^[a-f0-9]{64}\.(png|webp)$/.test(path)||!Number.isInteger(expected)||expected<1||expected>210000)throw Error("invalid_reference");
  if(!downloads.has(path))downloads.set(path,(async()=>{
   const r=await fetch(base+"/storage/v1/object/authenticated/jjack-art-private/"+path,{headers,signal:AbortSignal.timeout(8000)});
   if(!r.ok||!r.body)throw Error("storage_unavailable");
   const reader=r.body.getReader(),out=new Uint8Array(expected);let size=0;
   while(true){const {done,value}=await reader.read();if(done)break;
    if(size+value.length>expected){await reader.cancel();throw Error("size_mismatch")}
    out.set(value,size);size+=value.length;
   }
   if(size!==expected)throw Error("size_mismatch");
   const hash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",out))).map(n=>n.toString(16).padStart(2,"0")).join("");
   if(hash!==path.slice(0,64))throw Error("hash_mismatch");
   const ext=path.endsWith(".png")?"png":"webp";
   if(ext==="png"?!(out[0]===137&&out[1]===80&&out[2]===78&&out[3]===71&&out[4]===13&&out[5]===10&&out[6]===26&&out[7]===10):!(String.fromCharCode(...out.slice(0,4))==="RIFF"&&String.fromCharCode(...out.slice(8,12))==="WEBP"))throw Error("signature_mismatch");
   let raw="";for(let i=0;i<out.length;i+=8192)raw+=String.fromCharCode(...out.subarray(i,i+8192));
   return {image:"data:image/"+ext+";base64,"+btoa(raw),bytes:size};
  })());
  const result=await downloads.get(path)!;if(result.bytes!==expected)throw Error("size_mismatch");return result.image;
 }
 const isRef=(a:any)=>a!==null&&typeof a==="object"&&a.version===3;
 async function hydrate(ref:any){
  if(!isRef(ref)||!ref.files||typeof ref.files!=="object"||Array.isArray(ref.files))throw Error("invalid_reference");
  const entries=Object.entries(ref.files);if(entries.length>2)throw Error("invalid_reference");
  const images=Object.fromEntries(await Promise.all(entries.map(async([path,n])=>[path,await download(path,n as number)])));
  const restored=await rpc("jjack_art_reference_v3_unpack",{p_ref:ref,p_images:images});
  if(!restored||typeof restored!=="object"||Array.isArray(restored))throw Error("invalid_restore");
  return restored;
 }
 async function verifyLegacy(art:any){
  const ref=await rpc("jjack_art_reference_v3_pack",{p_art:art});
  return await hydrate(ref);
 }
 // The source text must be supplied only by an authorized server read, never the client.
 async function prepareExact(refText:string){
  if(typeof refText!=="string"||refText.length>120000)throw Error("invalid_reference_text");
  const ref=JSON.parse(refText);
  if(!isRef(ref)||!ref.files||typeof ref.files!=="object"||Array.isArray(ref.files))throw Error("invalid_reference");
  const entries=Object.entries(ref.files);if(entries.length>2)throw Error("invalid_reference");
  return Object.fromEntries(await Promise.all(entries.map(async([path,n])=>[path,await download(path,n as number)])));
 }
 function parseExact(raw:unknown){
  if(typeof raw!=="string")throw Error("invalid_restore");
  const art=JSON.parse(raw);if(!art||typeof art!=="object"||Array.isArray(art))throw Error("invalid_restore");
  return art;
 }
 async function hydrateExact(refText:string){
  const images=await prepareExact(refText);
  return parseExact(await rpc("jjack_art_reference_v3_unpack_text",{p_ref_text:refText,p_images:images}));
 }
 type ExactJob={refText:string,resolve:(art:any)=>void,reject:(reason:unknown)=>void};
 const queued:ExactJob[]=[];
 function queueExact(refText:string){
  return new Promise<any>((resolve,reject)=>queued.push({refText,resolve,reject}));
 }
 async function flushExact(){
  const jobs=queued.splice(0),ready:{job:ExactJob,images:Record<string,string>}[]=[];
  // Same maximum of four concurrently preparing items as v3. Only the codec HTTP calls are combined.
  for(let i=0;i<jobs.length;i+=4)await Promise.all(jobs.slice(i,i+4).map(async job=>{
   try{ready.push({job,images:await prepareExact(job.refText)})}catch(e){job.reject(e)}
  }));
  if(!ready.length)return;
  let result:unknown;
  try{
   result=await rpc("jjack_art_reference_v3_unpack_batch",{p_entries:ready.map(({job,images})=>({ref_text:job.refText,images}))});
   if(!Array.isArray(result)||result.length!==ready.length)throw Error("invalid_batch_restore");
  }catch{
   // Rollout/transport fallback uses the exact same codec and already verified bytes.
   // No extra Storage download; preserve the existing per-item failure semantics.
   for(let i=0;i<ready.length;i+=4)await Promise.all(ready.slice(i,i+4).map(async({job,images})=>{
    try{job.resolve(parseExact(await rpc("jjack_art_reference_v3_unpack_text",{p_ref_text:job.refText,p_images:images})))}catch(e){job.reject(e)}
   }));
   return;
  }
  const rows=result as unknown[];
  ready.forEach(({job},i)=>{try{job.resolve(parseExact(rows[i]))}catch(e){job.reject(e)}});
 }
 async function verifyLegacyExact(artText:string){
  const refText=await rpc("jjack_art_reference_v3_pack_text",{p_art_text:artText});
  return await hydrateExact(refText);
 }
 return {isRef,hydrate,verifyLegacy,hydrateExact,verifyLegacyExact,queueExact,flushExact};
}

// Verified, content-addressed V3 art only. The per-request authorized RPC must
// succeed BEFORE this cache is consulted; exact ref text keys include the full
// published metadata, so a new revision or visibility change cannot reuse stale art.
// Bounded warm-isolate cache, never stored in the client or exposed as a public URL.
const V3_CACHE_TTL=60_000,V3_CACHE_MAX_CHARS=4_000_000,V3_CACHE_MAX_ENTRIES=64,V3_MAX_INFLIGHT=32;
const v3Cache=new Map<string,{art:any,expires:number,chars:number}>();
const v3Inflight=new Map<string,Promise<any>>();
let v3CacheChars=0;
function evictV3(key:string){
 const old=v3Cache.get(key);if(old){v3Cache.delete(key);v3CacheChars-=old.chars;}
}
function cacheV3(key:string,art:any){
 const chars=key.length+JSON.stringify(art).length;
 if(chars>V3_CACHE_MAX_CHARS)return;
 const now=Date.now();
 for(const [k,v] of v3Cache)if(v.expires<=now)evictV3(k);
 evictV3(key);
 while(v3Cache.size>=V3_CACHE_MAX_ENTRIES||v3CacheChars+chars>V3_CACHE_MAX_CHARS){
  const first=v3Cache.keys().next();if(first.done)break;evictV3(first.value);
 }
 v3Cache.set(key,{art,expires:now+V3_CACHE_TTL,chars});v3CacheChars+=chars;
}
async function readVerifiedV3(refText:string,read:()=>Promise<any>){
 if(typeof refText!=="string"||refText.length>120000)throw Error("invalid_reference_text");
 const hit=v3Cache.get(refText);
 if(hit&&hit.expires>Date.now()){
  // Maintain LRU ordering without extending the original expiration.
  v3Cache.delete(refText);v3Cache.set(refText,hit);return hit.art;
 }
 if(hit)evictV3(refText);
 const pending=v3Inflight.get(refText);if(pending)return pending;
 if(v3Inflight.size>=V3_MAX_INFLIGHT)return read();
 // Cache only successful complete reads (including database codec integrity checks).
 const work=read().then(art=>{cacheV3(refText,art);return art});
 v3Inflight.set(refText,work);
 try{return await work}finally{if(v3Inflight.get(refText)===work)v3Inflight.delete(refText)}
}

// Revision fingerprints are computed only from the existing authorized RPC result.
async function artVersion(raw:unknown){
 if(raw!==null&&typeof raw!=="string")throw Error("invalid exact art");
 return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(raw===null?"null":raw)))).map(n=>n.toString(16).padStart(2,"0")).join("");
}
function validKnown(x:any,limit:number){
 if(x===undefined)return true;
 return !!x&&typeof x==="object"&&!Array.isArray(x)&&Object.keys(x).length<=limit&&Object.entries(x).every(([id,v])=>/^[A-Za-z0-9_-]{1,64}$/.test(id)&&typeof v==="string"&&/^[a-f0-9]{64}$/.test(v));
}

Deno.serve(async(req:Request)=>{
const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"apikey, authorization, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"};
const send=(d:unknown,status=200)=>new Response(JSON.stringify(d),{status,headers});
if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
if(req.method!=="POST")return send({ok:false,code:"invalid"},405);
try{
const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
if(!url||!service)return send({ok:false,code:"unavailable"},503);
const reader=req.body?.getReader();if(!reader)return send({ok:false,code:"invalid"},400);
const decoder=new TextDecoder();let raw="",size=0;
while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>12000){await reader.cancel();return send({ok:false,code:"invalid"},413)}raw+=decoder.decode(value,{stream:true})}raw+=decoder.decode();
let x;try{x=JSON.parse(raw)}catch{return send({ok:false,code:"invalid"},400)}
if(!x||!["monthly","all","history"].includes(x.period))return send({ok:false,code:"invalid"},400);
if(!validKnown(x.known,64)||(x.summary!==undefined&&typeof x.summary!=="boolean"))return send({ok:false,code:"invalid"},400);
if(typeof x.token!=="string"||!(/^[0-9a-f]{64}$/).test(x.token))return send({ok:false,code:"session_invalid"},401);
const history=x.period==="history";
const r=await fetch(url+"/rest/v1/rpc/"+(history?"jjack_honor_history":"jjack_honor_portal_exact"),{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(history?{p_token:x.token}:{p_token:x.token,p_period:x.period})});
if(!r.ok)return send({ok:false,code:"unavailable"},503);
const d=await r.json();
// The same authorized ranking query supplies both summary and full responses.
if(d.ok&&!history&&d.art&&typeof d.art==="object"&&!Array.isArray(d.art)){
 const readerV3=artReferenceReader(url,service),entries=Object.entries(d.art);
 const compact=x.summary===true||x.known!==undefined,versions=Object.create(null),reuse=Object.create(null);
 let checked=0,auditFailed=false;
 try{
  if(compact)await Promise.all(entries.map(async([id,raw])=>{versions[id]=await artVersion(raw);}));
  // No Storage download or codec call on the summary path.
  if(x.summary===true&&x.storage_v3!==true){d.art={};d.versions=versions;d.art_pending=true;return send(d);}
  // Codec batch is capped at eight. Reuse is allowed only after authorization
  // and exact revision equality; audits always check the underlying bytes.
  const art=Object.create(null);
  for(let i=0;i<entries.length;i+=8){
   let failed=false;
   const work=entries.slice(i,i+8).map(([id,raw])=>(async()=>{
    if(compact&&x.storage_v3!==true&&x.known&&Object.hasOwn(x.known,id)&&x.known[id]===versions[id]){reuse[id]=versions[id];return;}
    if(raw===null){art[id]=null;return;}
    if(typeof raw!=="string")throw Error("invalid exact art");
    const value=JSON.parse(raw);
    if(readerV3.isRef(value)){art[id]=await (x.storage_v3===true?readerV3.queueExact(raw):readVerifiedV3(raw,()=>readerV3.queueExact(raw)));checked++;return;}
    if(x.storage_v3===true){try{art[id]=await readerV3.verifyLegacyExact(raw);checked++;return;}catch{auditFailed=true;}}
    art[id]=value;
   })().catch(()=>{failed=true;}));
   await readerV3.flushExact();
   await Promise.all(work);if(failed)throw Error("art_restore_failed");
  }
  d.art=art;
 }catch{return send({ok:false,code:"unavailable"},503)}
 if(compact){d.versions=versions;d.reuse=reuse;}
 if(x.storage_v3===true){d.storage_v3_verified=!auditFailed&&checked>0;d.storage_v3_checked=auditFailed?0:checked;}
}
return send(d,d.code==="closed"?503:d.code==="session_invalid"?401:200);
}catch{return send({ok:false,code:"unavailable"},503)}
});