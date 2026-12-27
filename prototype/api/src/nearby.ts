// "Yakınımda bul": bir türün en yakın durakları, TIR'ın gerçekten gideceği yol ve süreyle.
import type { LatLon, Vehicle } from './config.ts';
import { pool } from './db.ts';
import * as valhalla from './valhalla.ts';

export const CATEGORIES = ['tir_parki', 'dinlenme_tesisi', 'akaryakit', 'mola_alani'];
/** Kuş uçuşu en yakın adaylar; yol uzaklığı bunlar arasında sıralanır (karşı yakadaki durak geriye düşer). */
const CANDIDATES = 24, RESULTS = 12;

export interface NearbyStop {
  id: number; name: string | null; category: string; area: string; lon: number; lat: number; km: number; min: number;
}

export async function nearby(from: LatLon, category: string, vehicle: Vehicle, avoidTolls: boolean): Promise<NearbyStop[]> {
  const { rows } = await pool.query(
    `SELECT id, name, category, concat_ws(', ', ilce, il) AS area, ST_X(location::geometry) AS lon, ST_Y(location::geometry) AS lat
       FROM facilities WHERE source <> 'synthetic' AND category = $3
      ORDER BY location <-> ST_SetSRID(ST_MakePoint($1, $2), 4326)::geography LIMIT $4`,
    [from.lon, from.lat, category, CANDIDATES]);
  if (!rows.length) return [];
  const roads = await valhalla.fromOne(from, rows.map((r) => ({ lat: r.lat, lon: r.lon })), vehicle, avoidTolls);
  return rank(rows.map((r, i) => ({
    id: Number(r.id), name: r.name, category: r.category, area: r.area, lon: r.lon, lat: r.lat, ...roads[i],
  })));
}

/** Yolu bulunamayanlar atılır, kalanlar süreye göre sıralanır. */
export function rank(list: (Omit<NearbyStop, 'km' | 'min'> & { km: number | null; timeS: number | null })[]): NearbyStop[] {
  return list.flatMap(({ km, timeS, ...f }) => (km == null || timeS == null ? [] : [{ ...f, km: Math.round(km * 10) / 10, timeS }]))
    .sort((a, b) => a.timeS - b.timeS).slice(0, RESULTS)
    .map(({ timeS, ...f }) => ({ ...f, min: Math.max(1, Math.round(timeS / 60)) }));
}
