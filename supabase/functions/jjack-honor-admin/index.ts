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
 const decoder=new TextDecoder();let raw="",size=0;
 while(true){const {done,value}=await rd.read();if(done)break;size+=value.byteLength;if(size>4096){await rd.cancel();return send({ok:false,code:"invalid"},413)}raw+=decoder.decode(value,{stream:true})}raw+=decoder.decode();
 let x;try{x=JSON.parse(raw||"{}")}catch{return send({ok:false,code:"invalid"},400)}
 if(!x||typeof x!=="object"||Array.isArray(x))return send({ok:false,code:"invalid"},400);
 let rpc="jjack_honor_admin",payload:Record<string,unknown>={p_actor:user.id};
 if(x.action==="save_rule"){
  if(!["monthly","all"].includes(x.period)||!["overall","wins","score","play","missions","collection"].includes(x.category)||typeof x.item_id!=="string"||!/^[A-Za-z0-9_-]{1,64}$/.test(x.item_id)||typeof x.enabled!=="boolean"||!(x.art_hash===null||typeof x.art_hash==="string"&&/^[a-f0-9]{32}$/.test(x.art_hash))||!(x.expected===null||x.expected&&typeof x.expected==="object"&&typeof x.expected.enabled==="boolean"&&(x.expected.approved_art_hash===null||typeof x.expected.approved_art_hash==="string"&&/^[a-f0-9]{32}$/.test(x.expected.approved_art_hash))))return send({ok:false,code:"invalid"},400);
  rpc="jjack_honor_rule_save";payload={p_actor:user.id,p_period:x.period,p_category:x.category,p_item:x.item_id,p_enabled:x.enabled,p_expected:x.expected,p_art_hash:x.art_hash};
 }else if(x.action!==undefined&&x.action!=="list")return send({ok:false,code:"invalid"},400);
 const r=await fetch(url+"/rest/v1/rpc/"+rpc,{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(payload)});
 if(!r.ok){const e=await r.json().catch(()=>({}));return send({ok:false,code:e.code==="42501"?"forbidden":"unavailable"},e.code==="42501"?403:503)}
 return send(await r.json());
 }catch{return send({ok:false,code:"unavailable"},503)}
});
