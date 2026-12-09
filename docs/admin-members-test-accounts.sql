-- Separate test accounts from DOT.T membership and preserve existing approval.
alter table jjack_private.accounts add column is_test boolean not null default false, add column test_login_name text;
alter table jjack_private.accounts alter column dott_member_id drop not null;
alter table jjack_private.accounts add constraint accounts_test_identity_check check ((not is_test and dott_member_id is not null and test_login_name is null) or (is_test and dott_member_id is null and test_login_name is not null and test_login_name ~ '^테스트-[가-힣A-Za-z0-9_-]{1,15}$'));
create unique index accounts_test_login_unique on jjack_private.accounts(lower(test_login_name)) where is_test;
create or replace function jjack_private.account_eligible(p_account uuid) returns boolean language sql stable set search_path to '' as $$
select exists(select 1 from jjack_private.accounts a left join public.attendance_members m on m.id=a.dott_member_id where a.id=p_account and a.status='approved' and (a.is_test or m.member_status='active'))
$$;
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
 from jjack_private.accounts a left join public.attendance_members m on m.id=a.dott_member_id join jjack_private.wallets w on w.account_id=a.id
 where a.status='approved' and ((a.is_test and lower(a.test_login_name)=lower(btrim(p_name))) or (not a.is_test and lower(btrim(m.name))=lower(btrim(p_name)) and m.member_status='active' and (select count(*) from public.attendance_members m2 where lower(btrim(m2.name))=lower(btrim(p_name)) and m2.member_status='active')=1 and not exists(select 1 from jjack_private.accounts t where t.is_test and lower(t.test_login_name)=lower(btrim(p_name)))));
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
  select case when count(*)=1 then jsonb_build_array(min(btrim(name))) else '[]'::jsonb end into result
   from public.attendance_members where member_status='active' and lower(btrim(name))=lower(btrim(p_name));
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
    perform jjack_private.register_account(p_name,p_nickname,p_password);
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
 from (select a.id,a.nickname,a.status,a.created_at,a.approved_at,case when a.is_test then a.test_login_name else m.name end as member_name,(a.is_test or coalesce(m.member_status='active',false)) as dott_active,a.is_test,coalesce(w.balance,0) as balance
 from jjack_private.accounts a left join public.attendance_members m on m.id=a.dott_member_id left join jjack_private.wallets w on w.account_id=a.id) x;
 return jsonb_build_object('accounts',result);
 when 'approve' then return jsonb_build_object('ok',jjack_private.review_account(p_actor,p_account,true));
 when 'reject' then return jsonb_build_object('ok',jjack_private.review_account(p_actor,p_account,false));
 when 'rename' then return jsonb_build_object('ok',jjack_private.rename_account(p_actor,p_account,p_nickname));
 else raise exception 'Unknown operation' using errcode='22023';
 end case;
end $function$;
create view jjack_private.official_game_results with (security_invoker=true) as
select g.* from jjack_private.game_results g join jjack_private.accounts a on a.id=g.account_id
where not a.is_test and not exists (
 select 1 from jjack_private.match_players mp join jjack_private.accounts t on t.id=mp.account_id where mp.match_id=g.game_id and t.is_test
) and not exists (select 1 from jjack_private.game_results tg join jjack_private.accounts t on t.id=tg.account_id where tg.game_id=g.game_id and t.is_test);
revoke all on jjack_private.official_game_results from public,anon,authenticated;
grant select on jjack_private.official_game_results to service_role;
create or replace function public.jjack_test_admin(p_actor uuid,p_action text,p_account uuid default null,p_login_name text default null,p_nickname text default null,p_password text default null) returns jsonb
language plpgsql set search_path to '' as $$
declare aid uuid; target integer; old_balance bigint; old_count bigint;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_action='create_test' then
  if p_login_name is null or p_login_name !~ '^테스트-[가-힣A-Za-z0-9_-]{1,15}$' or p_nickname is null or char_length(btrim(p_nickname)) not between 1 and 20 or p_password is null or char_length(p_password) not between 4 and 8 or octet_length(p_password)>72 then return jsonb_build_object('ok',false,'code','invalid'); end if;
  if exists(select 1 from public.attendance_members where lower(btrim(name))=lower(p_login_name)) then return jsonb_build_object('ok',false,'code','invalid'); end if;
  select signup_seeds into strict target from jjack_private.reward_settings where singleton;
  insert into jjack_private.accounts(is_test,test_login_name,nickname,password_hash,status,approved_at,approved_by) values(true,p_login_name,btrim(p_nickname),extensions.crypt(p_password,extensions.gen_salt('bf',12)),'approved',now(),p_actor) returning id into aid;
  insert into jjack_private.wallets(account_id,balance) values(aid,target);
  if target>0 then insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(aid,'signup',target,'테스트 가입 지급'); end if;
  insert into jjack_private.appearance(account_id) values(aid);
  insert into jjack_private.admin_audit(actor_id,account_id,action) values(p_actor,aid,'create_test');
  return jsonb_build_object('ok',true,'account',aid,'balance',target);
 elsif p_action='reset_test' then
  perform pg_advisory_xact_lock(713501,91);
  select id into aid from jjack_private.accounts where id=p_account and is_test for update;
  if aid is null then return jsonb_build_object('ok',false,'code','not_test'); end if;
  if exists(select 1 from jjack_private.room_seats where account_id=aid) or jjack_private.pending_match(aid) is not null then return jsonb_build_object('ok',false,'code','active_match'); end if;
  if exists(select 1 from jjack_private.sessions where account_id=aid and revoked_at is null and expires_at>now()) then return jsonb_build_object('ok',false,'code','active_session'); end if;
  select balance into strict old_balance from jjack_private.wallets where account_id=aid for update;
  select signup_seeds into strict target from jjack_private.reward_settings where singleton;
  select count(*) into old_count from jjack_private.game_results where account_id=aid;
  delete from jjack_private.game_results where account_id=aid;
  update jjack_private.wallets set balance=target,updated_at=now() where account_id=aid;
  if target<>old_balance then insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(aid,'test_reset:'||gen_random_uuid()::text,target-old_balance,'테스트 초기화'); end if;
  insert into jjack_private.admin_audit(actor_id,account_id,action,detail) values(p_actor,aid,'reset_test',jsonb_build_object('before',old_balance,'after',target,'cleared_results',old_count));
  return jsonb_build_object('ok',true,'balance',target,'cleared_results',old_count);
 else return jsonb_build_object('ok',false,'code','invalid');
 end if;
end $$;
revoke all on function public.jjack_test_admin(uuid,text,uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.jjack_test_admin(uuid,text,uuid,text,text,text) to service_role;
