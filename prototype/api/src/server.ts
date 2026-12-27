// Prototip API: uygulamanın rota ve tesis katmanını gerçek veriyle denemesi için. Üretim API'si değildir (kimlik, hız sınırı yok).
import http from 'node:http';
import { config, defaultVehicle } from './config.ts';
import { pool } from './db.ts';
import { planRoute, type PlanRequest } from './routes.ts';
import { NoRouteError } from './valhalla.ts';

function send(res: http.ServerResponse, status: number, body: unknown) {
  res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', 'access-control-allow-origin': '*' });
  res.end(JSON.stringify(body));
}

async function readJson(req: http.IncomingMessage): Promise<any> {
  const chunks: Buffer[] = [];
  for await (const c of req) chunks.push(c as Buffer);
  return JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}');
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url ?? '/', 'http://x');
  try {
    if (req.method === 'GET' && url.pathname === '/health') {
      await pool.query('SELECT 1');
      return send(res, 200, { ok: true });
    }
    // Uygulamanın cihaz indeksine benzer kompakt tesis listesi (yalnızca kimlik, kategori, ad, konum).
    if (req.method === 'GET' && url.pathname === '/v1/facilities.geojson') {
      const bbox = (url.searchParams.get('bbox') ?? '26,39.8,31,41.75').split(',').map(Number);
      const { rows } = await pool.query(
        `SELECT id, name, category, ST_X(location::geometry) AS lon, ST_Y(location::geometry) AS lat
           FROM facilities
          WHERE source <> 'synthetic' AND location::geometry && ST_MakeEnvelope($1, $2, $3, $4, 4326)
          LIMIT 20000`, bbox);
      return send(res, 200, {
        type: 'FeatureCollection',
        features: rows.map((r) => ({
          type: 'Feature', id: Number(r.id),
          geometry: { type: 'Point', coordinates: [r.lon, r.lat] },
          properties: { id: Number(r.id), name: r.name, category: r.category },
        })),
      });
    }
    if (req.method === 'POST' && url.pathname === '/v1/routes') {
      const body = await readJson(req);
      const plan: PlanRequest = {
        from: body.from, to: body.to,
        vehicle: { ...defaultVehicle, ...body.vehicle },
        avoidTolls: !!body.avoidTolls,
        maxDistanceKm: body.maxDistanceKm ?? 5,
        query: body.query,
      };
      return send(res, 200, await planRoute(plan));
    }
    send(res, 404, { title: 'Bulunamadı' });
  } catch (e) {
    if (e instanceof NoRouteError) {
      return send(res, 422, {
        title: 'Rota bulunamadı',
        // Sürücüye yalnızca gerçekten işe yarayacak öneriyi gösteririz.
        detail: e.avoidTolls
          ? 'Ücretli yollara girmeden bu yere gidilemiyor. Ayarlardan "Ücretli yollara girme" seçeneğini kapatıp tekrar deneyin.'
          : 'Bu noktaya TIR ile gidilebilecek bir yol bulunamadı. Haritada yola daha yakın bir yer seçin.',
      });
    }
    console.error(e);
    send(res, 500, { title: 'Sunucu hatası', detail: (e as Error).message });
  }
});

server.listen(config.port, () => console.log(`Prototip API http://localhost:${config.port}`));
