#!/usr/bin/env bash
# Prototip taban haritası: Protomaps günlük dünya derlemesinden bölge kesiti (HTTP aralık istekleriyle).
# Üretimde bunun yerine haftalık kendi Planetiler hattımız çalışacak.
source "$(dirname "$0")/env.sh"
BUILD="${PROTOMAPS_BUILD:-$(curl -fsL https://build-metadata.protomaps.dev/builds.json | python3 -c 'import json,sys;print(json.load(sys.stdin)[-1]["key"])')}"
MAXZOOM="${MAXZOOM:-15}"
OUT="$DATA/$REGION.pmtiles"
echo "Kaynak: https://build.protomaps.com/$BUILD  bbox=$BBOX maxzoom=$MAXZOOM"
pmtiles extract "https://build.protomaps.com/$BUILD" "$OUT" --bbox="$BBOX" --maxzoom="$MAXZOOM" --download-threads=4
pmtiles show "$OUT" | head -20
ls -lh "$OUT"
# Manifest en son yazılır: yarım kalmış bir dosya kullanıcıya hiç önerilmez.
"$(dirname "$0")/write-manifest.sh"
