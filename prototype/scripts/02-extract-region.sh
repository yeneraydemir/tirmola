#!/usr/bin/env bash
# Türkiye PBF'den prototip bölgesini keser ve Valhalla klasörüne koyar.
source "$(dirname "$0")/env.sh"
if [[ "$REGION" == turkey ]]; then cp "$TURKEY_PBF" "$REGION_PBF"; else
  osmium extract --overwrite -b "$BBOX" --strategy=smart "$TURKEY_PBF" -o "$REGION_PBF"
fi
mkdir -p "$DATA/valhalla"
rm -f "$DATA"/valhalla/*.pbf
cp "$REGION_PBF" "$DATA/valhalla/"
ls -lh "$REGION_PBF"
