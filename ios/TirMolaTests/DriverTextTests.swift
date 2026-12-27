import Testing
@testable import TirMola

struct DriverFormatTests {
    @Test func durationUsesHours() {
        #expect(DriverFormat.duration(minutes: 45) == "45 dk")
        #expect(DriverFormat.duration(minutes: 60) == "1 sa")
        #expect(DriverFormat.duration(minutes: 84) == "1 sa 24 dk")
    }

    @Test func aheadNeverSaysZeroKm() {
        #expect(DriverFormat.ahead(km: 0.1) == "Başlangıçta")
        #expect(DriverFormat.ahead(km: 0.4) == "400 m sonra")
        #expect(DriverFormat.ahead(km: 12.4) == "12 km sonra")
    }
}

struct StopGroupingTests {
    private func f(_ id: Int, _ cat: String, _ km: Double, _ access: String, name: String? = nil, detour: Double? = 0) -> RoutePlan.Facility {
        RoutePlan.Facility(id: id, name: name, category: cat, lon: 29, lat: 41, distanceFromRouteM: 50,
                           kmAlongRoute: km, detourMin: 1, detourKm: detour, access: access)
    }

    @Test func mergesSamePlaceAndPrefersParkingName() {
        let stops = Stop.group([
            f(1, "akaryakit", 48.3, "onRoute", name: "Shell"),
            f(2, "tir_parki", 48.1, "onRoute", name: "Bi Mola Ömerli Tır Parkı"),
            f(3, "dinlenme_tesisi", 48.2, "onRoute"),
        ])
        #expect(stops.count == 1)
        #expect(stops[0].mainCategory == "tir_parki")
        #expect(stops[0].title == "Bi Mola Ömerli Tır Parkı")
        #expect(stops[0].services == "TIR parkı · Dinlenme tesisi · Akaryakıt")
    }

    @Test func dropsStartFarAndUnknown() {
        let stops = Stop.group([
            f(1, "akaryakit", 0.3, "onRoute"),
            f(2, "akaryakit", 20, "far", detour: 40),
            f(3, "akaryakit", 25, "unknown", detour: nil),
            f(4, "akaryakit", 30, "detour", detour: 2.2),
        ])
        #expect(stops.map(\.id) == [4])
        #expect(stops[0].onRoute == false)
    }
}
