import CoreLocation

/// Yol tarifinin bir adımı (sunucu: `api/src/steps.ts`).
struct RouteStep: Decodable, Equatable, Sendable {
    let kind: String
    /// "Sağa dönün"
    let text: String
    /// Levhada yazan: "K-12 · İzmit (Batı)"
    let detail: String?
    let spokenDetail: String?
    /// Dönel kavşakta kaçıncı çıkış.
    var exit: Int?
    /// Dönüşün yol çizgisindeki nokta sırası.
    let index: Int
    /// Yolun başından bu adıma kadar tahmini süre (s).
    let atS: Double

    var symbol: String {
        switch kind {
        case "right": "arrow.turn.up.right"
        case "left": "arrow.turn.up.left"
        case "sharpRight": "arrow.turn.right.down"
        case "sharpLeft": "arrow.turn.left.down"
        case "slightRight", "keepRight", "exitRight": "arrow.up.right"
        case "slightLeft", "keepLeft", "exitLeft": "arrow.up.left"
        case "uTurn": "arrow.uturn.down"
        case "merge": "arrow.triangle.merge"
        case "roundabout": "arrow.counterclockwise"
        case "ferry": "ferry.fill"
        case "arrive": "flag.checkered"
        default: "arrow.up"
        }
    }
}

/// Konumu yol çizgisine oturtur: ne kadar gidildi, sıradaki dönüş nerede, yoldan çıkıldı mı. Ekrandan ve GPS'ten bağımsızdır.
struct RouteTracker: Sendable {
    struct Position: Sendable {
        /// Yolun başından uzaklık (m) ve yola dik uzaklık (m).
        let along: Double, off: Double
    }
    struct Progress: Sendable {
        let step: RouteStep, stepNumber: Int
        /// Sıradaki dönüşe kalan (m).
        let distance: Double
        /// Ondan sonraki dönüş ve aralarındaki uzaklık (m).
        let following: (step: RouteStep, gap: Double)?
        let remainingM: Double, remainingS: Double
    }

    /// Bu kadar yakındaysa sürücü yoldadır (bölünmüş yol ve GPS sapması payı).
    static let tolerance = 45.0

    let points: [CLLocationCoordinate2D]
    let steps: [RouteStep]
    let length: Double
    private let cum: [Double]
    private let bearings: [Double]
    private let durationS: Double
    private(set) var along = 0.0

    init?(points: [CLLocationCoordinate2D], steps: [RouteStep], durationS: Double) {
        guard points.count > 1, !steps.isEmpty, steps.allSatisfy({ points.indices.contains($0.index) }) else { return nil }
        self.points = points; self.steps = steps; self.durationS = durationS
        var cum = [0.0], bearings: [Double] = []
        for i in 1..<points.count {
            let v = Self.vector(points[i - 1], points[i])
            cum.append(cum[i - 1] + hypot(v.x, v.y))
            bearings.append(Self.bearing(v))
        }
        self.cum = cum; self.bearings = bearings; length = cum[cum.count - 1]
        guard length > 0 else { return nil }
    }

    /// Önce son bilinen yerin çevresine bakar: yol aynı caddeden iki kez geçse bile ileri atlamaz.
    /// Orada yoksa (tünel çıkışı, uzun GPS kesintisi) yolun kalanına bakar.
    mutating func update(_ c: CLLocationCoordinate2D, course: Double?) -> Position {
        let near = search(c, course: course, from: along - 60, to: along + 600)
        if let near, near.off <= Self.tolerance { along = near.along; return near }
        if let far = search(c, course: course, from: along, to: length), far.off <= Self.tolerance { along = far.along; return far }
        // Yoldan çıkıldı (ya da ters yöne gidiliyor): ilerleme korunur.
        return Position(along: along, off: near?.off ?? .infinity)
    }

    private func search(_ c: CLLocationCoordinate2D, course: Double?, from: Double, to: Double) -> Position? {
        var best: Position?
        for i in 1..<points.count where cum[i] >= from && cum[i - 1] <= to {
            // Karşı şerit ve ters yön, yakın da olsa bu yol değildir.
            if let course, Self.angle(course, bearings[i - 1]) > 100 { continue }
            let b = Self.vector(points[i - 1], points[i]), p = Self.vector(points[i - 1], c)
            let len2 = b.x * b.x + b.y * b.y
            let t = len2 == 0 ? 0 : max(0, min(1, (p.x * b.x + p.y * b.y) / len2))
            let off = hypot(p.x - t * b.x, p.y - t * b.y)
            if off < best?.off ?? .infinity { best = Position(along: cum[i - 1] + t * len2.squareRoot(), off: off) }
        }
        return best
    }

    /// `along` noktasındaki yer ve az ilerisine bakan gidiş yönü.
    func place(at along: Double) -> (coordinate: CLLocationCoordinate2D, heading: Double) {
        let here = point(at: along), ahead = point(at: min(length, along + 25))
        let v = Self.vector(here, ahead)
        return (here, hypot(v.x, v.y) > 1 ? Self.bearing(v) : bearings[bearings.count - 1])
    }

    private func point(at along: Double) -> CLLocationCoordinate2D {
        let s = max(0, min(length, along))
        let i = max(1, cum.firstIndex { $0 >= s } ?? cum.count - 1)
        let seg = cum[i] - cum[i - 1], t = seg == 0 ? 0 : (s - cum[i - 1]) / seg
        let a = points[i - 1], b = points[i]
        return .init(latitude: a.latitude + t * (b.latitude - a.latitude), longitude: a.longitude + t * (b.longitude - a.longitude))
    }

    var progress: Progress {
        let n = steps.firstIndex { cum[$0.index] > along + 3 } ?? steps.count - 1
        let step = steps[n], at = cum[step.index]
        let following = n + 1 < steps.count ? (steps[n + 1], cum[steps[n + 1].index] - at) : nil
        // Süre: iki adım arasında gidilen yol oranında.
        let fromM = n > 0 ? cum[steps[n - 1].index] : 0, fromS = n > 0 ? steps[n - 1].atS : 0
        let part = at > fromM ? max(0, min(1, (along - fromM) / (at - fromM))) : 1
        let elapsed = fromS + part * (step.atS - fromS)
        return Progress(step: step, stepNumber: n, distance: max(0, at - along), following: following,
                        remainingM: max(0, length - along), remainingS: max(0, durationS - elapsed))
    }

    // MARK: Düzlem hesabı (kısa parçalarda yeterli)

    static func vector(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> (x: Double, y: Double) {
        let k = 6_371_008.8 * Double.pi / 180
        return ((b.longitude - a.longitude) * k * cos(a.latitude * .pi / 180), (b.latitude - a.latitude) * k)
    }
    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double { let v = vector(a, b); return hypot(v.x, v.y) }
    static func bearing(_ v: (x: Double, y: Double)) -> Double { (atan2(v.x, v.y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360) }
    static func angle(_ a: Double, _ b: Double) -> Double { let d = abs(a - b).truncatingRemainder(dividingBy: 360); return min(d, 360 - d) }
}
