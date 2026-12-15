// Private, additive image mirror; PostgreSQL originals remain authoritative during migration.
const BUCKET="jjack-art-private";
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}});
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return reply({ok:false},405);
 const token=req.headers.get("x-jjack-worker");
 if(!token||!/^[a-f0-9]{64}$/.test(token))return reply({ok:false},403);
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!base||!key)return reply({ok:false},503);
 const auth={apikey:key,Authorization:"Bearer "+key};
 const rpc=async(name:string,body:Record<string,unknown>)=>fetch(base+"/rest/v1/rpc/"+name,{method:"POST",headers:{...auth,"Content-Type":"application/json"},body:JSON.stringify(body),signal:AbortSignal.timeout(15000)});
 type Part={path:string,image:string,bytes:number};
 async function batch():Promise<Part[]>{
  const r=await rpc("jjack_art_storage_batch",{p_token:token});
  if(!r.ok)throw new Error(r.status===403||r.status===401?"forbidden":"batch_failed");
  const d=await r.json();if(!Array.isArray(d))throw new Error("batch_invalid");return d;
 }
 let parts:Part[];try{parts=await batch()}catch(e){return reply({ok:false,code:e instanceof Error?e.message:"batch_failed"},e instanceof Error&&e.message==="forbidden"?403:503)}
 const storage=base+"/storage/v1";
 let count=0,failed=0;
 try{
  let b=await fetch(storage+"/bucket/"+BUCKET,{headers:auth,signal:AbortSignal.timeout(10000)});
  if(b.status===404||b.status===400){
   await fetch(storage+"/bucket",{method:"POST",headers:{...auth,"Content-Type":"application/json"},body:JSON.stringify({id:BUCKET,name:BUCKET,public:false,file_size_limit:210000,allowed_mime_types:["image/png","image/webp"]}),signal:AbortSignal.timeout(10000)});
   b=await fetch(storage+"/bucket/"+BUCKET,{headers:auth,signal:AbortSignal.timeout(10000)});
  }
  if(!b.ok)throw new Error("bucket_unavailable");
  const info=await b.json();if(info.public!==false)throw new Error("bucket_not_private");
  const hash=async(bin:Uint8Array)=>Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bin))).map(x=>x.toString(16).padStart(2,"0")).join("");
  async function copy(p:Part){
   if(!/^[a-f0-9]{64}\.(png|webp)$/.test(p.path)||typeof p.image!=="string")throw new Error("invalid_source");
   const ext=p.path.split(".")[1],mime="image/"+ext,match=p.image.match(/^data:image\/(png|webp);base64,([A-Za-z0-9+/]+={0,2})$/);
   if(!match||match[1]!==ext)throw new Error("invalid_source");
   const bin=Uint8Array.from(atob(match[2]),c=>c.charCodeAt(0));
   if(bin.length!==p.bytes||bin.length>210000||await hash(bin)!==p.path.split(".")[0])throw new Error("source_hash");
   if(ext==="png"?!(bin[0]===137&&bin[1]===80&&bin[2]===78&&bin[3]===71&&bin[4]===13&&bin[5]===10&&bin[6]===26&&bin[7]===10):!(String.fromCharCode(...bin.slice(0,4))==="RIFF"&&String.fromCharCode(...bin.slice(8,12))==="WEBP"))throw new Error("invalid_signature");
   const path=BUCKET+"/"+p.path;
   const upload=await fetch(storage+"/object/"+path,{method:"POST",headers:{...auth,"Content-Type":mime,"Cache-Control":"max-age=31536000","x-upsert":"false"},body:bin,signal:AbortSignal.timeout(12000)});
   if(!upload.ok&&![400,409].includes(upload.status))throw new Error("upload_failed");
   const read=await fetch(storage+"/object/authenticated/"+path,{headers:auth,signal:AbortSignal.timeout(12000)});
   if(!read.ok)throw new Error("readback_failed");
   const data=new Uint8Array(await read.arrayBuffer());
   if(data.length!==p.bytes||await hash(data)!==p.path.split(".")[0])throw new Error("readback_hash");
   const marked=await rpc("jjack_art_storage_mark",{p_token:token,p_path:p.path,p_bytes:p.bytes});
   if(!marked.ok||await marked.json()!==true)throw new Error("mark_failed");
  }
  const started=Date.now();let errorCode="";
  for(let round=0;round<7&&parts.length&&Date.now()-started<40000;round++){
   for(let i=0;i<parts.length;i+=6){
    const results=await Promise.allSettled(parts.slice(i,i+6).map(copy));
    for(const r of results){if(r.status==="fulfilled")count++;else{failed++;errorCode=r.reason instanceof Error?r.reason.message:"copy_failed";}}
   }
   if(failed)break;
   parts=await batch();
  }
  return reply({ok:failed===0,verified:count,failed,code:errorCode||null},failed?503:200);
 }catch(e){return reply({ok:false,verified:count,failed,code:e instanceof Error?e.message:"unavailable"},503)}
});
