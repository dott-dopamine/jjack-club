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
while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>2048){await reader.cancel();return send({ok:false,code:"invalid"},413)}raw+=decoder.decode(value,{stream:true})}raw+=decoder.decode();
let x;try{x=JSON.parse(raw)}catch{return send({ok:false,code:"invalid"},400)}
if(!x||!["list","create","join","leave","ready","start","close"].includes(x.action))return send({ok:false,code:"invalid"},400);
if(typeof x.token!=="string"||!(/^[0-9a-f]{64}$/).test(x.token))return send({ok:false,code:"session_invalid"},401);
if(!["list","create"].includes(x.action)&&(typeof x.room!=="string"||!(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i).test(x.room)))return send({ok:false,code:"invalid"},400);
const r=await fetch(url+"/rest/v1/rpc/jjack_rooms_portal",{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_token:x.token,p_action:x.action,p_room:["list","create"].includes(x.action)?null:x.room,p_data:x.action==="create"||x.action==="ready"?x.data??{}:x.action==="start"&&x.data?.fill_cpu===true?{fill_cpu:true}:{}})});
if(!r.ok)return send({ok:false,code:"unavailable"},503);
const d=await r.json();return send(d,d.code==="closed"?503:d.code==="session_invalid"?401:200);
}catch{return send({ok:false,code:"unavailable"},503)}
});