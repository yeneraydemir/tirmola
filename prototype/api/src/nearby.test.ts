import assert from 'node:assert/strict';
import test from 'node:test';
import { rank } from './nearby.ts';

test('yakındaki duraklar yol süresine göre sıralanır, yolu olmayan atılır', () => {
  const f = (id: number, km: number | null, timeS: number | null) => ({ id, name: null, category: 'tir_parki', area: 'Tuzla, İstanbul', lon: 29, lat: 41, km, timeS });
  const out = rank([f(1, 40.04, 3000), f(2, null, null), f(3, 5.26, 20)]);
  assert.deepEqual(out.map((x) => [x.id, x.km, x.min]), [[3, 5.3, 1], [1, 40, 50]]);
});
