// Prototip API: uygulamanın rota ve tesis katmanını gerçek veriyle denemesi için. Üretim API'si değildir (harita, duraklar ve rota girişsiz; HTTPS yok).
import http from 'node:http';
import * as auth from './auth.ts';
import { config, defaultVehicle } from './config.ts';
import { pool } from './db.ts';
import { CATEGORIES, nearby } from './nearby.ts';
import { search } from './search.ts';
import { planRoute, type PlanRequest } from './routes.ts';
import { NoRouteError } from './valhalla.ts';

function send(res: http.ServerResponse, status: number, body: unknown) {
  res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', 'access-control-allow-origin': '*' });
  res.end(JSON.stringify(body));
}

async function readJson(req: http.IncomingMessage): Promise<any> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const c of req) {
    size += (c as Buffer).length;
    if (size > 64 * 1024) throw new auth.ApiError(413, 'İstek çok büyük.');
    chunks.push(c as Buffer);
  }
  try {
    const body = JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}');
    if (body && typeof body === 'object') return body;
  } catch { /* aşağıda */ }
  throw new auth.ApiError(400, 'İstek okunamadı.');
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url ?? '/', 'http://x');
  try {
    if (req.method === 'GET' && url.pathname === '/health') {
      await pool.query('SELECT 1');
      return send(res, 200, { ok: true });
    }
    const ip = req.socket.remoteAddress ?? '';
    if (req.method === 'POST' && url.pathname === '/v1/auth/register') return send(res, 201, await auth.register(await readJson(req), ip));
    if (req.method === 'POST' && url.pathname === '/v1/auth/login') return send(res, 200, await auth.login(await readJson(req), ip));
    if (req.method === 'POST' && url.pathname === '/v1/auth/logout') { await auth.logout(req); return send(res, 200, { ok: true }); }

    // Uygulamanın cihaz indeksine benzer kompakt tesis listesi (yalnızca kimlik, kategori, ad, konum).
    if (req.method === 'GET' && url.pathname === '/v1/facilities.geojson') {
      const bbox = (url.searchParams.get('bbox') ?? '26,39.8,31,41.75').split(',').map(Number);
      const { rows } = await pool.query(
        `SELECT id, name, category, concat_ws(', ', ilce, il) AS area, ST_X(location::geometry) AS lon, ST_Y(location::geometry) AS lat
           FROM facilities
          WHERE source <> 'synthetic' AND location::geometry && ST_MakeEnvelope($1, $2, $3, $4, 4326)
          LIMIT 20000`, bbox);
      return send(res, 200, {
        type: 'FeatureCollection',
        features: rows.map((r) => ({
          type: 'Feature', id: Number(r.id),
          geometry: { type: 'Point', coordinates: [r.lon, r.lat] },
          properties: { id: Number(r.id), name: r.name, category: r.category, area: r.area },
        })),
      });
    }
    // POST: aranan metin ve konum adres satırına (ve olası loglara) yazılmasın.
    if (req.method === 'POST' && url.pathname === '/v1/search') {
      auth.limit(`search:${ip}`, 1500);
      const { q, near } = await readJson(req);
      const ok = Number.isFinite(near?.lat) && Number.isFinite(near?.lon) && Math.abs(near.lat) <= 90 && Math.abs(near.lon) <= 180;
      return send(res, 200, await search(typeof q === 'string' ? q : '', ok ? near : null));
    }
    if (req.method === 'POST' && url.pathname === '/v1/nearby') {
      auth.limit(`nearby:${ip}`, 300);
      const { from, category, vehicle, avoidTolls } = await readJson(req);
      if (!Number.isFinite(from?.lat) || !Number.isFinite(from?.lon) || Math.abs(from.lat) > 90 || Math.abs(from.lon) > 180
          || !CATEGORIES.includes(category)) throw new auth.ApiError(400, 'İstek okunamadı.');
      return send(res, 200, await nearby({ lat: from.lat, lon: from.lon }, category, { ...defaultVehicle, ...vehicle }, !!avoidTolls));
    }
    if (req.method === 'POST' && url.pathname === '/v1/routes') {
      auth.limit(`route:${ip}`, 300);
      const body = await readJson(req);
      const heading = Number.isFinite(body.from?.heading) ? ((Math.round(body.from.heading) % 360) + 360) % 360 : undefined;
      const plan: PlanRequest = {
        from: { lat: body.from?.lat, lon: body.from?.lon, heading }, to: body.to,
        vehicle: { ...defaultVehicle, ...body.vehicle },
        avoidTolls: !!body.avoidTolls,
        maxDistanceKm: body.maxDistanceKm ?? 5,
        query: body.query,
      };
      return send(res, 200, await planRoute(plan));
    }
    // Buradan sonrası hesaba bağlı özellikler. Harita, duraklar ve rota bilerek herkese açıktır
    // (App Store 5.1.1(v): hesaba bağlı olmayan temel özellikler giriş istemez).
    const user = await auth.requireUser(req);
    if (req.method === 'GET' && url.pathname === '/v1/me') return send(res, 200, user);
    if (req.method === 'DELETE' && url.pathname === '/v1/me') { await auth.deleteAccount(user); return send(res, 200, { ok: true }); }
    if (req.method === 'GET' && url.pathname === '/v1/saved') return send(res, 200, await auth.savedFacilities(user));
    const saved = /^\/v1\/saved\/(\d{1,15})$/.exec(url.pathname);
    if (saved && (req.method === 'PUT' || req.method === 'DELETE')) {
      await auth.setSaved(user, Number(saved[1]), req.method === 'PUT');
      return send(res, 200, { ok: true });
    }
    send(res, 404, { title: 'Bulunamadı' });
  } catch (e) {
    if (e instanceof auth.ApiError) return send(res, e.status, { title: 'İstek kabul edilmedi', detail: e.message });
    if (e instanceof NoRouteError) {
      return send(res, 422, {
        title: 'Rota bulunamadı',
        // Sürücüye yalnızca gerçekten işe yarayacak öneriyi gösteririz.
        detail: e.avoidTolls
          ? 'Ücretli yollara girmeden bu yere gidilemiyor. "Ücretli yoldan kaçın" seçeneğini kapatın.'
          : 'Bu noktaya TIR ile gidilebilecek bir yol bulunamadı. Haritada yola daha yakın bir yer seçin.',
      });
    }
    console.error(e);
    send(res, 500, { title: 'Sunucu hatası', detail: 'Sunucuda bir sorun oluştu. Biraz sonra tekrar deneyin.' });
  }
});

await auth.migrate();
server.listen(config.port, () => console.log(`Prototip API http://localhost:${config.port}`));
