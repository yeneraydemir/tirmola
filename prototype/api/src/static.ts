// HTTP Range destekli basit dosya sunucusu: PMTiles dosyalarını simülatöre CDN gibi sunar.
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';

const root = path.resolve(process.argv[2] ?? '.');
const port = Number(process.argv[3] ?? 8080);

http.createServer((req, res) => {
  // Telefon erişebilsin diye tüm ağa açık: yalnızca harita paketleri ve manifest sunulur.
  let name = '';
  try { name = decodeURIComponent(new URL(req.url ?? '/', 'http://x').pathname).slice(1); } catch { /* bozuk adres → 404 */ }
  const file = path.join(root, name);
  if (!/^[\w-]+\.pmtiles$|^manifest\.json$/.test(name) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
    res.writeHead(404).end(); return;
  }
  const size = fs.statSync(file).size;
  const headers = { 'accept-ranges': 'bytes', 'access-control-allow-origin': '*', 'content-type': 'application/octet-stream' };
  const m = /bytes=(\d+)-(\d*)/.exec(req.headers.range ?? '');
  if (m) {
    const start = Number(m[1]); const end = m[2] ? Math.min(Number(m[2]), size - 1) : size - 1;
    res.writeHead(206, { ...headers, 'content-range': `bytes ${start}-${end}/${size}`, 'content-length': end - start + 1 });
    fs.createReadStream(file, { start, end }).pipe(res);
  } else {
    res.writeHead(200, { ...headers, 'content-length': size });
    fs.createReadStream(file).pipe(res);
  }
}).listen(port, () => console.log(`Tile sunucusu http://localhost:${port}/ → ${root}`));
