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
 rpc="jjack_art_member";body={p_token:x.token,p_item:x.item};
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
 }
 rpc="jjack_art_admin";body={p_actor:user.id,p_action:x.action,p_item:x.item??null,p_payload:["save","create","sale"].includes(x.action)?x.payload:null,p_revision:x.revision??null};
}
const r=await fetch(url+"/rest/v1/rpc/"+rpc,{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(body)});
if(!r.ok){const e=await r.json().catch(()=>({}));return send({ok:false,code:e.code==="42501"?"forbidden":"unavailable"},e.code==="42501"?403:503)}
const d=await r.json();return send(d,d.code==="closed"?503:d.code==="session_invalid"?401:200);
}catch{return send({ok:false,code:"unavailable"},503)}
});