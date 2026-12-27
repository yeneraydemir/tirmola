#!/usr/bin/env bash
# data/ klasörünü HTTP aralık isteklerini destekleyen basit bir sunucuyla yayınlar (simülatör http://localhost:8080/marmara.pmtiles okur).
source "$(dirname "$0")/env.sh"
cd "$PROTO_DIR/api" && exec node src/static.ts "$DATA" 8080
