# TırMola

TIR şoförleri için sade bir iPhone uygulaması: aracın ölçülerine uygun yolu bulur, sesli tarif eder ve yol üstündeki TIR parkı, dinlenme tesisi ve akaryakıt duraklarını gösterir.

*A simple iPhone app for truck drivers in Türkiye: truck-aware routing, spoken turn-by-turn directions and the stops that are really on your way. SwiftUI, MapLibre, PMTiles, Valhalla, PostGIS. The interface and docs are in Turkish.*

> **Durum: prototip.** Marmara bölgesiyle çalışır ve kendi bilgisayarınızda çalışan sunuculara bağlanır. Sesli tarif simülatörde denendi, gerçek yolda denenmedi; sürüşte ona güvenmeyin: yükseklik ve ağırlık kısıtları OpenStreetMap'e dayanır ve eksik olabilir. Yoldaki trafik levhaları her zaman önceliklidir.

## Neler yapıyor

| Ekran | Ne işe yarar |
|---|---|
| **Ana sayfa** | Gidilecek yer aranır ya da tek dokunuşla en yakın TIR parkı, dinlenme tesisi, akaryakıt veya mola yeri bulunur |
| **Harita** | Duraklar türüne göre görünür |
| **Aracım** | TIR, kamyon + römork ya da kamyon seçilir; ölçüler ve tehlikeli madde (ADR) bilgisi girilir |
| **Yol** | Süre, uzaklık, varış saati ve yol boyunca sırayla duraklar |
| **Sürüş** | Sesli, adım adım tarif; yoldan çıkınca yeni yol; yoldaki durağa uğrayıp devam etme |

- Yol, aracın yüksekliğine, ağırlığına, uzunluğuna ve ADR bilgisine göre hesaplanır.
- "Ücretli yoldan kaçın" kesin kuraldır; ücretsiz yol yoksa bunu söyler.
- Duraklar gidiş yönüne göre seçilir: karşı şeritteki tesis listelenmez, sapma varsa yolu kaç km uzattığı yazar.
- Sesli tarif ekran kilitliyken de sürecek biçimde yapılmıştır. İnternet kesilirse başlamış yolun tarifi devam eder, yeni yol hesaplanamaz.
- Üyelik gerekmez; yalnızca durak kaydetmek için istenir.
- Gündüz ve gece görünümü vardır. Uygulama, indirilen haritalarla birlikte telefonda 500 MB'ı geçmeyecek biçimde sınırlanmıştır.

**Henüz yok:** trafik, hız sınırı ve şerit bilgisi, Marmara dışı, sokak ve kapı numarası araması, CarPlay.

## Kurulum

Gerekenler: Mac, güncel Xcode (27.3 ile denendi), Node 24+, Docker (ya da OrbStack) ve yaklaşık 3 GB boş alan.

```bash
brew install xcodegen osmium-tool pmtiles
git clone https://github.com/yeneraydemir/tirmola.git
cd tirmola
```

Projeyi iCloud Drive içine koymayın; iCloud dosyaları buluta taşıyınca derleme ve sunucular takılır.

### 1. Verileri hazırla (bir kez)

```bash
cd prototype
./scripts/01-download-osm.sh        # Türkiye OSM verisi, ~625 MB
./scripts/02-extract-region.sh      # Marmara kesiti
./scripts/03-basemap-pmtiles.sh     # Harita dosyası, ~230 MB
./scripts/04-facilities-geojson.sh  # Tesis adayları
./scripts/05-places.sh              # Arama için yer adları
docker compose up -d --wait db
(cd api && npm ci && node src/seed.ts --osm ../data/marmara-facilities.geojsonseq && npm run places)
cd ..
```

### 2. Sunucuları başlat

```bash
./start.sh
```

İlk çalıştırmada rota motoru yol ağını derler; bu birkaç dakika sürebilir.

### 3. Uygulamayı Xcode'da çalıştır

```bash
./setup-ios.sh
open ios/TirMola.xcodeproj
```

Üstten simülatörü ya da iPhone'unuzu seçip **Run** (⌘R) deyin.

**Kendi iPhone'unuzda:**

1. Bundle ID size özel olmalı. İlk kurulumda şunu kullanın: `BUNDLE_ID=com.adiniz.tirmola ./setup-ios.sh`
2. Telefon ile Mac aynı Wi-Fi ağında olsun; `./start.sh` açık kalsın.
3. Telefonda Ayarlar → Gizlilik ve Güvenlik → Geliştirici Modu açık olsun.
4. Uygulama yerel ağ ve konum izni isteyince izin verin.

Üyelik bilgileri kendi bilgisayarınızdaki veri tabanında durur. Prototip sunucusu HTTPS kullanmaz: başka yerde kullandığınız bir şifreyi yazmayın.

Harita sunucusuna ulaşılamazsa uygulama Apple haritasını gösterir ve arka planda yeniden dener. `setup-ios.sh`, Premium özellikleri (indirilen harita) denemeniz için açık başlatır; `ios/Config/Local.xcconfig` içinden kapatabilirsiniz.

`start.sh` 3000 ve 8080 portlarını yerel ağınıza açar ve bağlantı şifrelenmez. Harita, duraklar ve rota girişsiz açıktır. Yalnızca güvendiğiniz ağda çalıştırın.

## Yapı

| Klasör | İçerik |
|---|---|
| `ios/` | SwiftUI uygulaması, testler, XcodeGen tanımı (`project.yml`) |
| `prototype/api/` | Rota ve durak API'si (TypeScript, derleme adımı yok) |
| `prototype/scripts/` | Harita ve tesis verisini hazırlayan betikler |
| `prototype/regression/` | Ağır vasıta rota testleri |
| `docs/PROTOTYPE.md` | Ölçümler, tasarım kararları, bilinen eksikler |

## Testler

```bash
cd prototype/api && npm run typecheck && npm test && npm run regression   # ./start.sh açıkken
cd ../../ios && xcodebuild test -scheme TirMola -destination 'platform=iOS Simulator,name=iPhone 17'
```

`project.yml` dosyasını değiştirirseniz `cd ios && xcodegen generate` çalıştırın.

## Lisans ve veri

Kod [MIT](LICENSE) lisanslıdır. Harita, yol ve tesis verileri bu depoda yer almaz; betikler onları indirir ve kendi lisansları geçerlidir. Tek istisna tanıtım görselidir (`Hero.imageset`, `hero.json`): © OpenStreetMap katkıcıları, MIT kapsamında değildir.

- © [OpenStreetMap](https://www.openstreetmap.org/copyright) katkıcıları, ODbL. Bu verilerle bir uygulama yayımlarsanız kaynağı göstermeniz gerekir.
- Türkiye kesiti: [Geofabrik](https://download.geofabrik.de). Harita dosyası ve stil: [Protomaps](https://protomaps.com).
- [MapLibre Native](https://github.com/maplibre/maplibre-native) (BSD-2), [Valhalla](https://github.com/valhalla/valhalla) (MIT), [PostGIS](https://postgis.net) (GPL-2.0)
