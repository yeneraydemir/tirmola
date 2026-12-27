import CoreLocation
import Foundation

struct VehicleProfile: Codable, Equatable, Sendable {
    var height: Double, width: Double, length: Double, weight: Double, axleLoad: Double, hazmat: Bool

    /// Çekici + yarı römork varsayılanları (dorse türüne göre doldurulacak).
    static let tir = VehicleProfile(height: 4.0, width: 2.55, length: 16.5, weight: 40, axleLoad: 11.5, hazmat: false)
}

extension VehicleProfile {
    /// Sık görülen araçlar; ölçüler yasal üst sınırlardan başlar, sürücü değiştirebilir.
    enum Kind: String, CaseIterable {
        case tir = "TIR", trailer = "Kamyon + römork", truck = "Kamyon"
        var length: Double { switch self { case .tir: 16.5; case .trailer: 18.75; case .truck: 12 } }
        var weight: Double { self == .truck ? 32 : 40 }
    }
    /// Uzunluğa göre; ayrıca saklanmaz.
    var kind: Kind { length > 16.5 ? .trailer : length > 12 ? .tir : .truck }
    mutating func apply(_ kind: Kind) { height = 4; length = kind.length; weight = kind.weight }
}

/// Haritadaki durak.
struct MapFacility: Codable, Identifiable, Equatable, Sendable {
    let id: Int
    let name: String?
    let category: String
    /// "Tuzla, İstanbul"
    var area: String?
    let lon: Double
    let lat: Double
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    var title: String { name ?? FacilityCategory.title(category) }
}

/// Haritada seçilen yer: bir durak ya da herhangi bir nokta.
struct Place: Identifiable {
    let coordinate: CLLocationCoordinate2D
    let facility: MapFacility?
    /// Aramadan seçildiyse adı ve açıklaması.
    var name: String?
    var note: String?
    var title: String { name ?? facility?.title ?? "Haritada seçtiğiniz yer" }
    init(coordinate: CLLocationCoordinate2D, facility: MapFacility? = nil, name: String? = nil, note: String? = nil) {
        self.coordinate = coordinate; self.facility = facility; self.name = name; self.note = note
    }
    init(facility: MapFacility) { self.init(coordinate: facility.coordinate, facility: facility) }
    var id: String { facility.map { "f\($0.id)" } ?? "\(coordinate.latitude),\(coordinate.longitude)" }
}

struct RoutePlan: Decodable, Sendable {
    struct Route: Decodable, Sendable {
        struct Geometry: Decodable, Sendable { let coordinates: [[Double]] }
        let lengthKm: Double
        let durationMin: Int
        let hasToll: Bool
        let hasFerry: Bool
        let geometry: Geometry
        let steps: [RouteStep]?
    }
    struct Facility: Decodable, Identifiable, Sendable {
        let id: Int
        let name: String?
        let category: String
        let lon: Double
        let lat: Double
        let distanceFromRouteM: Int
        let kmAlongRoute: Double
        let detourMin: Double?
        let detourKm: Double?
        /// onRoute · detour · far · unknown (sunucu ek yola göre sınıflar)
        let access: String?

        var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
        var asMapFacility: MapFacility { MapFacility(id: id, name: name, category: category, lon: lon, lat: lat) }
    }
    struct Restriction: Decodable, Sendable { let id: Int; let kind: String; let value: Double }

    let route: Route
    let appliedRestrictions: [Restriction]
    let facilities: [Facility]
    let timings: [String: Int]
    /// Hesaplandığı andaki varış tahmini.
    let arrival: Date

    private enum CodingKeys: String, CodingKey { case route, appliedRestrictions, facilities, timings }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        route = try c.decode(Route.self, forKey: .route)
        appliedRestrictions = try c.decode([Restriction].self, forKey: .appliedRestrictions)
        facilities = try c.decode([Facility].self, forKey: .facilities)
        timings = try c.decode([String: Int].self, forKey: .timings)
        arrival = Date().addingTimeInterval(Double(route.durationMin) * 60)
    }

    /// Sürücüye gösterilecek duraklar. Kurallar (docs/PROTOTYPE.md "Sade arayüz"):
    /// - yalnızca yol üstünde ya da en fazla 3 km sapmalı tesisler (karşı yöndekiler gösterilmez),
    /// - ilk 1 km atlanır (sürücü zaten oradadır),
    /// - rota üzerinde 600 m içindeki tesisler tek durak olur (akaryakıt + TIR parkı + lokanta = bir tesis).
    var stops: [Stop] { Stop.group(facilities) }

    var coordinates: [CLLocationCoordinate2D] {
        route.geometry.coordinates.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
    }
}

struct Stop: Identifiable, Sendable {
    let facilities: [RoutePlan.Facility]
    var id: Int { facilities[0].id }
    var kmAlongRoute: Double { facilities[0].kmAlongRoute }
    var onRoute: Bool { facilities.contains { $0.access == "onRoute" } }
    var detourKm: Double? { facilities.compactMap(\.detourKm).min() }
    var coordinate: CLLocationCoordinate2D { main.coordinate }

    /// Hizmetler, sürücü için önem sırasıyla.
    var categories: [String] {
        FacilityCategory.order.filter { c in facilities.contains { $0.category == c } }
    }
    var mainCategory: String { categories.first ?? facilities[0].category }
    var main: RoutePlan.Facility { facilities.first { $0.category == mainCategory } ?? facilities[0] }

    /// Ad: tesis ya da TIR parkı adı tercih edilir; ad yoksa hizmet türü.
    var title: String {
        for c in ["dinlenme_tesisi", "tir_parki", "mola_alani", "akaryakit"] {
            if let n = facilities.first(where: { $0.category == c && $0.name != nil })?.name { return n }
        }
        return FacilityCategory.title(mainCategory)
    }
    var services: String { categories.map(FacilityCategory.title).joined(separator: " · ") }

    static func group(_ all: [RoutePlan.Facility]) -> [Stop] {
        let usable = all
            .filter { ($0.access == "onRoute" || $0.access == "detour") && $0.kmAlongRoute >= 1 }
            .sorted { $0.kmAlongRoute < $1.kmAlongRoute }
        var out: [[RoutePlan.Facility]] = []
        for f in usable {
            if let first = out.last?.first, f.kmAlongRoute - first.kmAlongRoute <= 0.6,
               (f.access == "onRoute") == (first.access == "onRoute") {
                out[out.count - 1].append(f)
            } else {
                out.append([f])
            }
        }
        return out.map { Stop(facilities: $0) }
    }
}

/// "En yakını bul" isteği: TIR yoluyla uzaklık ve süre.
struct NearbyService: Sendable {
    let base: URL

    func find(_ category: String, from: CLLocationCoordinate2D, vehicle: VehicleProfile, avoidTolls: Bool) async throws -> [NearbyStop] {
        struct Point: Encodable { let lat: Double; let lon: Double }
        struct Body: Encodable { let from: Point; let category: String; let vehicle: VehicleProfile; let avoidTolls: Bool }
        struct Item: Decodable { let id: Int; let name: String?; let category: String; let area: String?; let lon: Double; let lat: Double; let km: Double; let min: Int }
        var req = URLRequest(url: base.appendingPathComponent("v1/nearby"), timeoutInterval: 12)
        req.httpMethod = "POST"
        req.httpBody = try JSONEncoder().encode(Body(from: Point(lat: from.latitude, lon: from.longitude), category: category, vehicle: vehicle, avoidTolls: avoidTolls))
        let (data, res) = try await URLSession.shared.data(for: req)
        guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode([Item].self, from: data).map {
            NearbyStop(facility: MapFacility(id: $0.id, name: $0.name, category: $0.category, area: $0.area, lon: $0.lon, lat: $0.lat), km: $0.km, minutes: $0.min)
        }
    }
}

/// Prototip istemci. Üretimde OpenAPI şemasından swift-openapi-generator ile üretilecek.
struct RouteService: Sendable {
    let base: URL

    func plan(from: CLLocationCoordinate2D, heading: Double? = nil, to: CLLocationCoordinate2D, vehicle: VehicleProfile,
              avoidTolls: Bool, maxDistanceKm: Int, query: String) async throws -> RoutePlan {
        struct Point: Encodable { let lat: Double; let lon: Double; var heading: Double? }
        struct Body: Encodable {
            let from: Point; let to: Point; let vehicle: VehicleProfile
            let avoidTolls: Bool; let maxDistanceKm: Int; let query: String
        }
        var req = URLRequest(url: base.appendingPathComponent("v1/routes"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONEncoder().encode(Body(
            from: Point(lat: from.latitude, lon: from.longitude, heading: heading), to: Point(lat: to.latitude, lon: to.longitude),
            vehicle: vehicle, avoidTolls: avoidTolls, maxDistanceKm: maxDistanceKm, query: query))
        req.timeoutInterval = 30
        let (data, res) = try await URLSession.shared.data(for: req)
        guard (res as? HTTPURLResponse)?.statusCode == 200 else {
            struct Problem: Decodable { let title: String; let detail: String? }
            let p = try? JSONDecoder().decode(Problem.self, from: data)
            throw NSError(domain: "RouteService", code: 1, userInfo: [NSLocalizedDescriptionKey: p?.detail ?? p?.title ?? "Rota alınamadı"])
        }
        return try JSONDecoder().decode(RoutePlan.self, from: data)
    }
}

enum FacilityCategory: Sendable {
    /// TIR şoförü için önem sırası: önce park, sonra yemek/dinlenme, sonra yakıt.
    static let order = ["tir_parki", "dinlenme_tesisi", "akaryakit", "mola_alani"]

    static func title(_ c: String) -> String {
        switch c {
        case "akaryakit": "Akaryakıt"
        case "dinlenme_tesisi": "Dinlenme tesisi"
        case "mola_alani": "Mola yeri"
        case "tir_parki": "TIR parkı"
        default: "Tesis"
        }
    }

    static func symbol(_ c: String) -> String {
        switch c {
        case "akaryakit": "fuelpump.fill"
        case "dinlenme_tesisi": "fork.knife"
        case "mola_alani": "tree.fill"
        case "tir_parki": "parkingsign"
        default: "mappin"
        }
    }
}

/// Sürücünün okuyacağı biçimde süre ve mesafe.
enum DriverFormat {
    /// 84 → "1 sa 24 dk", 45 → "45 dk"
    static func duration(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) dk" }
        return m == 0 ? "\(h) sa" : "\(h) sa \(m) dk"
    }

    /// Rota başından uzaklık: "Başlangıçta", "600 m sonra", "12 km sonra"
    static func ahead(km: Double) -> String {
        if km < 0.2 { return "Başlangıçta" }
        if km < 1 { return "\(Int((km * 10).rounded()) * 100) m sonra" }
        return "\(Int(km.rounded())) km sonra"
    }

    /// Liste için kısa: "600 m", "12 km"
    static func aheadShort(km: Double) -> String {
        km < 1 ? "\(Int((km * 10).rounded()) * 100) m" : "\(Int(km.rounded())) km"
    }

    /// Dönüşe kalan: "80 m", "650 m", "1,4 km", "12 km"
    static func turnDistance(m: Double) -> String {
        if m >= 975 { return distance(km: m / 1000) }
        let unit = m > 300 ? 50.0 : 10.0
        return "\(Int((m / unit).rounded() * unit)) m"
    }

    static func distance(km: Double) -> String {
        km < 10 ? "\(km.formatted(.number.precision(.fractionLength(1)))) km" : "\(Int(km.rounded())) km"
    }
}
