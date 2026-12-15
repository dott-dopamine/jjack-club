// Standalone owner-only compact image writer. Never serves member reads.
// Existing read API and existing frontend remain unchanged.
Deno.serve(async(req:Request)=>{
 const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"apikey, authorization, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"};
 const id=crypto.randomUUID(),send=(d:Record<string,unknown>,status=200)=>new Response(JSON.stringify({...d,request_id:id}),{status,headers});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return send({ok:false,code:"invalid"},405);
 let stage="config",upstream=0;
 try{
  const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),anon=Deno.env.get("SUPABASE_ANON_KEY");
  if(!url||!service||!anon)throw Error("config");
  stage="auth";
  const auth=req.headers.get("authorization")||"";
  if(!/^Bearer [^\s]+$/i.test(auth))return send({ok:false,code:"unauthorized"},401);
  const u=await fetch(url+"/auth/v1/user",{headers:{apikey:anon,Authorization:auth},signal:AbortSignal.timeout(8000)});
  upstream=u.status;
  if(!u.ok)return send({ok:false,code:u.status>=500?"auth_unavailable":"unauthorized"},u.status>=500?503:401);
  const user=await u.json();
  if(typeof user.id!=="string")return send({ok:false,code:"unauthorized"},401);
  stage="body";upstream=0;
  const reader=req.body?.getReader();if(!reader)return send({ok:false,code:"invalid"},400);
  const decoder=new TextDecoder();let raw="",size=0;
  while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>620000){await reader.cancel();return send({ok:false,code:"too_large"},413)}raw+=decoder.decode(value,{stream:true})}raw+=decoder.decode();
  let x;try{x=JSON.parse(raw)}catch{return send({ok:false,code:"invalid"},400)}
  if(!x||typeof x!=="object"||x.action!=="save"||x.storage_v3_write!==true||typeof x.item!=="string"||!/^[A-Za-z0-9_-]{1,64}$/.test(x.item)||!Number.isSafeInteger(x.revision)||x.revision<0||!x.payload||typeof x.payload!=="object"||Array.isArray(x.payload)||x.payload.version===3)return send({ok:false,code:"invalid"},400);
  const parts:{path:string,bin:Uint8Array,mime:string}[]=[];
  for(const k of ["front","back"]){
   const l=x.payload[k];if(l==null)continue;
   const m=typeof l.image==="string"&&l.image.length<=280000?l.image.match(/^data:image\/(png|webp);base64,([A-Za-z0-9+/]+={0,2})$/):null;
   if(!m)return send({ok:false,code:"invalid_art"},400);
   let decoded;try{decoded=atob(m[2])}catch{return send({ok:false,code:"invalid_art"},400)}
   if(btoa(decoded)!==m[2]||decoded.length<1||decoded.length>210000)return send({ok:false,code:"invalid_art"},400);
   if(m[1]==="png"?!decoded.startsWith("\x89PNG\r\n\x1a\n"):!(decoded.startsWith("RIFF")&&decoded.slice(8,12)==="WEBP"))return send({ok:false,code:"invalid_art"},400);
   const bin=Uint8Array.from(decoded,c=>c.charCodeAt(0));
   const digest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bin))).map(n=>n.toString(16).padStart(2,"0")).join("");
   const path=digest+"."+m[1];if(!parts.some(p=>p.path===path))parts.push({path,bin,mime:"image/"+m[1]});
  }
  if(!parts.length)return send({ok:false,code:"invalid_art"},400);
  const authHeaders={apikey:service,Authorization:"Bearer "+service};
  const rpc=async(name:string,body:Record<string,unknown>)=>{
   upstream=0;const r=await fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:{...authHeaders,"Content-Type":"application/json"},body:JSON.stringify(body),signal:AbortSignal.timeout(10000)});
   upstream=r.status;
   if(!r.ok){const e=await r.json().catch(()=>({}));if(e.code==="42501")return {ok:false,code:"forbidden"};throw Error("rpc_failed")}
   return r.json();
  };
  stage="preflight";
  const args={p_actor:user.id,p_item:x.item,p_payload:x.payload,p_revision:x.revision};
  const ready=await rpc("jjack_art_v3_preflight",args);
  if(!ready||ready.ok!==true)return send({ok:false,code:ready?.code||"not_ready"},ready?.code==="forbidden"?403:ready?.code==="invalid_art"?400:409);
  const pilot=x.test_only===true,commit=x.test_only===false&&x.commit_new===true;
  if(!pilot&&!commit)return send({ok:false,code:"pilot_only"},409);
  const check=pilot?"jjack_art_v3_test_ready":"jjack_art_v3_controlled_ready";
  if(await rpc(check,{p_actor:user.id,p_item:x.item,p_revision:x.revision})!==true)return send({ok:false,code:pilot?"pilot_item_required":"v3_not_eligible"},409);
  if(x.dry_run===true)return send({ok:true,preflight:true,files:parts.length});
  for(const p of parts){
   stage="upload";upstream=0;
   const up=await fetch(url+"/storage/v1/object/jjack-art-private/"+p.path,{method:"POST",headers:{...authHeaders,"Content-Type":p.mime,"Cache-Control":"max-age=31536000","x-upsert":"false"},body:p.bin,signal:AbortSignal.timeout(12000)});
   upstream=up.status;
   if(!up.ok&&![400,409].includes(up.status))throw Error("upload_failed");
   stage="readback";upstream=0;
   const read=await fetch(url+"/storage/v1/object/authenticated/jjack-art-private/"+p.path,{headers:authHeaders,signal:AbortSignal.timeout(12000)});
   upstream=read.status;if(!read.ok||!read.body)throw Error("readback_failed");
   const reader=read.body.getReader();let offset=0;
   const bytes=new Uint8Array(p.bin.length);
   while(true){const {done,value}=await reader.read();if(done)break;if(offset+value.length>bytes.length){await reader.cancel();throw Error("size_mismatch")}bytes.set(value,offset);offset+=value.length}
   if(offset!==bytes.length||!bytes.every((v,i)=>v===p.bin[i]))throw Error("readback_mismatch");
   const digest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes))).map(n=>n.toString(16).padStart(2,"0")).join("");
   if(digest!==p.path.slice(0,64))throw Error("hash_mismatch");
   stage="register";
   if(await rpc("jjack_art_v3_register",{p_actor:user.id,p_path:p.path,p_bytes:p.bin.length})!==true)throw Error("register_failed");
   stage="backup_upload";upstream=0;
   const backup=await fetch(url+"/storage/v1/object/jjack-art-backup-private/"+p.path,{method:"POST",headers:{...authHeaders,"Content-Type":p.mime,"Cache-Control":"max-age=31536000","x-upsert":"false"},body:p.bin,signal:AbortSignal.timeout(12000)});
   upstream=backup.status;
   if(!backup.ok&&![400,409].includes(backup.status))throw Error("backup_upload_failed");
   stage="backup_readback";upstream=0;
   const br=await fetch(url+"/storage/v1/object/authenticated/jjack-art-backup-private/"+p.path,{headers:authHeaders,signal:AbortSignal.timeout(12000)});
   upstream=br.status;if(!br.ok||!br.body)throw Error("backup_read_failed");
   const breader=br.body.getReader();let boffset=0;const bbytes=new Uint8Array(p.bin.length);
   while(true){const {done,value}=await breader.read();if(done)break;if(boffset+value.length>bbytes.length){await breader.cancel();throw Error("backup_size_mismatch")}bbytes.set(value,boffset);boffset+=value.length}
   if(boffset!==bbytes.length||!bbytes.every((v,i)=>v===p.bin[i]))throw Error("backup_readback_mismatch");
   const bdigest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bbytes))).map(n=>n.toString(16).padStart(2,"0")).join("");
   if(bdigest!==p.path.slice(0,64))throw Error("backup_hash_mismatch");
   stage="backup_register";
   if(await rpc("jjack_art_v3_register_backup",{p_actor:user.id,p_path:p.path,p_bytes:p.bin.length})!==true)throw Error("backup_register_failed");

  }
  stage="save";
  const result=await rpc(pilot?"jjack_art_v3_test_save":"jjack_art_v3_controlled_save",args);
  if(!result||result.ok!==true)return send({ok:false,code:result?.code||"save_failed"},result?.code==="forbidden"?403:result?.code==="invalid_art"?400:409);
  return send(result);
 }catch{
  // Only bounded stage/status and correlation id. Never log tokens, image bytes, item IDs, or request bodies.
  console.error(JSON.stringify({event:"jjack_art_write_failure",request_id:id,stage,upstream}));
  // No automatic retry after save; caller must re-read revision before another attempt.
  return send({ok:false,code:stage==="save"?"save_outcome_unknown":"storage_write_failed"},503);
 }
});
