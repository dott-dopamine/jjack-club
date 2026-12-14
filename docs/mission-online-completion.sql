-- Preserve IDs, names, targets, reward amounts, historical progress and claims.
-- Each verified completed online match counts once (including a full four-round series).
-- A cancelled match has no verified result; practice remains local and reward-free.
CREATE OR REPLACE FUNCTION jjack_private.refresh_missions(p_account uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 with g as (select * from jjack_private.game_results where account_id=p_account),
 owned as (select c.* from jjack_private.inventory i join jjack_private.catalog c using(item_id) where i.account_id=p_account),
 runs as (select outcome, sum(case when outcome='win' then 0 else 1 end) over(order by finished_at,game_id) as grp from g),
 metrics as (
 select m.mission_id,m.target,
 case
 when m.mission_id ~ '^play[0-9]+
 when m.mission_id ~ '^win[0-9]+$' then (select count(*) from g where outcome='win')
 when m.mission_id ~ '^streak[0-9]+$' then (select coalesce(max(n),0) from (select count(*) n from runs where outcome='win' group by grp) x)
 when m.mission_id ~ '^(론|쯔모)[0-9]+$' then (select count(*) from g where outcome='win' and win_type=regexp_replace(m.mission_id,'[0-9]+$',''))
 when m.mission_id ~ '^(base|small|large)win[0-9]+$' then (select count(*) from g where outcome='win' and mode=split_part(m.mission_id,'win',1))
 when m.mission_id='allmodes' then (select count(distinct mode) from g)
 when m.mission_id='allwins' then (select count(distinct mode) from g where outcome='win')
 when m.mission_id='noassist' then (select count(*) from g where outcome='win' and not assist)
 when m.mission_id ~ '^score[0-9]+$' then (select coalesce(max(score+dealer_bonus),0) from g where outcome='win')
 when m.mission_id like 'yaku-%' then (select count(*) from g where outcome='win' and substring(m.mission_id from 6)=any(parts))
 when m.mission_id='chi' then (select count(*) from g where chi>0)
 when m.mission_id='pon' then (select count(*) from g where pon>0)
 when m.mission_id ~ '^owned[0-9]+$' then (select count(*) from owned)
 when m.mission_id like 'slot-%' then (select count(*) from owned where slot=substring(m.mission_id from 6))
 when m.mission_id='allslots' then (select count(distinct slot) from owned)
 when m.mission_id in ('look4','look6') then coalesce((select peak from jjack_private.look_peak where account_id=p_account),0)
 when m.mission_id in ('rare1','rare3') then (select count(*) from owned where rarity<>'일반')
 when m.mission_id='legend' then (select count(*) from owned where rarity='전설')
 else 0 end as progress
 from jjack_private.mission_catalog m
 )
 insert into jjack_private.mission_progress(account_id,mission_id,progress,completed_at)
 select p_account,mission_id,progress,case when progress>=target then now() else null end from metrics
 on conflict(account_id,mission_id) do update set progress=greatest(jjack_private.mission_progress.progress,excluded.progress),completed_at=coalesce(jjack_private.mission_progress.completed_at,excluded.completed_at);
end $function$
 then (select count(distinct game_id) from g where kind='online' and outcome in ('win','loss','draw'))
 when m.mission_id ~ '^win[0-9]+$' then (select count(*) from g where outcome='win')
 when m.mission_id ~ '^streak[0-9]+$' then (select coalesce(max(n),0) from (select count(*) n from runs where outcome='win' group by grp) x)
 when m.mission_id ~ '^(론|쯔모)[0-9]+$' then (select count(*) from g where outcome='win' and win_type=regexp_replace(m.mission_id,'[0-9]+$',''))
 when m.mission_id ~ '^(base|small|large)win[0-9]+$' then (select count(*) from g where outcome='win' and mode=split_part(m.mission_id,'win',1))
 when m.mission_id='allmodes' then (select count(distinct mode) from g)
 when m.mission_id='allwins' then (select count(distinct mode) from g where outcome='win')
 when m.mission_id='noassist' then (select count(*) from g where outcome='win' and not assist)
 when m.mission_id ~ '^score[0-9]+$' then (select coalesce(max(score+dealer_bonus),0) from g where outcome='win')
 when m.mission_id like 'yaku-%' then (select count(*) from g where outcome='win' and substring(m.mission_id from 6)=any(parts))
 when m.mission_id='chi' then (select count(*) from g where chi>0)
 when m.mission_id='pon' then (select count(*) from g where pon>0)
 when m.mission_id ~ '^owned[0-9]+$' then (select count(*) from owned)
 when m.mission_id like 'slot-%' then (select count(*) from owned where slot=substring(m.mission_id from 6))
 when m.mission_id='allslots' then (select count(distinct slot) from owned)
 when m.mission_id in ('look4','look6') then coalesce((select peak from jjack_private.look_peak where account_id=p_account),0)
 when m.mission_id in ('rare1','rare3') then (select count(*) from owned where rarity<>'일반')
 when m.mission_id='legend' then (select count(*) from owned where rarity='전설')
 else 0 end as progress
 from jjack_private.mission_catalog m
 )
 insert into jjack_private.mission_progress(account_id,mission_id,progress,completed_at)
 select p_account,mission_id,progress,case when progress>=target then now() else null end from metrics
 on conflict(account_id,mission_id) do update set progress=greatest(jjack_private.mission_progress.progress,excluded.progress),completed_at=coalesce(jjack_private.mission_progress.completed_at,excluded.completed_at);
end $function$;

update jjack_private.mission_catalog
set description='온라인 대전 '||target||'회 정상 완료'
where mission_id in ('play1','play5','play10','play30','play50','play100','play300');

do $verify$
begin
 if (select count(*) from jjack_private.mission_catalog where mission_id ~ '^play[0-9]+$' and description='온라인 대전 '||target||'회 정상 완료')<>7 then raise exception 'Unexpected play mission catalog'; end if;
end $verify$;
