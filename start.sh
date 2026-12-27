#!/usr/bin/env bash
# Uygulamanın ihtiyaç duyduğu tüm yerel servisleri başlatır. Durdurmak için Ctrl+C.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT/prototype"

for f in data/marmara.pmtiles data/manifest.json data/valhalla; do
  [[ -e "$f" ]] || { echo "Eksik veri: prototype/$f. Önce README'deki \"Verileri hazırla\" adımlarını çalıştırın." >&2; exit 1; }
done
[[ -d api/node_modules ]] || (cd api && npm ci)

if ! docker info >/dev/null 2>&1; then
  if command -v orb >/dev/null; then orb start; else echo "Docker çalışmıyor. Docker Desktop ya da OrbStack'i açın." >&2; exit 1; fi
fi
docker compose up -d --wait db
docker compose up -d valhalla

PIDS=()
trap 'kill "${PIDS[@]}" 2>/dev/null || true' EXIT INT TERM
(cd api && exec node src/server.ts) & PIDS+=($!)
(cd api && exec node src/static.ts "$ROOT/prototype/data" 8080) & PIDS+=($!)

printf 'Rota motoru bekleniyor'
for _ in $(seq 1 90); do curl -sf -m 2 localhost:8002/status >/dev/null && break; printf .; sleep 1; done; echo
curl -sf -m 5 localhost:3000/health >/dev/null && echo "✓ Rota sunucusu  :3000" || echo "✗ Rota sunucusu yanıt vermiyor"
curl -sf -m 5 localhost:8080/manifest.json >/dev/null && echo "✓ Harita sunucusu :8080" || echo "✗ Harita sunucusu yanıt vermiyor"
curl -sf -m 5 localhost:8002/status >/dev/null && echo "✓ Rota motoru    :8002" || echo "✗ Rota motoru hazır değil (ilk kurulumda dakikalar sürebilir: docker compose logs -f valhalla)"
echo "Hazır. Xcode'da Run'a basın. Telefon ile Mac aynı Wi-Fi ağında olmalı. Durdurmak için Ctrl+C."
wait
