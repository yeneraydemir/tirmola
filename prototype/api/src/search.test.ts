// Çalışan sunucuya karşı arama testi (önce ./start.sh ve yer verisi).
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fold } from './search.ts';

const API = process.env.API_URL ?? 'http://localhost:3000';
const post = async (path: string, body: unknown) => {
  const r = await fetch(API + path, { method: 'POST', body: JSON.stringify(body) });
  return { status: r.status, json: await r.json() as any };
};
const near = { lat: 40.83, lon: 29.3 };
const search = async (q: unknown, n: unknown = near) => (await post('/v1/search', { q, near: n })).json as any[];

test('Türkçe harfler sadeleşir', () => {
  assert.equal(fold('Hadımköy İSTANBUL Çığ'), 'hadimkoy istanbul cig');
});

test('beklenen yer ilk sırada; Türkçe harf, kısaltma ve yazım hatası sorun olmaz', async () => {
  for (const [q, name] of [['gebze', 'Gebze'], ['HADIMKÖY', 'Hadımköy'], ['hadimkoy', 'Hadımköy'], ['hadmköy', 'Hadımköy'], ['ist', 'İstanbul'],
    ['ambarli liman', 'Ambarlı Limani'], ['kapıkule', 'Kapıkule Sınır Kapısı'], ['bursa osb', 'Bursa Organize Sanayi Bölgesi']]) {
    assert.equal((await search(q))[0]?.name, name, q);
  }
  assert.equal((await search('hadımköy'))[0].context, 'Arnavutköy, İstanbul');
});

test('durak da bulunur', async () => {
  assert.ok((await search('opet gebze')).some((h) => h.facilityId && h.kind === 'akaryakit'));
});

test('boş, anlamsız ve bozuk girdi güvenle boş döner', async () => {
  for (const q of ['', 'a', '%_', "'; DROP", 'xqzwxqzw', 42, null]) assert.ok(Array.isArray(await search(q)));
  assert.deepEqual(await search('%_'), []);
  assert.ok((await search('gebze', { lat: 'x', lon: 999 })).length > 0);
});

test('aranan yere TIR rotası çıkar', async () => {
  const failed: string[] = [];
  for (const q of ['gebze', 'hadımköy', 'ambarlı', 'dilovası osb', 'çorlu', 'bursa osb', 'kapıkule', 'ikitelli', 'adapazarı', 'derince liman', 'istanbul', 'yalova']) {
    const h = (await search(q))[0];
    const r = await post('/v1/routes', { from: near, to: { lat: h.lat, lon: h.lon } });
    if (r.status !== 200) failed.push(`${q} → ${h.name}`);
  }
  assert.deepEqual(failed, []);
});
