import MapLibre
import SwiftUI

/// MapLibre Native (UIKit) sarmalayıcısı: PMTiles taban harita, kümelenen tesis katmanı, rota ve rota üstü tesisler.
struct MapView: UIViewRepresentable {
    let styleURL: URL?
    let facilities: [MapFacility]
    let plan: RoutePlan?
    /// Yol üstünde gösterilecek duraklar (süzülmüş).
    let stops: [Stop]
    let markers: [Marker]
    let selectedID: Int?
    let focus: AppModel.Focus?
    /// Yolun ekranda kalacağı boşluklar.
    let routePadding: UIEdgeInsets
    let drive: Drive?
    let onUserMove: () -> Void
    let onTap: (CLLocationCoordinate2D) -> Void
    let onSelect: (Int) -> Void
    let onStyleLoaded: (TimeInterval) -> Void

    /// Yolda harita gidiş yönüne döner ve sürücüyü izler.
    struct Drive: Equatable {
        let coordinate: CLLocationCoordinate2D, heading: Double, zoom: Double, isFollowing: Bool, padding: UIEdgeInsets
        static func == (a: Drive, b: Drive) -> Bool {
            a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
                && a.heading == b.heading && a.zoom == b.zoom && a.isFollowing == b.isFollowing && a.padding == b.padding
        }
    }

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
        for g in map.gestureRecognizers ?? [] where g is UIPanGestureRecognizer || g is UIPinchGestureRecognizer {
            g.addTarget(context.coordinator, action: #selector(Coordinator.userMoved(_:)))
        }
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
        /// Çizilen yolun hesaplanma anı; `.distantPast` henüz hiç çizilmedi demektir.
        private var renderedPlan: Date? = .distantPast
        private var renderedStops: [Int]?
        private var renderedFacilities: [MapFacility]?
        private var renderedSelectedID: Int?
        private var renderedFocus: AppModel.Focus?
        private var renderedMarkers: [Marker] = []
        private var renderedDrive: Drive?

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

        /// Yolda kamera hep hareketli olduğundan MapLibre'nin "bölge değişecek" bildirimi kaydırmada gelmez; parmak doğrudan dinlenir.
        @objc func userMoved(_ g: UIGestureRecognizer) {
            if g.state == .began, parent.drive?.isFollowing == true { parent.onUserMove() }
        }

        private func follow(_ d: Drive, on map: MLNMapView) {
            guard d != renderedDrive, map.bounds.height > 0 else { return }
            let first = renderedDrive == nil
            renderedDrive = d
            map.showsUserLocation = !d.isFollowing // izlerken ortadaki ok gösterilir
            guard d.isFollowing else { return }
            let altitude = MLNAltitudeForZoomLevel(d.zoom, 45, d.coordinate.latitude, map.bounds.size)
            let camera = MLNMapCamera(lookingAtCenter: d.coordinate, altitude: altitude, pitch: 45, heading: d.heading)
            // Konum saniyede bir gelir; arası doğrusal doldurulunca harita akar.
            map.setCamera(camera, withDuration: first ? 0 : 1, animationTimingFunction: CAMediaTimingFunction(name: .linear),
                          edgePadding: d.padding, completionHandler: nil)
        }

        private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

        /// Çıkış, varış ve seçilen yer: levhaların üstünde kalan mavi yuvarlak işaret.
        func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
            guard !(annotation is MLNUserLocation), let title = annotation.title ?? nil else { return nil }
            let symbol = switch title { case "Varış": "flag.checkered"; case "Çıkış": "circle.fill"; default: "mappin" }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: symbol) ?? MLNAnnotationView(reuseIdentifier: symbol)
            guard view.subviews.isEmpty else { return view }
            view.frame = CGRect(x: 0, y: 0, width: 36, height: 36)
            let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold)))
            icon.frame = view.bounds; icon.contentMode = .center; icon.tintColor = .white
            icon.backgroundColor = Design.sign
            icon.layer.cornerRadius = 18; icon.layer.borderWidth = 2.5; icon.layer.borderColor = UIColor.white.cgColor
            view.addSubview(icon)
            return view
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            DebugLog.mark("stil yüklendi")
            parent.onStyleLoaded(Date().timeIntervalSince(styleRequestedAt))
            for c in FacilityCategory.order {
                style.setImage(SignPlate.image(c, size: 24), forName: "stop-\(c)")
                style.setImage(SignPlate.image(c, size: 32), forName: "route-stop-\(c)")
            }
            addFacilityLayers(to: style)
            addRouteLayers(to: style)
            renderedPlan = .distantPast
            renderedStops = nil
            renderedSelectedID = nil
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
            clusters.circleColor = NSExpression(forConstantValue: dark ? UIColor(red: 0.20, green: 0.26, blue: 0.36, alpha: 1) : UIColor.white)
            clusters.circleStrokeColor = NSExpression(forConstantValue: dark ? UIColor(red: 0.42, green: 0.52, blue: 0.68, alpha: 1) : Design.sign)
            clusters.circleStrokeWidth = NSExpression(forConstantValue: 1.5)
            clusters.circleRadius = NSExpression(forConstantValue: 15)
            style.addLayer(clusters)

            let count = MLNSymbolStyleLayer(identifier: "facilities-count", source: source)
            count.predicate = NSPredicate(format: "cluster == YES")
            count.text = NSExpression(format: "CAST(point_count, 'NSString')")
            count.textFontNames = NSExpression(forConstantValue: ["Noto Sans Medium"])
            count.textFontSize = NSExpression(forConstantValue: 12)
            count.textColor = NSExpression(forConstantValue: dark ? UIColor.white : Design.sign)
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
            casing.lineWidth = Self.width(9, 18)
            casing.lineCap = NSExpression(forConstantValue: "round")
            casing.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(casing)
            let line = MLNLineStyleLayer(identifier: "route-line", source: route)
            line.lineColor = NSExpression(forConstantValue: dark ? UIColor(red: 0.36, green: 0.61, blue: 1, alpha: 1) : UIColor(red: 0.05, green: 0.40, blue: 0.90, alpha: 1))
            line.lineWidth = Self.width(6, 13)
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

        /// Uzaktan ince, sürüşte (yakın) kalın çizgi.
        private static func width(_ far: Double, _ near: Double) -> NSExpression {
            NSExpression(format: "mgl_interpolate:withCurveType:parameters:stops:($zoomLevel, 'linear', nil, %@)", [12: far, 16: near])
        }

        func syncOverlays(on map: MLNMapView) {
            if let drive = parent.drive { follow(drive, on: map) }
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
                for id in ["facilities", "route-facilities"] {
                    guard let layer = map.style?.layer(withIdentifier: id) as? MLNSymbolStyleLayer else { continue }
                    if id == "facilities" {
                        layer.iconScale = parent.selectedID.map { NSExpression(format: "TERNARY(id == %d, 1.5, 1.0)", $0) } ?? NSExpression(forConstantValue: 1.0)
                    } else {
                        // Yol ekranında seçilen durak öne çıkar, diğerleri solar.
                        layer.iconOpacity = parent.selectedID.map { NSExpression(format: "TERNARY(id == %d, 1.0, 0.45)", $0) } ?? NSExpression(forConstantValue: 1.0)
                    }
                }
            }

            if parent.focus != renderedFocus {
                renderedFocus = parent.focus
                if let focus = parent.focus { map.setCenter(focus.coordinate, zoomLevel: focus.zoom, animated: renderedPlan != .distantPast) }
                else if let plan = parent.plan { fit(plan.coordinates, on: map) } // durak kapatılınca yolun tamamı
            }

            // Rota açıkken genel tesis kümeleri gizlenir; yalnızca yol üstündeki duraklar kalır.
            let showAll = parent.plan == nil
            for id in ["facilities-clusters", "facilities-count", "facilities"] {
                map.style?.layer(withIdentifier: id)?.isVisible = showAll
            }

            guard let style = map.style,
                  let route = style.source(withIdentifier: "route") as? MLNShapeSource,
                  let stops = style.source(withIdentifier: "route-facilities") as? MLNShapeSource else { return }
            if parent.stops.map(\.id) != renderedStops {
                renderedStops = parent.stops.map(\.id)
                stops.shape = MLNShapeCollectionFeature(shapes: parent.stops.map { stop in
                    let p = MLNPointFeature()
                    p.coordinate = stop.coordinate
                    p.attributes = ["id": stop.main.id, "icon": "route-stop-\(stop.mainCategory)"]
                    return p
                })
            }
            guard parent.plan?.arrival != renderedPlan else { return }
            renderedPlan = parent.plan?.arrival

            guard let plan = parent.plan else {
                route.shape = nil; return
            }
            var coords = plan.coordinates
            route.shape = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))

            if parent.drive == nil { fit(coords, on: map) }
        }

        private func fit(_ list: [CLLocationCoordinate2D], on map: MLNMapView) {
            guard list.count > 1 else { return }
            var coords = list
            map.setVisibleCoordinates(&coords, count: UInt(coords.count), edgePadding: parent.routePadding, animated: true)
        }
    }
}
