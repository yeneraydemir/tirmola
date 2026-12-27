#!/usr/bin/env bash
# Bu Mac'e özel iOS ayarlarını yazar: imza ekibi, sunucu adresi, Premium açık deneme.
# Kullanım: ./setup-ios.sh            (Apple Development sertifikasından ekibi bulur)
#           TEAM_ID=ABCDE12345 BUNDLE_ID=com.ornek.tirmola ./setup-ios.sh
set -euo pipefail
cd "$(dirname "$0")/ios"
OUT=Config/Local.xcconfig
if [[ -f "$OUT" ]]; then echo "ios/$OUT zaten var, değiştirilmedi. Yeniden üretmek için önce silin."; exit 0; fi

TEAM_ID="${TEAM_ID:-$(security find-certificate -c "Apple Development" -p 2>/dev/null \
  | openssl x509 -noout -subject 2>/dev/null | sed -nE 's/.*OU ?= ?([A-Z0-9]{10}).*/\1/p' || true)}"
{
  echo "// setup-ios.sh üretti. Kişiseldir, git'e girmez."
  echo "SERVER_HOST = $(scutil --get LocalHostName).local"
  echo "PREMIUM_UNLOCKED = YES"
  if [[ -n "$TEAM_ID" ]]; then echo "DEVELOPMENT_TEAM = $TEAM_ID"; fi
  if [[ -n "${BUNDLE_ID:-}" ]]; then echo "APP_BUNDLE_ID = $BUNDLE_ID"; fi
} > "$OUT"
echo "ios/$OUT yazıldı."
[[ -n "$TEAM_ID" ]] || echo "İmza ekibi bulunamadı: Xcode > Settings > Accounts'tan Apple hesabınızı ekleyin, sonra TEAM_ID=... ile tekrar çalıştırın."
