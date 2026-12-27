#!/usr/bin/env bash
# Başlangıç tesis adayları (yalnızca prototip ölçümü için; OSM kökenli, ODbL — üretim verisine karıştırılmaz).
source "$(dirname "$0")/env.sh"
TMP="$DATA/$REGION-facilities.osm.pbf"
osmium tags-filter --overwrite "$REGION_PBF" \
  nwr/amenity=fuel nwr/highway=services,rest_area nwr/amenity=parking \
  -o "$TMP"
osmium export --overwrite -f geojsonseq -a type,id --geometry-types=point,polygon \
  "$TMP" -o "$DATA/$REGION-facilities.geojsonseq"
wc -l "$DATA/$REGION-facilities.geojsonseq"
