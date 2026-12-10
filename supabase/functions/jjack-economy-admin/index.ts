Deno.serve(async (req: Request) => {
 const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"apikey, authorization, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"};
 const send=(v:unknown,status=200)=>new Response(JSON.stringify(v),{status,headers});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
 if(req.method!=="POST")return send({ok:false,code:"invalid"},405);
 try{
 const auth=req.headers.get("authorization")||"";
 if(!/^Bearer [^\s]+$/i.test(auth))return send({ok:false,code:"unauthorized"},401);
 const url=Deno.env.get("SUPABASE_URL"),anon=Deno.env.get("SUPABASE_ANON_KEY"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!url||!anon||!service)return send({ok:false,code:"unavailable"},503);
 const u=await fetch(url+"/auth/v1/user",{headers:{apikey:anon,Authorization:auth}});
 if(!u.ok)return send({ok:false,code:"unauthorized"},401);
 const user=await u.json();if(typeof user.id!=="string")return send({ok:false,code:"unauthorized"},401);
 const rd=req.body?.getReader();if(!rd)return send({ok:false,code:"invalid"},400);
 const decoder=new TextDecoder();let raw="",n=0;
 while(true){const {done,value}=await rd.read();if(done)break;n+=value.byteLength;if(n>4096){await rd.cancel();return send({ok:false,code:"invalid"},413)}raw+=decoder.decode(value,{stream:true})}raw+=decoder.decode();
 let x;try{x=JSON.parse(raw)}catch{return send({ok:false,code:"invalid"},400)}
 if(!x||!["list","price","reward","tier"].includes(x.action))return send({ok:false,code:"invalid"},400);
 if(x.action!=="list"&&(typeof x.key!=="string"||x.key.length>64||!Number.isSafeInteger(x.value)||!Number.isSafeInteger(x.expected)||x.value<0||x.expected<0||x.value>1000000||x.expected>1000000))return send({ok:false,code:"invalid"},400);
 const r=await fetch(url+"/rest/v1/rpc/jjack_economy_admin",{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_actor:user.id,p_action:x.action,p_payload:x.action==="list"?{}:{key:x.key,value:x.value,expected:x.expected}})});
 if(!r.ok){const e=await r.json().catch(()=>({}));return send({ok:false,code:e.code==="42501"?"forbidden":"unavailable"},e.code==="42501"?403:503)}
 return send(await r.json());
 }catch{return send({ok:false,code:"unavailable"},503)}
});