// Arama tablosunu doldurur: node src/places.ts ../data/marmara-places.geojsonseq ../data/admin.geojsonseq
import fs from 'node:fs';
import readline from 'node:readline';
import { migrate } from './auth.ts';
import { pool } from './db.ts';
import { haystack } from './search.ts';

const [placesFile, adminFile] = process.argv.slice(2);
async function* features(file: string) {
  for await (const raw of readline.createInterface({ input: fs.createReadStream(file) })) {
    const line = raw.replace(/^\x1e/, '').trim();
    if (line) yield JSON.parse(line);
  }
}

/** Tür ve aramadaki ağırlığı. Küçük işletmeler (landuse=industrial) en sonda. */
function kindOf(p: Record<string, string>): [string, number] | null {
  if (p.place === 'city') return ['il', 34];
  if (p.place === 'town') return ['ilce', 28];
  if (p.place === 'suburb' || p.place === 'quarter') return ['mahalle', 16];
  if (p.place === 'neighbourhood') return ['mahalle', 12];
  if (p.place === 'village' || p.place === 'hamlet') return ['koy', 12];
  if (p.barrier === 'border_control') return ['sinir_kapisi', 22];
  if (p.landuse === 'port' || p.industrial === 'port' || p.harbour) return ['liman', 20];
  if (p.amenity === 'ferry_terminal') return ['iskele', 8];
  if (p.landuse === 'industrial' || p.industrial) {
    return /organize|osb|sanayi (sitesi|b[öo]lgesi)|serbest b[öo]lge|lojistik/i.test(p.name ?? '') ? ['sanayi', 22] : ['isletme', 2];
  }
  return null;
}

await migrate();
const db = await pool.connect();
try {
  await db.query('BEGIN');
  await db.query('CREATE TEMP TABLE adm (level int, name text, g geometry) ON COMMIT DROP');
  for await (const f of features(adminFile)) {
    // Dosyada sınır ilişkilerinin üye yolları da bulunur; yalnızca il (4) ve ilçe (6).
    if (f.properties.name && f.properties.boundary === 'administrative' && ['4', '6'].includes(f.properties.admin_level)) await db.query('INSERT INTO adm VALUES ($1, $2, ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON($3), 4326)))',
      [Number(f.properties.admin_level), f.properties.name, JSON.stringify(f.geometry)]);
  }
  await db.query('CREATE INDEX ON adm USING gist (g)'); await db.query('ANALYZE adm');
  await db.query('CREATE TEMP TABLE raw (name text, kind text, weight int, g geometry) ON COMMIT DROP');
  let batch: object[] = [];
  const flush = async () => {
    await db.query(`INSERT INTO raw SELECT x->>'n', x->>'k', (x->>'w')::int, ST_PointOnSurface(ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(x->>'g'), 4326)))
                      FROM jsonb_array_elements($1::jsonb) x`, [JSON.stringify(batch)]);
    batch = [];
  };
  for await (const f of features(placesFile)) {
    const p = f.properties, k = kindOf(p), n = p['name:tr'] ?? p.name;
    if (!k || !n) continue;
    batch.push({ n, k: k[0], w: k[1], g: JSON.stringify(f.geometry) });
    if (batch.length === 1000) await flush();
  }
  await flush();
  // İl bilgisi olmayanlar Türkiye dışındadır; kesit dışına taşanların yol verisi yoktur. İkisi de alınmaz.
  const { rows } = await db.query(`
    SELECT r.name, r.kind, r.weight, i.name AS ilce, l.name AS il, ST_AsEWKT(r.g) AS g FROM raw r
      JOIN LATERAL (SELECT name FROM adm WHERE level = 4 AND ST_Contains(adm.g, r.g) LIMIT 1) l ON true
      LEFT JOIN LATERAL (SELECT name FROM adm WHERE level = 6 AND ST_Contains(adm.g, r.g) LIMIT 1) i ON true
     WHERE r.g && ST_MakeEnvelope($1, $2, $3, $4, 4326)`, (process.env.BBOX ?? '26,39.8,31,41.75').split(',').map(Number));
  await db.query('TRUNCATE places RESTART IDENTITY');
  for (let i = 0; i < rows.length; i += 1000) {
    await db.query(`INSERT INTO places (name, kind, ilce, il, haystack, weight, location)
      SELECT x->>'name', x->>'kind', x->>'ilce', x->>'il', x->>'h', (x->>'weight')::int, ST_GeogFromText(x->>'g') FROM jsonb_array_elements($1::jsonb) x`,
      [JSON.stringify(rows.slice(i, i + 1000).map((r) => ({ ...r, h: haystack(r.name, r.ilce, r.il) })))]);
  }
  await db.query(`UPDATE facilities f SET
      il = (SELECT name FROM adm WHERE level = 4 AND ST_Contains(adm.g, f.location::geometry) LIMIT 1),
      ilce = (SELECT name FROM adm WHERE level = 6 AND ST_Contains(adm.g, f.location::geometry) LIMIT 1) WHERE source <> 'synthetic'`);
  const fac = (await db.query(`SELECT id, name, ilce, il FROM facilities WHERE source <> 'synthetic' AND name IS NOT NULL`)).rows;
  await db.query(`UPDATE facilities f SET haystack = x->>'h' FROM jsonb_array_elements($1::jsonb) x WHERE f.id = (x->>'id')::bigint`,
    [JSON.stringify(fac.map((r) => ({ id: r.id, h: haystack(r.name, r.ilce, r.il) })))]);
  await db.query('COMMIT');
} catch (e) { await db.query('ROLLBACK'); throw e; } finally { db.release(); }
await pool.query('ANALYZE places');
console.table((await pool.query('SELECT kind, count(*)::int FROM places GROUP BY 1 ORDER BY 2 DESC')).rows);
await pool.end();
