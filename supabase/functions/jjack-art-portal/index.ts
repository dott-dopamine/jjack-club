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
 async function hydrateExact(refText:string){
  if(typeof refText!=="string"||refText.length>120000)throw Error("invalid_reference_text");
  const ref=JSON.parse(refText);
  if(!isRef(ref)||!ref.files||typeof ref.files!=="object"||Array.isArray(ref.files))throw Error("invalid_reference");
  const entries=Object.entries(ref.files);if(entries.length>2)throw Error("invalid_reference");
  const images=Object.fromEntries(await Promise.all(entries.map(async([path,n])=>[path,await download(path,n as number)])));
  const raw=await rpc("jjack_art_reference_v3_unpack_text",{p_ref_text:refText,p_images:images});
  if(typeof raw!=="string")throw Error("invalid_restore");
  const art=JSON.parse(raw);if(!art||typeof art!=="object"||Array.isArray(art))throw Error("invalid_restore");
  return art;
 }
 async function verifyLegacyExact(artText:string){
  const refText=await rpc("jjack_art_reference_v3_pack_text",{p_art_text:artText});
  return await hydrateExact(refText);
 }
 return {isRef,hydrate,verifyLegacy,hydrateExact,verifyLegacyExact};
}

Deno.serve(async(req:Request)=>{
const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"apikey, authorization, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"};
const send=(d:unknown,status=200)=>new Response(JSON.stringify(d),{status,headers});
if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
if(req.method!=="POST")return send({ok:false,code:"invalid"},405);
try{
const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),anon=Deno.env.get("SUPABASE_ANON_KEY");if(!url||!service||!anon)return send({ok:false,code:"unavailable"},503);
const reader=req.body?.getReader();if(!reader)return send({ok:false,code:"invalid"},400);
const decoder=new TextDecoder();let size=0,raw="";
while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>620000){await reader.cancel();return send({ok:false,code:"too_large"},413)}raw+=decoder.decode(value,{stream:true})}raw+=decoder.decode();
let x;try{x=JSON.parse(raw)}catch{return send({ok:false,code:"invalid"},400)}
if(!x||typeof x!=="object"||!["list","get","create","save","publish","sale","member","history","history_get"].includes(x.action))return send({ok:false,code:"invalid"},400);
if(x.action!=="list"&&(typeof x.item!=="string"||!(/^[A-Za-z0-9_-]{1,64}$/).test(x.item)))return send({ok:false,code:"invalid"},400);
let rpc:string,body:Record<string,unknown>;
if(x.action==="member"){
 if(typeof x.token!=="string"||!(/^[0-9a-f]{64}$/).test(x.token))return send({ok:false,code:"session_invalid"},401);
 rpc="jjack_art_member_exact";body={p_token:x.token,p_item:x.item};
}else{
 const auth=req.headers.get("authorization")||"";
 if(!/^Bearer [^\s]+$/i.test(auth))return send({ok:false,code:"unauthorized"},401);
 const u=await fetch(url+"/auth/v1/user",{headers:{apikey:anon,Authorization:auth}});
 if(!u.ok)return send({ok:false,code:"unauthorized"},401);
 const user=await u.json();if(typeof user.id!=="string")return send({ok:false,code:"unauthorized"},401);
 if(["save","publish","sale","history_get"].includes(x.action)&&(!Number.isSafeInteger(x.revision)||x.revision<0))return send({ok:false,code:"invalid"},400);
 if(x.action==="sale"&&typeof x.payload?.approved!=="boolean")return send({ok:false,code:"invalid"},400);
 if(x.action==="save"){
  for(const k of ["front","back"]){const layer=x.payload?.[k];if(layer==null)continue;
   const img=layer?.image;if(typeof img!=="string"||img.length>280000||!/^data:image\/(png|webp);base64,[A-Za-z0-9+/]+={0,2}$/.test(img))return send({ok:false,code:"invalid_art"},400);
   let bin;try{bin=atob(img.split(",")[1])}catch{return send({ok:false,code:"invalid_art"},400)}
   if(img.startsWith("data:image/png")?!(bin.startsWith("\x89PNG\r\n\x1a\n")):!(bin.startsWith("RIFF")&&bin.slice(8,12)==="WEBP"))return send({ok:false,code:"invalid_art"},400);
  }
  // Existing workshop save button: use the owner-only V3 writer for eligible new/V3 items.
  // Forward the original user JWT; the writer rechecks owner, revision, art and backup.
  const ready=await fetch(url+"/rest/v1/rpc/jjack_art_v3_controlled_ready",{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_actor:user.id,p_item:x.item,p_revision:x.revision}),signal:AbortSignal.timeout(8000)});
  if(!ready.ok)return send({ok:false,code:"unavailable"},503);
  const eligible=await ready.json();
  if(typeof eligible!=="boolean")return send({ok:false,code:"unavailable"},503);
  if(eligible){
   // Never fall back to a legacy write after a V3 request: the save may already have committed.
   try{
    const v3=await fetch(url+"/functions/v1/jjack-art-write-v3",{method:"POST",headers:{apikey:anon,Authorization:auth,"Content-Type":"application/json"},body:JSON.stringify({action:"save",storage_v3_write:true,test_only:false,commit_new:true,item:x.item,payload:x.payload,revision:x.revision}),signal:AbortSignal.timeout(90000)});
    const result=await v3.json();
    if(!result||typeof result.ok!=="boolean")return send({ok:false,code:"save_outcome_unknown"},503);
    return send(result,v3.status);
   }catch{return send({ok:false,code:"save_outcome_unknown"},503);}
  }
 }
 rpc=["get","history_get"].includes(x.action)?"jjack_art_admin_read_exact":"jjack_art_admin";body={p_actor:user.id,p_action:x.action,p_item:x.item??null,p_payload:["save","create","sale"].includes(x.action)?x.payload:null,p_revision:x.revision??null};
}
const r=await fetch(url+"/rest/v1/rpc/"+rpc,{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(body)});
if(!r.ok){const e=await r.json().catch(()=>({}));return send({ok:false,code:e.code==="42501"?"forbidden":"unavailable"},e.code==="42501"?403:503)}
const d=await r.json();
// A V3 response has already fetched and SHA-verified the actual bytes on the server.
// Do not sign the same files for a second browser download. Legacy-only reads keep the opt-in manifest.
let hydratedV3=false;
// Authorized read only. Legacy traffic stays unchanged unless it explicitly asks for a V3 audit.
if(d.ok&&["member","get","history_get"].includes(x.action)){
 const keys=x.action==="member"?["art"]:["draft","published"];
 const readerV3=artReferenceReader(url,service);
 let checked=0,auditFailed=false;
 for(const k of keys){
  if(d[k]==null)continue;
  try{
   const raw=d[k];if(typeof raw!=="string")throw Error("invalid exact art");
   const a=JSON.parse(raw);
   if(readerV3.isRef(a)){d[k]=await readerV3.hydrateExact(raw);hydratedV3=true;checked++;}
   else{
    d[k]=a;
    if(x.storage_v3===true){try{d[k]=await readerV3.verifyLegacyExact(raw);checked++;}catch{auditFailed=true;}}
   }
  }catch{return send({ok:false,code:"unavailable"},503)}
 }
 if(x.storage_v3===true){d.storage_v3_verified=!auditFailed&&checked>0;d.storage_v3_checked=auditFailed?0:checked;}
}

// Opt-in only: existing member and administrator clients keep their exact legacy JSON format.
if(d.ok&&x.storage===true&&!hydratedV3&&["member","get","history_get"].includes(x.action)){
 try{
  const keys=x.action==="member"?["art"]:["draft","published"],manifest:Record<string,unknown>={},signs=new Map<string,Promise<string>>();
  const sign=async(path:string)=>{
   const res=await fetch(url+"/storage/v1/object/sign/jjack-art-private/"+path,{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({expiresIn:90}),signal:AbortSignal.timeout(3000)});
   if(!res.ok)throw Error("sign_unavailable");
   const data=await res.json(),value=data.signedURL||data.signedUrl;
   if(typeof value!=="string")throw Error("sign_invalid");
   const full=new URL(value.startsWith("/object/sign/")?"/storage/v1"+value:value,url);
   if(full.origin!==new URL(url).origin||full.pathname!=="/storage/v1/object/sign/jjack-art-private/"+path||!full.searchParams.get("token"))throw Error("sign_invalid");
   return full.pathname+full.search;
  };
  for(const k of keys){
   if(d[k]==null){manifest[k]=d[k];continue}
   const a={...d[k]};
   await Promise.all(["front","back"].map(async part=>{
    if(!a[part])return;
    const layer={...a[part]},m=typeof layer.image==="string"?layer.image.match(/^data:image\/(png|webp);base64,([A-Za-z0-9+/]+={0,2})$/):null;
    if(!m)throw Error("legacy_image");
    const bin=Uint8Array.from(atob(m[2]),c=>c.charCodeAt(0));
    const digest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bin))).map(n=>n.toString(16).padStart(2,"0")).join("");
    const path=digest+"."+m[1];if(!signs.has(path))signs.set(path,sign(path));
    const signed=await signs.get(path);delete layer.image;layer.storage={path,signed,bytes:bin.length};a[part]=layer;
   }));
   manifest[k]=a;
  }
  // Only replace legacy fields if the complete manifest was signed successfully.
  for(const k of keys)delete d[k];d.storage_v1=manifest;
 }catch{/* New parts may not yet have been mirrored; retain the original data URIs. */}
}
return send(d,d.code==="closed"?503:d.code==="session_invalid"?401:200);
}catch{return send({ok:false,code:"unavailable"},503)}
});