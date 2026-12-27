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

    // Gezinme
    enum Tab { case home, map, vehicle }
    enum HomePage: Hashable { case nearby(String), saved }
    var tab: Tab = .home
    var homePath: [HomePage] = []
    var searching: SearchView.Purpose?
    let search = SearchModel(base: AppModel.apiBase)
    var lastStyleLoadMs: Int? // yalnızca prototip ayarlarında gösterilir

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
    /// Gidilecek yer; doluyken yol ekranı açıktır.
    private(set) var destination: Place?
    /// Elle seçilen çıkış yeri; boşsa sürücünün konumu.
    private(set) var origin: Place?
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
    /// Haritada gösterilen tek tür; boşsa hepsi. TIR parklarıyla başlar: hepsi birden harita kalabalıklaşıyor.
    var filter: String? = "tir_parki" { didSet { updateVisible() } }
    private static let facilitiesFile = URL.cachesDirectory.appendingPathComponent("facilities.geojson")
    @ObservationIgnored private var started = false

    private func updateVisible() { visibleFacilities = filter.map { f in facilities.filter { $0.category == f } } ?? facilities }

    nonisolated private static func parseFacilities(_ data: Data) -> [MapFacility]? {
        struct Collection: Decodable {
            struct Feature: Decodable {
                struct Geometry: Decodable { let coordinates: [Double] }
                struct Properties: Decodable { let id: Int; let name: String?; let category: String; let area: String? }
                let geometry: Geometry; let properties: Properties
            }
            let features: [Feature]
        }
        return (try? JSONDecoder().decode(Collection.self, from: data))?.features.compactMap {
            guard $0.geometry.coordinates.count == 2 else { return nil }
            return MapFacility(id: $0.properties.id, name: $0.properties.name, category: $0.properties.category, area: $0.properties.area,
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
        URLCache.shared.diskCapacity = OfflinePolicy.urlCacheBytes
        MLNOfflineStorage.shared.setMaximumAmbientCacheSize(OfflinePolicy.ambientCacheBytes) { _ in }
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "net-monitor"))
        offlinePack.refreshLocalState(file: regionFile)
        location.start()
        Task { // ilk konumda haritayı bir kez oraya götür
            for _ in 0..<60 where focus == nil && destination == nil {
                if coveredLocation != nil { recenter(); return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    // MARK: Çıkış ve varış
    //
    // Çıkış = sürücünün konumu. Konum yoksa (izin yok, GPS yok, kapsam dışı) çıkış yeri yazılır.

    let location = LocationProvider()
    /// Harita sekmesinde dokunulan yer.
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
    var start: CLLocationCoordinate2D? { origin?.coordinate ?? coveredLocation }
    var canUseLocation: Bool { coveredLocation != nil }

    /// Çıkış yeri bilinmiyorsa nedeni. Konum hâlâ aranıyorsa ya da her şey yolundaysa boş.
    var startProblem: (title: String, text: String)? {
        if start != nil { return nil }
        if location.denied { return ("Konum izni kapalı", "Nereden çıkacağınızı yazın ya da konumu açın.") }
        if location.coordinate != nil { return ("Bulunduğunuz bölge henüz yok", "Şimdilik yalnızca Marmara var. Marmara'dan bir çıkış yeri yazabilirsiniz.") }
        if location.unavailable { return ("Konumunuz bulunamadı", "Nereden çıkacağınızı yazın.") }
        return nil
    }

    func recenter(zoom: Double = 10) { if let c = start { focus = Focus(number: (focus?.number ?? 0) + 1, coordinate: c, zoom: zoom) } }

    /// "TIR parkı · Tuzla, İstanbul"; adsız durakta tür zaten başlıktadır.
    func detail(of f: MapFacility) -> String? {
        let area = f.area ?? facilities.first { $0.id == f.id }?.area
        let parts = [f.name == nil ? nil : FacilityCategory.title(f.category), area].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    func select(facilityID id: Int) {
        if let f = facilities.first(where: { $0.id == id }) { selected = Place(facility: f) }
    }

    func setOrigin(_ place: Place?) {
        origin = place
        if destination != nil { replan() } else { recenter() }
    }

    /// Yol ekranını açar. Çıkış yeri bilinmiyorsa ekran önce onu sorar.
    func go(to place: Place) {
        selected = nil; afterStop = nil
        destination = place
        replan()
    }

    func closeRoute() {
        endDriving(); afterStop = nil
        planNumber += 1; isPlanning = false
        destination = nil; plan = nil; errorMessage = nil
    }

    /// Yolu güncel çıkış yeri, araç ve yol tercihiyle hesaplar.
    func replan() {
        guard let to = destination?.coordinate, let from = start else { return }
        Task { await planRoute(from: from, to: to) }
    }

    private func planRoute(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) async {
        planNumber += 1
        let number = planNumber
        plan = nil; errorMessage = nil
        guard mapMode.allowsRouting else {
            isPlanning = false
            errorMessage = "İnternet yokken yol hesaplanamaz. Bağlanınca tekrar deneyin."
            return
        }
        isPlanning = true
        DebugLog.mark("rota isteği başladı")
        let result: RoutePlan?, message: String?
        do {
            result = try await RouteService(base: apiBase).plan(
                from: from, to: to, vehicle: vehicle, avoidTolls: avoidTolls,
                maxDistanceKm: maxDistanceKm, query: queryVariant)
            message = nil
        } catch let error as URLError {
            result = nil
            message = error.code == .timedOut
                ? "Yol hesaplaması çok uzun sürdü. Tekrar deneyin."
                : "Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edip tekrar deneyin."
        } catch {
            result = nil
            message = error.localizedDescription
        }
        DebugLog.mark("rota isteği bitti plan=\(result != nil) hata=\(message ?? "-")")
        guard number == planNumber else { return } // kapatıldı ya da yenisi istendi
        plan = result; errorMessage = message; isPlanning = false
        if driveWhenPlanned { driveWhenPlanned = false; if result != nil { startDriving() } }
    }

    // MARK: Yolda

    private(set) var navigator: Navigator?
    @ObservationIgnored private let voice = Voice()
    /// Durağa uğramadan önceki asıl varış yeri; durağa varınca oraya devam edilir.
    private(set) var afterStop: Place?

    /// Çıkış yeri elle başka bir yer seçildiyse yol tarifi oradan başlayamaz.
    var isAtOrigin: Bool {
        guard let here = coveredLocation else { return false }
        return origin.map { RouteTracker.distance($0.coordinate, here) < 300 } ?? true
    }

    func startDriving() {
        guard let to = destination?.coordinate, coveredLocation != nil else { return }
        guard isAtOrigin else { // önce bulunulan yerden yeni yol
            origin = nil
            driveWhenPlanned = true
            replan()
            return
        }
        guard let plan, navigator == nil else { return }
        let nav = Navigator(plan: plan, voice: voice) { [weak self] from, heading in
            guard let self else { throw CancellationError() }
            guard self.mapMode.allowsRouting else { throw URLError(.notConnectedToInternet) }
            let fresh = try await RouteService(base: self.apiBase).plan(
                from: from, heading: heading, to: to, vehicle: self.vehicle, avoidTolls: self.avoidTolls,
                maxDistanceKm: self.maxDistanceKm, query: self.queryVariant)
            if self.navigator != nil { self.plan = fresh }
            return fresh
        }
        guard let nav else { errorMessage = "Yol tarifi alınamadı. Tekrar deneyin."; self.plan = nil; return }
        navigator = nav
        location.beginDriving { [weak nav] in nav?.receive($0) }
        nav.start()
    }

    private func endDriving() {
        driveWhenPlanned = false
        guard let navigator else { return }
        location.endDriving()
        navigator.stop()
        self.navigator = nil
    }

    /// Tarifi bitirir, yol ekranına güncel konumdan döner.
    func stopDriving() {
        endDriving()
        origin = nil
        replan()
    }

    /// Yoldayken durağa uğra ya da duraktan sonra yola devam et.
    func drive(to place: Place, thenContinue: Bool) {
        if thenContinue { afterStop = afterStop ?? destination } else { afterStop = nil }
        endDriving()
        origin = nil; destination = place
        driveWhenPlanned = true
        replan()
    }

    @ObservationIgnored private var driveWhenPlanned = false

    /// En yakın duraklar; sunucuya ulaşılamazsa telefondaki listeden kuş uçuşu.
    func nearby(_ category: String, from: CLLocationCoordinate2D) async -> [NearbyStop] {
        if effectiveOnline, let found = try? await NearbyService(base: apiBase).find(category, from: from, vehicle: vehicle, avoidTolls: avoidTolls) { return found }
        return NearbyStop.straight(from: from, in: facilities, category: category)
    }
}
