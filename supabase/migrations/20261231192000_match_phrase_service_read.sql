grant select on table jjack_private.match_phrases to service_role;
do $$
begin
 if not has_table_privilege('service_role','jjack_private.match_phrases','select')
 or has_table_privilege('anon','jjack_private.match_phrases','select')
 or has_table_privilege('authenticated','jjack_private.match_phrases','update')
 then raise exception 'Invalid match phrase privileges'; end if;
end $$;
