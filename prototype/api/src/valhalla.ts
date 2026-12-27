import { config, type LatLon, type Vehicle } from './config.ts';
import { decodePolyline6 } from './polyline.ts';
import { steps, type Step } from './steps.ts';

export interface RouteOptions {
  vehicle: Vehicle;
  avoidTolls?: boolean;
  excludePolygons?: [number, number][][];
  costing?: 'truck' | 'auto';
}

export interface ValhallaRoute {
  lengthKm: number;
  timeS: number;
  coords: [number, number][];
  streetNames: string[];
  hasToll: boolean;
  hasFerry: boolean;
  steps: Step[];
}

function truckCosting(v: Vehicle, avoidTolls: boolean) {
  return {
    truck: {
      height: v.height, width: v.width, length: v.length, weight: v.weight,
      axle_load: v.axleLoad, hazmat: v.hazmat,
      // Ürün kararı (4 Ara 2026): "ücretli yoldan kaçın" kesin yasaktır. use_tolls yalnızca tercih olduğu için
      // exclude_tolls kullanılır. Valhalla başlangıç/varış ücretli yol üzerindeyse o kısma izin verir.
      use_tolls: 0.5,
      exclude_tolls: avoidTolls,
      use_highways: 1,
    },
  };
}

async function post(path: string, body: unknown): Promise<any> {
  const res = await fetch(`${config.valhallaUrl}${path}`, {
    method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body),
  });
  const json = await res.json();
  // 442: "No path could be found for input" (kısıtlamalar veya ücretli yol yasağıyla rota yok).
  // 442: yol yok · 170/171: nokta yola bağlanamadı (deniz, kapalı alan vb.)
  if (!res.ok && [170, 171, 442].includes(json.error_code)) throw new NoRouteError(json.error);
  if (!res.ok) throw new Error(`Valhalla ${path} ${res.status}: ${json.error ?? JSON.stringify(json)}`);
  return json;
}

export class NoRouteError extends Error {
  readonly avoidTolls: boolean;
  constructor(message: string, avoidTolls = false) { super(message); this.avoidTolls = avoidTolls; }
}

/** `from.heading` (yeniden hesaplamada gidiş yönü) verilirse yol o yöne doğru başlar, sürücüye geri dönüş önerilmez. */
export async function route(from: LatLon & { heading?: number }, to: LatLon, opts: RouteOptions): Promise<ValhallaRoute> {
  const costing = opts.costing ?? 'truck';
  const json = await post('/route', {
    locations: [from.heading == null ? from : { ...from, heading_tolerance: 60 }, to],
    costing,
    costing_options: costing === 'truck' ? truckCosting(opts.vehicle, !!opts.avoidTolls) : undefined,
    exclude_polygons: opts.excludePolygons?.length ? opts.excludePolygons : undefined,
    units: 'kilometers',
    language: 'tr-TR',
  }).catch((e) => {
    // Yön uymuyorsa (yanlış pusula, tek yön, otopark) yönsüz dene: hiç yol vermemekten iyidir.
    if (e instanceof NoRouteError && from.heading != null) return null;
    throw e instanceof NoRouteError ? new NoRouteError(e.message, !!opts.avoidTolls) : e;
  });
  if (!json) return route({ lat: from.lat, lon: from.lon }, to, opts);
  const trip = json.trip;
  const coords = trip.legs.flatMap((l: any) => decodePolyline6(l.shape));
  const streetNames = trip.legs.flatMap((l: any) =>
    l.maneuvers.flatMap((m: any) => [...(m.street_names ?? []), ...(m.begin_street_names ?? [])]));
  return {
    lengthKm: trip.summary.length,
    timeS: trip.summary.time,
    coords,
    streetNames: [...new Set<string>(streetNames)],
    hasToll: !!trip.summary.has_toll,
    hasFerry: !!trip.summary.has_ferry,
    steps: steps(trip.legs[0].maneuvers), // tek bacak: iki nokta arası
  };
}

/** Kaynak[i] → hedef[i] çiftlerinin süre (s) ve mesafesini (km) döndürür. */
export async function pairwise(sources: LatLon[], targets: LatLon[], vehicle: Vehicle) {
  if (!sources.length) return [];
  const json = await post('/sources_to_targets', {
    sources, targets, costing: 'truck', costing_options: truckCosting(vehicle, false), units: 'kilometers',
  });
  const m = json.sources_to_targets;
  return sources.map((_, i) => {
    const cell = Array.isArray(m[i]) ? m[i][i] : m.find((c: any) => c.from_index === i && c.to_index === i);
    return { timeS: cell?.time ?? null, km: cell?.distance ?? null };
  });
}

/** Bir noktadan her hedefe TIR yolu (km) ve süresi (s); ulaşılamayan hedefte null. */
export async function fromOne(from: LatLon, targets: LatLon[], vehicle: Vehicle, avoidTolls: boolean) {
  const json = await post('/sources_to_targets', {
    sources: [from], targets, costing: 'truck', costing_options: truckCosting(vehicle, avoidTolls), units: 'kilometers',
  });
  const row = (json.sources_to_targets as any[]).flat();
  return targets.map((_, i) => {
    const cell = row.find((c) => c.to_index === i);
    return { timeS: (cell?.time ?? null) as number | null, km: (cell?.distance ?? null) as number | null };
  });
}

/**
 * Rotadaki nokta ↔ tesis için gidiş + dönüş süresi. Her çift yerel bir 2×2 matris isteğidir;
 * tek büyük N×N matris (rota boyunca yayılmış noktalar) yerine paralel küçük istekler çok daha hızlı.
 */
export interface HeadedPoint extends LatLon { heading: number }

/**
 * Bir tesise uğramanın rotaya eklediği süre: A → tesis → B, eksi A → B.
 * A, tesisin rotadaki izdüşümünden biraz önce, B biraz sonradır; ikisi de gidiş yönüyle verilir ki
 * bölünmüş yolda karşı şeride oturmasın. Karşı yöndeki otoyol tesisi bu yüzden doğal olarak
 * "dönüp gelmek" kadar pahalı çıkar.
 */
export async function detours(items: { a: HeadedPoint; b: HeadedPoint; facility: LatLon }[], vehicle: Vehicle,
                              avoidTolls = false, concurrency = 8) {
  const out: { extraS: number | null; extraKm: number | null }[] = new Array(items.length);
  const loc = (p: HeadedPoint) => ({ lat: p.lat, lon: p.lon, heading: p.heading, heading_tolerance: 45 });
  let next = 0;
  const worker = async () => {
    while (next < items.length) {
      const i = next++;
      const { a, b, facility: f } = items[i];
      try {
        const json = await post('/sources_to_targets', {
          sources: [loc(a), f], targets: [f, loc(b)], costing: 'truck',
          costing_options: truckCosting(vehicle, avoidTolls), units: 'kilometers',
        });
        const m = json.sources_to_targets;
        const cell = (x: number, y: number) => (Array.isArray(m[x]) ? m[x][y] : m.find((c: any) => c.from_index === x && c.to_index === y));
        const af = cell(0, 0), ab = cell(0, 1), fb = cell(1, 1);
        out[i] = af?.time != null && fb?.time != null && ab?.time != null
          ? { extraS: Math.max(0, af.time + fb.time - ab.time),
              extraKm: Math.max(0, af.distance + fb.distance - ab.distance) }
          : { extraS: null, extraKm: null };
      } catch { out[i] = { extraS: null, extraKm: null }; }
    }
  };
  await Promise.all(Array.from({ length: concurrency }, worker));
  return out;
}
