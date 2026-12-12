-- 7 minutes (workout-app): online opslag in Supabase
-- Plak dit in Supabase > SQL Editor en klik op Run. Je kunt het veilig vaker draaien.
-- Werkt naast de tabellen van de mannengroep-app; alles begint met "seven_".
--
-- Hoe het beveiligd is:
-- * De tabel zelf is dicht (RLS aan, geen policies): de app kan er niet direct in lezen of schrijven.
-- * De app praat alleen via de functies hieronder, en die controleren steeds naam + pincode.
-- * Pincodes worden versleuteld (bcrypt) opgeslagen.
-- * Na 5 foute pincodes is een account 15 minuten geblokkeerd.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.seven_users (
  id           uuid primary key default gen_random_uuid(),
  name         text not null,
  name_key     text not null unique,
  pin_hash     text not null,
  data         jsonb not null default '{}'::jsonb,
  failed       int not null default 0,
  locked_until timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

alter table public.seven_users add column if not exists visible boolean not null default true;
alter table public.seven_users add column if not exists is_admin boolean not null default false;
alter table public.seven_users enable row level security;
revoke all on table public.seven_users from anon, authenticated;

-- Gedeelde workouts via een link (korte code)
create table if not exists public.seven_shares (
  code       text primary key,
  from_id    uuid references public.seven_users(id) on delete set null,
  from_name  text,
  payload    jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.seven_shares enable row level security;
revoke all on table public.seven_shares from anon, authenticated;

-- Workouts die iemand rechtstreeks naar een andere gebruiker stuurt
create table if not exists public.seven_inbox (
  id         uuid primary key default gen_random_uuid(),
  to_id      uuid not null references public.seven_users(id) on delete cascade,
  from_name  text not null,
  payload    jsonb not null,
  created_at timestamptz not null default now()
);
create index if not exists seven_inbox_to on public.seven_inbox(to_id);
alter table public.seven_inbox enable row level security;
revoke all on table public.seven_inbox from anon, authenticated;

-- Interne controle van naam + pincode (niet direct aan te roepen door de app)
create or replace function public.seven_auth(p_name text, p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  u public.seven_users;
begin
  select * into u from public.seven_users where name_key = lower(trim(p_name));
  if not found then
    return jsonb_build_object('ok', false, 'err', 'onbekend');
  end if;
  if u.locked_until is not null and u.locked_until > now() then
    return jsonb_build_object('ok', false, 'err', 'geblokkeerd');
  end if;
  if u.pin_hash <> crypt(coalesce(p_pin, ''), u.pin_hash) then
    update public.seven_users
       set failed = failed + 1,
           locked_until = case when failed + 1 >= 5 then now() + interval '15 minutes' else null end
     where id = u.id;
    return jsonb_build_object('ok', false, 'err', 'pin');
  end if;
  update public.seven_users set failed = 0, locked_until = null where id = u.id and failed > 0;
  return jsonb_build_object('ok', true, 'id', u.id);
end $$;

-- Nieuw account
drop function if exists public.seven_register(text, text, jsonb);
create or replace function public.seven_register(p_name text, p_pin text, p_data jsonb default '{}'::jsonb, p_visible boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  n text := trim(coalesce(p_name, ''));
begin
  if length(n) < 1 or length(n) > 40 or coalesce(p_pin, '') !~ '^[0-9]{4,8}$' then
    return jsonb_build_object('ok', false, 'err', 'ongeldig');
  end if;
  if pg_column_size(p_data) > 500000 then
    return jsonb_build_object('ok', false, 'err', 'groot');
  end if;
  if exists (select 1 from public.seven_users where name_key = lower(n)) then
    return jsonb_build_object('ok', false, 'err', 'bestaat');
  end if;
  insert into public.seven_users (name, name_key, pin_hash, data, visible)
  values (n, lower(n), crypt(p_pin, gen_salt('bf')), coalesce(p_data, '{}'::jsonb), coalesce(p_visible, true));
  return jsonb_build_object('ok', true, 'name', n);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'err', 'bestaat');
end $$;

-- Inloggen en gegevens ophalen
create or replace function public.seven_login(p_name text, p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  a jsonb := public.seven_auth(p_name, p_pin);
  u public.seven_users;
begin
  if not (a->>'ok')::boolean then return a; end if;
  select * into u from public.seven_users where id = (a->>'id')::uuid;
  return jsonb_build_object('ok', true, 'name', u.name, 'data', u.data, 'visible', u.visible, 'admin', u.is_admin);
end $$;

-- Gegevens opslaan
create or replace function public.seven_save(p_name text, p_pin text, p_data jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  a jsonb := public.seven_auth(p_name, p_pin);
begin
  if not (a->>'ok')::boolean then return a; end if;
  if pg_column_size(p_data) > 500000 then
    return jsonb_build_object('ok', false, 'err', 'groot');
  end if;
  update public.seven_users set data = coalesce(p_data, '{}'::jsonb), updated_at = now()
   where id = (a->>'id')::uuid;
  return jsonb_build_object('ok', true);
end $$;

-- Account verwijderen
create or replace function public.seven_delete(p_name text, p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  a jsonb := public.seven_auth(p_name, p_pin);
begin
  if not (a->>'ok')::boolean then return a; end if;
  delete from public.seven_users where id = (a->>'id')::uuid;
  return jsonb_build_object('ok', true);
end $$;

-- Wie gebruikt de app nog meer (alleen wie vindbaar is, en alleen voor ingelogde gebruikers)
create or replace function public.seven_people(p_name text, p_pin text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a jsonb := public.seven_auth(p_name, p_pin);
begin
  if not (a->>'ok')::boolean then return a; end if;
  return jsonb_build_object('ok', true, 'people', coalesce((
    select jsonb_agg(name order by lower(name)) from (
      select name from public.seven_users
       where visible and id <> (a->>'id')::uuid order by lower(name) limit 500) t), '[]'::jsonb));
end $$;

-- Vindbaar zijn aan- of uitzetten
create or replace function public.seven_set_visible(p_name text, p_pin text, p_visible boolean)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a jsonb := public.seven_auth(p_name, p_pin);
begin
  if not (a->>'ok')::boolean then return a; end if;
  update public.seven_users set visible = coalesce(p_visible, true) where id = (a->>'id')::uuid;
  return jsonb_build_object('ok', true);
end $$;

-- Workout rechtstreeks naar een andere gebruiker sturen
create or replace function public.seven_send(p_name text, p_pin text, p_to text, p_payload jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a jsonb := public.seven_auth(p_name, p_pin); me text; t uuid;
begin
  if not (a->>'ok')::boolean then return a; end if;
  if pg_column_size(p_payload) > 200000 then return jsonb_build_object('ok', false, 'err', 'groot'); end if;
  select id into t from public.seven_users where name_key = lower(trim(p_to)) and visible;
  if t is null then return jsonb_build_object('ok', false, 'err', 'onbekend'); end if;
  if (select count(*) from public.seven_inbox where to_id = t) >= 100 then
    return jsonb_build_object('ok', false, 'err', 'vol');
  end if;
  select name into me from public.seven_users where id = (a->>'id')::uuid;
  insert into public.seven_inbox (to_id, from_name, payload) values (t, me, p_payload);
  return jsonb_build_object('ok', true);
end $$;

-- Ontvangen workouts bekijken
create or replace function public.seven_inbox_list(p_name text, p_pin text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a jsonb := public.seven_auth(p_name, p_pin);
begin
  if not (a->>'ok')::boolean then return a; end if;
  return jsonb_build_object('ok', true, 'items', coalesce((
    select jsonb_agg(jsonb_build_object('id', id, 'from', from_name, 'payload', payload, 'at', created_at) order by created_at desc)
      from public.seven_inbox where to_id = (a->>'id')::uuid), '[]'::jsonb));
end $$;

-- Ontvangen workout weghalen (na toevoegen of weigeren)
create or replace function public.seven_inbox_remove(p_name text, p_pin text, p_id uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a jsonb := public.seven_auth(p_name, p_pin);
begin
  if not (a->>'ok')::boolean then return a; end if;
  delete from public.seven_inbox where id = p_id and to_id = (a->>'id')::uuid;
  return jsonb_build_object('ok', true);
end $$;

-- Deellink maken: geeft een korte code terug
create or replace function public.seven_share_create(p_name text, p_pin text, p_payload jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a jsonb := public.seven_auth(p_name, p_pin); me text; c text; b bytea; i int;
  abc constant text := 'abcdefghjkmnpqrstuvwxyz23456789';
begin
  if not (a->>'ok')::boolean then return a; end if;
  if pg_column_size(p_payload) > 200000 then return jsonb_build_object('ok', false, 'err', 'groot'); end if;
  select name into me from public.seven_users where id = (a->>'id')::uuid;
  loop
    b := gen_random_bytes(7); c := '';
    for i in 0..6 loop c := c || substr(abc, (get_byte(b, i) % 31) + 1, 1); end loop;
    begin
      insert into public.seven_shares (code, from_id, from_name, payload) values (c, (a->>'id')::uuid, me, p_payload);
      exit;
    exception when unique_violation then
      -- code bestond al: nieuwe proberen
    end;
  end loop;
  return jsonb_build_object('ok', true, 'code', c);
end $$;

-- Deellink openen (ook zonder account)
create or replace function public.seven_share_get(p_code text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare s public.seven_shares;
begin
  select * into s from public.seven_shares where code = lower(trim(p_code));
  if not found then return jsonb_build_object('ok', false, 'err', 'link'); end if;
  return jsonb_build_object('ok', true, 'payload', s.payload, 'from', s.from_name);
end $$;

-- Rechten: de app (anon) mag alleen deze vier functies gebruiken
revoke all on function public.seven_auth(text, text) from public, anon, authenticated;
revoke all on function public.seven_register(text, text, jsonb, boolean) from public;
revoke all on function public.seven_login(text, text) from public;
revoke all on function public.seven_save(text, text, jsonb) from public;
revoke all on function public.seven_delete(text, text) from public;
grant execute on function public.seven_register(text, text, jsonb, boolean) to anon, authenticated;
grant execute on function public.seven_login(text, text) to anon, authenticated;
grant execute on function public.seven_save(text, text, jsonb) to anon, authenticated;
grant execute on function public.seven_delete(text, text) to anon, authenticated;

do $$
declare f text;
begin
  foreach f in array array['seven_people(text, text)','seven_set_visible(text, text, boolean)','seven_send(text, text, text, jsonb)',
    'seven_inbox_list(text, text)','seven_inbox_remove(text, text, uuid)','seven_share_create(text, text, jsonb)','seven_share_get(text)'] loop
    execute 'revoke all on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to anon, authenticated';
  end loop;
end $$;

-- ===== Pincode wijzigen en beheer (versie 2) =====
alter table public.seven_users add column if not exists is_admin boolean not null default false;

-- Eigen pincode wijzigen
create or replace function public.seven_change_pin(p_name text, p_pin text, p_new text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a jsonb := public.seven_auth(p_name, p_pin);
begin
  if not (a->>'ok')::boolean then return a; end if;
  if coalesce(p_new, '') !~ '^[0-9]{4,8}$' then return jsonb_build_object('ok', false, 'err', 'ongeldig'); end if;
  update public.seven_users set pin_hash = crypt(p_new, gen_salt('bf')) where id = (a->>'id')::uuid;
  return jsonb_build_object('ok', true);
end $$;

-- Beheer: lijst van alle gebruikers (alleen voor beheerders)
create or replace function public.seven_admin_users(p_name text, p_pin text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a jsonb := public.seven_auth(p_name, p_pin);
begin
  if not (a->>'ok')::boolean then return a; end if;
  if not exists (select 1 from public.seven_users where id = (a->>'id')::uuid and is_admin) then
    return jsonb_build_object('ok', false, 'err', 'geenbeheer');
  end if;
  return jsonb_build_object('ok', true, 'users', coalesce((
    select jsonb_agg(jsonb_build_object('name', name, 'created', created_at, 'updated', updated_at,
             'locked', coalesce(locked_until > now(), false), 'admin', is_admin) order by lower(name))
      from public.seven_users), '[]'::jsonb));
end $$;

-- Beheer: pincode van iemand anders resetten (en blokkade opheffen)
create or replace function public.seven_admin_reset(p_name text, p_pin text, p_target text, p_new text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a jsonb := public.seven_auth(p_name, p_pin); n int;
begin
  if not (a->>'ok')::boolean then return a; end if;
  if not exists (select 1 from public.seven_users where id = (a->>'id')::uuid and is_admin) then
    return jsonb_build_object('ok', false, 'err', 'geenbeheer');
  end if;
  if coalesce(p_new, '') !~ '^[0-9]{4,8}$' then return jsonb_build_object('ok', false, 'err', 'ongeldig'); end if;
  update public.seven_users set pin_hash = crypt(p_new, gen_salt('bf')), failed = 0, locked_until = null
   where name_key = lower(trim(p_target));
  get diagnostics n = row_count;
  if n = 0 then return jsonb_build_object('ok', false, 'err', 'onbekend'); end if;
  return jsonb_build_object('ok', true);
end $$;

do $$
declare f text;
begin
  foreach f in array array['seven_change_pin(text, text, text)','seven_admin_users(text, text)','seven_admin_reset(text, text, text, text)'] loop
    execute 'revoke all on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to anon, authenticated';
  end loop;
end $$;
