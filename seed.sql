-- a made-up database, shaped like a Supabase one
create role supabase_auth_admin nologin;
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create role "app.owner" login password 'made-up-pw' nosuperuser bypassrls createrole;
create schema extensions;
create extension pg_trgm schema extensions;
create extension pgcrypto schema extensions;
create schema auth authorization supabase_auth_admin;
create type auth.level as enum ('aal1', 'aal2');
create table auth.users (id uuid primary key default gen_random_uuid(), email text unique, encrypted_password text, created_at timestamptz default now());
create table auth.sessions (id uuid primary key, user_id uuid references auth.users(id) on delete cascade, aal auth.level);
create table auth.refresh_tokens (id bigserial primary key, token text, session_id uuid references auth.sessions(id));
create table auth.mfa_amr_claims (id uuid primary key, session_id uuid references auth.sessions(id));
create table auth.audit_log_entries (id uuid primary key, payload json);
create table auth.flow_state (id uuid primary key);
create table auth.one_time_tokens (id uuid primary key);
create table auth.schema_migrations (version text primary key);
insert into auth.schema_migrations values ('1');
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'auth' loop
    execute format('alter table auth.%I owner to supabase_auth_admin', t); end loop; end $$;
alter function auth.uid() owner to supabase_auth_admin;
grant usage on schema auth to "app.owner", anon, authenticated;
grant all on all tables in schema auth to "app.owner";
grant all on all sequences in schema auth to "app.owner";
revoke all on auth.schema_migrations from "app.owner";
alter schema public owner to "app.owner";
grant usage on schema public, extensions to anon, authenticated, service_role, "app.owner";
set role "app.owner";
create table public.profiles (id uuid primary key references auth.users(id) on delete cascade, name text not null);
create table public.foods (id bigint generated always as identity primary key, name text not null, kcal numeric(8,1));
create index on public.foods using gin (lower(name) extensions.gin_trgm_ops);
create table public.water (id uuid primary key default gen_random_uuid(), who uuid references public.profiles(id) on delete cascade, ml int check (ml > 0), key text default encode(extensions.gen_random_bytes(8), 'hex'));
create table public.backups (id bigserial primary key, made_at timestamptz default now(), ok boolean, bytes bigint, things bigint);
alter table public.profiles enable row level security;
alter table public.water enable row level security;
create policy mine on public.profiles for all to authenticated using (id = auth.uid());
create policy mine on public.water for all to authenticated using (who = auth.uid());
revoke all on public.backups from public;
create function public.new_person() returns trigger language plpgsql security definer set search_path = '' as $$
begin insert into public.profiles (id, name) values (new.id, 'Made up ' || new.email); return new; end $$;
create function public.uses_missing() returns void language plpgsql as $$ begin perform cron.nothing(); end $$;
create function public.backup_done(p_ok boolean, p_bytes bigint default null, p_things bigint default null) returns void language sql as $$
  insert into public.backups (ok, bytes, things) values (p_ok, p_bytes, p_things) $$;
reset role;
create trigger on_new_person after insert on auth.users for each row execute function public.new_person();
insert into auth.users (email, encrypted_password) select 'person' || g || '@example.com', 'made-up' from generate_series(1, 40) g;
insert into public.water (who, ml) select p.id, 250 from public.profiles p, generate_series(1, 50);
insert into public.foods (name, kcal) select 'Made-up food ' || g, g from generate_series(1, 2000) g;
insert into auth.sessions select gen_random_uuid(), id, 'aal1' from auth.users;
insert into auth.refresh_tokens (token, session_id) select 'SECRETTOKEN', id from auth.sessions;
