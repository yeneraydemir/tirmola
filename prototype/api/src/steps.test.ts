import assert from 'node:assert/strict';
import { test } from 'node:test';
import { steps } from './steps.ts';

const m = (type: number, i: number, extra = {}) => ({ type, time: 10, begin_shape_index: i, ...extra });

test('başlangıç ve "devam edin" atılır, süre yine de sayılır', () => {
  const s = steps([m(2, 0), m(8, 3), m(10, 5, { street_names: ['2914', 'Vatan Caddesi'] }), m(4, 9)]);
  assert.deepEqual(s.map((x) => [x.kind, x.index, x.atS]), [['right', 5, 20], ['arrive', 9, 30]]);
  assert.equal(s[0].detail, 'Vatan Caddesi');
  assert.equal(s[1].detail, null);
});

test('dönel kavşak tek adımdır, adı çıkıştaki yoldur', () => {
  const s = steps([m(26, 4, { roundabout_exit_count: 2, street_names: ['Hatboyu Caddesi'] }), m(27, 6, { street_names: ['İstasyon Caddesi'] }), m(5, 9)]);
  assert.equal(s.length, 2);
  assert.equal(s[0].text, 'Dönel kavşakta ikinci çıkıştan çıkın');
  assert.equal(s[0].detail, 'İstasyon Caddesi');
  assert.equal(s[0].exit, 2);
});

test('çıkış levhası: numara ve yön', () => {
  const [s] = steps([m(20, 1, { street_names: ['İzmit Açık Tüneli'], sign: { exit_number_elements: [{ text: 'K-12' }], exit_toward_elements: [{ text: 'İzmit(Batı)' }] } })]);
  assert.equal(s.detail, 'K-12 · İzmit (Batı)');
  assert.equal(s.spokenDetail, 'K-12 çıkışı, İzmit Batı yönü');
});
