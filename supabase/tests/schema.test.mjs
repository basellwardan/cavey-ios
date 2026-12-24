// Runs schema.sql on an in-process Postgres with a stand-in for Supabase's auth schema.
// CAVEY_UPGRADE_FROM=<old schema.sql> tests an old database plus supabase/updates instead.
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFile } from 'node:fs/promises';
import { test, before } from 'node:test';
import assert from 'node:assert/strict';

const db = new PGlite({ extensions: { pgcrypto } });
const ids = { admin: crypto.randomUUID(), sam: crypto.randomUUID(), lina: crypto.randomUUID() };
const phone = { admin: '963911111111', sam: '963922222222', lina: '963933333333' };

const signUp = (id, p, name) => db.query(
  `insert into auth.users (id, email, encrypted_password, raw_user_meta_data)
   values ($1, $2, extensions.crypt('first-pass', extensions.gen_salt('bf', 4)), $3)`,
  [id, p.includes('@') ? p : `${p}@phone.cavey.invalid`, JSON.stringify({ full_name: name, is_admin: true })]);

async function as(who, sql, args = []) {
  return db.transaction(async tx => {
    await tx.query(`select set_config('request.jwt.claim.sub', $1, true)`, [ids[who] ?? '']);
    await tx.exec(`set local role ${who === 'anon' ? 'anon' : 'authenticated'}`);
    return (await tx.query(sql, args)).rows[0]?.r;
  });
}
const add = (who, target, kind, min) => as(who, 'select public.admin_add_time($1,$2,$3) r', [ids[target], kind, min]);
const session = (target, kind, on) => as('admin', 'select public.admin_set_session($1,$2,$3) r', [ids[target], kind, on]);
const plan = (m, kind) => (m.member ?? m).plans.find(p => p.kind === kind);
const rewind = (who, kind, sec) => db.query(
  `update public.plans set started_at = started_at - make_interval(secs => $3) where user_id=$1 and kind=$2`, [ids[who], kind, sec]);
const near = (a, b) => assert.ok(Math.abs(a - b) <= 2, `${a} is not near ${b}`);

before(async () => {
  await db.exec(`
    create schema auth; create schema extensions;
    create role anon; create role authenticated;
    grant usage on schema public, auth to anon, authenticated;
    alter default privileges in schema public grant all on tables to anon, authenticated;
    alter default privileges in schema public grant all on functions to anon, authenticated;
    create table auth.users (id uuid primary key, email text unique, encrypted_password text,
      raw_user_meta_data jsonb, updated_at timestamptz);
    create table auth.sessions (id uuid primary key default gen_random_uuid(), user_id uuid);
    create function auth.uid() returns uuid language sql stable as
      $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;`);
  const old = process.env.CAVEY_UPGRADE_FROM;
  if (old) {
    await db.exec(await readFile(old, 'utf8'));
    await db.exec(await readFile(new URL('../updates/001-admin-email.sql', import.meta.url), 'utf8'));
  } else {
    await db.exec(await readFile(new URL('../schema.sql', import.meta.url), 'utf8'));
  }
  await signUp(ids.admin, phone.admin, 'Desk');
  await signUp(ids.sam, phone.sam, '  Sam  ');
  await signUp(ids.lina, phone.lina, 'Lina');
  await db.query('select private.make_admin($1)', [phone.admin]);
});

test('sign up creates a member with two empty plans and never an admin', async () => {
  const me = await as('sam', 'select public.my_status() r');
  assert.equal(me.full_name, 'Sam'); assert.equal(me.phone, phone.sam); assert.equal(me.is_admin, false);
  assert.deepEqual(me.plans.map(p => [p.kind, p.remaining_seconds, p.running]), [['study', 0, false], ['gaming', 0, false]]);
});
test('malformed phone logins cannot register', async () => {
  for (const bad of ['0944@phone.cavey.invalid', 'abc@phone.cavey.invalid', '963944123456@other.invalid'])
    await assert.rejects(signUp(crypto.randomUUID(), bad, 'X'), /phone number/, bad);
});
test('an email account is an ordinary member until it is made an admin', async () => {
  ids.boss = crypto.randomUUID();
  await signUp(ids.boss, 'boss@example.com', '');
  let me = await as('boss', 'select public.my_status() r');
  assert.deepEqual([me.phone, me.email, me.is_admin, me.full_name], [null, 'boss@example.com', false, 'Member']);
  await assert.rejects(as('boss', 'select public.admin_members() r'));
  await db.query('select private.make_admin($1)', [' Boss@Example.com ']);
  me = await as('boss', 'select public.my_status() r');
  assert.deepEqual([me.is_admin, me.full_name], [true, 'Cavey admin']);
  const list = await as('boss', 'select public.admin_members() r');
  assert.ok(list.members.every(m => !m.is_admin)); assert.equal(list.total, 2); assert.equal(list.members.length, 2);
  await assert.rejects(db.query('select private.make_admin($1)', ['nobody@example.com']), /No Cavey account/);
});
test('a phone number registers once', async () => {
  await assert.rejects(signUp(crypto.randomUUID(), phone.sam, 'Copy'));
});
test('members and visitors cannot use admin functions', async () => {
  for (const who of ['sam', 'anon']) {
    await assert.rejects(add(who, 'sam', 'study', 600));
    await assert.rejects(as(who, 'select public.admin_members() r'));
    await assert.rejects(as(who, 'select public.admin_member($1) r', [ids.lina]));
    await assert.rejects(as(who, 'select public.admin_set_session($1,$2,true) r', [ids.sam, 'study']));
    await assert.rejects(as(who, 'select public.admin_reset_password($1,$2) r', [ids.admin, 'hacked-pass']));
    await assert.rejects(as(who, 'select public.admin_suggestions() r'));
  }
  await assert.rejects(as('anon', 'select public.my_status() r'));
});
test('nobody reaches the tables or private functions directly', async () => {
  for (const who of ['sam', 'admin', 'anon']) {
    for (const t of ['profiles', 'plans', 'time_entries', 'suggestions'])
      await assert.rejects(as(who, `select 1 r from public.${t}`), /permission denied/);
    await assert.rejects(as(who, `update public.profiles set is_admin = true`), /permission denied/);
    await assert.rejects(as(who, `select private.make_admin('${phone.sam}') r`), /permission denied/);
  }
});
test('adding hours fills the plan, taking away stops at zero', async () => {
  let r = await add('admin', 'sam', 'study', 120);
  assert.deepEqual([plan(r, 'study').total_seconds, plan(r, 'study').remaining_seconds], [7200, 7200]);
  assert.equal(plan(r, 'gaming').remaining_seconds, 0);
  r = await add('admin', 'sam', 'study', -30);
  assert.deepEqual([plan(r, 'study').total_seconds, plan(r, 'study').remaining_seconds], [7200, 5400]);
  r = await add('admin', 'sam', 'study', -600);
  assert.equal(plan(r, 'study').remaining_seconds, 0);
  assert.deepEqual(r.entries.slice(0, 3).map(e => e.seconds), [-5400, -1800, 7200]);
  for (const bad of [0, 60001, -60001]) await assert.rejects(add('admin', 'sam', 'study', bad), /between/);
});
test('a session counts down, takes a top-up while running, and books the time used', async () => {
  await assert.rejects(session('lina', 'gaming', true), /Add hours first/);
  await add('admin', 'lina', 'gaming', 60);
  assert.equal(plan(await session('lina', 'gaming', true), 'gaming').running, true);
  await rewind('lina', 'gaming', 1200);
  near(plan(await as('lina', 'select public.my_status() r'), 'gaming').remaining_seconds, 2400);
  const top = plan(await add('admin', 'lina', 'gaming', 30), 'gaming');
  near(top.remaining_seconds, 4200); near(top.total_seconds, 4200); assert.equal(top.running, true);
  const again = plan(await session('lina', 'gaming', true), 'gaming');
  near(again.remaining_seconds, 4200);
  const r = await session('lina', 'gaming', false);
  near(plan(r, 'gaming').remaining_seconds, 4200); assert.equal(plan(r, 'gaming').running, false);
  assert.equal(r.entries[0].reason, 'session'); near(r.entries[0].seconds, -1200);
});
test('a session that ran out reads as zero and restarts cleanly after new hours', async () => {
  await session('lina', 'gaming', true); await rewind('lina', 'gaming', 999999);
  const s = plan(await as('lina', 'select public.my_status() r'), 'gaming');
  assert.deepEqual([s.remaining_seconds, s.running], [0, false]);
  const p = plan(await add('admin', 'lina', 'gaming', 60), 'gaming');
  assert.deepEqual([p.remaining_seconds, p.total_seconds, p.running], [3600, 3600, false]);
});
test('removing everything ends a running session', async () => {
  await session('lina', 'gaming', true); await rewind('lina', 'gaming', 600);
  const r = await add('admin', 'lina', 'gaming', -600);
  assert.deepEqual([plan(r, 'gaming').remaining_seconds, plan(r, 'gaming').running], [0, false]);
  const sum = (await db.query(`select sum(seconds)::int s from public.time_entries where user_id=$1 and kind='gaming'`, [ids.lina])).rows[0].s;
  near(sum, 0);
});
test('admin list counts, sorts active first, and searches by name or local number', async () => {
  await add('admin', 'sam', 'study', 60); await session('sam', 'study', true);
  const all = await as('admin', 'select public.admin_members() r');
  assert.deepEqual([all.total, all.studying, all.gaming, all.members[0].full_name], [2, 1, 0, 'Sam']);
  const names = async q => (await as('admin', 'select public.admin_members($1) r', [q])).members.map(m => m.full_name);
  assert.deepEqual(await names('lin'), ['Lina']);
  assert.deepEqual(await names('0933 333'), ['Lina']);
  assert.deepEqual(await names('%'), []);
});
test('password reset changes the login and signs the member out', async () => {
  await db.query('insert into auth.sessions (user_id) values ($1)', [ids.sam]);
  await assert.rejects(as('admin', 'select public.admin_reset_password($1,$2) r', [ids.sam, 'short']), /8 to 72/);
  await as('admin', 'select public.admin_reset_password($1,$2) r', [ids.sam, 'brand-new-pass']);
  const ok = async p => (await db.query('select encrypted_password = extensions.crypt($2, encrypted_password) ok from auth.users where id=$1', [ids.sam, p])).rows[0].ok;
  assert.equal(await ok('brand-new-pass'), true); assert.equal(await ok('first-pass'), false);
  assert.equal((await db.query('select count(*)::int n from auth.sessions where user_id=$1', [ids.sam])).rows[0].n, 0);
});
test('suggestions reach the admin and are limited to ten a day', async () => {
  await assert.rejects(as('sam', 'select public.send_suggestion($1) r', ['   ']), /1 to 1000/);
  for (let i = 0; i < 10; i++) await as('sam', 'select public.send_suggestion($1) r', [`idea ${i}`]);
  await assert.rejects(as('sam', 'select public.send_suggestion($1) r', ['one more']), /10 suggestions/);
  const s = await as('admin', 'select public.admin_suggestions() r');
  assert.equal(s.length, 10); assert.equal(s[0].body, 'idea 9'); assert.equal(s[0].full_name, 'Sam');
});
