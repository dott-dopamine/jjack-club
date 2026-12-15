// Private V3 read adapter. Call only after the existing authorized RPC succeeds.
// Never accept an image path or reference envelope directly from request input.
function artReferenceReader(base:string,service:string,bucket='jjack-art-private'){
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
   const r=await fetch(base+"/storage/v1/object/authenticated/"+bucket+"/"+path,{headers,signal:AbortSignal.timeout(8000)});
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
 return {isRef,hydrate,verifyLegacy,download};
}

const reply=(d:unknown,status=200)=>new Response(JSON.stringify(d),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return reply({ok:false},405);
 const token=req.headers.get("x-jjack-backup");if(!token||!/^[a-f0-9]{64}$/.test(token))return reply({ok:false},403);
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)return reply({ok:false},503);
 const auth={apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"};
 let stage="auth";
 try{
  const rpc=async(action:string,art:unknown=null)=>{
   const r=await fetch(base+"/rest/v1/rpc/jjack_art_v3_qa",{method:"POST",headers:auth,body:JSON.stringify({p_token:token,p_action:action,p_art:art}),signal:AbortSignal.timeout(12000)});
   if(!r.ok)throw Error(r.status===401||r.status===403?"forbidden":"qa_rpc_failed");return r.json();
  };
  const src=await rpc("source"),phase=(await req.json()).phase;
  const primary=artReferenceReader(base,key),backup=artReferenceReader(base,key,"jjack-art-backup-private");
  if(phase==="write"){
   stage="download";const image=await primary.download(src.path,src.bytes);
   if(await backup.download(src.path,src.bytes)!==image)throw Error("backup_mismatch");
   const art={front:{image,pos:[18,-7,120,67],enabled:true},back:null};
   stage="save";const s=await rpc("save",art);if(s.revision!==1)throw Error("save_failed");
   stage="read_draft";const d=await rpc("get");const restored=await primary.hydrate(d.draft);
   if(restored.front.image!==image||JSON.stringify(restored.front.pos)!==JSON.stringify(art.front.pos))throw Error("draft_mismatch");
   stage="publish";const p=await rpc("publish");if(p.revision!==2)throw Error("publish_failed");
  }else if(phase!=="read")throw Error("invalid_phase");
  stage="persisted_read";const row=await rpc("get");
  if(row.revision!==2||row.draft!==null||!row.published||row.history.length!==2)throw Error("revision_mismatch");
  const a=await primary.hydrate(row.published),b=await backup.hydrate(row.published);
  if(JSON.stringify(a)!==JSON.stringify(b))throw Error("backup_restore_mismatch");
  for(const h of row.history){
   const ref=h.draft||h.published;const old=await backup.hydrate(ref);
   if(JSON.stringify(old)!==JSON.stringify(a))throw Error("history_mismatch");
  }
  if(a.front.image!==await primary.download(src.path,src.bytes)||JSON.stringify(a.front.pos)!=="[18,-7,120,67]")throw Error("original_mismatch");
  return reply({ok:true,phase,revision:row.revision,history:row.history.length,primary_verified:true,backup_verified:true,original_bytes:row.original_bytes,reference_bytes:new TextEncoder().encode(JSON.stringify(row.published)).length});
 }catch(e){return reply({ok:false,stage,code:e instanceof Error?e.message:"unknown"},e instanceof Error&&e.message==="forbidden"?403:503)}
});
