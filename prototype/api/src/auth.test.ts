// Çalışan sunucuya karşı üyelik testi: önce ./start.sh. Kendi test üyesini oluşturur ve siler.
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { test } from 'node:test';

const API = process.env.API_URL ?? 'http://localhost:3000';
const call = async (method: string, path: string, body?: unknown, token?: string) => {
  const res = await fetch(API + path, {
    method, body: body === undefined ? undefined : JSON.stringify(body),
    headers: token ? { authorization: `Bearer ${token}` } : {},
  });
  return { status: res.status, json: await res.json() as any };
};
const trip = { from: { lat: 40.83, lon: 29.3 }, to: { lat: 41.115, lon: 28.63 } };

test('misafir: rota ve duraklar açık, kaydetme üyelik ister', async () => {
  assert.equal((await call('POST', '/v1/routes', trip)).status, 200);
  assert.ok((await call('GET', '/v1/facilities.geojson')).json.features.length > 0);
  assert.equal((await call('GET', '/v1/saved')).status, 401);
  assert.equal((await call('PUT', '/v1/saved/1')).status, 401);
  assert.equal((await call('GET', '/v1/saved', undefined, 'x'.repeat(43))).status, 401);
});

test('hatalı kayıt bilgileri anlaşılır hatayla reddedilir', async () => {
  const ok = { name: 'Test', email: 'a@example.test', password: 'on karakterden uzun' };
  for (const bad of [{ name: ' ' }, { email: 'eposta' }, { password: 'kisa' }, { email: { $ne: 1 } }]) {
    const r = await call('POST', '/v1/auth/register', { ...ok, ...bad });
    assert.equal(r.status, 400); assert.ok(r.json.detail);
  }
});

test('üyelik: kayıt → durak kaydetme → çıkış → giriş → hesap silme', async () => {
  const email = `test-${crypto.randomUUID()}@example.test`, password = crypto.randomUUID();
  const reg = await call('POST', '/v1/auth/register', { name: 'Test Şoför', email: email.toUpperCase(), password });
  assert.equal(reg.status, 201);
  assert.equal(reg.json.user.email, email);
  assert.equal(reg.json.user.password_hash, undefined);
  let token = reg.json.token;
  try {
    assert.equal((await call('POST', '/v1/auth/register', { name: 'Baska', email, password })).status, 409);
    const id = (await call('GET', '/v1/facilities.geojson')).json.features[0].properties.id;
    for (let i = 0; i < 2; i++) assert.equal((await call('PUT', `/v1/saved/${id}`, undefined, token)).status, 200);
    assert.deepEqual((await call('GET', '/v1/saved', undefined, token)).json.map((f: any) => f.id), [id]);
    assert.equal((await call('PUT', '/v1/saved/999999999', undefined, token)).status, 404);
    assert.equal((await call('DELETE', `/v1/saved/${id}`, undefined, token)).status, 200);
    assert.deepEqual((await call('GET', '/v1/saved', undefined, token)).json, []);

    await call('POST', '/v1/auth/logout', undefined, token);
    assert.equal((await call('GET', '/v1/me', undefined, token)).status, 401);
    assert.equal((await call('POST', '/v1/auth/login', { email, password: 'yanlis sifre' })).status, 401);
    const login = await call('POST', '/v1/auth/login', { email, password });
    assert.equal(login.status, 200);
    token = login.json.token;
  } finally {
    await call('DELETE', '/v1/me', undefined, token);
  }
  assert.equal((await call('GET', '/v1/me', undefined, token)).status, 401);
  assert.equal((await call('POST', '/v1/auth/login', { email, password })).status, 401);
});

test('art arda yanlış şifre denemesi durdurulur', async () => {
  const email = `yok-${crypto.randomUUID()}@example.test`;
  const statuses: number[] = [];
  for (let i = 0; i < 9; i++) statuses.push((await call('POST', '/v1/auth/login', { email, password: 'x' })).status);
  assert.deepEqual(statuses, [...Array(8).fill(401), 429]);
});
