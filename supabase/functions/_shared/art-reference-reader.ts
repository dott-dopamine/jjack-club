// Private V3 read adapter. Call only after the existing authorized RPC succeeds.
// Never accept an image path or reference envelope directly from request input.
export function artReferenceReader(base:string,service:string){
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
