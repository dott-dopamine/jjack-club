-- Selected DOT.T identity and nickname-only login. Existing accounts and password hashes preserved.
create or replace function jjack_private.register_selected_account(p_name text,p_nickname text,p_password text,p_selection text) returns uuid language plpgsql set search_path to '' as $$
declare v_member uuid; v_date date; v_id uuid;
begin
 if p_name is null or p_nickname is null or p_password is null or char_length(btrim(p_nickname)) not between 1 and 20 or char_length(p_password) not between 4 and 8 or octet_length(p_password)>72 or p_selection is null or p_selection !~ '^[0-9a-f]{64}$' then raise exception 'Invalid registration input'; end if;
 select id,joined_at into v_member,v_date from public.attendance_members where lower(btrim(name))=lower(btrim(p_name)) and member_status='active' and encode(extensions.digest('jjack-selection-v1:'||id::text,'sha256'),'hex')=p_selection;
 if v_member is null or (select count(*) from public.attendance_members where member_status='active' and lower(btrim(name))=lower(btrim(p_name)) and joined_at=v_date)<>1 then raise exception 'Registration unavailable'; end if;
 insert into jjack_private.accounts(dott_member_id,nickname,password_hash) values(v_member,btrim(p_nickname),extensions.crypt(p_password,extensions.gen_salt('bf',12))) returning id into v_id;
 return v_id;
end $$;
revoke all on function jjack_private.register_selected_account(text,text,text,text) from public,anon,authenticated;
grant execute on function jjack_private.register_selected_account(text,text,text,text) to service_role;
CREATE OR REPLACE FUNCTION jjack_private.login_account(p_name text, p_password text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_key text; v_limit jjack_private.login_limits%rowtype; v_id uuid; v_hash text; v_token text; v_nick text; v_balance bigint; v_valid boolean:=false;
begin
 if p_name is null or p_password is null or char_length(btrim(p_name)) not between 1 and 80 or char_length(p_password) not between 4 and 8 or octet_length(p_password)>72 then return jsonb_build_object('ok',false); end if;
 v_key:=encode(extensions.digest(lower(btrim(p_name)),'sha256'),'hex');
 insert into jjack_private.login_limits(key_hash) values(v_key) on conflict do nothing;
 select * into strict v_limit from jjack_private.login_limits where key_hash=v_key for update;
 if v_limit.blocked_until>now() then return jsonb_build_object('ok',false,'retry_later',true); end if;
 if v_limit.window_start<now()-interval '15 minutes' then
   update jjack_private.login_limits set failures=0,window_start=now(),blocked_until=null where key_hash=v_key;
   v_limit.failures:=0;
 end if;
 select a.id,a.password_hash,a.nickname,w.balance into v_id,v_hash,v_nick,v_balance
 from jjack_private.accounts a join jjack_private.wallets w on w.account_id=a.id
 where lower(a.nickname)=lower(btrim(p_name)) and a.status='approved' and jjack_private.account_eligible(a.id);
 if v_id is not null then v_valid:=extensions.crypt(p_password,v_hash)=v_hash; else perform extensions.crypt(p_password,extensions.gen_salt('bf',12)); end if;
 if not v_valid then
   update jjack_private.login_limits set failures=v_limit.failures+1,blocked_until=case when v_limit.failures+1>=5 then now()+interval '15 minutes' else null end where key_hash=v_key;
   return jsonb_build_object('ok',false);
 end if;
 delete from jjack_private.login_limits where key_hash=v_key;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into jjack_private.sessions(token_hash,account_id,expires_at) values(encode(extensions.digest(v_token,'sha256'),'hex'),v_id,now()+interval '24 hours');
 return jsonb_build_object('ok',true,'token',v_token,'nickname',v_nick,'balance',v_balance);
end $function$;
CREATE OR REPLACE FUNCTION public.jjack_member_portal(p_action text, p_name text DEFAULT NULL::text, p_nickname text DEFAULT NULL::text, p_password text DEFAULT NULL::text, p_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare enabled boolean; budget jjack_private.request_budgets%rowtype; aid uuid; result jsonb; max_attempts integer;
begin
 select member_access into strict enabled from jjack_private.rollout where singleton;
 if p_action='status' then return jsonb_build_object('open',enabled); end if;
 if not enabled then return jsonb_build_object('ok',false,'code','closed'); end if;
 if p_action='search' then
  if p_name is null or char_length(btrim(p_name)) not between 1 and 80 then return jsonb_build_object('ok',false,'code','invalid'); end if;
  insert into jjack_private.request_budgets(action) values('search') on conflict do nothing;
  select * into strict budget from jjack_private.request_budgets where action='search' for update;
  if budget.window_start<now()-interval '15 minutes' then
   update jjack_private.request_budgets set attempts=0,window_start=now() where action='search';
   budget.attempts:=0;
  end if;
  if budget.attempts>=150 then return jsonb_build_object('ok',false,'code','limited'); end if;
  update jjack_private.request_budgets set attempts=attempts+1 where action='search';
  with matched as (
    select id,btrim(name) as name,joined_at,count(*) over(partition by joined_at) as same_day
    from public.attendance_members where member_status='active' and lower(btrim(name))=lower(btrim(p_name))
  )
  select coalesce(jsonb_agg(jsonb_build_object('name',name,'joined_at',joined_at,'selection',case when same_day=1 then encode(extensions.digest('jjack-selection-v1:'||id::text,'sha256'),'hex') else null end,'needs_admin',same_day>1) order by joined_at,id),'[]'::jsonb) into result from matched;
  return jsonb_build_object('ok',true,'names',result);
 end if;
 if p_action in ('register','login') then
  if p_name is null or char_length(btrim(p_name)) not between 1 and 80 or p_password is null or char_length(p_password) not between 4 and 8 or octet_length(p_password)>72 then return jsonb_build_object('ok',false,'code','invalid'); end if;
  if p_action='register' and (p_nickname is null or char_length(btrim(p_nickname)) not between 1 and 20) then return jsonb_build_object('ok',false,'code','invalid'); end if;
  max_attempts := case when p_action='register' then 30 else 150 end;
  insert into jjack_private.request_budgets(action) values(p_action) on conflict do nothing;
  select * into strict budget from jjack_private.request_budgets where action=p_action for update;
  if budget.window_start<now()-interval '15 minutes' then
    update jjack_private.request_budgets set attempts=0,window_start=now() where action=p_action;
    budget.attempts:=0;
  end if;
  if budget.attempts>=max_attempts then return jsonb_build_object('ok',false,'code','limited'); end if;
  update jjack_private.request_budgets set attempts=attempts+1 where action=p_action;
  if p_action='register' then
   begin
    perform jjack_private.register_selected_account(p_name,p_nickname,p_password,p_token);
    return jsonb_build_object('ok',true);
   exception when unique_violation or raise_exception or check_violation then
    return jsonb_build_object('ok',false,'code','registration_unavailable');
   end;
  end if;
  return jjack_private.login_account(p_name,p_password);
 elsif p_action='me' then
  aid:=jjack_private.session_account(p_token);
  if aid is null then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
  select jsonb_build_object('ok',true,'nickname',a.nickname,'is_test',a.is_test,'balance',w.balance,'equipped',coalesce(ap.equipped,'{}'::jsonb),'inventory',coalesce((select jsonb_agg(i.item_id order by i.item_id) from jjack_private.inventory i where i.account_id=aid),'[]'::jsonb)) into result
  from jjack_private.accounts a join jjack_private.wallets w on w.account_id=a.id left join jjack_private.appearance ap on ap.account_id=a.id where a.id=aid;
  return coalesce(result,jsonb_build_object('ok',false,'code','session_invalid'));
 elsif p_action='logout' then
  if p_token is not null and p_token ~ '^[0-9a-f]{64}$' then perform jjack_private.logout_account(p_token); end if;
  return jsonb_build_object('ok',true);
 end if;
 return jsonb_build_object('ok',false,'code','invalid');
end; $function$;
CREATE OR REPLACE FUNCTION public.jjack_owner_portal(p_actor uuid, p_action text, p_account uuid DEFAULT NULL::uuid, p_nickname text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501'; end if;
 case p_action
 when 'list' then
 select coalesce(jsonb_agg(x order by x.created_at desc),'[]'::jsonb) into result
 from (select a.id,a.nickname,a.status,a.created_at,a.approved_at,case when a.is_test then a.test_login_name else m.name end as member_name,m.joined_at as dott_joined_at,(a.is_test or coalesce(m.member_status='active',false)) as dott_active,a.is_test,coalesce(w.balance,0) as balance
 from jjack_private.accounts a left join public.attendance_members m on m.id=a.dott_member_id left join jjack_private.wallets w on w.account_id=a.id) x;
 return jsonb_build_object('accounts',result);
 when 'approve' then return jsonb_build_object('ok',jjack_private.review_account(p_actor,p_account,true));
 when 'reject' then return jsonb_build_object('ok',jjack_private.review_account(p_actor,p_account,false));
 when 'rename' then return jsonb_build_object('ok',jjack_private.rename_account(p_actor,p_account,p_nickname));
 else raise exception 'Unknown operation' using errcode='22023';
 end case;
end $function$;
