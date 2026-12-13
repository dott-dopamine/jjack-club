-- DEVELOPMENT PROTOTYPE ONLY. DO NOT APPLY TO PRODUCTION.
-- No CPU identity, seat, reward, scheduling or online action integration is provided here.
-- CPU decisions may use own hand/open tiles, public tiles, public dora and own discard history only. Never pass other hands or hidden wall.

create function jjack_private.cpu_choose_discard_dev(p_hand integer[],p_mode text,p_dora integer,p_open integer[] default '{}',p_public integer[] default '{}')
returns integer language plpgsql immutable set search_path='' as $fn$
declare candidate int; future int; rest int[]; s jsonb; outs int; strength int; shape int; retain int; best_outs int:=-1; best_strength int:=-1; best_shape int:=-1; best_retain int:=-1; chosen int; target int;
begin
 target:=case when p_mode='small' then 8 else 6 end;
 if p_mode not in ('base','small','large') or p_dora not between 4 and 47 or p_hand is null or p_open is null or p_public is null or cardinality(p_hand)+cardinality(p_open)<>target or cardinality(p_hand)=0 then return null;end if;
 if exists(select 1 from unnest(p_hand||p_open) x where x is null or x not between 4 and 47) or (select count(distinct x) from unnest(p_hand||p_open) x)<>target then return null;end if;
 foreach candidate in array p_hand loop
  rest:=array_remove(p_hand,candidate);outs:=0;strength:=0;
  for future in select v from generate_series(4,47) v where v<>p_dora and not v=any(p_hand||p_open||p_public) loop
   s:=jjack_private.score_hand(array_append(rest,future),p_mode,p_dora/4,p_open);
   if s->>'valid'='true' then outs:=outs+1;strength:=strength+(s->>'points')::int;end if;
  end loop;
  select coalesce(sum(case when x/4=y/4 then 3 when x/4<=9 and y/4<=9 and abs(x/4-y/4)=1 then 2 when x/4<=9 and y/4<=9 and abs(x/4-y/4)=2 then 1 else 0 end),0) into shape from unnest(rest) x cross join unnest(rest) y where x<y;
  select count(*) filter(where x/4=p_dora/4 or x/4=11 or (x/4<=9 and x%4=0)) into retain from unnest(rest) x;
  if (outs,strength,shape,retain)>(best_outs,best_strength,best_shape,best_retain) or ((outs,strength,shape,retain)=(best_outs,best_strength,best_shape,best_retain) and candidate>chosen) then
   chosen:=candidate;best_outs:=outs;best_strength:=strength;best_shape:=shape;best_retain:=retain;
  end if;
 end loop;
 return chosen;
end $fn$;

create function jjack_private.cpu_can_ron_dev(p_hand integer[],p_mode text,p_dora integer,p_open integer[],p_last integer,p_discard_history integer[])
returns boolean language plpgsql immutable set search_path='' as $fn$
declare s jsonb;
begin
 if p_last is null or p_last not between 4 and 47 or p_dora is null or p_dora not between 4 and 47 or p_discard_history is null then return false;end if;
 if exists(select 1 from unnest(p_discard_history) t where t/4=p_last/4) then return false;end if;
 s:=jjack_private.score_hand(array_append(p_hand,p_last),p_mode,p_dora/4,p_open);
 return coalesce(s->>'valid'='true',false);
end $fn$;

-- Rollback-only regression fixture:
-- declare t int; h int[]; mode text; i int:=0;
-- begin
--  foreach mode in array array['base','small','large'] loop
--   h:=case when mode='small' then array[25,26,9,13,17,33,34,20] else array[9,13,17,33,34,20] end;
--   t:=jjack_private.cpu_choose_discard_dev(h,mode,44,'{}','{}');
--   if t is null or not t=any(h) then raise exception 'Illegal discard % %',mode,t;end if;
--   if t<>jjack_private.cpu_choose_discard_dev(h,mode,44,'{}','{}') then raise exception 'Nondeterministic choice';end if;
--   if t<>20 then raise exception 'Expected isolated tile discarded % %',mode,t;end if;
--   if not jjack_private.cpu_can_ron_dev(array_remove(h,20),mode,44,'{}',35,'{}') then raise exception 'Valid ron missed %',mode;end if;
--   if jjack_private.cpu_can_ron_dev(array_remove(h,20),mode,44,'{}',35,array[32]) then raise exception 'Forbidden ron %',mode;end if;
--   i:=i+5;
--  end loop;
--  if jjack_private.cpu_choose_discard_dev(array[4,4,5,6,7,8],'base',44,'{}','{}') is not null then raise exception 'Duplicate tile accepted';end if;
--  if jjack_private.cpu_choose_discard_dev(array[9,13,17,33,34,20],'large',44,'{}',array[35,32]) is null then raise exception 'Public knowledge case failed';end if;
-- end
