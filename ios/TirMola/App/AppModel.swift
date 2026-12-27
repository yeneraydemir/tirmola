import CoreLocation
import Foundation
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
    var apiBase = URL(string: "http://\(AppModel.serverHost):3000")!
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
    var vehicle = VehicleProfile.tir
    var avoidTolls = false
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

    var facilitiesURL: URL {
        apiBase.appendingPathComponent("v1/facilities.geojson")
    }

    func start() async {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "net-monitor"))
        offlinePack.refreshLocalState(file: regionFile)
        location.start()
        // Tema 06.00 ve 20.00 (İstanbul) sınırlarında değişir.
        while !Task.isCancelled {
            clockTheme = ThemeClock.theme()
            try? await Task.sleep(for: .seconds(ThemeClock.secondsUntilNextBoundary()))
        }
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
            plan = try await RouteService(base: apiBase).plan(
                from: from, to: to, vehicle: vehicle, avoidTolls: avoidTolls,
                maxDistanceKm: maxDistanceKm, query: queryVariant)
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
