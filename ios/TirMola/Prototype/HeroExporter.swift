#if DEBUG
import MapLibre
import UIKit

/// Tanıtımdaki harita görselini üretir (geliştirici aracı): SIMCTL_CHILD_TM_EXPORT_HERO=1 ile başlatın,
/// çıktı uygulamanın Documents klasöründe hero.png ve hero.json. Harita ve rota sunucusu açık olmalı.
@MainActor
enum HeroExporter {
    static func runIfRequested(model: AppModel) async {
        guard ProcessInfo.processInfo.environment["TM_EXPORT_HERO"] != nil else { return }
        do {
            let plan = try await RouteService(base: model.apiBase).plan(
                from: .init(latitude: 40.83, longitude: 29.3), to: .init(latitude: 41.095, longitude: 28.80),
                vehicle: .tir, avoidTolls: false, maxDistanceKm: 5, query: "naive")
            let size = CGSize(width: 440, height: 660)
            let camera = MLNMapCamera()
            camera.centerCoordinate = .init(latitude: 40.98, longitude: 29.10)
            let options = MLNMapSnapshotOptions(styleURL: try MapStyle.styleURL(theme: .night, pmtiles: model.pmtilesURL), camera: camera, size: size)
            options.zoomLevel = 8.22
            options.scale = 3
            options.showsLogo = false
            let snapshotter = MLNMapSnapshotter(options: options)
            struct Box: @unchecked Sendable { let shot: MLNMapSnapshot? }
            let box: Box = await withCheckedContinuation { c in snapshotter.start { shot, _ in c.resume(returning: Box(shot: shot)) } }
            guard let snapshot = box.shot else { throw CocoaError(.featureUnsupported) }
            func unit(_ p: CLLocationCoordinate2D) -> [Double] {
                let q = snapshot.point(for: p); return [q.x / size.width, q.y / size.height]
            }
            let stops = plan.stops.map { s -> [String: Any] in
                let u = unit(s.coordinate)
                return ["x": u[0], "y": u[1], "category": s.mainCategory, "label": DriverFormat.aheadShort(km: s.kmAlongRoute), "title": s.title]
            }
            let route = plan.coordinates.enumerated().filter { $0.offset % 6 == 0 }.map { unit($0.element) } + [unit(plan.coordinates.last!)]
            let json = try JSONSerialization.data(withJSONObject: ["aspect": size.width / size.height, "route": route, "stops": stops])
            try json.write(to: URL.documentsDirectory.appendingPathComponent("hero.json"))
            try snapshot.image.pngData()?.write(to: URL.documentsDirectory.appendingPathComponent("hero.png"))
            DebugLog.mark("hero hazır")
        } catch { DebugLog.mark("hero hatası: \(error)") }
    }
}
#endif
