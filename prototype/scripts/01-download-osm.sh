#!/usr/bin/env bash
# Geofabrik Türkiye OSM verisini indirir (yarıda kalırsa devam eder).
source "$(dirname "$0")/env.sh"
curl -fL -C - -o "$TURKEY_PBF" https://download.geofabrik.de/europe/turkey-latest.osm.pbf
curl -fsL https://download.geofabrik.de/europe/turkey-latest.osm.pbf.md5 | awk '{print $1"  '"$TURKEY_PBF"'"}' | md5sum -c - 2>/dev/null \
  || (cd "$DATA" && echo "md5 kontrolü: $(md5 -q "$TURKEY_PBF") (Geofabrik: $(curl -fsL https://download.geofabrik.de/europe/turkey-latest.osm.pbf.md5 | awk '{print $1}'))")
ls -lh "$TURKEY_PBF"
