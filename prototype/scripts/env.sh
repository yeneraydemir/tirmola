# Ortak ayarlar. REGION=turkey ile tüm Türkiye, varsayılan marmara (hızlı prototip).
set -euo pipefail
PROTO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DATA="$PROTO_DIR/data"
REGION="${REGION:-marmara}"
mkdir -p "$DATA"
# Marmara: Edirne–Çanakkale–Bursa–Sakarya. İstanbul boğaz geçişleri, OSB'ler, Ambarlı/Gebze limanları.
case "$REGION" in
  marmara) BBOX="26.0,39.8,31.0,41.75" ;;
  turkey)  BBOX="25.6,35.8,44.9,42.2" ;;
  *) echo "Bilinmeyen REGION: $REGION" >&2; exit 1 ;;
esac
TURKEY_PBF="$DATA/turkey-latest.osm.pbf"
REGION_PBF="$DATA/$REGION.osm.pbf"
