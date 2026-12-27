import type { LatLon, Vehicle } from './config.ts';
import { pool } from './db.ts';
import { toWkt } from './polyline.ts';
import { RouteLine } from './geo.ts';
import * as valhalla from './valhalla.ts';

export interface PlanRequest {
  from: LatLon & { heading?: number }; to: LatLon; vehicle: Vehicle;
  avoidTolls?: boolean;
  maxDistanceKm?: 1 | 5 | 10 | 20;
  query?: 'naive' | 'subdivided';
}

export interface RouteFacility {
  id: number; name: string | null; category: string; lon: number; lat: number;
  distanceFromRouteM: number; kmAlongRoute: number;
  /** Tesise uğramanın rotaya eklediği süre ve yol (hesaplanmadıysa null). */
  detourMin: number | null; detourKm: number | null;
  /**
   * Ek yola göre sınıf: onRoute ≤ 1 km · detour ≤ 3 km · far daha fazla (çoğunlukla karşı yöndeki otoyol tesisi)
   * · unknown hesaplanmadı. Süre yerine yol kullanılır: Valhalla tesis içi servis yollarını çok yavaş sayıyor
   * (Ömerli: +0,1 km ama +8,7 dk), bu yüzden süre "yol üstünde" tesisleri bile sapma gibi gösteriyordu.
   */
  access: 'onRoute' | 'detour' | 'far' | 'unknown';
}

const DETOUR_CANDIDATES = 40;
/** Aday seçerken rotayı bu uzunlukta dilimlere bölüp her dilimden en fazla PER_BIN tesis alırız. */
const BIN_M = 3000, PER_BIN = 3;
/** Ek süre ölçümü için tesisin rotadaki izdüşümünden önceki/sonraki nokta. */
const DETOUR_WINDOW_M = 1500;

export async function planRoute(req: PlanRequest) {
  const t: Record<string, number> = {};
  const lap = async <T>(name: string, fn: () => Promise<T>) => {
    const s = performance.now(); const r = await fn(); t[name] = Math.round(performance.now() - s); return r;
  };

  // 1) İlk rota, ardından koridordaki aşılan kısıtlamalar varsa exclude_polygons ile tekrar.
  let r = await lap('valhalla_route_ms', () => valhalla.route(req.from, req.to, req));
  const restrictions = await lap('restrictions_ms', async () => {
    const { rows } = await pool.query(
      `SELECT id, kind, value, ST_AsGeoJSON(ring)::json AS ring
         FROM restrictions_for_vehicle($1::geography, 5000, $2, $3, $4, $5, $6, $7)`,
      [toWkt(r.coords), req.vehicle.height, req.vehicle.weight, req.vehicle.width,
       req.vehicle.length, req.vehicle.axleLoad, req.vehicle.hazmat]);
    return rows as { id: number; kind: string; value: string; ring: { coordinates: [number, number][] } }[];
  });
  if (restrictions.length) {
    r = await lap('valhalla_reroute_ms', () => valhalla.route(req.from, req.to, {
      ...req, excludePolygons: restrictions.map((x) => x.ring.coordinates),
    }));
  }

  // 2) Rota üstü tesisler (PostGIS).
  const maxM = (req.maxDistanceKm ?? 20) * 1000;
  // Ölçüm (docs/PROTOTYPE.md): doğrudan ST_DWithin, parçalı sürümden hızlı çıktı; varsayılan o.
  const fn = req.query === 'subdivided' ? 'facilities_along_route' : 'facilities_along_route_naive';
  const rows = await lap('db_along_route_ms', async () => (await pool.query(
    `SELECT id, name, category, lon, lat, dist_m, along_m FROM ${fn}($1::geography, $2, 500)`,
    [toWkt(r.coords), maxM])).rows);

  // 3) Rota boyunca konum (metre, JS'te) ve en umut verici adaylar için gerçek ek süre.
  const line = new RouteLine(r.coords as [number, number][]);
  const located = rows.map((f) => ({ ...f, ...line.project([f.lon, f.lat]) }));
  const perBin = new Map<number, number>();
  const nearest = [...located].sort((a, b) => a.dist_m - b.dist_m).filter((f) => {
    const bin = Math.floor(f.alongM / BIN_M);
    const n = perBin.get(bin) ?? 0;
    if (n >= PER_BIN) return false;
    perBin.set(bin, n + 1);
    return true;
  }).slice(0, DETOUR_CANDIDATES);

  const detours = new Map<number, { extraS: number | null; extraKm: number | null }>();
  if (nearest.length) {
    await lap('valhalla_detour_ms', async () => {
      const res = await valhalla.detours(nearest.map((f) => ({
        a: line.pointAt(f.alongM - DETOUR_WINDOW_M),
        b: line.pointAt(f.alongM + DETOUR_WINDOW_M),
        facility: { lat: f.lat, lon: f.lon },
      })), req.vehicle, !!req.avoidTolls);
      nearest.forEach((f, i) => detours.set(Number(f.id), res[i]));
    });
  }

  const facilities = located.map((f): RouteFacility => {
    const d = detours.get(Number(f.id));
    const min = d?.extraS != null ? Math.round(d.extraS / 6) / 10 : null;
    const km = d?.extraKm != null ? Math.round(d.extraKm * 10) / 10 : null;
    return {
      id: Number(f.id), name: f.name, category: f.category, lon: f.lon, lat: f.lat,
      distanceFromRouteM: Math.round(f.dist_m),
      kmAlongRoute: Math.round(f.alongM / 100) / 10,
      detourMin: min,
      detourKm: km,
      // 3 km: 40 t'luk TIR için gidiş-dönüş ~6 km'den uzun sapma pratikte durak sayılmaz (ürün kararı 12 Ara 2026).
      access: km == null ? 'unknown' : km <= 1 ? 'onRoute' : km <= 3 ? 'detour' : 'far',
    };
  }).sort((a, b) => a.kmAlongRoute - b.kmAlongRoute);

  return {
    route: {
      lengthKm: r.lengthKm, durationMin: Math.round(r.timeS / 60),
      hasToll: r.hasToll, hasFerry: r.hasFerry,
      geometry: { type: 'LineString', coordinates: r.coords },
      streetNames: r.streetNames,
      steps: r.steps,
    },
    appliedRestrictions: restrictions.map(({ id, kind, value }) => ({ id, kind, value: Number(value) })),
    facilities,
    timings: t,
  };
}
