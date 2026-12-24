// Runs the real function code with a stand-in for Supabase's servers.
import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';

let handler, calls, env, me, made;
globalThis.Deno = { env: { get: k => env[k] }, serve: h => { handler = h; } };
globalThis.fetch = async (url, init) => {
  calls.push({ url, headers: init.headers, body: JSON.parse(init.body) });
  const [status, json] = url.endsWith('/rpc/my_status') ? me : made;
  return new Response(JSON.stringify(json), { status });
};
env = { SUPABASE_URL: 'https://x.supabase.co' };
await import('../functions/create-member/index.ts');

const good = { full_name: '  Sam ', phone: '963944123456', password: 'long-enough' };
const post = (body = good, headers = { Authorization: 'Bearer admin-token' }) =>
  handler(new Request('https://x/f', { method: 'POST', headers, body: typeof body === 'string' ? body : JSON.stringify(body) }));

beforeEach(() => {
  calls = [];
  env = { SUPABASE_URL: 'https://x.supabase.co', SUPABASE_SECRET_KEYS: '{"default":"sb_secret_s"}', SUPABASE_PUBLISHABLE_KEYS: '{"default":"sb_publishable_p"}' };
  me = [200, { is_admin: true }];
  made = [200, { id: 'new-id' }];
});

test('an admin creates a confirmed account that signs in with the phone number', async () => {
  const r = await post();
  assert.equal(r.status, 201); assert.deepEqual(await r.json(), { id: 'new-id' });
  assert.deepEqual(calls[1].body, { email: '963944123456@phone.cavey.invalid', password: 'long-enough', email_confirm: true, user_metadata: { full_name: 'Sam' } });
  assert.equal(calls[0].headers.Authorization, 'Bearer admin-token');
  assert.equal(calls[0].headers.apikey, 'sb_publishable_p');
  assert.equal(calls[1].headers.apikey, 'sb_secret_s'); assert.equal(calls[1].headers.Authorization, undefined);
});
test('older projects with token keys work too', async () => {
  env = { SUPABASE_URL: 'https://x.supabase.co', SUPABASE_SERVICE_ROLE_KEY: 'legacy', SUPABASE_ANON_KEY: 'anon' };
  await post();
  assert.equal(calls[1].headers.Authorization, 'Bearer legacy'); assert.equal(calls[0].headers.apikey, 'anon');
});
test('members, strangers and bad tokens never reach account creation', async () => {
  me = [200, { is_admin: false }]; assert.equal((await post()).status, 403);
  me = [200, { is_admin: 'true' }]; assert.equal((await post()).status, 403);
  me = [200, null]; assert.equal((await post()).status, 403);
  me = [401, {}]; assert.equal((await post()).status, 401);
  assert.equal((await post(good, {})).status, 401);
  assert.ok(calls.every(c => c.url.endsWith('/rpc/my_status')));
});
test('bad input is refused before an account is made', async () => {
  for (const bad of [{ full_name: ' ' }, { full_name: 'x'.repeat(81) }, { phone: '0944123456' }, { phone: '963944123456@evil.com' }, { phone: 5 }, { password: 'short' }, { password: 'ع'.repeat(40) }])
    assert.equal((await post({ ...good, ...bad })).status, 400, JSON.stringify(bad));
  assert.equal((await post('not json')).status, 400);
  assert.ok(calls.every(c => c.url.endsWith('/rpc/my_status')));
});
test('a number that is taken says so, and other failures stay vague', async () => {
  made = [422, { error_code: 'email_exists', msg: 'x' }]; let r = await post();
  assert.equal(r.status, 422); assert.equal((await r.json()).code, 'email_exists');
  made = [500, { msg: 'internal detail' }]; r = await post();
  assert.equal(r.status, 500); assert.ok(!(await r.text()).includes('internal detail'));
});
