-- Production migration: room-configured 1–4 dealer rotations; existing rooms default to four.

select pg_advisory_xact_lock(713501,91);
alter table jjack_private.rooms add column rotations integer not null default 4 check(rotations between 1 and 4);
alter table jjack_private.match_series_state drop constraint match_series_state_hand_total_check, add constraint match_series_state_hand_total_check check(hand_total in (2,3,4,5,6,8,9,10,12,15,16,20));
do $migration$
declare olddef text; newdef text;
begin
 olddef:=pg_get_functiondef('jjack_private.room_action(uuid,text,uuid,jsonb)'::regprocedure);
 newdef:=replace(olddef,$a$cap int; ast boolean;$a$,$b$cap int; ast boolean; rotations int;$b$);
 newdef:=replace(newdef,$a$cap:=(p_data->>'capacity')::int;ast:=(p_data->>'assist')::boolean;$a$,$b$cap:=(p_data->>'capacity')::int;ast:=(p_data->>'assist')::boolean;
 if p_data ? 'rotations' then
  if (p_data->'rotations') not in ('1'::jsonb,'2'::jsonb,'3'::jsonb,'4'::jsonb) then return jsonb_build_object('ok',false,'code','invalid');end if;
  rotations:=((p_data->>'rotations')::numeric)::int;
 else rotations:=4;end if;$b$);
 newdef:=replace(newdef,$a$rooms(title,host_id,mode,capacity,assist) values(nm,p_account,md,cap,ast)$a$,$b$rooms(title,host_id,mode,capacity,assist,rotations) values(nm,p_account,md,cap,ast,rotations)$b$);
 if strpos(newdef,'rotations int;')=0 or strpos(newdef,'rotations:=4')=0 or strpos(newdef,'assist,rotations) values')=0 then raise exception 'room action mismatch';end if;
 execute newdef;
 olddef:=pg_get_functiondef('jjack_private.room_snapshot(uuid)'::regprocedure);
 newdef:=replace(olddef,'r.capacity,r.assist,r.created_at','r.capacity,r.assist,r.rotations,r.created_at');
 newdef:=replace(newdef,$a$'capacity',r.capacity,'assist',r.assist$a$,$b$'capacity',r.capacity,'rotations',r.rotations,'assist',r.assist$b$);
 if strpos(newdef,'r.assist,r.rotations,r.created_at')=0 or strpos(newdef,$a$'rotations',r.rotations$a$)=0 then raise exception 'snapshot mismatch';end if;
 execute newdef;
 olddef:=pg_get_functiondef('jjack_private.series_init(uuid)'::regprocedure);
 newdef:=replace(olddef,'declare g jjack_private.matches%rowtype;','declare g jjack_private.matches%rowtype; rotations int;');
 newdef:=replace(newdef,' insert into jjack_private.match_series_state(', ' select r.rotations into strict rotations from jjack_private.rooms r where r.id=g.room_id;
 insert into jjack_private.match_series_state(');
 newdef:=replace(newdef,'g.capacity*4','g.capacity*rotations');
 if strpos(newdef,'rotations int;')=0 or strpos(newdef,'into strict rotations')=0 or strpos(newdef,'g.capacity*rotations')=0 then raise exception 'series init mismatch';end if;
 execute newdef;
 olddef:=pg_get_functiondef('jjack_private.series_snapshot_info(uuid,uuid)'::regprocedure);
 newdef:=replace(olddef,$a$'hand_total',s.hand_total,'round'$a$,$b$'hand_total',s.hand_total,'rotations',s.hand_total/g.capacity,'round'$b$);
 if newdef=olddef then raise exception 'series snapshot mismatch';end if;
 execute newdef;
end $migration$;
