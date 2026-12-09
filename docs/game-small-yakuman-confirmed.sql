DO $guard$ BEGIN
PERFORM pg_advisory_xact_lock(713501,91);
IF EXISTS (SELECT 1 FROM jjack_private.matches WHERE mode='small' AND phase<>'ended') THEN RAISE EXCEPTION 'Active small match; abort scoring update'; END IF;
END $guard$;
CREATE OR REPLACE FUNCTION jjack_private.score_hand(p_hand integer[], p_mode text, p_dora integer, p_open integer[] DEFAULT '{}'::integer[])
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare sm boolean:=p_mode='small'; alltiles integer[]; body integer[]; head integer[]; g1 integer[]; g2 integer[]; k1 text; k2 text; pair record; part record; t integer; total int; best int:=-999; yak_best int:=0; yak_parts jsonb; parts jsonb; bestparts jsonb; hscore int; distinctn int; mincount int; maxcount int; redcount int; doracount int; normal boolean; greenall boolean; redall boolean; termall boolean; a int; b int; opens int; target int;
begin
 if p_mode is null or p_mode not in ('base','small','large') or p_dora is null or p_dora not between 1 and 11 or p_hand is null or p_open is null then return null; end if;
 opens:=cardinality(p_open); target:=case when sm then 8 else 6 end;
 if opens not in (0,3) or (opens>0 and p_mode<>'large') then return null; end if;
 alltiles:=p_hand||p_open;
 if cardinality(alltiles)<>target then return null; end if;
 if exists(select 1 from unnest(alltiles) t0 where t0 is null or t0 not between 4 and 47) or (select count(distinct x) from unnest(alltiles) x)<>cardinality(alltiles) then return null; end if;
 select count(*),min(n),max(n),coalesce(sum(case when v in (1,9,10,11) then 2 else 1 end),0) into distinctn,mincount,maxcount,hscore from (select x/4 v,count(*) n from unnest(alltiles) x group by 1) q;
 select count(*) filter(where x/4=11 or (x/4<=9 and x%4=0)),count(*) filter(where x/4=p_dora),bool_and(x/4 between 2 and 8) into redcount,doracount,normal from unnest(alltiles) x;
 if opens=0 and p_mode<>'base' and distinctn=(case when sm then 4 else 3 end) and mincount=2 and maxcount=2 then
 if sm then best:=hscore+1;bestparts:=jsonb_build_array(jsonb_build_array('머리 합계',hscore),jsonb_build_array('치또이츠',1));
 else best:=3+redcount+doracount+normal::int;bestparts:=jsonb_build_array(jsonb_build_array('삼대자',3),jsonb_build_array('적패',redcount),jsonb_build_array('도라',doracount),jsonb_build_array('탕야오',normal::int));end if;
 end if;
 if sm and distinctn=2 and mincount=4 and maxcount=4 then yak_best:=30;yak_parts:='[["양캉즈",30]]'::jsonb;end if;
 for pair in select array[]::int[] as h where not sm union all select array[x,y] from unnest(p_hand) x cross join unnest(p_hand) y where sm and x<y and x/4=y/4 loop
 head:=pair.h;
 select array_agg(x order by x) into body from unnest(alltiles) x where not x=any(head);
 for part in select array[x,y,z] g from unnest(body) x cross join unnest(body) y cross join unnest(body) z where opens=0 and x<y and y<z and x=body[1] union all select p_open where opens=3 loop
 g1:=part.g;
 select array_agg(x order by x) into g2 from unnest(body) x where not x=any(g1);
 k1:=jjack_private.meld_kind(g1);k2:=jjack_private.meld_kind(g2);
 if k1 is null or k2 is null then continue;end if;
 select min(x/4) into a from unnest(g1) x;select min(x/4) into b from unnest(g2) x;
 total:=2+(k1='trip')::int+(k2='trip')::int;
 parts:=jsonb_build_array(jsonb_build_array('몸통',total));
 if sm then hscore:=case when head[1]/4 in (1,9,10,11) then 2 else 1 end;total:=total+hscore;parts:=parts||jsonb_build_array(jsonb_build_array('머리',hscore));end if;
 select bool_and(x/4 in (2,3,4,6,8,10) and not (x/4<=9 and x%4=0)),bool_and(x/4=11 or (x/4<=9 and x%4=0)) into greenall,redall from unnest(alltiles) x;
 select bool_and(x/4 in (1,9,10,11)) into termall from unnest(body) x;
 if sm and (redall or greenall or termall) then
  t:=case when redall then 30 when greenall then 20 else 15 end;
  if total+t>yak_best then yak_best:=total+t;yak_parts:=parts||jsonb_build_array(jsonb_build_array(case when redall then '슈퍼레드' when greenall then '올그린' else '칭야오' end,t));end if;
  continue;
 end if;
 if redall then t:=case when sm then 30 else 20 end;total:=total+t;parts:=parts||jsonb_build_array(jsonb_build_array('슈퍼레드',t));
 elsif greenall and sm then total:=total+20;parts:=parts||'[["올그린",20]]'::jsonb;
 elsif termall then total:=total+15;parts:=parts||'[["칭야오",15]]'::jsonb;
 elsif greenall then total:=total+10;parts:=parts||'[["올그린",10]]'::jsonb;
 else
 select count(*) filter(where x/4=11 or (x/4<=9 and x%4=0)),bool_and(x/4 between 2 and 8) into redcount,normal from unnest(body) x;
 total:=total+redcount+doracount+normal::int;parts:=parts||jsonb_build_array(jsonb_build_array('적패',redcount),jsonb_build_array('도라',doracount),jsonb_build_array('탕야오',normal::int));
 if exists(select 1 from unnest(g1) x where x/4 in (1,9,10,11)) and exists(select 1 from unnest(g2) x where x/4 in (1,9,10,11)) then total:=total+2;parts:=parts||'[["찬타",2]]'::jsonb;end if;
 if k1='seq' and k2='seq' and a=b and (sm or (p_mode='large' and opens=0)) then t:=case when sm then 4 else 1 end;total:=total+t;parts:=parts||jsonb_build_array(jsonb_build_array('이페코',t));end if;
 if p_mode='large' and k1='trip' and k2='trip' then total:=total+1;parts:=parts||'[["또이또이",1]]'::jsonb;end if;
 if sm and k1='seq' and k2='seq' and abs(a-b)=3 and head[1]/4 between least(a,b) and greatest(a,b)+2 then total:=total+3;parts:=parts||'[["스트레이트",3]]'::jsonb;end if;
 end if;
 if opens>0 then total:=total-1;parts:=parts||'[["치·퐁",-1]]'::jsonb;end if;
 if total>best or (p_mode='large' and total=best and bestparts->0->>0='삼대자') then best:=total;bestparts:=parts;end if;
 end loop;
 end loop;
 if sm and yak_best>0 then return jsonb_build_object('points',yak_best,'parts',yak_parts,'valid',true);end if;
 if bestparts is null then return null;end if;
 select jsonb_agg(x) into bestparts from jsonb_array_elements(bestparts) x where (x->>1)::int<>0;
 return jsonb_build_object('points',best,'parts',bestparts,'valid',best>=(case when sm then 6 else 5 end));
end $function$;
DO $qa$ DECLARE x record; r jsonb; BEGIN
FOR x IN SELECT * FROM (VALUES ('칭야오',ARRAY[4,5,6,36,37,38,8,9],'small',1,ARRAY[]::integer[],20,true,'칭야오'),
('칭야오 특수 머리',ARRAY[4,5,6,36,37,38,40,41],'small',9,ARRAY[]::integer[],21,true,'칭야오'),
('올그린',ARRAY[9,13,17,25,26,27,33,34],'small',8,ARRAY[]::integer[],24,true,'올그린'),
('슈퍼레드',ARRAY[4,8,12,16,20,24,44,45],'small',11,ARRAY[]::integer[],34,true,'슈퍼레드'),
('양캉즈',ARRAY[4,5,6,7,8,9,10,11],'small',1,ARRAY[]::integer[],30,true,'양캉즈'),
('일반 6점',ARRAY[4,5,8,9,24,25,32,33],'small',11,ARRAY[]::integer[],6,true,null),
('일반 9점',ARRAY[20,25,29,21,26,30,33,34],'small',11,ARRAY[]::integer[],9,true,null),
('일반 4점',ARRAY[9,13,17,21,25,29,33,34],'small',11,ARRAY[]::integer[],4,false,null),
('치또이츠',ARRAY[4,5,8,9,24,25,40,41],'small',11,ARRAY[]::integer[],7,true,null),
('기본 칭야오',ARRAY[4,5,6,36,37,38],'base',11,ARRAY[]::integer[],19,true,'칭야오'),
('4~5인 치 올그린',ARRAY[33,34,35],'large',8,ARRAY[9,13,17]::integer[],12,true,'올그린'),
('4~5인 이페코',ARRAY[13,17,21,14,18,22],'large',3,ARRAY[]::integer[],6,true,null)) AS v(label,hand,mode,dora,opened,points,valid,yak) LOOP
r:=jjack_private.score_hand(x.hand,x.mode,x.dora,x.opened);
IF (r->>'points')::int IS DISTINCT FROM x.points OR (r->>'valid')::bool IS DISTINCT FROM x.valid OR (x.yak IS NOT NULL AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'parts') p WHERE p->>0=x.yak)) OR (x.mode='small' AND x.yak IS NOT NULL AND EXISTS(SELECT 1 FROM jsonb_array_elements(r->'parts') p WHERE p->>0 NOT IN ('몸통','머리',x.yak))) OR (x.yak='양캉즈' AND jsonb_array_length(r->'parts')<>1) THEN RAISE EXCEPTION 'Score regression % %',x.label,r; END IF;
END LOOP; END $qa$;