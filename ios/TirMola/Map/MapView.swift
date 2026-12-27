import MapLibre
import SwiftUI

/// MapLibre Native (UIKit) sarmalayıcısı: PMTiles taban harita, kümelenen tesis katmanı, rota ve rota üstü tesisler.
struct MapView: UIViewRepresentable {
    let styleURL: URL?
    let facilitiesURL: URL?
    let plan: RoutePlan?
    let markers: [Marker]
    let onTap: (CLLocationCoordinate2D) -> Void
    let onStyleLoaded: (TimeInterval) -> Void

    struct Marker: Equatable {
        let coordinate: CLLocationCoordinate2D
        let title: String
        static func == (a: Marker, b: Marker) -> Bool {
            a.title == b.title && a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MLNMapView {
        DebugLog.mark("makeUIView başladı")
        let map = MLNMapView(frame: .zero)
        DebugLog.mark("MLNMapView oluşturuldu")
        map.delegate = context.coordinator
        map.setCenter(CLLocationCoordinate2D(latitude: 40.95, longitude: 29.1), zoomLevel: 8.5, animated: false)
        map.attributionButtonPosition = .bottomLeft
        map.logoView.isHidden = true
        map.compassViewPosition = .topRight
        map.showsUserLocation = true
        // Tek dokunuş yer seçer. Uzun basmayı denemeler bulamadı; tek dokunuş herkesin bildiği hareket.
        // Çift dokunuş (yakınlaştırma) çalışmaya devam etsin diye onun başarısız olması beklenir.
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        for case let other as UITapGestureRecognizer in map.gestureRecognizers ?? [] where other.numberOfTapsRequired == 2 {
            tap.require(toFail: other)
        }
        map.addGestureRecognizer(tap)
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        context.coordinator.parent = self
        if let styleURL, styleURL != context.coordinator.styleURL {
            context.coordinator.styleURL = styleURL
            context.coordinator.styleRequestedAt = Date()
            DebugLog.mark("stil isteniyor")
            map.styleURL = styleURL
        }
        context.coordinator.syncOverlays(on: map)
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency MLNMapViewDelegate {
        var parent: MapView
        var styleURL: URL?
        var styleRequestedAt = Date()
        private var renderedPlanID: ObjectIdentifier?
        private var renderedPlanCount = -1
        private var renderedFacilitiesURL: URL?
        private var renderedMarkers: [Marker] = []
        static let categories: [(String, UIColor)] = ["akaryakit", "dinlenme_tesisi", "mola_alani", "tir_parki"]
            .map { ($0, CategoryColor.uiColor($0)) }

        init(_ parent: MapView) { self.parent = parent }

        @objc func tap(_ g: UITapGestureRecognizer) {
            guard g.state == .ended, let map = g.view as? MLNMapView else { return }
            parent.onTap(map.convert(g.location(in: map), toCoordinateFrom: map))
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            DebugLog.mark("stil yüklendi")
            parent.onStyleLoaded(Date().timeIntervalSince(styleRequestedAt))
            addFacilityLayers(to: style)
            addRouteLayers(to: style)
            renderedPlanCount = -1
            syncOverlays(on: mapView)
        }

        // MARK: Tesis katmanı (kümelenmiş)

        private func addFacilityLayers(to style: MLNStyle) {
            let source = MLNShapeSource(identifier: "facilities", shapes: [], options: [
                .clustered: true, .clusterRadius: 44, .maximumZoomLevelForClustering: 12,
            ])
            style.addSource(source)
            renderedFacilitiesURL = nil

            let clusters = MLNCircleStyleLayer(identifier: "facilities-clusters", source: source)
            clusters.predicate = NSPredicate(format: "cluster == YES")
            clusters.circleColor = NSExpression(forConstantValue: UIColor(red: 0.96, green: 0.55, blue: 0.0, alpha: 0.9))
            clusters.circleRadius = NSExpression(forConstantValue: 17)
            clusters.circleStrokeColor = NSExpression(forConstantValue: UIColor.white)
            clusters.circleStrokeWidth = NSExpression(forConstantValue: 2)
            style.addLayer(clusters)

            let count = MLNSymbolStyleLayer(identifier: "facilities-count", source: source)
            count.predicate = NSPredicate(format: "cluster == YES")
            count.text = NSExpression(format: "CAST(point_count, 'NSString')")
            count.textFontNames = NSExpression(forConstantValue: ["Noto Sans Medium"])
            count.textFontSize = NSExpression(forConstantValue: 12)
            count.textColor = NSExpression(forConstantValue: UIColor.white)
            style.addLayer(count)

            for (category, color) in Self.categories {
                let layer = MLNCircleStyleLayer(identifier: "facilities-\(category)", source: source)
                layer.predicate = NSPredicate(format: "cluster != YES AND category == %@", category)
                layer.circleColor = NSExpression(forConstantValue: color)
                layer.circleRadius = NSExpression(forConstantValue: 6)
                layer.circleStrokeColor = NSExpression(forConstantValue: UIColor.white)
                layer.circleStrokeWidth = NSExpression(forConstantValue: 1.5)
                style.addLayer(layer)
            }
        }

        // MARK: Rota

        private func addRouteLayers(to style: MLNStyle) {
            let route = MLNShapeSource(identifier: "route", shape: nil, options: nil)
            style.addSource(route)
            let casing = MLNLineStyleLayer(identifier: "route-casing", source: route)
            casing.lineColor = NSExpression(forConstantValue: UIColor.white)
            casing.lineWidth = NSExpression(forConstantValue: 9)
            casing.lineCap = NSExpression(forConstantValue: "round")
            casing.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(casing)
            let line = MLNLineStyleLayer(identifier: "route-line", source: route)
            line.lineColor = NSExpression(forConstantValue: UIColor.systemIndigo)
            line.lineWidth = NSExpression(forConstantValue: 5.5)
            line.lineCap = NSExpression(forConstantValue: "round")
            line.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(line)

            let stops = MLNShapeSource(identifier: "route-facilities", shape: nil, options: nil)
            style.addSource(stops)
            let stopLayer = MLNCircleStyleLayer(identifier: "route-facilities", source: stops)
            var byCategory: [NSExpression: NSExpression] = [:]
            for (category, color) in Self.categories {
                byCategory[NSExpression(forConstantValue: category)] = NSExpression(forConstantValue: color)
            }
            stopLayer.circleColor = NSExpression(forMLNMatchingKey: NSExpression(forKeyPath: "category"), in: byCategory,
                                                 default: NSExpression(forConstantValue: UIColor.systemGray))
            stopLayer.circleRadius = NSExpression(forConstantValue: 10)
            stopLayer.circleStrokeColor = NSExpression(forConstantValue: UIColor.white)
            stopLayer.circleStrokeWidth = NSExpression(forConstantValue: 2.5)
            style.addLayer(stopLayer)
        }

        func syncOverlays(on map: MLNMapView) {
            // İşaretler: elle seçilen çıkış, varış, onay bekleyen nokta. Sürücünün konumu mavi noktadır.
            if parent.markers != renderedMarkers {
                renderedMarkers = parent.markers
                let existing = (map.annotations ?? []).filter { !($0 is MLNUserLocation) }
                map.removeAnnotations(existing)
                for m in parent.markers {
                    let a = MLNPointAnnotation()
                    a.coordinate = m.coordinate
                    a.title = m.title
                    map.addAnnotation(a)
                }
            }

            if parent.facilitiesURL != renderedFacilitiesURL,
               let source = map.style?.source(withIdentifier: "facilities") as? MLNShapeSource {
                renderedFacilitiesURL = parent.facilitiesURL
                if let url = parent.facilitiesURL { source.url = url }
            }

            // Rota açıkken genel tesis kümeleri gizlenir; yalnızca yol üstündeki duraklar kalır.
            let showAll = parent.plan == nil
            for id in ["facilities-clusters", "facilities-count"] + Self.categories.map({ "facilities-\($0.0)" }) {
                map.style?.layer(withIdentifier: id)?.isVisible = showAll
            }

            guard let style = map.style,
                  let route = style.source(withIdentifier: "route") as? MLNShapeSource,
                  let stops = style.source(withIdentifier: "route-facilities") as? MLNShapeSource else { return }
            let count = parent.plan?.route.geometry.coordinates.count ?? 0
            guard count != renderedPlanCount else { return }
            renderedPlanCount = count

            guard let plan = parent.plan else {
                route.shape = nil; stops.shape = nil; return
            }
            var coords = plan.coordinates
            route.shape = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))

            // Haritada da listedeki duraklar: yol üstünde ya da kısa sapmalı olanlar.
            let features: [MLNPointFeature] = plan.stops.map { stop in
                let p = MLNPointFeature()
                p.coordinate = stop.coordinate
                p.attributes = ["id": stop.id, "category": stop.mainCategory]
                return p
            }
            stops.shape = MLNShapeCollectionFeature(shapes: features)

            if coords.count > 1 {
                map.setVisibleCoordinates(&coords, count: UInt(coords.count),
                                          edgePadding: UIEdgeInsets(top: 80, left: 40, bottom: 460, right: 90), animated: true)
            }
        }
    }
}
