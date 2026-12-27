// Rota üstü tesis sorgusu ölçümü: doğrudan (naive) ve parçalı (subdivided) sürüm, 1/5/10/20 km koridor.
// Önce: node src/seed.ts --osm ...   İsteğe bağlı ölçek testi: node src/seed.ts --synthetic 50000
import fs from 'node:fs';
import { defaultVehicle } from './config.ts';
import { pool } from './db.ts';
import { toWkt } from './polyline.ts';
import { planRoute } from './routes.ts';
import * as valhalla from './valhalla.ts';

const REPEAT = Number(process.env.REPEAT ?? 7);
const { cases } = JSON.parse(fs.readFileSync(new URL('../../regression/routes.json', import.meta.url), 'utf8'));
const pct = (xs: number[], p: number) => { const s = [...xs].sort((a, b) => a - b); return s[Math.min(s.length - 1, Math.floor(p * s.length))]; };

const { rows: [{ n }] } = await pool.query('SELECT count(*)::int AS n FROM facilities');
console.log(`Tesis sayısı: ${n}`);

const shapes = [];
for (const c of cases) shapes.push({ id: c.id, r: await valhalla.route(c.from, c.to, { vehicle: defaultVehicle }) });

const out = [];
for (const fn of ['facilities_along_route_naive', 'facilities_along_route']) {
  for (const km of [1, 5, 10, 20]) {
    const times: number[] = []; let found = 0;
    for (const { r } of shapes) {
      const wkt = toWkt(r.coords);
      for (let i = 0; i < REPEAT; i++) {
        const s = performance.now();
        const { rowCount } = await pool.query(`SELECT * FROM ${fn}($1::geography, $2, 500)`, [wkt, km * 1000]);
        times.push(performance.now() - s); found = Math.max(found, rowCount ?? 0);
      }
    }
    out.push({ sorgu: fn.endsWith('naive') ? 'doğrudan' : 'parçalı', koridor_km: km, p50_ms: Math.round(pct(times, 0.5)), p95_ms: Math.round(pct(times, 0.95)), en_fazla_sonuc: found });
  }
}
console.table(out);

// Uçtan uca POST /v1/routes eşdeğeri (rota + kısıtlama + PostGIS + sapma matrisi).
const e2e: number[] = []; const parts: Record<string, number[]> = {};
for (const c of cases) for (let i = 0; i < 3; i++) {
  const s = performance.now();
  const p = await planRoute({ from: c.from, to: c.to, vehicle: defaultVehicle, maxDistanceKm: 5 });
  e2e.push(performance.now() - s);
  for (const [k, v] of Object.entries(p.timings)) (parts[k] ??= []).push(v);
}
console.log('\nUçtan uca rota + rota üstü tesisler (5 km koridor)');
console.table([{ p50_ms: Math.round(pct(e2e, 0.5)), p95_ms: Math.round(pct(e2e, 0.95)), hedef_p95_ms: 1500 },
  ...Object.entries(parts).map(([k, v]) => ({ adim: k, p50_ms: pct(v, 0.5), p95_ms: pct(v, 0.95) }))]);
await pool.end();
