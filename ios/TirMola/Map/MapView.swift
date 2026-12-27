import MapLibre
import SwiftUI

/// MapLibre Native (UIKit) sarmalayıcısı: PMTiles taban harita, kümelenen tesis katmanı, rota ve rota üstü tesisler.
struct MapView: UIViewRepresentable {
    let styleURL: URL?
    let facilities: [MapFacility]
    let plan: RoutePlan?
    let markers: [Marker]
    let selectedID: Int?
    let focus: AppModel.Focus?
    let onTap: (CLLocationCoordinate2D) -> Void
    let onSelect: (Int) -> Void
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
        map.attributionButton.isHidden = true // kaynak bilgisi ekranda ayrıca yazılı
        map.logoView.isHidden = true
        map.compassView.compassVisibility = .hidden
        map.allowsRotating = false
        map.allowsTilting = false
        map.tintColor = UIColor(named: "AccentColor")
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
        private var renderedFacilities: [MapFacility]?
        private var renderedSelectedID: Int?
        private var renderedFocus: AppModel.Focus?
        private var renderedMarkers: [Marker] = []

        init(_ parent: MapView) { self.parent = parent }

        @objc func tap(_ g: UITapGestureRecognizer) {
            guard g.state == .ended, let map = g.view as? MLNMapView else { return }
            let point = g.location(in: map)
            let area = CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)
            // Rota durakları önce; sonra genel duraklar; küme ise yakınlaş.
            for layers in [["route-facilities"], ["facilities"]] as [Set<String>] {
                let hits = map.visibleFeatures(in: area, styleLayerIdentifiers: layers).sorted {
                    distance(map.convert($0.coordinate, toPointTo: map), point) < distance(map.convert($1.coordinate, toPointTo: map), point)
                }
                if let id = hits.first?.attribute(forKey: "id") as? NSNumber { parent.onSelect(id.intValue); return }
            }
            if let cluster = map.visibleFeatures(in: area, styleLayerIdentifiers: ["facilities-clusters"]).first {
                map.setCenter(cluster.coordinate, zoomLevel: map.zoomLevel + 2, animated: true)
                return
            }
            parent.onTap(map.convert(point, toCoordinateFrom: map))
        }

        private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

        /// Durak işareti: tür renginde daire, beyaz simge.
        private static func badge(_ category: String, diameter: CGFloat) -> UIImage {
            let size = CGSize(width: diameter + 4, height: diameter + 4)
            return UIGraphicsImageRenderer(size: size).image { c in
                let circle = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
                c.cgContext.setShadow(offset: CGSize(width: 0, height: 0.5), blur: 1.5, color: UIColor.black.withAlphaComponent(0.35).cgColor)
                UIColor.white.setFill(); UIBezierPath(ovalIn: circle).fill()
                c.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
                CategoryColor.uiColor(category).setFill(); UIBezierPath(ovalIn: circle.insetBy(dx: 1.5, dy: 1.5)).fill()
                let config = UIImage.SymbolConfiguration(pointSize: diameter * 0.42, weight: .bold)
                if let symbol = UIImage(systemName: FacilityCategory.symbol(category), withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                    symbol.draw(at: CGPoint(x: (size.width - symbol.size.width) / 2, y: (size.height - symbol.size.height) / 2))
                }
            }
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            DebugLog.mark("stil yüklendi")
            parent.onStyleLoaded(Date().timeIntervalSince(styleRequestedAt))
            for c in FacilityCategory.order {
                style.setImage(Self.badge(c, diameter: 26), forName: "stop-\(c)")
                style.setImage(Self.badge(c, diameter: 34), forName: "route-stop-\(c)")
            }
            addFacilityLayers(to: style)
            addRouteLayers(to: style)
            renderedPlanCount = -1
            syncOverlays(on: mapView)
        }

        // MARK: Tesis katmanı (kümelenmiş)

        private func addFacilityLayers(to style: MLNStyle) {
            let source = MLNShapeSource(identifier: "facilities", shapes: [], options: [
                .clustered: true, .clusterRadius: 52, .maximumZoomLevelForClustering: 11,
            ])
            style.addSource(source)
            renderedFacilities = nil

            let dark = parent.styleURL?.lastPathComponent.contains("night") == true
            let clusters = MLNCircleStyleLayer(identifier: "facilities-clusters", source: source)
            clusters.predicate = NSPredicate(format: "cluster == YES")
            clusters.circleColor = NSExpression(forConstantValue: dark ? UIColor(red: 0.27, green: 0.34, blue: 0.45, alpha: 0.96) : UIColor(red: 0.16, green: 0.20, blue: 0.28, alpha: 0.92))
            clusters.circleRadius = NSExpression(forConstantValue: 15)
            style.addLayer(clusters)

            let count = MLNSymbolStyleLayer(identifier: "facilities-count", source: source)
            count.predicate = NSPredicate(format: "cluster == YES")
            count.text = NSExpression(format: "CAST(point_count, 'NSString')")
            count.textFontNames = NSExpression(forConstantValue: ["Noto Sans Medium"])
            count.textFontSize = NSExpression(forConstantValue: 12)
            count.textColor = NSExpression(forConstantValue: UIColor.white)
            count.textAllowsOverlap = NSExpression(forConstantValue: true)
            style.addLayer(count)

            let stops = MLNSymbolStyleLayer(identifier: "facilities", source: source)
            stops.predicate = NSPredicate(format: "cluster != YES")
            stops.iconImageName = NSExpression(forKeyPath: "icon")
            // Üst üste binenlerden önemlisi kalır (TIR parkı önce); yaklaşınca hepsi görünür.
            stops.symbolSortKey = NSExpression(forKeyPath: "rank")
            stops.iconPadding = NSExpression(forConstantValue: NSValue(uiEdgeInsets: UIEdgeInsets(top: -5, left: -5, bottom: -5, right: -5)))
            style.addLayer(stops)
        }

        // MARK: Rota

        private func addRouteLayers(to style: MLNStyle) {
            let route = MLNShapeSource(identifier: "route", shape: nil, options: nil)
            style.addSource(route)
            let dark = parent.styleURL?.lastPathComponent.contains("night") == true
            let casing = MLNLineStyleLayer(identifier: "route-casing", source: route)
            casing.lineColor = NSExpression(forConstantValue: dark ? UIColor(red: 0.067, green: 0.086, blue: 0.122, alpha: 1) : UIColor.white)
            casing.lineWidth = NSExpression(forConstantValue: 9)
            casing.lineCap = NSExpression(forConstantValue: "round")
            casing.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(casing)
            let line = MLNLineStyleLayer(identifier: "route-line", source: route)
            line.lineColor = NSExpression(forConstantValue: dark ? UIColor(red: 0.36, green: 0.61, blue: 1, alpha: 1) : UIColor(red: 0.04, green: 0.37, blue: 0.91, alpha: 1))
            line.lineWidth = NSExpression(forConstantValue: 6)
            line.lineCap = NSExpression(forConstantValue: "round")
            line.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(line)

            let stops = MLNShapeSource(identifier: "route-facilities", shape: nil, options: nil)
            style.addSource(stops)
            let stopLayer = MLNSymbolStyleLayer(identifier: "route-facilities", source: stops)
            stopLayer.iconImageName = NSExpression(forKeyPath: "icon")
            stopLayer.iconAllowsOverlap = NSExpression(forConstantValue: true)
            // Uzaktan bakınca üst üste binmesin, yaklaşınca büyüsün.
            stopLayer.iconScale = NSExpression(format: "mgl_interpolate:withCurveType:parameters:stops:($zoomLevel, 'linear', nil, %@)", [7: 0.6, 11: 1.0])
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

            if parent.facilities != renderedFacilities,
               let source = map.style?.source(withIdentifier: "facilities") as? MLNShapeSource {
                renderedFacilities = parent.facilities
                source.shape = MLNShapeCollectionFeature(shapes: parent.facilities.map { f in
                    let p = MLNPointFeature()
                    p.coordinate = f.coordinate
                    p.attributes = ["id": f.id, "icon": "stop-\(f.category)", "rank": FacilityCategory.order.firstIndex(of: f.category) ?? 9]
                    return p
                })
            }

            if parent.selectedID != renderedSelectedID {
                renderedSelectedID = parent.selectedID
                for (id, normal, big) in [("facilities", 1.0, 1.5)] {
                    (map.style?.layer(withIdentifier: id) as? MLNSymbolStyleLayer)?.iconScale = parent.selectedID.map {
                        NSExpression(format: "TERNARY(id == %d, \(big), \(normal))", $0)
                    } ?? NSExpression(forConstantValue: normal)
                }
            }

            if let focus = parent.focus, focus != renderedFocus {
                renderedFocus = focus
                map.setCenter(focus.coordinate, zoomLevel: focus.zoom, animated: renderedPlanCount >= 0)
            }

            // Rota açıkken genel tesis kümeleri gizlenir; yalnızca yol üstündeki duraklar kalır.
            let showAll = parent.plan == nil
            for id in ["facilities-clusters", "facilities-count", "facilities"] {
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
                p.attributes = ["id": stop.main.id, "icon": "route-stop-\(stop.mainCategory)"]
                return p
            }
            stops.shape = MLNShapeCollectionFeature(shapes: features)

            if coords.count > 1 {
                map.setVisibleCoordinates(&coords, count: UInt(coords.count),
                                          edgePadding: UIEdgeInsets(top: 130, left: 44, bottom: 500, right: 44), animated: true)
            }
        }
    }
}
