import MapKit
import SwiftUI

/// Uygulamanın haritası. Harita sunucusuna ulaşılamazsa Apple haritasına geçer, arka planda yeniden dener.
struct MapCanvas: View {
    @Environment(AppModel.self) private var model
    var facilities: [MapFacility] = []
    var plan: RoutePlan?
    var stops: [Stop] = []
    var markers: [MapView.Marker] = []
    var selectedID: Int?
    var focus: AppModel.Focus?
    var routePadding = UIEdgeInsets(top: 80, left: 40, bottom: 48, right: 40)
    /// Yolda: harita sürücüyü izler.
    var drive: MapView.Drive?
    var onUserMove: () -> Void = {}
    let onTap: (CLLocationCoordinate2D) -> Void
    let onSelect: (Int) -> Void
    @State private var useSystemMap = false

    var body: some View {
        Group {
            if useSystemMap && model.effectiveOnline && !model.pmtilesURL.isFileURL {
                SystemMap(plan: plan, stops: stops, markers: markers, drive: drive, onTap: onTap)
            } else {
                MapView(
                    styleURL: try? MapStyle.styleURL(theme: model.theme, pmtiles: model.pmtilesURL),
                    facilities: facilities, plan: plan, stops: stops, markers: markers, selectedID: selectedID, focus: focus,
                    routePadding: routePadding, drive: drive, onUserMove: onUserMove, onTap: onTap, onSelect: onSelect,
                    onStyleLoaded: { model.lastStyleLoadMs = Int($0 * 1000) }
                )
            }
        }
        .task(id: model.pmtilesURL) { await watchTileServer() }
    }

    /// iPhone'da yerel ağ izni sorulurken ilk istek başarısız olur; bu yüzden tekrar denenir.
    private func watchTileServer() async {
        let url = model.pmtilesURL
        guard !url.isFileURL else { useSystemMap = false; return }
        var request = URLRequest(url: url, timeoutInterval: 3)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("bytes=0-7", forHTTPHeaderField: "Range")
        while !Task.isCancelled {
            let result = try? await URLSession.shared.data(for: request)
            guard !Task.isCancelled else { return }
            useSystemMap = result?.0.starts(with: "PMTiles".utf8) != true
            if !useSystemMap { return }
            try? await Task.sleep(for: .seconds(5))
        }
    }
}

private struct SystemMap: View {
    let plan: RoutePlan?
    let stops: [Stop]
    let markers: [MapView.Marker]
    let drive: MapView.Drive?
    let onTap: (CLLocationCoordinate2D) -> Void
    @State private var camera: MapCameraPosition = .userLocation(
        followsHeading: false,
        fallback: .region(MKCoordinateRegion(center: .init(latitude: 40.95, longitude: 29.1),
                                             latitudinalMeters: 45000, longitudinalMeters: 45000))
    )

    var body: some View {
        MapReader { proxy in
            Map(position: $camera) {
                UserAnnotation()
                ForEach(markers, id: \.title) { Marker($0.title, coordinate: $0.coordinate) }
                if let plan {
                    MapPolyline(coordinates: plan.coordinates).stroke(Color.accentColor, lineWidth: 6)
                    ForEach(stops) { stop in
                        Marker(stop.title, systemImage: FacilityCategory.symbol(stop.mainCategory), coordinate: stop.coordinate).tint(Design.signColor)
                    }
                }
            }
            .onTapGesture { point in if let c = proxy.convert(point, from: .local) { onTap(c) } }
            .onChange(of: plan != nil, initial: true) { _, active in if active, drive == nil { camera = .automatic } }
            .onChange(of: drive, initial: true) { _, d in
                guard let d, d.isFollowing else { return }
                withAnimation(.linear(duration: 1)) {
                    camera = .camera(MapCamera(centerCoordinate: d.coordinate, distance: 900, heading: d.heading, pitch: 45))
                }
            }
        }
    }
}

struct MapCredit: View {
    var body: some View {
        Link("© OpenStreetMap", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
            .font(.caption2).foregroundStyle(.secondary)
            .padding(.horizontal, 7).padding(.vertical, 3).background(.thinMaterial, in: Capsule())
    }
}
