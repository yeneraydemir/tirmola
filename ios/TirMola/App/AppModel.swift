import CoreLocation
import Foundation
import MapLibre
import Network
import Observation

@Observable @MainActor
final class AppModel {
    // Sunucu adresi: simülatör Mac'e localhost ile, telefon ağdaki adıyla (Config/Local.xcconfig) ulaşır.
    static let serverHost: String = {
        #if targetEnvironment(simulator)
        return "localhost"
        #else
        let host = Bundle.main.object(forInfoDictionaryKey: "TMServerHost") as? String ?? ""
        return host.isEmpty ? "localhost" : host
        #endif
    }()
    static let apiBase = URL(string: "http://\(AppModel.serverHost):3000")!
    var apiBase: URL { Self.apiBase }
    var tileBase = URL(string: "http://\(AppModel.serverHost):8080/")!
    var regionFile = "marmara.pmtiles"

    // Yetki ve bağlantı
    var isPremium = Bundle.main.object(forInfoDictionaryKey: "TMPremiumUnlocked") as? String == "YES"
    var isOnline = true
    var simulateOffline = false
    var effectiveOnline: Bool { isOnline && !simulateOffline }

    // Tema
    var themeOverride: MapTheme?
    private(set) var clockTheme: MapTheme = ThemeClock.theme()
    var theme: MapTheme { themeOverride ?? clockTheme }

    // Rota
    // Araç ve yol tercihi bir kez girilir, uygulama kapansa da saklanır.
    var vehicle: VehicleProfile = UserDefaults.standard.data(forKey: "vehicle")
        .flatMap { try? JSONDecoder().decode(VehicleProfile.self, from: $0) } ?? .tir {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(vehicle), forKey: "vehicle") }
    }
    var avoidTolls = UserDefaults.standard.bool(forKey: "avoidTolls") {
        didSet { UserDefaults.standard.set(avoidTolls, forKey: "avoidTolls") }
    }
    var maxDistanceKm = 5
    var queryVariant = "naive"
    var from: CLLocationCoordinate2D?
    var to: CLLocationCoordinate2D?
    var plan: RoutePlan?
    var isPlanning = false
    var errorMessage: String?

    let offlinePack = OfflinePackManager()
    private let monitor = NWPathMonitor()

    var mapMode: OfflinePolicy.MapMode {
        OfflinePolicy.mode(isPremium: isPremium, online: effectiveOnline, hasLocalPack: offlinePack.localFile != nil)
    }

    /// Harita kaynağı: Premium + indirilmiş paket → yerel dosya; aksi halde CDN (ortam önbelleğiyle).
    var pmtilesURL: URL {
        if isPremium, let local = offlinePack.localFile { return local }
        return tileBase.appendingPathComponent(regionFile)
    }

    /// Tesis listesi üyelere özeldir: oturum anahtarıyla indirilir, harita yerel dosyadan okur.
    private(set) var facilitiesURL: URL?
    private static let facilitiesFile = URL.cachesDirectory.appendingPathComponent("facilities.geojson")

    @ObservationIgnored private let account: AccountModel
    @ObservationIgnored private var started = false

    init(account: AccountModel) { self.account = account }

    private func loadFacilities() async {
        if FileManager.default.fileExists(atPath: Self.facilitiesFile.path) { facilitiesURL = Self.facilitiesFile }
        while !Task.isCancelled, let token = account.token {
            var request = URLRequest(url: apiBase.appendingPathComponent("v1/facilities.geojson"), timeoutInterval: 20)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if let (data, response) = try? await URLSession.shared.data(for: request) {
                let status = (response as? HTTPURLResponse)?.statusCode
                guard account.token == token else { return }
                if status == 401 { account.sessionExpired(); return }
                if status == 200, (try? data.write(to: Self.facilitiesFile, options: .atomic)) != nil {
                    facilitiesURL = nil // aynı dosya yenilendi: harita yeniden okusun
                    await Task.yield()
                    facilitiesURL = Self.facilitiesFile
                    return
                }
            }
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// Çıkışta üyeye ait her şeyi temizler. İndirilen harita paketi kalır (kişisel değil, büyük).
    func resetForSignOut() {
        clearRoute()
        manualStart = nil
        facilitiesURL = nil
        try? FileManager.default.removeItem(at: Self.facilitiesFile)
        vehicle = .tir
        avoidTolls = false
    }

    /// Üye içeri girince çağrılır: konum izni ve ağ istekleri tanıtım sırasında başlamaz.
    func start() async {
        async let facilities: Void = loadFacilities()
        if !started { startOnce(); started = true }
        // Tema 06.00 ve 20.00 (İstanbul) sınırlarında değişir.
        while !Task.isCancelled {
            clockTheme = ThemeClock.theme()
            try? await Task.sleep(for: .seconds(ThemeClock.secondsUntilNextBoundary()))
        }
        await facilities
    }

    private func startOnce() {
        // Ücretsiz kullanıcı çevrim dışıyken yalnızca son görüntülediği bölgeyi görür:
        // MapLibre ortam önbelleği 50 MB ile sınırlı, en eski tile'lar atılır.
        MLNOfflineStorage.shared.setMaximumAmbientCacheSize(OfflinePolicy.ambientCacheBytes) { _ in }
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "net-monitor"))
        offlinePack.refreshLocalState(file: regionFile)
        location.start()
    }

    // MARK: Konum ve hedef seçimi
    //
    // Sürücü için en basit akış: başlangıç = bulunduğu yer. Haritada gideceği yere dokunur,
    // "Buraya git" düğmesine basar. Konum yoksa (izin verilmedi, GPS yok) önce çıkış noktasına dokunur.

    let location = LocationProvider()
    /// Konum bulunamadığında elle seçilen çıkış noktası.
    var manualStart: CLLocationCoordinate2D?
    /// Dokunulan ama henüz onaylanmamış nokta.
    var pending: CLLocationCoordinate2D?

    var start: CLLocationCoordinate2D? { manualStart ?? location.coordinate }
    var hasRoute: Bool { plan != nil || isPlanning || errorMessage != nil }

    func handleTap(at coordinate: CLLocationCoordinate2D) {
        guard !hasRoute else { return }
        pending = coordinate
    }

    func confirmPending() {
        guard let point = pending else { return }
        pending = nil
        guard let start else {
            manualStart = point
            return
        }
        from = start
        to = point
        Task { await planRoute() }
    }

    func cancelPending() { pending = nil }

    func planRoute() async {
        guard let from, let to else { return }
        guard mapMode.allowsRouting else {
            errorMessage = "İnternet yokken yol hesaplanamaz. İnternete bağlanınca tekrar deneyin."
            return
        }
        isPlanning = true; errorMessage = nil
        DebugLog.mark("rota isteği başladı")
        defer { DebugLog.mark("rota isteği bitti plan=\(plan != nil) hata=\(errorMessage ?? "-")") }
        defer { isPlanning = false }
        do {
            let result = try await RouteService(base: apiBase, token: account.token).plan(
                from: from, to: to, vehicle: vehicle, avoidTolls: avoidTolls,
                maxDistanceKm: maxDistanceKm, query: queryVariant)
            guard account.member != nil else { return }
            plan = result
        } catch is RouteService.Unauthorized {
            account.sessionExpired()
        } catch let error as URLError {
            errorMessage = error.code == .timedOut
                ? "Yol hesaplaması çok uzun sürdü. Tekrar deneyin."
                : "Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edip tekrar deneyin."
            plan = nil
        } catch {
            errorMessage = error.localizedDescription
            plan = nil
        }
    }

    func clearRoute() {
        from = nil; to = nil; plan = nil; errorMessage = nil; pending = nil
    }

    /// Ayarlar değişince açık rotayı yeni araç bilgileriyle yeniden hesapla.
    func replanIfNeeded() {
        guard from != nil, to != nil else { return }
        Task { await planRoute() }
    }
}
