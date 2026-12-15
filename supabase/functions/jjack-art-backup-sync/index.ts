// Independent object copy within the same Supabase project. Never deletes or overwrites files.
const PRIMARY="jjack-art-private",BACKUP="jjack-art-backup-private";
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}});
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return reply({ok:false},405);
 const token=req.headers.get("x-jjack-backup");if(!token||!/^[a-f0-9]{64}$/.test(token))return reply({ok:false},403);
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)return reply({ok:false},503);
 const auth={apikey:key,Authorization:"Bearer "+key},storage=base+"/storage/v1";
 async function rpc(name:string,body:Record<string,unknown>){
  const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",headers:{...auth,"Content-Type":"application/json"},body:JSON.stringify(body),signal:AbortSignal.timeout(10000)});
  if(!r.ok)throw Error(r.status===403||r.status===401?"forbidden":"rpc_failed");return r.json();
 }
 type Part={path:string,bytes:number};
 const batch=async():Promise<Part[]>=>{const r=await rpc("jjack_art_backup_batch",{p_token:token});if(!Array.isArray(r))throw Error("invalid_batch");return r};
 const hash=async(bin:Uint8Array)=>Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bin))).map(x=>x.toString(16).padStart(2,"0")).join("");
 async function read(bucket:string,p:Part){
  const r=await fetch(storage+"/object/authenticated/"+bucket+"/"+p.path,{headers:auth,signal:AbortSignal.timeout(12000)});
  if(!r.ok||!r.body)throw Error("download_failed");
  const rd=r.body.getReader(),bytes=new Uint8Array(p.bytes);let offset=0;
  while(true){const {done,value}=await rd.read();if(done)break;if(offset+value.length>bytes.length){await rd.cancel();throw Error("length_mismatch")}bytes.set(value,offset);offset+=value.length}
  if(offset!==bytes.length||await hash(bytes)!==p.path.slice(0,64))throw Error("hash_mismatch");
  return bytes;
 }
 let verified=0,failed=0,code="";
 try{
  let parts=await batch();
  let b=await fetch(storage+"/bucket/"+BACKUP,{headers:auth,signal:AbortSignal.timeout(10000)});
  if(b.status===404||b.status===400){
   await fetch(storage+"/bucket",{method:"POST",headers:{...auth,"Content-Type":"application/json"},body:JSON.stringify({id:BACKUP,name:BACKUP,public:false,file_size_limit:210000,allowed_mime_types:["image/png","image/webp"]}),signal:AbortSignal.timeout(10000)});
   b=await fetch(storage+"/bucket/"+BACKUP,{headers:auth,signal:AbortSignal.timeout(10000)});
  }
  if(!b.ok||(await b.json()).public!==false)throw Error("backup_bucket_invalid");
  async function copy(p:Part){
   if(!/^[a-f0-9]{64}\.(png|webp)$/.test(p.path)||!Number.isInteger(p.bytes)||p.bytes<1||p.bytes>210000)throw Error("invalid_part");
   const bytes=await read(PRIMARY,p);
   const upload=await fetch(storage+"/object/"+BACKUP+"/"+p.path,{method:"POST",headers:{...auth,"Content-Type":"image/"+p.path.split(".")[1],"Cache-Control":"max-age=31536000","x-upsert":"false"},body:bytes,signal:AbortSignal.timeout(12000)});
   if(!upload.ok&&![400,409].includes(upload.status))throw Error("backup_upload_failed");
   const restored=await read(BACKUP,p);
   if(!restored.every((v,i)=>v===bytes[i]))throw Error("restore_mismatch");
   if(await rpc("jjack_art_backup_mark",{p_token:token,p_path:p.path,p_bytes:p.bytes})!==true)throw Error("mark_failed");
  }
  const start=Date.now();
  for(let round=0;round<7&&parts.length&&Date.now()-start<35000;round++){
   for(let i=0;i<parts.length;i+=6){
    const results=await Promise.allSettled(parts.slice(i,i+6).map(copy));
    for(const r of results){if(r.status==="fulfilled")verified++;else{failed++;code=r.reason instanceof Error?r.reason.message:"copy_failed"}}
    if(failed)break;
   }
   if(failed)break;
   parts=await batch();
  }
  return reply({ok:failed===0,verified,failed,code:code||null},failed?503:200);
 }catch(e){code=e instanceof Error?e.message:"unavailable";return reply({ok:false,verified,failed,code},code==="forbidden"?403:503)}
});
