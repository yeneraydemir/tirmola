#!/usr/bin/env bash
# Arama için yer adları (il, ilçe, mahalle, köy, sanayi, liman) ve il/ilçe sınırları. OSM kökenli, ODbL.
source "$(dirname "$0")/env.sh"
OUT="$DATA/$REGION-places"
osmium tags-filter --overwrite "$REGION_PBF" \
  nwr/place=city,town,suburb,quarter,neighbourhood,village,hamlet nwr/landuse=industrial,port nwr/industrial \
  nwr/harbour nwr/amenity=ferry_terminal nwr/barrier=border_control -o "$OUT.osm.pbf"
osmium export --overwrite -f geojsonseq -a type,id --geometry-types=point,polygon "$OUT.osm.pbf" -o "$OUT.geojsonseq"
# Sınırlar bölge kesitinde yarım kalır; Türkiye dosyasından alınır.
osmium tags-filter --overwrite "$TURKEY_PBF" r/admin_level=4,6 -o "$DATA/admin.osm.pbf"
osmium export --overwrite -f geojsonseq -a type,id --geometry-types=polygon "$DATA/admin.osm.pbf" -o "$DATA/admin.geojsonseq"
wc -l "$OUT.geojsonseq" "$DATA/admin.geojsonseq"
