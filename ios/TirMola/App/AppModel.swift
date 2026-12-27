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
    #if DEBUG
    var themeOverride: MapTheme? = ProcessInfo.processInfo.environment["TM_THEME"].flatMap(MapTheme.init(rawValue:))
    #else
    var themeOverride: MapTheme?
    #endif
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
    @ObservationIgnored private var planNumber = 0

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

    // Duraklar: herkese açık. Son liste saklanır, internetsiz de görünür.
    private(set) var facilities: [MapFacility] = []
    private(set) var visibleFacilities: [MapFacility] = []
    private(set) var categories: Set<String> = Set(FacilityCategory.order)
    private static let facilitiesFile = URL.cachesDirectory.appendingPathComponent("facilities.geojson")
    @ObservationIgnored private var started = false

    var isFiltering: Bool { categories.count < FacilityCategory.order.count }

    func toggleCategory(_ c: String) {
        // Hepsi açıkken bir türe dokunmak yalnızca onu gösterir; son açık tür kapatılınca hepsi geri gelir.
        if categories.count == FacilityCategory.order.count { categories = [c] }
        else if categories.contains(c) { categories.remove(c) } else { categories.insert(c) }
        if categories.isEmpty { categories = Set(FacilityCategory.order) }
        updateVisible()
    }

    private func updateVisible() { visibleFacilities = facilities.filter { categories.contains($0.category) } }

    nonisolated private static func parseFacilities(_ data: Data) -> [MapFacility]? {
        struct Collection: Decodable {
            struct Feature: Decodable {
                struct Geometry: Decodable { let coordinates: [Double] }
                struct Properties: Decodable { let id: Int; let name: String?; let category: String }
                let geometry: Geometry; let properties: Properties
            }
            let features: [Feature]
        }
        return (try? JSONDecoder().decode(Collection.self, from: data))?.features.compactMap {
            guard $0.geometry.coordinates.count == 2 else { return nil }
            return MapFacility(id: $0.properties.id, name: $0.properties.name, category: $0.properties.category,
                               lon: $0.geometry.coordinates[0], lat: $0.geometry.coordinates[1])
        }
    }

    private func loadFacilities() async {
        let file = Self.facilitiesFile, url = apiBase.appendingPathComponent("v1/facilities.geojson")
        if facilities.isEmpty, let cached = await Task.detached(operation: { (try? Data(contentsOf: file)).flatMap(Self.parseFacilities) }).value {
            facilities = cached; updateVisible()
        }
        while !Task.isCancelled {
            if let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 20)),
               (response as? HTTPURLResponse)?.statusCode == 200,
               let fresh = await Task.detached(operation: { () -> [MapFacility]? in
                   guard let list = Self.parseFacilities(data) else { return nil }
                   try? data.write(to: file, options: .atomic)
                   return list
               }).value {
                if fresh != facilities { facilities = fresh; updateVisible() }
                return
            }
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// Harita açılınca çağrılır: konum izni ve ağ istekleri tanıtım sırasında başlamaz.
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
        Task { // ilk konumda haritayı bir kez oraya götür
            for _ in 0..<60 where focus == nil && !hasRoute {
                if coveredLocation != nil { recenter(); return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    // MARK: Konum ve hedef seçimi
    //
    // Başlangıç = sürücünün konumu. Konum yoksa (izin yok, GPS yok, kapsam dışı) önce çıkış noktası seçilir.

    let location = LocationProvider()
    var manualStart: CLLocationCoordinate2D?
    var selected: Place?

    /// Haritanın gitmesi istenen yer; her istek yeni bir numara alır.
    struct Focus: Equatable {
        let number: Int; let coordinate: CLLocationCoordinate2D; let zoom: Double
        static func == (a: Focus, b: Focus) -> Bool { a.number == b.number }
    }
    private(set) var focus: Focus?

    /// Prototip verisi yalnızca Marmara'yı kapsar.
    static func isCovered(_ c: CLLocationCoordinate2D) -> Bool {
        (39.8...41.75).contains(c.latitude) && (26.0...31.0).contains(c.longitude)
    }
    private var coveredLocation: CLLocationCoordinate2D? { location.coordinate.flatMap { Self.isCovered($0) ? $0 : nil } }
    var start: CLLocationCoordinate2D? { manualStart ?? coveredLocation }
    var canRecenter: Bool { coveredLocation != nil }
    var hasRoute: Bool { plan != nil || isPlanning || errorMessage != nil }

    var startProblem: String {
        if location.denied { return "Konum izni kapalı. Çıkış yerini yazın ya da haritada dokunun." }
        if location.coordinate != nil { return "Şimdilik yalnızca Marmara bölgesi var. Çıkış yerini yazın ya da haritada dokunun." }
        if location.unavailable { return "Konumunuz alınamadı. Çıkış yerini yazın ya da haritada dokunun." }
        return "Konumunuz aranıyor. İsterseniz çıkış yerini yazın ya da haritada dokunun."
    }

    func recenter() { if let c = coveredLocation { move(to: c, zoom: 11.5) } }
    private func move(to c: CLLocationCoordinate2D, zoom: Double) { focus = Focus(number: (focus?.number ?? 0) + 1, coordinate: c, zoom: zoom) }

    func straightKm(to c: CLLocationCoordinate2D) -> Double? {
        start.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) / 1000 }
    }

    /// "Akaryakıt · kuş uçuşu 2,6 km"; adsız durakta tür zaten başlıkta olduğu için yalnızca uzaklık.
    func detail(of f: MapFacility?, at c: CLLocationCoordinate2D) -> String? {
        var parts: [String] = []
        if let f, f.name != nil { parts.append(FacilityCategory.title(f.category)) }
        if let km = straightKm(to: c) { parts.append("kuş uçuşu \(DriverFormat.distance(km: km))") }
        // Yol daha uzundur; düz çizgi olduğu açıkça yazılır.
        let s = parts.joined(separator: " · ")
        return s.isEmpty ? nil : s.prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + s.dropFirst()
    }

    func select(coordinate: CLLocationCoordinate2D) {
        if hasRoute { if plan != nil { selected = nil }; return }
        selected = Place(coordinate: coordinate, facility: nil)
    }

    func select(facilityID id: Int) {
        if let f = facilities.first(where: { $0.id == id }) ?? plan?.facilities.first(where: { $0.id == id })?.asMapFacility {
            select(facility: f, focus: false)
        }
    }

    func select(facility: MapFacility, focus: Bool) {
        selected = Place(coordinate: facility.coordinate, facility: facility)
        if focus { move(to: facility.coordinate, zoom: 13) }
    }

    func select(_ hit: SearchHit) {
        if hasRoute { clearRoute() }
        selected = Place(coordinate: hit.coordinate, facility: hit.facility, name: hit.name, note: hit.subtitle)
        move(to: hit.coordinate, zoom: hit.zoom)
    }

    /// Rota kartında gösterilen varış adı (haritadan seçilen adsız noktada boş).
    private(set) var destinationName: String?

    func confirmSelection() {
        guard let place = selected else { return }
        selected = nil
        guard let start else { manualStart = place.coordinate; return }
        from = start
        to = place.coordinate
        destinationName = place.name ?? place.facility?.title
        plan = nil
        replanIfNeeded()
    }

    func planRoute() async {
        guard let from, let to else { return }
        guard mapMode.allowsRouting else {
            errorMessage = "İnternet yokken yol hesaplanamaz. İnternete bağlanınca tekrar deneyin."
            return
        }
        isPlanning = true; errorMessage = nil
        planNumber += 1
        let number = planNumber
        DebugLog.mark("rota isteği başladı")
        defer { DebugLog.mark("rota isteği bitti plan=\(plan != nil) hata=\(errorMessage ?? "-")") }
        defer { if number == planNumber { isPlanning = false } }
        do {
            let result = try await RouteService(base: apiBase).plan(
                from: from, to: to, vehicle: vehicle, avoidTolls: avoidTolls,
                maxDistanceKm: maxDistanceKm, query: queryVariant)
            guard number == planNumber else { return } // kapatıldı ya da yenisi istendi
            plan = result
        } catch let error as URLError {
            guard number == planNumber else { return }
            errorMessage = error.code == .timedOut
                ? "Yol hesaplaması çok uzun sürdü. Tekrar deneyin."
                : "Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edip tekrar deneyin."
            plan = nil
        } catch {
            guard number == planNumber else { return }
            errorMessage = error.localizedDescription
            plan = nil
        }
    }

    func clearRoute() {
        planNumber += 1; isPlanning = false
        from = nil; to = nil; plan = nil; errorMessage = nil; selected = nil
    }

    /// Ayarlar değişince açık rotayı yeni araç bilgileriyle yeniden hesapla.
    func replanIfNeeded() {
        guard from != nil, to != nil else { return }
        Task { await planRoute() }
    }
}
