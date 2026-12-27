// Yer ve durak arama: Türkçe harf duyarsız, kelime başından eşleşir, yazım hatasında benzerliğe düşer.
import { pool } from './db.ts';

/** "Hadımköy Organize Sanayi Bölgesi" → "hadimkoy organize sanayi bolgesi" */
export function fold(s: string) {
  return s.toLocaleLowerCase('tr').replace(/ı/g, 'i').normalize('NFD').replace(/\p{M}/gu, '')
    .replace(/[^a-z0-9]+/g, ' ').trim();
}

/** Aranan metin: ad + ilçe + il, yaygın kısaltmalarla. Baştaki boşluk kelime başı eşleşmesi içindir. */
export function haystack(name: string, ilce: string | null, il: string | null) {
  let s = fold([name, ilce, il].filter(Boolean).join(' '));
  if (s.includes('organize sanayi')) s += ' osb';
  if (/\bosb\b/.test(s)) s += ' organize sanayi bolgesi';
  return ` ${s}`;
}

export interface SearchHit {
  id: string; name: string; kind: string; context: string; lat: number; lon: number; facilityId: number | null;
}

export async function search(q: string, near: { lat: number; lon: number } | null): Promise<SearchHit[]> {
  const folded = fold(q).slice(0, 80);
  const words = folded.split(' ').filter(Boolean).slice(0, 6);
  if (folded.length < 2) return [];
  const point = near ? `SRID=4326;POINT(${near.lon} ${near.lat})` : null;
  const run = async (fuzzy: boolean) => (await pool.query(
    `WITH candidates AS (
       SELECT 'p' || id AS id, name, kind, ilce, il, haystack, weight, location, NULL::int AS facility_id FROM places
       UNION ALL
       SELECT 'f' || id, name, category, ilce, il, haystack, CASE category WHEN 'tir_parki' THEN 14 WHEN 'dinlenme_tesisi' THEN 10 ELSE 4 END,
              location, id::int FROM facilities WHERE haystack IS NOT NULL AND name IS NOT NULL
     ), hits AS (
       SELECT *, CASE WHEN $4 THEN word_similarity($1, haystack) * 60 ELSE 0 END
         + CASE WHEN haystack LIKE ' ' || $1 || '%' THEN 40 ELSE 0 END      -- ad böyle başlıyor
         + CASE WHEN haystack LIKE ' ' || $5 || '%' THEN 25 ELSE 0 END      -- ilk kelime adda
         + weight
         - CASE WHEN $3::geography IS NULL THEN 0 ELSE LEAST(ST_Distance(location, $3::geography) / 8000, 25) END AS score
       FROM candidates
       WHERE CASE WHEN $4 THEN word_similarity($1, haystack) >= 0.5 ELSE haystack LIKE ALL ($2) END
     )
     SELECT id, name, kind, ilce, il, facility_id, ST_Y(location::geometry) AS lat, ST_X(location::geometry) AS lon
       FROM hits ORDER BY score DESC, length(name), id LIMIT 60`,
    [folded, words.map((w) => `% ${w}%`), point, fuzzy, words[0]])).rows;
  let rows = await run(false);
  if (!rows.length && folded.length >= 4) rows = await run(true);

  // Aynı ad + aynı ilçe bir kez (yakıt istasyonları hariç: ayrı istasyonlardır).
  const seen = new Set<string>(), out: SearchHit[] = [];
  for (const r of rows) {
    const key = r.facility_id ? r.id : `${fold(r.name)}|${r.ilce}|${r.il}`;
    if (seen.has(key)) continue;
    seen.add(key);
    const parts = [r.kind === 'ilce' || r.kind === 'il' ? null : r.ilce, r.kind === 'il' ? null : r.il].filter((x) => x && x !== r.name);
    out.push({ id: r.id, name: r.name, kind: r.kind, context: parts.join(', '), lat: r.lat, lon: r.lon, facilityId: r.facility_id });
    if (out.length === 20) break;
  }
  return out;
}
