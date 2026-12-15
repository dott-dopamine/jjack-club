// Art-only portable archive, restored solely from private backup objects.
const reply=(d:unknown,status=200)=>new Response(JSON.stringify(d),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
const encoder=new TextEncoder();
const hash=async(b:Uint8Array)=>Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",b))).map(n=>n.toString(16).padStart(2,"0")).join("");
function tarEntry(name:string,data:Uint8Array){
 const header=new Uint8Array(512);
 const put=(v:string,at:number,len:number)=>{const b=encoder.encode(v);if(b.length>len)throw Error("tar_field");header.set(b,at)};
 const oct=(v:number,len:number)=>v.toString(8).padStart(len-1,"0")+"\0";
 put(name,0,100);put(oct(420,8),100,8);put(oct(0,8),108,8);put(oct(0,8),116,8);put(oct(data.length,12),124,12);put(oct(0,12),136,12);put("        ",148,8);put("0",156,1);put("ustar\0",257,6);put("00",263,2);
 put(header.reduce((s,v)=>s+v,0).toString(8).padStart(6,"0")+"\0 ",148,8);
 return [header,data,new Uint8Array((512-data.length%512)%512)];
}
const concat=(parts:Uint8Array[])=>{const out=new Uint8Array(parts.reduce((n,p)=>n+p.length,0));let off=0;for(const p of parts){out.set(p,off);off+=p.length}return out};
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return reply({ok:false},405);
 const token=req.headers.get("x-jjack-backup");if(!token||!/^[a-f0-9]{64}$/.test(token))return reply({ok:false},403);
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)return reply({ok:false},503);
 const auth={apikey:key,Authorization:"Bearer "+key},storage=base+"/storage/v1";
 const rpc=async(name:string,body:Record<string,unknown>)=>{
  const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",headers:{...auth,"Content-Type":"application/json"},body:JSON.stringify(body),signal:AbortSignal.timeout(15000)});
  if(!r.ok)throw Error(r.status===401||r.status===403?"forbidden":"rpc_failed");return r.json();
 };
 let stage="manifest";
 try{
  const rawManifest=await rpc("jjack_art_backup_manifest_text",{p_token:token});
  if(typeof rawManifest!=="string"||encoder.encode(rawManifest).length>1500000)throw Error("manifest_text_invalid");
  const m=JSON.parse(rawManifest);
  if(m.format!=="jjack-art-backup-v3"||!Array.isArray(m.files)||!Array.isArray(m.current)||!Array.isArray(m.history)||m.files.length>500)throw Error("invalid_manifest");
  const total=m.files.reduce((n:number,p:any)=>n+p.bytes,0);if(!Number.isFinite(total)||total>16000000)throw Error("archive_limit");
  const data=new Map<string,Uint8Array>();
  stage="backup_read";
  for(let i=0;i<m.files.length;i+=8)await Promise.all(m.files.slice(i,i+8).map(async(p:any)=>{
   if(!/^[a-f0-9]{64}\.(png|webp)$/.test(p.path)||!Number.isInteger(p.bytes)||p.bytes<1||p.bytes>210000)throw Error("invalid_path");
   const r=await fetch(storage+"/object/authenticated/jjack-art-backup-private/"+p.path,{headers:auth,signal:AbortSignal.timeout(12000)});
   if(!r.ok||!r.body)throw Error("backup_read_failed");
   const rd=r.body.getReader(),b=new Uint8Array(p.bytes);let off=0;
   while(true){const {done,value}=await rd.read();if(done)break;if(off+value.length>b.length){await rd.cancel();throw Error("size_mismatch")}b.set(value,off);off+=value.length}
   if(off!==b.length||await hash(b)!==p.path.slice(0,64))throw Error("hash_mismatch");
   data.set(p.path,b);
  }));
  stage="restore";
  const refs=[...m.current,...m.history].flatMap((r:any)=>[r.draft,r.published]).filter(Boolean);
  for(const ref of refs){if(ref.version!==3||!ref.files||typeof ref.files!=="object")throw Error("invalid_ref");for(const [path,bytes] of Object.entries(ref.files)){if(data.get(path)?.length!==bytes)throw Error("missing_ref")}}
  const asImage=(p:string)=>{const b=data.get(p);if(!b)throw Error("missing_file");let raw="";for(let i=0;i<b.length;i+=8192)raw+=String.fromCharCode(...b.subarray(i,i+8192));return "data:image/"+p.split(".")[1]+";base64,"+btoa(raw)};
  async function verify(ref:any){const images=Object.fromEntries(Object.keys(ref.files).map(p=>[p,asImage(p)]));const a=await rpc("jjack_art_reference_v3_unpack",{p_ref:ref,p_images:images});if(!a||typeof a!=="object")throw Error("restore_failed")}
  const sample=refs.find((r:any)=>r.art?.front&&r.art?.back)||refs[0];if(!sample)throw Error("missing_sample");
  const checked=await rpc("jjack_art_backup_verify_text_batch",{p_token:token,p_manifest:rawManifest,p_indices:[refs.indexOf(sample)],p_images:Object.fromEntries(Object.keys(sample.files).map(p=>[p,asImage(p)]))});if(!checked.ok||checked.checked!==1)throw Error("restore_failed");
  const only=m.files.find((p:any)=>p.storage_only);if(only){const art={front:{image:asImage(only.path),pos:[18,-7,120,67],enabled:true},back:null};const ref=await rpc("jjack_art_reference_v3_pack",{p_art:art});await verify(ref)}
  stage="archive";
  // The archive retains exact PostgreSQL numeric representations; never stringify parsed manifest.
  const entries:Uint8Array[][]=[tarEntry("manifest.json",encoder.encode(rawManifest)),tarEntry("README.txt",encoder.encode("JJACK CLUB ART BACKUP V3\nAll image names contain their SHA-256 digest. manifest.json stores current and historical art references, coordinates and revisions. This archive excludes member and economy data. Restore through a reviewed migration; do not overwrite production directly.\n"))];
  for(const p of m.files)entries.push(tarEntry("images/"+p.path,data.get(p.path)!));
  const tar=concat([...entries.flat(),new Uint8Array(1024)]);
  const archive=new Uint8Array(await new Response(new Blob([tar]).stream().pipeThrough(new CompressionStream("gzip"))).arrayBuffer());
  const unzipped=new Uint8Array(await new Response(new Blob([archive]).stream().pipeThrough(new DecompressionStream("gzip"))).arrayBuffer());
  if(unzipped.length!==tar.length||await hash(unzipped)!==await hash(tar))throw Error("archive_roundtrip");
  const digest=await hash(archive),bucket="jjack-art-export-private",path="art-v3-"+digest+".tar.gz";
  stage="store_archive";
  let b=await fetch(storage+"/bucket/"+bucket,{headers:auth,signal:AbortSignal.timeout(10000)});
  if(b.status===404||b.status===400){await fetch(storage+"/bucket",{method:"POST",headers:{...auth,"Content-Type":"application/json"},body:JSON.stringify({id:bucket,name:bucket,public:false,file_size_limit:20000000,allowed_mime_types:["application/gzip"]}),signal:AbortSignal.timeout(10000)});b=await fetch(storage+"/bucket/"+bucket,{headers:auth,signal:AbortSignal.timeout(10000)})}
  if(!b.ok||(await b.json()).public!==false)throw Error("archive_bucket_invalid");
  const up=await fetch(storage+"/object/"+bucket+"/"+path,{method:"POST",headers:{...auth,"Content-Type":"application/gzip","x-upsert":"false"},body:archive,signal:AbortSignal.timeout(15000)});
  if(!up.ok&&![400,409].includes(up.status))throw Error("archive_upload_failed");
  const read=await fetch(storage+"/object/authenticated/"+bucket+"/"+path,{headers:auth,signal:AbortSignal.timeout(15000)});
  if(!read.ok)throw Error("archive_read_failed");const restored=new Uint8Array(await read.arrayBuffer());
  if(restored.length!==archive.length||await hash(restored)!==digest)throw Error("archive_hash_mismatch");
  return reply({ok:true,bucket,path,sha256:digest,bytes:archive.length,files:data.size,current:m.current.length,history:m.history.length,references:refs.length,storage_only_verified:!!only});
 }catch(e){return reply({ok:false,stage,code:e instanceof Error?e.message:"unknown"},e instanceof Error&&e.message==="forbidden"?403:503)}
});
