// Ağır vasıta rota regresyon seti + kendi kısıtlama katmanımızın (exclude_polygons) çalıştığının kanıtı.
import fs from 'node:fs';
import { defaultVehicle } from './config.ts';
import { pool } from './db.ts';
import * as valhalla from './valhalla.ts';
import { planRoute } from './routes.ts';

const { cases, crossings } = JSON.parse(fs.readFileSync(new URL('../../regression/routes.json', import.meta.url), 'utf8'));
type Pt = { lat: number; lon: number; radius_m: number };
/** Noktanın rota çizgisine en kısa uzaklığı (m), eşdikdörtgen yaklaşımı — birkaç km ölçeğinde yeterli. */
function distanceToRoute(p: Pt, coords: [number, number][]): number {
  const k = Math.cos((p.lat * Math.PI) / 180) * 111320, m = 110540;
  const xy = ([lon, lat]: [number, number]) => [(lon - p.lon) * k, (lat - p.lat) * m];
  let best = Infinity;
  for (let i = 1; i < coords.length; i++) {
    const [ax, ay] = xy(coords[i - 1]), [bx, by] = xy(coords[i]);
    const dx = bx - ax, dy = by - ay, len = dx * dx + dy * dy;
    const t = len ? Math.max(0, Math.min(1, -(ax * dx + ay * dy) / len)) : 0;
    best = Math.min(best, Math.hypot(ax + t * dx, ay + t * dy));
  }
  return best;
}
const passes = (name: string, coords: [number, number][]) => distanceToRoute(crossings[name], coords) <= crossings[name].radius_m;
let failures = 0;
const rows: Record<string, string | number>[] = [];

for (const c of cases) {
  try {
    const truck = await valhalla.route(c.from, c.to, { vehicle: defaultVehicle, avoidTolls: c.avoidTolls });
    const auto = await valhalla.route(c.from, c.to, { vehicle: defaultVehicle, costing: 'auto' });
    const violated = c.avoid.filter((a: string) => passes(a, truck.coords));
    if (c.tollFree && truck.hasToll) violated.push('ücretli yol');
    const missing = c.expect.filter((a: string) => !passes(a, truck.coords));
    const autoViolates = c.avoid.filter((a: string) => passes(a, auto.coords));
    const known = violated.length && c.knownIssue;
    if (violated.length && !known) failures++;
    rows.push({
      id: c.id,
      sonuc: known ? 'bilinen sorun' : violated.length ? 'BAŞARISIZ' : missing.length ? 'uyarı' : 'geçti',
      tir_km: Math.round(truck.lengthKm), tir_dk: Math.round(truck.timeS / 60),
      oto_km: Math.round(auto.lengthKm), oto_dk: Math.round(auto.timeS / 60),
      ihlal: violated.join(', '), eksik: missing.join(', '),
      oto_yasakli_yolu_kullandi: autoViolates.join(', '),
      ucretli: truck.hasToll ? 'evet' : 'hayır',
    });
  } catch (e) {
    failures++;
    rows.push({ id: c.id, sonuc: 'HATA', ihlal: (e as Error).message.slice(0, 80) });
  }
}
console.log('\nAğır vasıta rota regresyonu');
console.table(rows);
for (const c of cases) if (c.knownIssue) console.log(`Bilinen sorun (${c.id}): ${c.knownIssue}`);

// Kısıtlama mekanizması: ilk rotanın ortasına geçici bir 4,0 m yükseklik sınırı koy.
// 4,2 m araç başka yoldan gitmeli; 3,8 m araç aynı yoldan devam etmeli.
const c = cases[0];
const base = await valhalla.route(c.from, c.to, { vehicle: defaultVehicle });
const mid = base.coords[Math.floor(base.coords.length / 2)];
const { rows: [ins] } = await pool.query(
  `INSERT INTO road_restrictions (kind, value, geom, note)
   VALUES ('maxheight', 4.0, ST_SetSRID(ST_MakePoint($1, $2), 4326)::geography, 'regresyon testi') RETURNING id`, mid);
try {
  const tall = await planRoute({ from: c.from, to: c.to, vehicle: { ...defaultVehicle, height: 4.2 }, maxDistanceKm: 1 });
  const low = await planRoute({ from: c.from, to: c.to, vehicle: { ...defaultVehicle, height: 3.8 }, maxDistanceKm: 1 });
  const tallAvoids = !tall.route.geometry.coordinates.some(([x, y]) => Math.abs(x - mid[0]) < 1e-5 && Math.abs(y - mid[1]) < 1e-5);
  const lowKeeps = low.appliedRestrictions.length === 0 && Math.abs(low.route.lengthKm - base.lengthKm) < 0.01;
  console.log('\nKısıtlama katmanı (exclude_polygons) testi');
  console.table([
    { arac: '4,2 m', uygulanan_kisit: tall.appliedRestrictions.length, km: tall.route.lengthKm.toFixed(1), noktadan_kacti: tallAvoids ? 'evet' : 'HAYIR' },
    { arac: '3,8 m', uygulanan_kisit: low.appliedRestrictions.length, km: low.route.lengthKm.toFixed(1), ayni_rota: lowKeeps ? 'evet' : 'HAYIR' },
  ]);
  if (!tallAvoids || !lowKeeps) failures++;
} finally {
  await pool.query('DELETE FROM road_restrictions WHERE id = $1', [ins.id]);
}

await pool.end();
console.log(failures ? `\n${failures} başarısız` : '\nTümü geçti');
process.exitCode = failures ? 1 : 0;
