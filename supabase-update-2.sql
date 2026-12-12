-- 7 minutes: update 2 (pincode wijzigen + beheer). Plak in de SQL Editor en klik op Run.
-- Daarna, met jouw naam: update public.seven_users set is_admin = true where name_key = lower('Erwin');

alter table public.seven_users add column if not exists is_admin boolean not null default false;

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
