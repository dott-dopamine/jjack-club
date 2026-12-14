Deno.serve(async (req: Request) => {
  const headers = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"};
  const send = (value: unknown, status=200) => new Response(JSON.stringify(value), {status,headers});
  if(req.method==="OPTIONS") return new Response(null,{status:204,headers});
  if(req.method!=="POST") return send({error:"허용되지 않은 요청입니다."},405);
  try {
    const auth = req.headers.get("authorization") ?? "";
    if(!/^Bearer [^\s]+$/i.test(auth)) return send({error:"관리자 로그인이 필요합니다."},401);
    const url=Deno.env.get("SUPABASE_URL"), anon=Deno.env.get("SUPABASE_ANON_KEY"), service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if(!url||!anon||!service) return send({error:"서버 설정 확인이 필요합니다."},503);
    const authRes=await fetch(url+"/auth/v1/user",{headers:{apikey:anon,Authorization:auth}});
    if(!authRes.ok) return send({error:"관리자 로그인이 필요합니다."},401);
    const user=await authRes.json();
    if(typeof user.id!=="string") return send({error:"관리자 로그인이 필요합니다."},401);
    if(Number(req.headers.get("content-length")||0)>4096) return send({error:"요청이 너무 큽니다."},413);
    const raw=await req.text();
    if(raw.length>4096) return send({error:"요청이 너무 큽니다."},413);
    let input;
    try{input=JSON.parse(raw)}catch{return send({error:"잘못된 요청입니다."},400)}
    if(!input||typeof input!=="object"||!["list","approve","reject","rename","create_test","reset_test","suspend","restore","archive","adjust_seeds"].includes(input.action)) return send({error:"잘못된 요청입니다."},400);
    const action=input.action;
    if(action!=="list"&&action!=="create_test"&&(typeof input.account!=="string"||!(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(input.account)))) return send({error:"회원 정보가 올바르지 않습니다."},400);
    if(action==="rename"&&(typeof input.nickname!=="string"||[...input.nickname.trim()].length<1||[...input.nickname.trim()].length>20)) return send({error:"닉네임은 1~20글자입니다."},400);
    if(action==="adjust_seeds"){
      if(!Number.isSafeInteger(input.delta)||input.delta===0||Math.abs(input.delta)>1000000||!Number.isSafeInteger(input.expected)||input.expected<0||typeof input.reason!=="string"||[...input.reason.trim()].length<1||[...input.reason.trim()].length>200||typeof input.request!=="string"||!(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(input.request)))return send({error:"조정 정보를 확인해 주세요."},400);
      const rr=await fetch(url+"/rest/v1/rpc/jjack_adjust_seeds",{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_actor:user.id,p_account:input.account,p_delta:input.delta,p_expected:input.expected,p_reason:input.reason.trim(),p_request:input.request})});
      if(!rr.ok){const err=await rr.json().catch(()=>({}));return send({error:err.code==="42501"?"대표 관리자만 이용할 수 있습니다.":"씨앗 조정 요청을 처리할 수 없습니다."},err.code==="42501"?403:400);}
      return send(await rr.json());
    }
    const test=action==="create_test"||action==="reset_test";
    if(action==="create_test"&&(typeof input.login_name!=="string"||typeof input.nickname!=="string"||typeof input.password!=="string")) return send({error:"테스트 이름, 닉네임, 비밀번호를 입력해 주세요."},400);
    const r=await fetch(url+"/rest/v1/rpc/"+(test?"jjack_test_admin":"jjack_owner_portal"),{method:"POST",headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(test?{p_actor:user.id,p_action:action,p_account:action==="reset_test"?input.account:null,p_login_name:action==="create_test"?input.login_name.trim():null,p_nickname:action==="create_test"?input.nickname.trim():null,p_password:action==="create_test"?input.password:null}:{p_actor:user.id,p_action:action,p_account:action==="list"?null:input.account,p_nickname:action==="rename"?input.nickname.trim():null})});
    if(!r.ok) { const err=await r.json().catch(()=>({})); return send({error:r.status===403||err.code==="42501"?"대표 관리자만 이용할 수 있습니다.":err.code==="23505"?"이미 사용 중인 닉네임입니다.":"요청을 처리할 수 없습니다."}, r.status===403||err.code==="42501"?403:400); }
    return send(await r.json());
  } catch { return send({error:"서버 연결을 확인해 주세요."},503); }
});