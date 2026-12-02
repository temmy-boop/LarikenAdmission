-- 0007 — restore service_role privileges
--
-- 0004 revokes all table privileges from anon and authenticated so the client has
-- no write path. Supabase's service_role carries BYPASSRLS but still needs table
-- privileges for PostgREST/Edge Functions, and the blanket revoke can leave it
-- with only TRIGGER/TRUNCATE/REFERENCES. Grant it full server-side access back.
--
-- Nothing here weakens client security: service_role keys never leave the server.

grant all privileges on all tables in schema public to service_role;
grant all privileges on all sequences in schema public to service_role;
grant execute on all functions in schema public to service_role;

alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant all on sequences to service_role;
alter default privileges in schema public grant execute on functions to service_role;
