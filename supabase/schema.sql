-- Cavey: database for the study zone and gaming lounge app.
-- Paste the whole file into the Supabase SQL editor and run it once.
--
-- The app never reads or writes tables directly. Everything goes through the
-- functions at the bottom, and only an admin can change anyone's hours.

create extension if not exists pgcrypto with schema extensions;
create schema if not exists private;

-- ---------------------------------------------------------------- tables

create type public.plan_kind as enum ('study', 'gaming');

create table public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  phone       text unique check (phone ~ '^[1-9][0-9]{7,14}$'),
  email       text unique,
  full_name   text not null check (char_length(full_name) between 1 and 80),
  is_admin    boolean not null default false,
  created_at  timestamptz not null default now(),
  constraint profiles_login check (num_nonnulls(phone, email) = 1)
);

-- While a session runs, started_at is set and remaining_seconds is the balance
-- at that moment. The live balance is remaining_seconds minus the time since.
create table public.plans (
  user_id            uuid not null references public.profiles (id) on delete cascade,
  kind               public.plan_kind not null,
  total_seconds      integer not null default 0 check (total_seconds >= 0),
  remaining_seconds  integer not null default 0 check (remaining_seconds >= 0),
  started_at         timestamptz,
  primary key (user_id, kind)
);

create table public.time_entries (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  kind        public.plan_kind not null,
  seconds     integer not null,
  reason      text not null check (reason in ('added', 'removed', 'session')),
  created_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now()
);
create index time_entries_user_idx on public.time_entries (user_id, id desc);

create table public.suggestions (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  body        text not null check (char_length(body) between 1 and 1000),
  created_at  timestamptz not null default now()
);
create index suggestions_user_idx on public.suggestions (user_id, created_at desc);

alter table public.profiles     enable row level security;
alter table public.plans        enable row level security;
alter table public.time_entries enable row level security;
alter table public.suggestions  enable row level security;

-- No policies on purpose: with row level security on and no grants, the API
-- roles cannot touch these tables at all.
revoke all on public.profiles, public.plans, public.time_entries, public.suggestions
  from public, anon, authenticated;
revoke all on schema private from public, anon, authenticated;

-- ---------------------------------------------------------------- sign up

-- Members sign in with a phone number. Supabase stores it as the login name
-- <digits>@phone.cavey.invalid (".invalid" can never receive mail). An account with
-- an ordinary email can only be added in the Supabase dashboard, for an admin.
create function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_email text := coalesce(new.email, '');
  v_phone text := substring(v_email from '^([1-9][0-9]{7,14})@phone\.cavey\.invalid$');
  v_name  text := left(btrim(coalesce(new.raw_user_meta_data ->> 'full_name', '')), 80);
begin
  if v_email = '' or (v_phone is null and v_email like '%.invalid') then
    raise exception 'Cavey accounts need a phone number';
  end if;
  insert into public.profiles (id, phone, email, full_name)
  values (new.id, v_phone, case when v_phone is null then v_email end, coalesce(nullif(v_name, ''), 'Member'));
  insert into public.plans (user_id, kind) values (new.id, 'study'), (new.id, 'gaming');
  return new;
end $$;

create trigger cavey_new_user after insert on auth.users
  for each row execute function private.handle_new_user();

-- ---------------------------------------------------------------- helpers

create function private.require_admin() returns uuid
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and is_admin) then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  return auth.uid();
end $$;

create function private.live_seconds(p public.plans) returns integer
language sql stable set search_path = '' as $$
  select case when p.started_at is null then p.remaining_seconds
    else greatest(0, p.remaining_seconds
      - floor(extract(epoch from (now() - p.started_at)))::integer) end
$$;

create function private.plans_json(p_user uuid) returns json
language sql stable security definer set search_path = '' as $$
  select coalesce(json_agg(json_build_object(
    'kind', p.kind,
    'total_seconds', p.total_seconds,
    'remaining_seconds', private.live_seconds(p),
    'running', p.started_at is not null and private.live_seconds(p) > 0
  ) order by p.kind), '[]'::json)
  from public.plans p where p.user_id = p_user
$$;

create function private.member_json(p_user uuid) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'id', u.id, 'phone', u.phone, 'email', u.email, 'full_name', u.full_name, 'is_admin', u.is_admin,
    'plans', private.plans_json(u.id))
  from public.profiles u where u.id = p_user
$$;

create function private.detail_json(p_user uuid) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'member', private.member_json(p_user),
    'entries', coalesce((
      select json_agg(json_build_object(
        'id', e.id, 'kind', e.kind, 'seconds', e.seconds, 'reason', e.reason,
        'created_at', extract(epoch from e.created_at)) order by e.id desc)
      from (select * from public.time_entries where user_id = p_user
            order by id desc limit 50) e), '[]'::json))
$$;

-- Ends a session: books the time used and stops the clock.
create function private.close_session(p_user uuid, p_kind public.plan_kind, p_by uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v public.plans;
  v_left integer;
begin
  select * into v from public.plans where user_id = p_user and kind = p_kind for update;
  if v.started_at is null then return; end if;
  v_left := private.live_seconds(v);
  update public.plans set remaining_seconds = v_left, started_at = null
    where user_id = p_user and kind = p_kind;
  if v.remaining_seconds > v_left then
    insert into public.time_entries (user_id, kind, seconds, reason, created_by)
    values (p_user, p_kind, v_left - v.remaining_seconds, 'session', p_by);
  end if;
end $$;

-- ---------------------------------------------------------------- app: members

create function public.my_status() returns json
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;
  return private.member_json(auth.uid());
end $$;

create function public.send_suggestion(p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_body text := btrim(coalesce(p_body, ''));
begin
  if auth.uid() is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;
  if char_length(v_body) not between 1 and 1000 then
    raise exception 'A suggestion needs 1 to 1000 characters' using errcode = '22023';
  end if;
  if (select count(*) from public.suggestions
      where user_id = auth.uid() and created_at > now() - interval '1 day') >= 10 then
    raise exception 'You can send 10 suggestions a day' using errcode = '54000';
  end if;
  insert into public.suggestions (user_id, body) values (auth.uid(), v_body);
end $$;

-- ---------------------------------------------------------------- app: admin

create function public.admin_members(p_search text default '') returns json
language plpgsql stable security definer set search_path = '' as $$
declare
  v_text   text := lower(btrim(coalesce(p_search, '')));
  v_digits text := ltrim(regexp_replace(coalesce(p_search, ''), '[^0-9]', '', 'g'), '0');
begin
  perform private.require_admin();
  return json_build_object(
    'total', (select count(*) from public.profiles where not is_admin),
    'studying', (select count(*) from public.plans p
                 where p.kind = 'study' and p.started_at is not null and private.live_seconds(p) > 0),
    'gaming', (select count(*) from public.plans p
               where p.kind = 'gaming' and p.started_at is not null and private.live_seconds(p) > 0),
    'members', coalesce((
      select json_agg(private.member_json(m.id) order by m.active desc, m.created_at desc)
      from (
        select u.id, u.created_at, exists (
          select 1 from public.plans p where p.user_id = u.id
            and p.started_at is not null and private.live_seconds(p) > 0) as active
        from public.profiles u
        where not u.is_admin and (v_text = ''
           or strpos(lower(u.full_name), v_text) > 0
           or (v_digits <> '' and strpos(u.phone, v_digits) > 0))
        order by active desc, u.created_at desc
        limit 200) m), '[]'::json));
end $$;

create function public.admin_member(p_user uuid) returns json
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_admin();
  return private.detail_json(p_user);
end $$;

-- Positive minutes add time, negative minutes take it away (never below zero).
create function public.admin_add_time(p_user uuid, p_kind public.plan_kind, p_minutes integer)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_admin uuid := private.require_admin();
  v       public.plans;
  v_live  integer;
  v_delta integer;
begin
  if p_minutes is null or p_minutes = 0 or abs(p_minutes) > 60000 then
    raise exception 'Choose between 1 minute and 1000 hours' using errcode = '22023';
  end if;
  select * into v from public.plans where user_id = p_user and kind = p_kind for update;
  if not found then
    raise exception 'Member not found' using errcode = 'P0002';
  end if;

  v_live := private.live_seconds(v);
  if v.started_at is not null and (v_live = 0 or v_live + p_minutes * 60 <= 0) then
    perform private.close_session(p_user, p_kind, v_admin);
    select * into v from public.plans where user_id = p_user and kind = p_kind;
  end if;

  v_delta := greatest(p_minutes * 60, -v_live);
  if v_delta <> 0 then
    update public.plans set
      remaining_seconds = v.remaining_seconds + v_delta,
      total_seconds = case when v_delta > 0 then v_live + v_delta else v.total_seconds end
      where user_id = p_user and kind = p_kind;
    insert into public.time_entries (user_id, kind, seconds, reason, created_by)
    values (p_user, p_kind, v_delta, case when v_delta > 0 then 'added' else 'removed' end, v_admin);
  end if;
  return private.detail_json(p_user);
end $$;

create function public.admin_set_session(p_user uuid, p_kind public.plan_kind, p_running boolean)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_admin uuid := private.require_admin();
  v       public.plans;
begin
  select * into v from public.plans where user_id = p_user and kind = p_kind for update;
  if not found then
    raise exception 'Member not found' using errcode = 'P0002';
  end if;
  -- A session whose time already ran out is closed first, then judged as stopped.
  if v.started_at is not null and (not p_running or private.live_seconds(v) = 0) then
    perform private.close_session(p_user, p_kind, v_admin);
    select * into v from public.plans where user_id = p_user and kind = p_kind;
  end if;
  if p_running and v.started_at is null then
    if v.remaining_seconds = 0 then
      raise exception 'No time left. Add hours first' using errcode = '22023';
    end if;
    update public.plans set started_at = now() where user_id = p_user and kind = p_kind;
  end if;
  return private.detail_json(p_user);
end $$;

-- Members have no email, so the desk resets forgotten passwords.
create function public.admin_reset_password(p_user uuid, p_password text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_admin();
  if char_length(coalesce(p_password, '')) < 8 or octet_length(p_password) > 72 then
    raise exception 'A password needs 8 to 72 characters' using errcode = '22023';
  end if;
  update auth.users set
    encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf', 10)),
    updated_at = now()
    where id = p_user;
  if not found then
    raise exception 'Member not found' using errcode = 'P0002';
  end if;
  delete from auth.sessions where user_id = p_user;
end $$;

create function public.admin_suggestions() returns json
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_admin();
  return coalesce((
    select json_agg(json_build_object(
      'id', s.id, 'body', s.body, 'full_name', u.full_name, 'phone', u.phone,
      'created_at', extract(epoch from s.created_at)) order by s.id desc)
    from (select * from public.suggestions order by id desc limit 200) s
    join public.profiles u on u.id = s.user_id), '[]'::json);
end $$;

-- ---------------------------------------------------------------- permissions

revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function
  public.my_status(), public.send_suggestion(text), public.admin_members(text),
  public.admin_member(uuid), public.admin_add_time(uuid, public.plan_kind, integer),
  public.admin_set_session(uuid, public.plan_kind, boolean),
  public.admin_reset_password(uuid, text), public.admin_suggestions()
  from public, anon;
grant execute on function
  public.my_status(), public.send_suggestion(text), public.admin_members(text),
  public.admin_member(uuid), public.admin_add_time(uuid, public.plan_kind, integer),
  public.admin_set_session(uuid, public.plan_kind, boolean),
  public.admin_reset_password(uuid, text), public.admin_suggestions()
  to authenticated;

-- ---------------------------------------------------------------- first admin

-- Add the user under Authentication, Users first, with an email and password. Then
-- run this in the SQL editor with the same email (or a member's full phone number):
--   select private.make_admin('desk@example.com');
create function private.make_admin(p_login text) returns text
language plpgsql security definer set search_path = '' as $$
begin
  update public.profiles
    set is_admin = true, full_name = case when full_name = 'Member' then 'Cavey admin' else full_name end
    where phone = p_login or email = lower(btrim(p_login));
  if not found then
    raise exception 'No Cavey account uses %', p_login;
  end if;
  return p_login || ' is now an admin';
end $$;
revoke execute on function private.make_admin(text) from public, anon, authenticated;
