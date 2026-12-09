-- Member access management. Archive retains accounting and match history.
alter table jjack_private.accounts drop constraint accounts_status_check;
alter table jjack_private.accounts add constraint accounts_status_check check(status in ('pending','approved','rejected','suspended','archived'));
drop index jjack_private.jjack_account_member_active;
create unique index jjack_account_member_active on jjack_private.accounts(dott_member_id) where status not in ('rejected','archived');
drop index jjack_private.jjack_account_nickname_active;
create unique index jjack_account_nickname_active on jjack_private.accounts(lower(nickname)) where status not in ('rejected','archived');
drop index jjack_private.accounts_test_login_unique;
create unique index accounts_test_login_unique on jjack_private.accounts(lower(test_login_name)) where is_test and status<>'archived';
create or replace function jjack_private.manage_account_access(p_actor uuid,p_account uuid,p_action text) returns jsonb language plpgsql set search_path to '' as $$
declare a jjack_private.accounts%rowtype; target text; mid uuid;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(713501,91);
 select * into a from jjack_private.accounts where id=p_account for update;
 if not found then return jsonb_build_object('ok',false,'code','not_found');end if;
 if p_action='suspend' and a.status='approved' then target:='suspended';
 elsif p_action='restore' and a.status='suspended' then
  if not a.is_test and not exists(select 1 from public.attendance_members where id=a.dott_member_id and member_status='active') then return jsonb_build_object('ok',false,'code','dott_inactive'); end if;
  target:='approved';
 elsif p_action='archive' and a.status in ('approved','suspended','pending','rejected') then target:='archived';
 else return jsonb_build_object('ok',false,'code','invalid_state');end if;
 update jjack_private.accounts set status=target,updated_at=now() where id=a.id;
 update jjack_private.sessions set revoked_at=now() where account_id=a.id and revoked_at is null;
 if target in ('suspended','archived') then
  perform jjack_private.room_cleanup();
  for mid in select g.id from jjack_private.matches g join jjack_private.match_players mp on mp.match_id=g.id where mp.account_id=a.id and g.phase<>'ended' order by g.id loop
   perform jjack_private.expire_online_match(mid);
  end loop;
 end if;
 insert into jjack_private.admin_audit(actor_id,account_id,action,detail) values(p_actor,a.id,p_action,jsonb_build_object('before',a.status,'after',target));
 return jsonb_build_object('ok',true,'status',target);
end $$;
revoke all on function jjack_private.manage_account_access(uuid,uuid,text) from public,anon,authenticated;
grant execute on function jjack_private.manage_account_access(uuid,uuid,text) to service_role;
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
 when 'suspend' then return jjack_private.manage_account_access(p_actor,p_account,p_action);
 when 'restore' then return jjack_private.manage_account_access(p_actor,p_account,p_action);
 when 'archive' then return jjack_private.manage_account_access(p_actor,p_account,p_action);
 else raise exception 'Unknown operation' using errcode='22023';
 end case;
end $function$;
CREATE OR REPLACE FUNCTION public.jjack_test_admin(p_actor uuid, p_action text, p_account uuid DEFAULT NULL::uuid, p_login_name text DEFAULT NULL::text, p_nickname text DEFAULT NULL::text, p_password text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
  select id into aid from jjack_private.accounts where id=p_account and is_test and status in ('approved','suspended') for update;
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
end $function$;
