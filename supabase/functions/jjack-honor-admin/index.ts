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
 const r=await fetch(url+"/rest/v1/rpc/jjack_honor_admin",{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_actor:user.id})});
 if(!r.ok){const e=await r.json().catch(()=>({}));return send({ok:false,code:e.code==="42501"?"forbidden":"unavailable"},e.code==="42501"?403:503)}
 return send(await r.json());
 }catch{return send({ok:false,code:"unavailable"},503)}
});
