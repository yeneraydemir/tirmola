import SwiftUI
import MapKit

/// Tek ekran: harita, üstte ne yapılacağını söyleyen tek cümle, altta o an gereken tek kart.
struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false
    @State private var lastStyleLoadMs: Int?

    @State private var useSystemMap = false

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                if useSystemMap && model.effectiveOnline && !model.pmtilesURL.isFileURL {
                    SystemMap(markers: markers)
                } else {
                    MapView(
                        styleURL: styleURL,
                        facilitiesURL: model.facilitiesURL,
                        plan: model.plan,
                        markers: markers,
                        onTap: { model.handleTap(at: $0) },
                        onStyleLoaded: { lastStyleLoadMs = Int($0 * 1000) }
                    )
                }
            }
            .task(id: model.pmtilesURL) {
                let url = model.pmtilesURL
                guard !url.isFileURL else {
                    useSystemMap = false
                    return
                }
                var request = URLRequest(url: url, timeoutInterval: 3)
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.setValue("bytes=0-7", forHTTPHeaderField: "Range")
                // Harita sunucusu yanıt verene kadar yeniden dene: iPhone'da yerel ağ izni
                // sorulurken ilk istek başarısız olur, sunucu da uygulamadan sonra açılabilir.
                while !Task.isCancelled {
                    let result = try? await URLSession.shared.data(for: request)
                    guard !Task.isCancelled else { return }
                    useSystemMap = result?.0.starts(with: "PMTiles".utf8) != true
                    if !useSystemMap { return }
                    try? await Task.sleep(for: .seconds(5))
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 8) {
                OfflineBanner(mode: model.mapMode)
                Instruction()
            }
            .padding(.horizontal, 10)
            .padding(.trailing, 76) // Ayarlar düğmesine yer
        }
        .overlay(alignment: .topTrailing) {
            Button { showSettings = true } label: {
                VStack(spacing: 2) {
                    Image(systemName: "gearshape.fill").font(.title2)
                    Text("Ayarlar").font(.caption.weight(.semibold))
                }
                .frame(width: 68, height: 68)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
            .padding(.trailing, 10)
        }
        .safeAreaInset(edge: .bottom) {
            if model.pending != nil {
                ConfirmCard()
            } else if model.hasRoute {
                RoutePanel()
            }
        }
        .sheet(isPresented: $showSettings, onDismiss: { model.replanIfNeeded() }) {
            SettingsView(lastStyleLoadMs: lastStyleLoadMs)
        }
        .preferredColorScheme(model.theme == .night ? .dark : .light)
    }

    private var markers: [MapView.Marker] {
        var list: [MapView.Marker] = []
        if let s = model.manualStart ?? model.from, model.manualStart != nil || model.location.coordinate == nil {
            list.append(.init(coordinate: s, title: "Çıkış"))
        }
        if let to = model.to { list.append(.init(coordinate: to, title: "Varış")) }
        if let p = model.pending { list.append(.init(coordinate: p, title: "Seçilen yer")) }
        return list
    }

    private var styleURL: URL? {
        try? MapStyle.styleURL(theme: model.theme, pmtiles: model.pmtilesURL)
    }
}

/// Ekranın üstündeki tek yönerge. Rota açıkken gösterilmez.
private struct Instruction: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.hasRoute && model.pending == nil {
            VStack(alignment: .leading, spacing: 4) {
                if model.start != nil {
                    Text("Nereye gideceksiniz?").font(.title3.weight(.bold))
                    Text("Haritada gideceğiniz yere dokunun.").font(.body)
                } else {
                    Text(model.location.denied ? "Konum izni kapalı" : model.location.unavailable ? "Konum alınamadı" : "Konum aranıyor…").font(.title3.weight(.bold))
                    Text("Önce yola çıkacağınız yere dokunun.").font(.body)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
    }
}

/// Dokunulan yeri onaylatır: yanlışlıkla dokunmalar rota başlatmaz.
private struct ConfirmCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let isStart = model.start == nil
        VStack(spacing: 12) {
            Button { model.confirmPending() } label: {
                Label(isStart ? "Buradan çıkacağım" : "Buraya git",
                      systemImage: isStart ? "mappin.and.ellipse" : "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(.borderedProminent)

            Button { model.cancelPending() } label: {
                Text("Vazgeç").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.bordered)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, 10)
    }
}

private struct OfflineBanner: View {
    let mode: OfflinePolicy.MapMode

    var body: some View {
        switch mode {
        case .online:
            EmptyView()
        case .offlinePack:
            Label("İnternet yok · kayıtlı harita açık", systemImage: "wifi.slash")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
        case .lastSeenOnly:
            VStack(alignment: .leading, spacing: 4) {
                Label("İnternet yok", systemImage: "wifi.slash").font(.title3.weight(.bold))
                Text("Sadece son baktığınız yerler görünür. Tüm Türkiye haritası internetsiz Premium'da.")
                    .font(.body)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.orange, in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(.black)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct SystemMap: View {
    @Environment(AppModel.self) private var model
    let markers: [MapView.Marker]
    @State private var camera: MapCameraPosition = .userLocation(
        followsHeading: false,
        fallback: .region(MKCoordinateRegion(center: .init(latitude: 40.95, longitude: 29.1),
                                             latitudinalMeters: 45000, longitudinalMeters: 45000))
    )

    var body: some View {
        MapReader { proxy in
            Map(position: $camera) {
                UserAnnotation()
                ForEach(markers, id: \.title) { point in
                    Marker(point.title, coordinate: point.coordinate)
                }
                if let plan = model.plan {
                    MapPolyline(coordinates: plan.coordinates).stroke(.blue, lineWidth: 5)
                    ForEach(plan.stops) { stop in
                        Marker("Mola", coordinate: stop.coordinate).tint(.orange)
                    }
                }
            }
            .onTapGesture { point in
                if let coordinate = proxy.convert(point, from: .local) {
                    model.handleTap(at: coordinate)
                }
            }
            .onChange(of: model.plan != nil) { _, active in
                if active { camera = .automatic }
            }
        }
    }
}
