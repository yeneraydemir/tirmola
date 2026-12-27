# TırMola — Prototip (Aşama 0)

Amaç: tasarımdaki en riskli üç varsayımı gerçek veriyle, birkaç hafta içinde doğrulamak.

| # | Varsayım | Nasıl ölçülür | Durum |
|---|---|---|---|
| 1 | MapLibre Native iOS, PMTiles'ı hem CDN'den (HTTP aralık) hem yerel dosyadan açar | iOS uygulaması: Prototip paneli → kaynak, stil yükleme süresi; "marmara.pmtiles indir" ile yerel dosyaya geçiş | **Geçti (CDN)**: 12 Ara 2026 simülatörde harita, Türkçe etiketler, kümelenen tesisler ve rota çizildi. **Geçti (yerel dosya)**: 27 Ara 2026, 228 MB paket indirildi, SHA-256 doğrulandı, harita sunucusu kapalıyken harita çizildi |
| 2 | Valhalla truck profili Türkiye'de kabul edilebilir rota üretir; kendi kısıtlama katmanımız anında etkili olur | `npm run regression` | **Geçti** (6/6 güzergâh + kısıtlama testi) |
| 3 | Rota üstü tesis sorgusu hızlıdır (rotada p95 < 1,5 sn) | `npm run bench` | **Geçti**: gerçek veriyle p95 417 ms, 50k tesisle p95 1,31 sn |

Prototip bölgesi **Marmara**'dır (Edirne–Çanakkale–Bursa–Sakarya): Boğaz geçişleri, OSB'ler, limanlar ve yoğun TIR trafiği küçük bir veriyle denenebilir. `REGION=turkey` ile tüm scriptler Türkiye için çalışır.

## Yapı

```
docs/                    Prototip dokümanı
prototype/
  docker-compose.yml     PostGIS (5433) + Valhalla (8002)
  scripts/               01 indir → 02 bölge kes → 03 taban harita PMTiles → 04 tesis adayları; serve-tiles
  db/init/               Şema ve rota üstü tesis fonksiyonları (doğrudan / parçalı)
  api/                   Node 24+ TypeScript (derleme adımı yok): API, seed, regresyon, ölçüm, stil üretimi
  regression/routes.json Ağır vasıta regresyon güzergâhları
  data/                  İndirilen ve üretilen büyük dosyalar (git'e girmez)
ios/
  project.yml            XcodeGen tanımı (xcodegen generate)
  TirMola/               SwiftUI + MapLibre prototip uygulaması
  TirMolaTests/          Swift Testing: çevrim dışı kural, tema saati
```

## Çalıştırma

Kurulum ve çalıştırma adımları [README](../README.md) içinde. Ölçümler: `cd prototype/api && npm run regression` ve `npm run bench`.

## Prototipte verilen kararlar

- **Ücretli yollar:** "Ücretli yolları kullanma" kesin yasaktır (`exclude_tolls`).
- **Çevrim dışı:** ücretsiz kullanıcı yalnızca son görüntülediği bölgeyi görür (50 MB ortam önbelleği, Premium bandı, rota kapalı). Premium kullanıcı indirdiği paketle tam harita kullanır. Kural `OfflinePolicy` içinde ve birim testli.
- **Taban harita kaynağı (yalnızca prototip):** Protomaps günlük derlemesinden `pmtiles extract`. Üretimde haftalık kendi Planetiler hattımız ve truck katmanı.
- **Tesis verisi (yalnızca prototip):** OSM'den ölçüm amaçlı aday. ODbL nedeniyle üretim tesis veri tabanına karıştırılmaz (Açık sorular #7).

## Sonuçlar

Ölçüm ortamı: MacBook (8 GB RAM, Docker'a 3,9 GB), Marmara verisi, Valhalla 4 iş parçacığı. Sunucu donanımında sayılar daha iyi olmalı.

### 1. Taban harita (PMTiles)

- Marmara, z0–15, binalar dahil: **228 MB** (105.708 tile). Dokümandaki "tek bölge 50–250 MB" tahminiyle uyumlu; Türkiye tamamı için binalar çıkarılarak ölçülmeli.
- Protomaps şemasıyla gündüz/gece stilleri Türkçe etiketlerle üretildi (71 katman).
- **Ekranda doğrulandı (12 Ara 2026, iPhone 17 simülatörü):** `pmtiles://http…` kaynağı çiziliyor; stil yükleme 1,2 sn. Türkçe yer adları ve yol numaraları (D-100, O-2) görünüyor, 2.747 tesis kümeleniyor. Tuzla → Başakşehir rotası ekranda: 105 km · 84 dk, Yavuz Sultan Selim üzerinden, 5 km içinde 201 tesis, sunucu 1,1 sn.
- İndirilen paket (`pmtiles://file…`) simülatörde doğrulandı (27 Ara 2026). Eksik: yazı tipleri ve simgeler hâlâ internetten (protomaps.github.io) geliyor; hiç açılmamış bir bölgede tamamen internetsizken yer adları görünmeyebilir. Uygulamaya gömülmeli. Tam çevrim dışı (Wi-Fi kapalı) test yapılmadı.
- **Ekranda görülen sorunlar:**
  - **Uzun basmanın kaçması ve açılışta beyaz ekran (araştırıldı, 12 Ara 2026):** kök neden uygulama değil, geliştirme Mac'i. Ana iş parçacığı takılma izleyicisi (yalnızca DEBUG) boştayken bile 0,5–1,3 sn gecikmeler ölçtü. `sample` ile alınan 4.852 örnekte ana iş parçacığı boşta, olay bekliyordu. Aynı anda takas (swap) 10,6 / 11,2 GB doluydu; 8 GB'lık Mac'te OrbStack (4 GB), başka konteynerler, tarayıcılar ve simülatör birlikte çalışıyordu. Ana iş parçacığı takıldığında simülatörün dokunma başlangıcı ve bitişi birlikte teslim ediliyor, bu yüzden uzun basma tanınmıyordu. Yük azken iki basma da 10 ms içinde işlendi ve rota çizildi.
  - Uygulama tarafında düzeltilenler: uzun basma MapLibre hareketleriyle eşzamanlı tanınıyor; stil dosyası her SwiftUI çiziminde yeniden yazılıyordu (~50 ms), artık önbellekte. Açılışta tek gerçek maliyet ortam önbelleğinin açılması (~1,2 sn, MapLibre veri tabanı) ve harita görünümünün oluşturulması (~0,4 sn); gerçek cihazda ölçülmeli.
  - Düzeltildi: haritada rota üstündeki 201 tesisin hepsi çiziliyordu; artık yalnızca sapması hesaplanan en yakın 30 tesis gösteriliyor. Adı olmayan tesislerde kategori iki kez yazıyordu.

### 2. Ağır vasıta rotası (Valhalla truck)

| Güzergâh | TIR | Otomobil | Sonuç |
|---|---|---|---|
| Gebze OSB → Ambarlı | 133 km · 127 dk, **Yavuz Sultan Selim** | 98 km · 105 dk, FSM | Geçti: TIR, FSM'yi kullanmıyor |
| Hadımköy → Tuzla | 137 km · 107 dk, YSS | 104 km · 87 dk, FSM | Geçti |
| Tuzla → Bursa OSB | 124 km · 99 dk, Osmangazi | aynı | Geçti |
| Tuzla → Bursa OSB, ücretli yol yasak | 206 km · 249 dk, İzmit üzerinden, ücretli yol yok | — | Geçti |
| Dilovası → Adapazarı | 100 km · 76 dk | aynı | Geçti |
| Çorlu → Kapıkule | 161 km · 130 dk | aynı | Geçti |

- Boğaz köprülerindeki ağır vasıta kuralını OSM etiketleri sayesinde Valhalla kendisi uyguluyor.
- **Kendi kısıtlama katmanımız çalışıyor:** rotanın ortasına konan 4,0 m yükseklik sınırı, 4,2 m araçta rotayı değiştiriyor (132,8 → 149,3 km), 3,8 m araçta rota aynı kalıyor. Graf yeniden derlenmeden, onay anında.
- Valhalla köprü adı değil yol numarası (O-2, O-7) döndürüyor. Bu yüzden regresyon kontrolleri geçiş noktasına uzaklıkla yapılıyor.
- **Ücretli yol (karar: kesin yasak):** `use_tolls: 0` yalnızca tercihti; rota yine Osmangazi'yi kullanıyordu. Valhalla'nın `exclude_tolls` seçeneğine geçildi: rota artık hiç ücretli yol kullanmıyor (206 km · 249 dk, ücretli rotadan +150 dk). Ücretsiz rota yoksa API `422 Rota bulunamadı` döner (test edildi). Valhalla, başlangıç veya varış ücretli bir yolun üzerindeyse o kısma izin verir.

### 3. Rota üstü tesisler (PostGIS + sapma)

OSM'den Marmara'da 2.747 aday çıktı: 2.316 akaryakıt, 190 dinlenme tesisi, 147 mola alanı, yalnızca **94 TIR parkı**. Dokümandaki "OSM'de ağır vasıta verisi seyrek" riski doğrulandı; kurucu veri toplama şart.

| Veri | Sorgu | 1 km p95 | 5 km p95 | 20 km p95 |
|---|---|---|---|---|
| 2.747 gerçek | doğrudan ST_DWithin | 35 ms | 38 ms | 60 ms |
| 2.747 gerçek | parçalı (subdivide) | 59 ms | 75 ms | 415 ms |
| +50.000 sentetik (Marmara'ya sıkıştırılmış, gerçekte Türkiye geneline yayılır) | doğrudan | 58 ms | 103 ms | 393 ms |
| +50.000 sentetik | parçalı | 205 ms | 407 ms | 2.911 ms |

- **Karar:** basit `ST_DWithin` sorgusu yeterli ve daha hızlı; parçalı sürüm terk edildi (kıyaslama için kodda duruyor).
- **Asıl darboğaz sapma hesabıydı.** İki adet 30×30 Valhalla matrisi p95 6,2 sn sürüyordu. Her tesis için küçük paralel 2×2 isteğe geçince p95 0,19 sn oldu.
- **Sapma hesabı düzeltildi (12 Ara 2026).** Eski hesap "rotadaki en yakın noktadan tesise git, geri dön" süresiydi; o nokta bölünmüş yolda çoğu zaman karşı şeride oturduğu için otoyolun 80 m yanındaki tesis +48 dk çıkıyordu. Yeni hesap gerçek ek yolu ölçer: tesisin rotadaki izdüşümünden 1,5 km önceki A ve 1,5 km sonraki B noktası, ikisi de gidiş yönüyle (heading, ±45°) verilir; ek = (A→tesis→B) − (A→B). Rota üstü konum artık metre cinsinden JS'te hesaplanıyor (PostGIS'in derece düzlemindeki oranı yerine).
- **Sınıflandırma süreye değil ek yola göre.** Valhalla tesis içi servis yollarını çok yavaş sayıyor (Ömerli Servis Alanı: +0,1 km ama +8,7 dk). Sınıflar: ≤ 1 km "Yol üstünde" · ≤ 3 km "+X km sapma" · daha fazlası gösterilmez (çoğunlukla karşı yöndeki otoyol tesisi; Çiftalan aynı yön +0,1 km, karşı yön +52 dk). 3 km sınırı ürün kararı: 40 t'luk TIR için daha uzun sapma pratikte durak değil.
- Aday seçimi: rotaya en yakın 40 tesis, her 3 km'lik dilimden en fazla 3 (önceden en yakın 30, hepsi başlangıç çevresinde toplanabiliyordu). Ek hesap süresi ~60–120 ms.
- Veri temizliği: `highway=rest_area` olarak işaretlenmiş "Kimyasal ve Tehlikeli Madde Kontrolü" noktaları mola yeri sayılmıyor.

Uçtan uca `POST /v1/routes` (rota + kısıtlama + tesis + 30 tesis sapması, 5 km koridor):

| Veri | p50 | p95 | Hedef p95 |
|---|---|---|---|
| Gerçek (2.747) | 144 ms | **417 ms** | 1.500 ms |
| +50.000 sentetik | 452 ms | **1.309 ms** | 1.500 ms |

### Prototipten çıkan yeni işler

1. ~~Yön uyumu~~: yapıldı (12 Ara 2026, yukarıda). Kalan: tesis girişini Valhalla /locate ile kesinleştirmek; şu an tesis noktası en yakın yola bağlanıyor.
2. **Ücretli yol süre farkını göstermek:** yasak açıkken uygulama ücretli rotaya göre ek süreyi de göstermeli (ör. "+2 sa 30 dk, ücretsiz"), şoför bilerek seçsin.
3. **Çevrim dışı önbellek:** CDN'den PMTiles ekranda doğrulandı. Kalan: ortam önbelleğinin pmtiles:// aralık isteklerini önbelleğe alıp almadığı (ücretsiz kullanıcının "son görülen bölge" kuralı buna bağlı) gerçek çevrim dışı testle ölçülecek.
4. **Regresyon setini büyütmek:** gerçek şoförlerden 100+ güzergâh, alçak alt geçitler ve şehir içi saatli yasaklar.

## Sade arayüz (12 Ara 2026)

> Akış ve görünüm 27 Ara 2026'da baştan yazıldı (sondaki "Yeni arayüz"). Buradan yalnızca dil ve durak gruplama kuralları geçerlidir.

Hedef kullanıcı: telefonla az uğraşmış TIR şoförü. Kurallar:

- **Bir ekran, bir yönerge, bir düğme.** Üstte tek cümle ("Nereye gideceksiniz? Haritada gideceğiniz yere dokunun."), altta o an gereken tek kart.
- **Başlangıç = sürücünün konumu.** Haritada gidilecek yere **tek dokunuş** + büyük "Buraya git" düğmesi (yanlış dokunuş rota başlatmaz, "Vazgeç" var). Konum yoksa önce "Buradan çıkacağım". Uzun basma kaldırıldı: bulunması zor ve simülatörde güvenilmezdi.
- **Teknik ifade yok.** Kaldırılanlar: "sunucu ms", "rotaya 584 m", "5 km içinde 201 tesis", "Ağır vasıta rotası hesaplanıyor". Yerine: "1 sa 27 dk · 110 km", "Ücretli yol var", "Aracınıza uymayan yollardan kaçınıldı", "Yol hesaplanıyor…".
- **Duraklar, tesisler değil.** Rota üzerinde 600 m içindeki akaryakıt + TIR parkı + lokanta tek satır olur; ad olarak tesis ya da TIR parkı adı, altında hizmetler ("TIR parkı · Dinlenme tesisi · Akaryakıt"). Simge önceliği: TIR parkı > dinlenme > akaryakıt > mola yeri. İlk 1 km gösterilmez. Mesafe "12 km sonra", 1 km altı "600 m sonra" ("0 km ileride" hatası buydu: başlangıca yakın tesisler yuvarlanıyordu).
- **Rota açıkken** genel tesis kümeleri (turuncu sayılı daireler) gizlenir; haritada yalnızca listedeki duraklar, türüne göre renkli.
- **Büyük dokunma alanları:** düğmeler en az 56–64 pt, satırlar 68 pt, yazılar title3 ve üstü. Ayarlar düğmesi simge + "Ayarlar" yazısı.
- **Ayarlar yalnızca "Aracım"** (yükseklik, ağırlık, uzunluk büyük − / + düğmeleriyle; "Tehlikeli madde taşıyorum (ADR)") ve **"Ücretli yoldan kaçın"**. Kapatınca açık rota yeni bilgilerle yeniden hesaplanır. Prototip ölçümleri "Prototip ayarları" alt sayfasında (üretimde kalkacak).
- **Hata mesajları ne yapılacağını söyler:** "Ücretli yollara girmeden bu yere gidilemiyor. Ayarlardan … kapatıp tekrar deneyin." ya da "Bu noktaya TIR ile gidilebilecek bir yol bulunamadı. Haritada yola daha yakın bir yer seçin." Ücretli yol kapalıyken artık ücretli yoldan söz edilmiyor. Her hatada büyük "Tekrar dene" ve "Kapat".
- **Adlar:** "Mola alanı" → "Mola yeri", "Ücretli yolları kullanma" → "Ücretli yoldan kaçın", "Temizle" → kapat (X), "Çevrim dışı" → "İnternet yok".

Gerçek şoförlerle 5–6 kişilik kullanılabilirlik testi 1.0 öncesi şart.

## Tanıtım, üyelik ve görünüm (27 Ara 2026)

**Üyelik kuralı.** App Store 5.1.1(v), hesaba bağlı olmayan temel özelliklerin girişsiz kullanılmasını ister; HIG de girişi ertelemeyi ve nedenini açıklamayı önerir. Bu yüzden:

| Üyeliksiz | Üyelik ister |
|---|---|
| Harita, duraklar, süzgeçler, araç ölçüleri, rota | Durak kaydetme, "Kaydettiklerim" |

- Üyelik ekranı yalnızca özelliğe dokununca açılır, nedenini söyler, "Şimdi değil" ile kapanır. Üye olunca yarım kalan iş tamamlanır (durak kendiliğinden kaydedilir).
- Yeni bir özellik ancak hesap olmadan çalışamıyorsa üyelik isteyebilir. Rotayı üyeliğe bağlamak ret riskidir.
- Şifre scrypt, oturum anahtarı SHA-256 özetiyle saklanır (60 gün). Hesap silinince oturumlar ve kayıtlı duraklar da silinir.

**Tanıtım.** Üç adım: rota, duraklar, araç ölçüleri. İlk ikisi uygulamanın kendi gece haritası üzerinde gerçek bir rotadır (`HeroExporter` üretir). Her an atlanabilir, bir kez gösterilir, Ayarlar'dan yeniden açılır. Konum izni tanıtımda değil, harita açılınca istenir.

**Görünüm.** `Design.swift`: tek vurgu rengi (mavi), harita üstündeki kontrollerde Liquid Glass (iOS 26+, öncesinde sistem malzemesi), içerik kartlarında opak zemin. Harita renkleri `api/src/style.ts` içinde; Protomaps'in varsayılan camgöbeği denizi kullanılmaz. Süzgeçler nötrdür, yalnızca seçilen tür renklenir. Düğmeler en az 44 pt.

**Yayın öncesi eksikler:** HTTPS, e-posta doğrulama, şifremi unuttum, Apple ile giriş, gizlilik politikası ve KVKK metni.

## Yer arama (27 Ara 2026)

- **Kapsam:** Marmara'da ~8.700 yer (il, ilçe, mahalle, köy, sanayi bölgesi, işletme, liman, iskele, sınır kapısı) ve adı olan tesisler. Hepsi OSM'den; il ve ilçe adları sınır poligonlarından hesaplanır ("Mahalle · Arnavutköy, İstanbul"). Üyelik gerekmez.
- **Eşleşme:** `search.ts` Türkçe harfleri sadeleştirir, her kelimeyi kelime başından arar ("gebze osb", "opet gebze"), hiç sonuç yoksa benzerliğe düşer ("hadmköy"). Sıralama: ad eşleşmesi + yer türü ağırlığı − uzaklık.
- **Neden kendi aramamız:** Apple'ın yer sonuçlarını Apple dışı bir haritada göstermek lisans sorunu doğurabilir (hukuken doğrulanmadı); OSM verisi zaten elimizde ve sunucu dışına konum gitmez.
- **Gizlilik:** aranan metin ve konum istek gövdesinde gider, adres satırında değil; sunucu saklamaz. Son 8 arama yalnızca telefonda tutulur, silinebilir.
- **Kuş uçuşu mesafe** arama sonuçlarında gösterilmez: Hadımköy düz çizgi 68 km, TIR yolu 126 km.
- **Eksik:** sokak ve kapı numarası, posta kodu, internetsiz arama, Marmara dışı. `REGION=turkey` için `BBOX` ortam değişkeni de verilmelidir.

## Telefonda en fazla 500 MB (27 Ara 2026)

Ürün kuralı: uygulama telefonda hiçbir zaman 500 MB'ı geçmez.

- Yayın sürümü 12 MB (sıkıştırılmış 4,4 MB). Harita, rota ve arama verisi sunucudadır; kapsam büyüyünce uygulama büyümez.
- 100 MB uygulamaya ve geçici kayıtlara ayrılır (harita önbelleği 50 MB, ağ önbelleği 10 MB sınırlı). İndirilen haritaların toplamı en fazla 400 MB (`OfflinePolicy.packBudgetBytes`).
- İndirme başlamadan boyuta bakılır; dosya bildirilenden büyük gelirse kesilir. Güncellemede eski ve yeni sürüm birlikte sığmıyorsa önce eskisi silinir; bu durumda indirme yarım kalırsa harita yeniden indirilmelidir. Yarım dosyalar açılışta temizlenir.
- **Sonucu:** tüm Türkiye tek paket olamaz (z14 861 MB, z13 462 MB). İnternetsiz harita bölge bölge sunulmalı; her bölge 200 MB'ın altında tutulursa ikisi birlikte sığar ve güncellemede silmek gerekmez. Marmara (239 MB) bunun üstünde: binalar ya da z15 çıkarılmalı.

## Yeni arayüz (27 Ara 2026)

Önceki sürüm haritayla açılıyor, seçim için haritaya dokunmayı ve küçük kartları bilmeyi gerektiriyordu. Yeni düzen liste ve büyük düğme üzerine kurulu; harita yardımcıdır.

| Yer | Ne var |
|---|---|
| **Ana sayfa** | "Nereye gidiyorsunuz?" alanı, "En yakını bul" için dört levha düğmesi, kayıtlı duraklar ve son gidilen yerler |
| **Harita** | Üstte tür seçimi (TIR parkıyla başlar), dokununca tek kart |
| **Aracım** | Araç türü, ölçüler, ADR, ücretli yol, hesap |
| **Yol ekranı** | Harita, süre / yol / varış, "Ücretli yoldan kaçın", yol çizgisi üzerinde sırayla duraklar |

- **Yer seçmek = gitmek.** Aramada, yakındakilerde ve kayıtlılarda satıra dokununca yol hemen açılır; ara onay kartı yok. Yalnızca haritada (yanlış dokunuş kolay) "Buraya git" sorulur.
- **En yakını bul:** `POST /v1/nearby`, kuş uçuşu en yakın 24 aday için TIR yoluyla km ve dakika hesaplar, süreye göre ilk 12'yi verir. Sunucuya ulaşılamazsa telefondaki listeden kuş uçuşu gösterilir ve bu yazılır.
- **Çıkış yeri** konumdur; yol ekranındaki "Değiştir" ile yazılabilir. Konum yoksa nedeni ve "Çıkış yerini yaz" görünür.
- **Ad:** "Ücretli yollara girme" kapalı anahtarla "giriş kapalı" diye okunabiliyordu; "Ücretli yoldan kaçın" oldu. Anahtarlarda satırın tamamı dokunulabilir.
- **Araç türleri** ölçüleri yasal üst sınırlardan doldurur: TIR 16,5 m / 40 t, kamyon + römork 18,75 m / 40 t, kamyon 12 m / 32 t; yükseklik 4,0 m.
- **Görünüm:** tek renk (levha mavisi). Simgeler yol levhası gibi: TIR parkı mavi zeminde P, diğerleri mavi çerçeveli beyaz. Harita ve listelerde aynı levha kullanılır (`SignPlate`).
- **Tanıtım** iki ekrandır: ne yapar, aracınız hangisi.

## Sesli yol tarifi (27 Ara 2026)

Yol ekranındaki "Yola çık" sürüş ekranını açar. Üyelik istemez.

- **Tarif cümleleri** sunucuda kurulur (`api/src/steps.ts`). Valhalla'nın Türkçesi sürücüye okunacak gibi değil ("Decam edin", "2.5kilometre"). Yol adına ek getirilmez, ad cümleden sonra söylenir: "400 metre sonra sola dönün. Vatan Caddesi."
- **Takip** (`Navigation/RouteTracker.swift`): konum yol çizgisine oturtulur. Önce son yerin çevresine, bulunmazsa (tünel çıkışı) yolun kalanına bakılır. Ters yöndeki parçalar sayılmaz.
- **Uyarı zamanı** (`Announcer.swift`): 70 km/sa üstünde 2 km ve 700 m, altında 400 m önce; sonra dönüşe birkaç saniye kala. 3 km'den uzakken dönüş oku yerine "Bu yolda devam edin" görünür.
- **Yoldan çıkınca** gidiş yönü de gönderilir, böylece otoyolda geri dönüş önerilmez. İnternet yoksa "Yola devam edin" denir ve bağlantı gelince yol kendiliğinden yenilenir. Geri dönmeye çağrılmaz: otoyolda tehlikelidir.
- **Varış:** yolun sonuna 30 m kala, 60 m içinde durunca ya da tesisin içinde (200 m) çizgiden ayrılınca.
- **Uğra:** yoldaki bir durağa gider; varınca "Yola devam et" asıl yere götürür.
- **Arka plan:** ekran kilitliyken ve başka uygulamadayken sürer (`UIBackgroundModes: location, audio`, izin "uygulamayı kullanırken" kalır). App Store incelemesinde bu iki kipin gerekçesi yazılmalı.
- **Ses** ayrı kuyrukta çalışır: ana iş parçacığında oturum açmak ekranı 2 sn donduruyordu.

**Eksik:** trafik, hız sınırı ve şerit bilgisi, tünelde tahmini ilerleme, CarPlay, uygulama kapanırsa yola kaldığı yerden devam. Gerçek yolda denenmedi.
