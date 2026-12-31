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
if(!x||!["list","draw","discard","pass","ron","tsumo","chi","pon","ack","leave","react"].includes(x.action))return send({ok:false,code:"invalid"},400);
if(typeof x.token!=="string"||!(/^[0-9a-f]{64}$/).test(x.token))return send({ok:false,code:"session_invalid"},401);
if(typeof x.match!=="string"||!(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i).test(x.match))return send({ok:false,code:"invalid"},400);
if(!["list","ack","leave","react"].includes(x.action)&&(!Number.isSafeInteger(x.revision)||x.revision<0))return send({ok:false,code:"invalid"},400);
const validTile=(v:unknown)=>typeof v==="number"&&Number.isInteger(v)&&v>=4&&v<=47;
if(x.action==="react"&&(!Number.isInteger(x.emoji)||x.emoji<0||x.emoji>1000000))return send({ok:false,code:"invalid"},400);
if(x.action==="discard"&&!validTile(x.tile))return send({ok:false,code:"invalid"},400);
if(["chi","pon"].includes(x.action)&&(!Array.isArray(x.claim)||x.claim.length!==2||!x.claim.every(validTile)||x.claim[0]===x.claim[1]))return send({ok:false,code:"invalid"},400);
const r=await fetch(url+"/rest/v1/rpc/jjack_match_portal",{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_token:x.token,p_match:x.match,p_revision:["list","ack","leave","react"].includes(x.action)?null:x.revision,p_action:x.action,p_tile:x.action==="react"?x.emoji:x.action==="discard"?x.tile:null,p_claim:["chi","pon"].includes(x.action)?x.claim:[]})});
if(!r.ok)return send({ok:false,code:"unavailable"},503);
const d=await r.json();return send(d,["closed","match_closed"].includes(d.code)?503:d.code==="session_invalid"?401:200);
}catch{return send({ok:false,code:"unavailable"},503)}
});