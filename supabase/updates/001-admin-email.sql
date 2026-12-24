-- Update 1: lets an admin sign in with an ordinary email instead of a phone number.
-- Only for a database made before this change. schema.sql already includes it.
begin;

alter table public.profiles alter column phone drop not null;
alter table public.profiles add column email text unique;
alter table public.profiles add constraint profiles_login check (num_nonnulls(phone, email) = 1);

create or replace function private.handle_new_user() returns trigger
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

create or replace function private.member_json(p_user uuid) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'id', u.id, 'phone', u.phone, 'email', u.email, 'full_name', u.full_name, 'is_admin', u.is_admin,
    'plans', private.plans_json(u.id))
  from public.profiles u where u.id = p_user
$$;

create or replace function public.admin_members(p_search text default '') returns json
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

drop function private.make_admin(text);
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

commit;
