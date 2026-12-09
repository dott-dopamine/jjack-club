Deno.serve(async (req: Request) => {
 const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"apikey, content-type, authorization","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"};
 const send=(v:unknown,status=200)=>new Response(JSON.stringify(v),{status,headers});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return send({ok:false,code:"invalid"},405);
 try {
  const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if(!url||!service)return send({ok:false,code:"unavailable"},503);
  if(Number(req.headers.get("content-length")||0)>4096)return send({ok:false,code:"invalid"},413);
  const reader=req.body?.getReader();if(!reader)return send({ok:false,code:"invalid"},400);
  let size=0,raw="";const decoder=new TextDecoder();
  while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>4096){await reader.cancel();return send({ok:false,code:"invalid"},413);}raw+=decoder.decode(value,{stream:true});}raw+=decoder.decode();
  let x;try{x=JSON.parse(raw)}catch{return send({ok:false,code:"invalid"},400)}
  if(!x||!["status","register","login","me","logout","search"].includes(x.action))return send({ok:false,code:"invalid"},400);
  const a=x.action;const str=(v:unknown)=>typeof v==="string"?v:null;
  const token=a==="register"?str(x.selection):a==="me"||a==="logout"?str(x.token):null;
  const name=a==="register"||a==="login"||a==="search"?str(x.name):null;
  const password=a==="register"||a==="login"?str(x.password):null;
  const nickname=a==="register"?str(x.nickname):null;
  const r=await fetch(url+"/rest/v1/rpc/jjack_member_portal",{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_action:a,p_name:name,p_nickname:nickname,p_password:password,p_token:token})});
  if(!r.ok)return send({ok:false,code:"unavailable"},503);
  const result=await r.json();
  if(result.code==="closed")return send(result,503);
  if(result.code==="limited"||result.retry_later)return send(result,429);
  if(result.code==="session_invalid")return send(result,401);
  return send(result);
 }catch{return send({ok:false,code:"unavailable"},503)}
});