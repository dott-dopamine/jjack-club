set local lock_timeout='1500ms';
create table jjack_private.match_phrases (
 id integer primary key check(id between 10 and 1000000),
 slot integer not null check(slot between 10 and 45),
 phrase text not null check(char_length(phrase) between 1 and 8 and phrase=btrim(phrase) and phrase !~ '[[:cntrl:]]'),
 active boolean not null default true
);
create unique index match_phrase_slot on jjack_private.match_phrases(slot) where active;
create unique index match_phrase_text on jjack_private.match_phrases(phrase) where active;
alter table jjack_private.match_phrases enable row level security;
revoke all on jjack_private.match_phrases from public,anon,authenticated;
insert into jjack_private.match_phrases(id,slot,phrase) values (10,10,'빨리해'),(11,11,'헐'),(12,12,'안돼'),(13,13,'신난다'),(14,14,'누구야?'),(15,15,'나이스!'),(16,16,'잠깐만'),(17,17,'아깝다'),(18,18,'ㅋㅋㅋ');
create function public.jjack_phrase_list() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_agg(jsonb_build_object('id',id,'text',phrase) order by slot) from jjack_private.match_phrases where active
$$;
revoke all on function public.jjack_phrase_list() from public;
grant execute on function public.jjack_phrase_list() to anon,authenticated;
create function public.jjack_phrase_save(p_id integer,p_text text) returns jsonb language plpgsql security definer set search_path='' as $$
declare pos integer; next_id integer; val text:=btrim(p_text);
begin
 if not exists(select 1 from public.dott_admin_members where user_id=auth.uid() and role='owner') then raise exception 'Forbidden' using errcode='42501'; end if;
 if val is null or char_length(val) not between 1 and 8 or val ~ '[[:cntrl:]]' or val !~ '[^[:space:]​‌‍﻿]' then return '{"error":"문구를 1~8자로 입력해 주세요."}'::jsonb; end if;
 lock table jjack_private.match_phrases in share row exclusive mode;
 if exists(select 1 from jjack_private.match_phrases where active and phrase=val and id is distinct from p_id) then return '{"error":"이미 있는 문구예요."}'::jsonb; end if;
 select max(id)+1 into next_id from jjack_private.match_phrases;
 if p_id is null then
 select max(slot)+1 into pos from jjack_private.match_phrases;
 if pos>45 then return '{"error":"최대 36개까지 등록할 수 있어요."}'::jsonb; end if;
 else
 select slot into pos from jjack_private.match_phrases where id=p_id and active;
 if not found then return '{"error":"이미 변경된 문구예요. 목록을 다시 열어 주세요."}'::jsonb;end if;
 if exists(select 1 from jjack_private.match_phrases where id=p_id and phrase=val) then return public.jjack_phrase_list(); end if;
 update jjack_private.match_phrases set active=false where id=p_id;
 end if;
 insert into jjack_private.match_phrases(id,slot,phrase) values(next_id,pos,val);
 return public.jjack_phrase_list();
end $$;
revoke all on function public.jjack_phrase_save(integer,text) from public,anon;
grant execute on function public.jjack_phrase_save(integer,text) to authenticated;
do $change$
declare src text:=pg_get_functiondef('jjack_private.match_react(uuid,uuid,integer)'::regprocedure);
 pres text:=pg_get_functiondef('jjack_private.add_match_presence(uuid,jsonb)'::regprocedure);
begin
 if strpos(src,'p_emoji not between 0 and 18 then')=0 or strpos(src,'''id'',p_emoji,''until''')=0 or strpos(pres,'''id'',p.reaction_id,''until''')=0 then raise exception 'unexpected function';end if;
 alter table jjack_private.match_players drop constraint match_players_reaction_id_check, add constraint match_players_reaction_id_check check(reaction_id between 0 and 1000000);
 execute replace(replace(src,'p_emoji not between 0 and 18 then','p_emoji < 0 or (p_emoji>=10 and not exists(select 1 from jjack_private.match_phrases where id=p_emoji and active)) then'),'''id'',p_emoji,''until''','''id'',p_emoji,''phrase'',(select phrase from jjack_private.match_phrases where id=p_emoji),''until''');
 execute replace(pres,'''id'',p.reaction_id,''until''','''id'',p.reaction_id,''phrase'',(select phrase from jjack_private.match_phrases where id=p.reaction_id),''until''');
end $change$;
notify pgrst,'reload schema';