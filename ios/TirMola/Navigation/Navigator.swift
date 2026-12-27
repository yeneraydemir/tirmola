import CoreLocation
import Observation
import UIKit

/// Yoldaki sürüş: konumu yola oturtur, tarifi seslendirir, yoldan çıkılınca yeni yol ister.
@Observable @MainActor
final class Navigator {
    enum Status { case driving, rerouting, waitingForNetwork, arrived }

    private(set) var plan: RoutePlan { didSet { stops = plan.stops } }
    /// Yolun durakları; her konumda yeniden gruplanmasın diye saklanır.
    private var stops: [Stop]
    private(set) var status = Status.driving
    private(set) var progress: RouteTracker.Progress
    /// Haritadaki ok: yoldaysa çizginin üstünde, değilse gerçek konum.
    private(set) var coordinate: CLLocationCoordinate2D
    private(set) var heading: Double
    private(set) var speed = 0.0
    private(set) var along = 0.0
    /// Tünel gibi yerlerde konum gelmez.
    private(set) var signalLost = false
    var isMuted: Bool { didSet { voice.isMuted = isMuted } }

    @ObservationIgnored private var tracker: RouteTracker
    @ObservationIgnored private var announcer = Announcer()
    @ObservationIgnored private let voice: Voice
    @ObservationIgnored private let reroute: (CLLocationCoordinate2D, Double?) async throws -> RoutePlan
    @ObservationIgnored private var joined = false
    @ObservationIgnored private var offCount = 0
    @ObservationIgnored private var lastFix: CLLocation?
    @ObservationIgnored private var lastFixAt = Date()
    @ObservationIgnored private var course: Double?
    @ObservationIgnored private var lastReroute = Date.distantPast
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    /// Yola henüz girilmemişken (otopark, tesis içi) yoldan çıkmış sayılmaz.
    private static let joinTolerance = 150.0

    init?(plan: RoutePlan, voice: Voice, reroute: @escaping (CLLocationCoordinate2D, Double?) async throws -> RoutePlan) {
        guard let tracker = Self.tracker(plan) else { return nil }
        self.plan = plan; stops = plan.stops; self.tracker = tracker; self.voice = voice; self.reroute = reroute
        isMuted = voice.isMuted
        progress = tracker.progress
        (coordinate, heading) = tracker.place(at: 0)
    }

    private static func tracker(_ plan: RoutePlan) -> RouteTracker? {
        RouteTracker(points: plan.coordinates, steps: plan.route.steps ?? [], durationS: Double(plan.route.durationMin) * 60)
    }

    func start() {
        UIApplication.shared.isIdleTimerDisabled = true // yolda ekran kararmasın
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                let silence = Date().timeIntervalSince(self.lastFixAt)
                // Duran araçta konum gelmeyebilir: varışa çok yakınken sessizlik, durmak demektir.
                if self.status == .driving, silence > 5, self.joined, self.offCount == 0, self.progress.remainingM < 60 { self.arrive() }
                self.signalLost = self.status != .arrived && silence > 8
            }
        })
        if let f = lastFix { receive(f) } else { announce() }
    }

    func stop() {
        UIApplication.shared.isIdleTimerDisabled = false
        tasks.forEach { $0.cancel() }; tasks = []
        voice.stop()
    }

    func receive(_ fix: CLLocation) {
        guard status != .arrived, fix.horizontalAccuracy >= 0, fix.horizontalAccuracy < 100 else { return }
        lastFixAt = Date(); signalLost = false
        speed = max(0, fix.speed)
        updateCourse(fix)
        let moving = speed > 3
        let position = tracker.update(fix.coordinate, course: moving ? course : nil)
        if position.off <= max(RouteTracker.tolerance, fix.horizontalAccuracy) {
            joined = true; offCount = 0
            along = position.along
            (coordinate, heading) = tracker.place(at: position.along)
            if status == .waitingForNetwork { status = .driving } // yola kendiliğinden döndü
        } else {
            coordinate = fix.coordinate
            if let course { heading = course }
            if joined || position.off > Self.joinTolerance { offCount += 1 }
        }
        progress = tracker.progress
        if hasArrived(off: offCount >= 3) { arrive(); return }
        if offCount >= 4, moving { requestReroute() } else if offCount == 0, status == .driving { announce() }
    }

    /// Yolun sonuna gelindi, yakınında duruldu ya da tesisin içinde park yeri aranıyor (o zaman yeni yol istenmez).
    private func hasArrived(off: Bool) -> Bool {
        guard joined else { return false }
        if off { return RouteTracker.distance(coordinate, tracker.points[tracker.points.count - 1]) < 200 }
        return offCount == 0 && (progress.remainingM < 30 || (progress.remainingM < 60 && speed < 1.5))
    }

    private func updateCourse(_ fix: CLLocation) {
        if fix.course >= 0, fix.speed > 2 { course = fix.course; lastFix = fix; return }
        // Yön bildirilmediyse gidilen yoldan.
        guard let last = lastFix else { lastFix = fix; return }
        let v = RouteTracker.vector(last.coordinate, fix.coordinate)
        if hypot(v.x, v.y) > 12 { course = RouteTracker.bearing(v); lastFix = fix }
    }

    private func announce() {
        if let text = announcer.next(progress, speed: speed) { voice.say(text) }
    }

    private func arrive() {
        status = .arrived
        UIApplication.shared.isIdleTimerDisabled = false
        voice.say("\(plan.route.steps?.last?.text ?? "Varış yerinize geldiniz").")
    }

    private func requestReroute() {
        guard status != .rerouting, Date().timeIntervalSince(lastReroute) > 8 else { return }
        lastReroute = Date()
        if status == .driving { voice.say("Yeni yol hesaplanıyor.") }
        status = .rerouting
        let from = coordinate, course = course
        tasks.append(Task { [weak self] in
            let fresh = try? await self?.reroute(from, course)
            guard let self, !Task.isCancelled else { return }
            if let fresh, let tracker = Self.tracker(fresh) {
                self.plan = fresh; self.tracker = tracker; self.progress = tracker.progress; self.along = 0
                self.joined = false; self.offCount = 0; self.announcer.reset()
                self.status = .driving
            } else {
                self.status = .waitingForNetwork
            }
        })
    }

    /// İlerideki duraklar ve onlara kalan yol (km).
    var stopsAhead: [(stop: Stop, km: Double)] {
        stops.compactMap { s in
            let km = s.kmAlongRoute - along / 1000
            return km > 0.3 ? (s, km) : nil
        }
    }
}
