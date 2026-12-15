-- pg_net is new in this project. Prevent client access to worker request headers.
revoke all on schema net from public,anon,authenticated;
revoke all on all tables in schema net from public,anon,authenticated;
revoke all on all sequences in schema net from public,anon,authenticated;
revoke execute on all functions in schema net from public,anon,authenticated;
-- Automatic synchronization of new saved or historical parts. No job is sent when caught up.
select cron.schedule('jjack-art-storage-sync','*/5 * * * *',$job$select jjack_private.art_storage_enqueue();$job$);
