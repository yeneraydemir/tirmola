import MapKit
import SwiftUI

/// Ana ekran: harita, üstte araç özeti ve ayarlar, altta o an gereken tek kart.
struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(AccountModel.self) private var account
    @State private var showSettings = false
    @State private var showSaved = false
    @State private var lastStyleLoadMs: Int?
    @State private var useSystemMap = false

    var body: some View {
        @Bindable var account = account
        Group {
            if useSystemMap && model.effectiveOnline && !model.pmtilesURL.isFileURL {
                SystemMap(markers: markers)
            } else {
                MapView(
                    styleURL: try? MapStyle.styleURL(theme: model.theme, pmtiles: model.pmtilesURL),
                    facilities: model.visibleFacilities,
                    plan: model.plan,
                    markers: markers,
                    selectedID: model.selected?.facility?.id,
                    focus: model.focus,
                    onTap: { model.select(coordinate: $0) },
                    onSelect: { model.select(facilityID: $0) },
                    onStyleLoaded: { lastStyleLoadMs = Int($0 * 1000) }
                )
            }
        }
        .ignoresSafeArea()
        .task(id: model.pmtilesURL) { await watchTileServer() }
        .safeAreaInset(edge: .top) { topBar }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                HStack(alignment: .bottom) {
                    Link("© OpenStreetMap", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                        .font(.caption2).foregroundStyle(.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 3).background(.thinMaterial, in: Capsule())
                    Spacer()
                    if model.canRecenter {
                        Button { model.recenter() } label: {
                            Image(systemName: "location.fill").font(.title3).frame(width: 52, height: 52).contentShape(Circle())
                        }
                        .floatingControl(in: Circle())
                        .accessibilityLabel("Konumuma git")
                    }
                }
                .padding(.horizontal, 16)
                bottomCard
            }
        }
        .animation(.snappy(duration: 0.3), value: cardKey)
        .sheet(isPresented: $showSettings, onDismiss: { model.replanIfNeeded() }) { SettingsView(lastStyleLoadMs: lastStyleLoadMs) }
        .sheet(isPresented: $showSaved) { SavedStopsView { model.select(facility: $0, focus: true) } }
        .sheet(item: $account.prompt, onDismiss: {
            if account.takeOpenSavedRequest() { showSaved = true }
        }) { MembershipSheet(reason: $0) }
        .alert("Kaydedilemedi", isPresented: Binding(get: { account.saveError != nil }, set: { if !$0 { account.saveError = nil } })) {
            Button("Tamam") {}
        } message: { Text(account.saveError ?? "") }
        .preferredColorScheme(model.theme == .night ? .dark : .light)
    }

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack {
                Button { showSettings = true } label: {
                    Label {
                        Text(model.vehicle.summary).font(.subheadline.weight(.semibold))
                    } icon: { Image(systemName: "truck.box.fill").foregroundStyle(Color.accentColor) }
                    .padding(.horizontal, 16).frame(minHeight: 48).contentShape(Capsule())
                }
                .buttonStyle(.plain).floatingControl()
                .accessibilityLabel("Aracım, \(model.vehicle.summary)").accessibilityHint("Araç ölçülerini değiştirir")
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape.fill").font(.title3).frame(width: 48, height: 48).contentShape(Circle())
                }
                .buttonStyle(.plain).floatingControl(in: Circle())
                .accessibilityLabel("Ayarlar")
            }
            OfflineBanner(mode: model.mapMode)
        }
        .padding(.horizontal, 16).padding(.top, 4)
    }

    @ViewBuilder private var bottomCard: some View {
        if let place = model.selected { PlaceCard(place: place) }
        else if model.hasRoute { RoutePanel() }
        else { HomeCard { if account.requireMember(for: .openSaved) { showSaved = true } } }
    }

    private var cardKey: String {
        "\(model.selected?.id ?? "-")|\(model.isPlanning)|\(model.plan != nil)|\(model.errorMessage ?? "")|\(model.start != nil)"
    }

    private var markers: [MapView.Marker] {
        var list: [MapView.Marker] = []
        if let s = model.manualStart { list.append(.init(coordinate: s, title: "Çıkış")) }
        if let to = model.to { list.append(.init(coordinate: to, title: "Varış")) }
        if let p = model.selected, p.facility == nil { list.append(.init(coordinate: p.coordinate, title: "Seçilen yer")) }
        return list
    }

    /// Harita sunucusuna ulaşılamazsa Apple haritası gösterilir ve arka planda yeniden denenir
    /// (iPhone'da yerel ağ izni sorulurken ilk istek başarısız olur).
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

/// Seçim yokken: ne yapılacağı ve durak süzgeçleri.
private struct HomeCard: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(AppModel.self) private var model
    let onSaved: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(model.start == nil ? "Nereden çıkıyorsunuz?" : "Nereye gidiyorsunuz?").font(.title2.weight(.bold))
                    Spacer()
                    Button(action: onSaved) {
                        Image(systemName: "bookmark.fill").font(.body.weight(.semibold)).foregroundStyle(Color.accentColor)
                            .frame(width: 44, height: 44).background(Color.accentColor.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Kaydettiklerim")
                }
                Text(model.start == nil ? model.startProblem : "Haritada bir durağa ya da gideceğiniz yere dokunun.")
                    .font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(FacilityCategory.order, id: \.self) { c in
                        // Süzgeç yokken nötr; yalnızca seçilen tür renklenir.
                        let on = model.isFiltering && model.categories.contains(c)
                        Button { model.toggleCategory(c) } label: {
                            Label { Text(FacilityCategory.title(c)) } icon: {
                                Image(systemName: FacilityCategory.symbol(c)).foregroundStyle(on ? .white : CategoryColor.color(c))
                                    .brightness(!on && scheme == .dark ? 0.3 : 0)
                            }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(on ? .white : .primary)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(on ? CategoryColor.color(c) : Color(uiColor: .secondarySystemFill), in: Capsule())
                        }
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .buttonStyle(.plain).padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -20)
        }
        .card()
    }
}

/// Dokunulan durak ya da nokta.
private struct PlaceCard: View {
    @Environment(AppModel.self) private var model
    @Environment(AccountModel.self) private var account
    let place: Place

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                if let f = place.facility { CategoryIcon(category: f.category, size: 48) } else {
                    Image(systemName: "mappin").font(.title3.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 48, height: 48).background(Color.accentColor, in: Circle()).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.facility?.title ?? "Seçtiğiniz yer").font(.title3.weight(.bold)).lineLimit(2)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }
                .padding(.top, place.facility?.name == nil && detail == nil ? 11 : 1)
                Spacer(minLength: 0)
                CloseButton(label: "Kapat") { model.selected = nil }
            }
            HStack(spacing: 10) {
                Button { model.confirmSelection() } label: {
                    Label(model.start == nil ? "Buradan çıkacağım" : "Buraya git", systemImage: model.start == nil ? "mappin" : "arrow.triangle.turn.up.right.diamond.fill")
                }
                .buttonStyle(PrimaryButton())
                if let f = place.facility {
                    let saved = account.isSaved(f)
                    Button { if account.requireMember(for: .save(f)) { account.toggleSaved(f) } } label: {
                        Label(saved ? "Kayıtlı" : "Kaydet", systemImage: saved ? "bookmark.fill" : "bookmark")
                    }
                    .buttonStyle(SecondaryButton()).frame(maxWidth: 136)
                }
            }
        }
        .card()
    }

    private var detail: String? { model.detail(of: place.facility, at: place.coordinate) }
}

private struct OfflineBanner: View {
    let mode: OfflinePolicy.MapMode

    var body: some View {
        if mode != .online {
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text("İnternet yok").font(.subheadline.weight(.semibold))
                    Text(mode == .offlinePack ? "İndirdiğiniz harita kullanılıyor." : "Son baktığınız yerler görünür. Tüm harita için Premium gerekir.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "wifi.slash").foregroundStyle(.orange) }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 10)
            .background(Design.cardColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                    MapPolyline(coordinates: plan.coordinates).stroke(Color.accentColor, lineWidth: 6)
                    ForEach(plan.stops) { stop in
                        Marker(stop.title, systemImage: FacilityCategory.symbol(stop.mainCategory), coordinate: stop.coordinate)
                            .tint(CategoryColor.color(stop.mainCategory))
                    }
                }
            }
            .onTapGesture { point in
                if let coordinate = proxy.convert(point, from: .local) { model.select(coordinate: coordinate) }
            }
            .onChange(of: model.plan != nil) { _, active in
                if active { camera = .automatic }
            }
        }
    }
}
