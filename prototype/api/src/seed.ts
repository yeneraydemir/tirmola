// Kullanım:
//   node src/seed.ts --osm ../data/marmara-facilities.geojsonseq      OSM'den gerçek tesis adayları
//   node src/seed.ts --synthetic 50000 --bbox 26,39.8,31,41.75         Ölçek testi için rastgele tesisler
import fs from 'node:fs';
import readline from 'node:readline';
import { pool } from './db.ts';

const args = process.argv.slice(2);
const arg = (k: string) => { const i = args.indexOf(k); return i >= 0 ? args[i + 1] : undefined; };

function categoryOf(tags: Record<string, string>): string | null {
  if (tags.amenity === 'fuel') return 'akaryakit';
  if (tags.highway === 'services') return 'dinlenme_tesisi';
  // Denetim ve kontrol noktaları da highway=rest_area ile işaretlenebiliyor; mola yeri değiller.
  if (tags.highway === 'rest_area') return /kontrol|denetim|kantar/i.test(tags.name ?? '') ? null : 'mola_alani';
  if (tags.amenity === 'parking') {
    const hgv = tags.hgv ?? tags['access:hgv'];
    if (hgv === 'yes' || hgv === 'designated' || tags['capacity:hgv'] || /t[ıi]r|kamyon|truck/i.test(tags.name ?? '')) return 'tir_parki';
    return null; // sıradan otoparklar ağır vasıta için ilgisiz
  }
  return null;
}

async function insertBatch(batch: object[]) {
  if (!batch.length) return;
  await pool.query(`
    INSERT INTO facilities (source, source_ref, name, category, location, props)
    SELECT x->>'source', x->>'ref', x->>'name', x->>'category',
           ST_PointOnSurface(ST_SetSRID(ST_GeomFromGeoJSON(x->>'geom'), 4326))::geography,
           COALESCE(x->'props', '{}')
      FROM jsonb_array_elements($1::jsonb) x
    ON CONFLICT (source, source_ref) DO UPDATE SET name = EXCLUDED.name, category = EXCLUDED.category, location = EXCLUDED.location`,
    [JSON.stringify(batch)]);
}

async function seedOsm(file: string) {
  const rl = readline.createInterface({ input: fs.createReadStream(file) });
  let batch: object[] = []; let n = 0; const counts: Record<string, number> = {};
  for await (let line of rl) {
    line = line.replace(/^\x1e/, '').trim();
    if (!line) continue;
    const f = JSON.parse(line);
    const p = f.properties ?? {};
    const cat = categoryOf(p);
    if (!cat) continue;
    counts[cat] = (counts[cat] ?? 0) + 1;
    batch.push({
      source: 'osm', ref: `${p['@type']}/${p['@id']}`, name: p.name ?? p.brand ?? null, category: cat,
      geom: JSON.stringify(f.geometry),
      props: { brand: p.brand, operator: p.operator, hgv: p.hgv, opening_hours: p.opening_hours },
    });
    if (batch.length >= 2000) { await insertBatch(batch); n += batch.length; batch = []; }
  }
  await insertBatch(batch); n += batch.length;
  console.log(`OSM tesis adayları yüklendi: ${n}`, counts);
}

async function seedSynthetic(count: number, bbox: number[]) {
  const [w, s, e, nn] = bbox;
  const cats = ['akaryakit', 'dinlenme_tesisi', 'mola_alani', 'tir_parki'];
  await pool.query(`DELETE FROM facilities WHERE source = 'synthetic'`);
  for (let i = 0; i < count; i += 5000) {
    const batch = Array.from({ length: Math.min(5000, count - i) }, (_, j) => ({
      source: 'synthetic', ref: String(i + j), name: `Sentetik ${i + j}`, category: cats[(i + j) % cats.length],
      geom: JSON.stringify({ type: 'Point', coordinates: [w + Math.random() * (e - w), s + Math.random() * (nn - s)] }),
    }));
    await insertBatch(batch);
  }
  console.log(`Sentetik tesis: ${count}`);
}

const osm = arg('--osm');
const synthetic = arg('--synthetic');
if (osm) await seedOsm(osm);
if (synthetic) await seedSynthetic(Number(synthetic), (arg('--bbox') ?? '26,39.8,31,41.75').split(',').map(Number));
await pool.query('ANALYZE facilities');
const { rows } = await pool.query(`SELECT source, category, count(*)::int FROM facilities GROUP BY 1, 2 ORDER BY 1, 2`);
console.table(rows);
await pool.end();
