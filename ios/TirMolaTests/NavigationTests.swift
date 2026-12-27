import CoreLocation
import Testing
@testable import TirMola

/// Doğuya 2 km, sonra kuzeye 1 km giden yol.
private func makeTracker() -> RouteTracker {
    let lat = 40.8, lon = 29.3
    let dx = 1000 / (111_194.93 * cos(lat * .pi / 180)), dy = 1000 / 111_194.93
    let points = [(0.0, 0.0), (1, 0), (2, 0), (2, 1)].map { CLLocationCoordinate2D(latitude: lat + $0.1 * dy, longitude: lon + $0.0 * dx) }
    return RouteTracker(points: points, steps: [step("left", "Sola dönün", 2, 120, "Vatan Caddesi"), step("arrive", "Varış yeriniz sağda", 3, 180)], durationS: 180)!
}
private func step(_ kind: String, _ text: String, _ index: Int, _ at: Double, _ detail: String? = nil) -> RouteStep {
    RouteStep(kind: kind, text: text, detail: detail, spokenDetail: detail, index: index, atS: at)
}
private func at(_ t: RouteTracker, east: Double, north: Double) -> CLLocationCoordinate2D {
    let o = t.points[0]
    return .init(latitude: o.latitude + north / 111_194.93, longitude: o.longitude + east / (111_194.93 * cos(o.latitude * .pi / 180)))
}

struct NavigationTests {
    @Test func followsRoute() {
        var t = makeTracker()
        let p = t.update(at(t, east: 1500, north: 10), course: 90)
        #expect(abs(p.along - 1500) < 3 || p.off <= 45)
        // İlk 600 metrenin ötesi (tünel çıkışı) yolun kalanında bulunur.
        #expect(abs(t.along - 1500) < 3)
        let g = t.progress
        #expect(g.step.kind == "left")
        #expect(abs(g.distance - 500) < 3)
        #expect(abs(g.remainingM - 1500) < 5)
        #expect(abs(g.remainingS - 90) < 1)
    }

    @Test func passesTurn() {
        var t = makeTracker()
        _ = t.update(at(t, east: 1990, north: 0), course: 90)
        _ = t.update(at(t, east: 2000, north: 100), course: 0)
        #expect(t.progress.step.kind == "arrive")
        #expect(abs(t.progress.distance - 900) < 5)
    }

    @Test func leavingRouteAndWrongWay() {
        var t = makeTracker()
        _ = t.update(at(t, east: 500, north: 0), course: 90)
        #expect(t.update(at(t, east: 600, north: 120), course: 0).off > RouteTracker.tolerance)
        #expect(t.update(at(t, east: 450, north: 0), course: 270).off > RouteTracker.tolerance) // ters yön
        #expect(abs(t.along - 500) < 3) // ilerleme korunur
    }

    @Test func announcesOncePerStage() {
        var t = makeTracker(), a = Announcer()
        var said: [String] = []
        for x in stride(from: 0.0, through: 1990, by: 14) {
            _ = t.update(at(t, east: x, north: 0), course: 90)
            if let s = a.next(t.progress, speed: 14) { said.append(s) }
        }
        #expect(said == ["400 metre sonra sola dönün. Vatan Caddesi.", "150 metre sonra sola dönün. Vatan Caddesi."])
    }

    @Test func lateStartSaysItOnce() {
        var t = makeTracker(), a = Announcer()
        _ = t.update(at(t, east: 1790, north: 0), course: 90)
        #expect(a.next(t.progress, speed: 14) != nil)
        _ = t.update(at(t, east: 1830, north: 0), course: 90)
        #expect(a.next(t.progress, speed: 14) == nil)
    }

    @Test func highwayWarnsEarly() {
        var t = makeTracker(), a = Announcer()
        _ = t.update(at(t, east: 100, north: 0), course: 90)
        #expect(a.next(t.progress, speed: 23) == "2 kilometre sonra sola dönün. Vatan Caddesi.")
        #expect(a.next(t.progress, speed: 23) == nil)
    }

    @Test(arguments: [(1480.0, "1 buçuk kilometre"), (1000, "1 kilometre"), (12_300, "12 kilometre"), (640, "600 metre"), (130, "150 metre"), (20, "50 metre")])
    func spokenDistance(m: Double, text: String) { #expect(Announcer.spoken(m) == text) }
}
