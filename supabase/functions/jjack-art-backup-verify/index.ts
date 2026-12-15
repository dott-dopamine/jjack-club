// Read-only restore drill from the portable archive itself (not the primary images).
const reply=(d:unknown,status=200)=>new Response(JSON.stringify(d),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
const digest=async(a:Uint8Array)=>Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",a))).map(v=>v.toString(16).padStart(2,"0")).join("");
async function bounded(stream:ReadableStream<Uint8Array>,limit:number){
 const rd=stream.getReader(),parts:Uint8Array[]=[];let size=0;
 while(true){const {done,value}=await rd.read();if(done)break;size+=value.length;if(size>limit){await rd.cancel();throw Error("size_limit")}parts.push(value)}
 const out=new Uint8Array(size);let off=0;for(const p of parts){out.set(p,off);off+=p.length}return out;
}
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return reply({ok:false},405);
 const token=req.headers.get("x-jjack-backup");if(!token||!/^[a-f0-9]{64}$/.test(token))return reply({ok:false},403);
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)return reply({ok:false},503);
 const auth={apikey:key,Authorization:"Bearer "+key};let stage="authorize";
 try{
  const rpc=async(name:string,body:unknown)=>{
   const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",headers:{...auth,"Content-Type":"application/json"},body:JSON.stringify(body),signal:AbortSignal.timeout(15000)});
   if(!r.ok)throw Error(r.status===403||r.status===401?"forbidden":"rpc_failed");return r.json();
  };
  const live=await rpc("jjack_art_backup_manifest",{p_token:token});
  const body=await req.json(),path=body?.path;
  if(typeof path!=="string"||!/^art-v3-[a-f0-9]{64}\.tar\.gz$/.test(path))return reply({ok:false,code:"invalid"},400);
  stage="archive_download";
  const r=await fetch(base+"/storage/v1/object/authenticated/jjack-art-export-private/"+path,{headers:auth,signal:AbortSignal.timeout(20000)});
  if(!r.ok||!r.body)throw Error("archive_unavailable");
  const compressed=await bounded(r.body,20000000);
  if(await digest(compressed)!==path.slice(7,71))throw Error("archive_hash");
  const tar=await bounded(new Blob([compressed]).stream().pipeThrough(new DecompressionStream("gzip")),22000000);
  stage="archive_parse";
  const decoder=new TextDecoder("utf-8",{fatal:true}),entries=new Map<string,Uint8Array>();
  const field=(h:Uint8Array,a:number,b:number)=>decoder.decode(h.subarray(a,b)).split("\0")[0].trim();
  let off=0,terminated=false;
  while(off+512<=tar.length){
   const h=tar.subarray(off,off+512);off+=512;
   if(h.every(v=>v===0)){if(off+512>tar.length||!tar.subarray(off).every(v=>v===0))throw Error("tar_end");terminated=true;break;}
   const name=field(h,0,100),n=field(h,124,136),check=field(h,148,156);
   if(!/^[0-7]+$/.test(n)||! /^[0-7]+$/.test(check)||field(h,257,263)!=="ustar"||h[156]!==48)throw Error("tar_header");
   let sum=0;for(let i=0;i<512;i++)sum+=i>=148&&i<156?32:h[i];
   if(sum!==parseInt(check,8))throw Error("tar_checksum");
   const size=parseInt(n,8);
   if(!/^(manifest\.json|README\.txt|images\/[a-f0-9]{64}\.(png|webp))$/.test(name)||entries.has(name)||size<1||size>2000000||off+size>tar.length||entries.size>=502)throw Error("tar_entry");
   entries.set(name,tar.subarray(off,off+size));off+=Math.ceil(size/512)*512;
  }
  if(!terminated||!entries.has("manifest.json")||!entries.has("README.txt"))throw Error("tar_incomplete");
  const m=JSON.parse(decoder.decode(entries.get("manifest.json")));
  if(m.format!=="jjack-art-backup-v3"||!Array.isArray(m.files)||!Array.isArray(m.current)||!Array.isArray(m.history)||m.files.length>500||entries.size!==m.files.length+2)throw Error("manifest_invalid");
  stage="file_verify";
  const images=new Map<string,string>();
  for(const p of m.files){
   if(!/^[a-f0-9]{64}\.(png|webp)$/.test(p.path)||!Number.isInteger(p.bytes)||p.bytes<1||p.bytes>210000||images.has(p.path))throw Error("file_invalid");
   const bytes=entries.get("images/"+p.path);
   if(!bytes||bytes.length!==p.bytes||await digest(bytes)!==p.path.slice(0,64))throw Error("image_hash");
   let raw="";for(let i=0;i<bytes.length;i+=8192)raw+=String.fromCharCode(...bytes.subarray(i,i+8192));
   images.set(p.path,"data:image/"+p.path.split(".")[1]+";base64,"+btoa(raw));
  }
  stage="restore";
  const refs=[...m.current,...m.history].flatMap((a:any)=>[a.draft,a.published]).filter(Boolean);
  if(!refs.length||refs.length>2000)throw Error("ref_count");
  let batch:any[]=[],keys=new Set<string>(),size=0,checked=0,original=0,compact=0;
  const flush=async()=>{
   if(!batch.length)return;
   const result=await rpc("jjack_art_backup_verify_batch",{p_token:token,p_refs:batch,p_images:Object.fromEntries([...keys].map(k=>[k,images.get(k)]))});
   if(!result.ok||result.checked!==batch.length)throw Error("restore_count");
   checked+=result.checked;original+=result.original_bytes;compact+=result.compact_bytes;batch=[];keys=new Set();size=0;
  };
  for(const ref of refs){
   if(ref.version!==3||!ref.files||typeof ref.files!=="object"||Array.isArray(ref.files)||Object.keys(ref.files).length>2)throw Error("ref_invalid");
   const paths=Object.keys(ref.files);
   if(paths.some(p=>!images.has(p)))throw Error("ref_missing");
   const extra=paths.filter(p=>!keys.has(p)).reduce((n,p)=>n+images.get(p)!.length+100,0);
   if(batch.length>=12||size+extra>1400000)await flush();
   for(const p of paths)if(!keys.has(p)){keys.add(p);size+=images.get(p)!.length+100}
   batch.push(ref);
  }
  await flush();
  // Canonical comparison avoids JSON property ordering and manifest timestamp differences.
  const canonical=(v:any):string=>v===null||typeof v!=="object"?JSON.stringify(v):Array.isArray(v)?"["+v.map(canonical).join(",")+"]":"{"+Object.keys(v).sort().map(k=>JSON.stringify(k)+":"+canonical(v[k])).join(",")+"}";
  const same=["files","current","history"].every(k=>canonical(m[k])===canonical(live[k]));
  return reply({ok:true,files:images.size,current:m.current.length,history:m.history.length,references:checked,original_bytes:original,reference_bytes:compact,matches_current_manifest:same,archive_bytes:compressed.length,sha256:path.slice(7,71)});
 }catch(e){return reply({ok:false,stage,code:e instanceof Error?e.message:"unknown"},e instanceof Error&&e.message==="forbidden"?403:503)}
});