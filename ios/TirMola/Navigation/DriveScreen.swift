import SwiftUI

/// Yolda: üstte otoyol levhası gibi sıradaki dönüş, altta varış saati ve sıradaki durak. Bakmak bir saniye sürmeli.
struct DriveScreen: View {
    @Environment(AppModel.self) private var model
    let nav: Navigator
    @State private var following = true
    @State private var showStops = false
    /// Sürücünün oku ekranın ortasından bu kadar aşağıdadır: ileri taraf daha çok görünsün.
    private static let puckOffset: CGFloat = 70

    var body: some View {
        ZStack {
            MapCanvas(
                plan: nav.plan, stops: stopsAhead.map(\.stop), markers: markers,
                drive: .init(coordinate: nav.coordinate, heading: nav.heading, zoom: zoom, isFollowing: following,
                             padding: UIEdgeInsets(top: Self.puckOffset * 2 + 100, left: 0, bottom: 100, right: 0)),
                onUserMove: { following = false }, onTap: { _ in }, onSelect: { _ in }
            )
            // Ok, haritanın tam çerçevesine göre yerleşir: panellerin boyu değişse de çizgiden kaymaz.
            .overlay { if following { Puck().offset(y: Self.puckOffset).allowsHitTesting(false) } }
            .ignoresSafeArea()
        }
        .safeAreaInset(edge: .top, spacing: 0) { sign.padding(.horizontal, 10).padding(.top, 4) }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
        .sheet(isPresented: $showStops) { StopsAhead(stops: stopsAhead) }
        .task(id: following) { // harita kurcalandıysa bir süre sonra kendiliğinden yola döner
            guard !following else { return }
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled { following = true }
        }
    }

    /// Gidilen yerin kendisi durak olarak sayılmaz.
    private var stopsAhead: [(stop: Stop, km: Double)] {
        let end = model.destination?.facility?.id
        return nav.stopsAhead.filter { item in !item.stop.facilities.contains { $0.id == end } }
    }

    /// Hızlandıkça uzaklaşır, dönüşe yaklaşınca yakınlaşır.
    private var zoom: Double {
        let z = 16.6 - max(0, min(1, (nav.speed - 8) / 18)) * 1.7
        return nav.progress.distance < 300 ? max(z, 16) : z
    }

    private var markers: [MapView.Marker] { model.destination.map { [.init(coordinate: $0.coordinate, title: "Varış")] } ?? [] }

    // MARK: Levha

    private var sign: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                switch nav.status {
                case .arrived: row(symbol: "flag.checkered", big: "Vardınız", text: nav.progress.step.text)
                case .rerouting: row(symbol: "arrow.triangle.2.circlepath", big: "Yoldan çıktınız", text: "Yeni yol hesaplanıyor…")
                case .waitingForNetwork: row(symbol: "wifi.slash", big: "İnternet yok", text: "Yola devam edin. İnternet gelince yeni yol hesaplanacak.")
                case .driving: turn
                }
            }
            .padding(16)
            if nav.status == .driving, nav.signalLost { strip { Label("Konum alınamıyor, bekleniyor", systemImage: "location.slash.fill") } }
            else if nav.status == .driving, let f = nav.progress.following, f.gap < 300, nav.progress.distance < 1500, f.step.kind != "arrive" {
                strip { HStack(spacing: 10) { Text("Ardından"); Image(systemName: f.step.symbol).fontWeight(.heavy); Text(f.step.text).lineLimit(2) } }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Design.signColor)
        .clipShape(RoundedRectangle(cornerRadius: Design.radius, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Design.radius - 4, style: .continuous).inset(by: 4).strokeBorder(.white.opacity(0.9), lineWidth: 2) }
        .shadow(color: .black.opacity(0.25), radius: 10, y: 3)
        .accessibilityElement(children: .combine)
    }

    private var turn: some View {
        let p = nav.progress
        // Kilometrelerce varken dönüş oku göstermek erken döndürür.
        if p.distance > 3000 {
            return row(symbol: "arrow.up", big: DriverFormat.turnDistance(m: p.distance), text: "Bu yolda devam edin",
                       detail: p.step.kind == "arrive" ? nil : "Sonra: \([p.step.text, p.step.detail].compactMap { $0 }.joined(separator: ", "))")
        }
        let text = p.step.kind == "arrive" && !p.step.text.hasPrefix("Varış yeriniz ") ? "Varış yerinize yaklaştınız" : p.step.text
        return row(symbol: p.step.symbol, big: DriverFormat.turnDistance(m: p.distance), text: text, detail: p.step.detail, number: p.step.exit)
    }

    private func row(symbol: String, big: String, text: String, detail: String? = nil, number: Int? = nil) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol).font(.system(size: number == nil ? 46 : 58, weight: number == nil ? .heavy : .bold)).frame(width: 64)
                .overlay { if let number { Text("\(number)").font(.system(size: 22, weight: .heavy)).offset(y: 8) } }
            VStack(alignment: .leading, spacing: 0) {
                Text(big).font(.system(size: 38, weight: .heavy).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                Text(text).font(.title3.weight(.semibold)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if let detail { Text(detail).font(.title3).opacity(0.9).lineLimit(2) }
            }
            Spacer(minLength: 0)
        }
    }

    private func strip(@ViewBuilder _ content: () -> some View) -> some View {
        content().font(.headline).padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading).background(.black.opacity(0.22))
    }

    // MARK: Alt bölüm

    private var bottom: some View {
        VStack(spacing: 10) {
            HStack(alignment: .bottom) {
                MapCredit()
                Spacer()
                VStack(alignment: .trailing, spacing: 10) {
                    control(nav.isMuted ? "Ses kapalı" : "Ses açık", nav.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") { nav.isMuted.toggle() }
                    if !following { control("Konumuma dön", "location.north.fill") { following = true } }
                }
            }
            .padding(.horizontal, 12)
            VStack(spacing: 14) { if nav.status == .arrived { arrived } else { summary } }
                .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background(Design.card, in: UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous))
                .background(alignment: .bottom) { Design.card.frame(height: 60).offset(y: 60).ignoresSafeArea() }
        }
    }

    private func control(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.body.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 52).contentShape(Capsule())
        }
        .floatingControl()
    }

    @ViewBuilder private var summary: some View {
        if let next = stopsAhead.first {
            Button { showStops = true } label: {
                HStack(spacing: 12) {
                    SignPlate(category: next.stop.mainCategory, size: 44)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Sıradaki durak").font(.subheadline).foregroundStyle(.secondary)
                        Text(next.stop.title).font(.headline).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(DriverFormat.aheadShort(km: next.km)).font(.title3.weight(.bold).monospacedDigit())
                    Image(systemName: "chevron.up").font(.body.weight(.semibold)).foregroundStyle(.secondary)
                }
                .foregroundStyle(Color(uiColor: .label)).frame(minHeight: 52)
            }
            .buttonStyle(RowButton())
            .accessibilityHint("Yoldaki durakları gösterir")
            Divider()
        }
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(Date().addingTimeInterval(nav.progress.remainingS).formatted(date: .omitted, time: .shortened)) varış")
                    .font(.title2.weight(.bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(DriverFormat.duration(minutes: max(1, Int((nav.progress.remainingS / 60).rounded())))) · \(DriverFormat.turnDistance(m: nav.progress.remainingM))")
                    .font(.body.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("Bitir") { model.stopDriving() }.buttonStyle(SecondaryButton()).frame(width: 110)
        }
    }

    @ViewBuilder private var arrived: some View {
        Text(model.destination?.title ?? "").font(.title2.weight(.bold)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
        if let next = model.afterStop {
            Button("Yola devam et: \(next.title)") { model.drive(to: next, thenContinue: false) }.buttonStyle(PrimaryButton()).lineLimit(1)
            Button("Bitir") { model.closeRoute() }.buttonStyle(SecondaryButton())
        } else {
            Button("Tamam") { model.closeRoute() }.buttonStyle(PrimaryButton())
        }
    }
}

/// Sürücünün haritadaki oku. Harita gidiş yönüne döndüğü için hep yukarı bakar.
private struct Puck: View {
    var body: some View {
        Image(systemName: "location.north.fill").font(.system(size: 30, weight: .bold)).foregroundStyle(Design.signColor)
            .frame(width: 58, height: 58).background(.white, in: Circle())
            .overlay { Circle().strokeBorder(Design.signColor, lineWidth: 4) }
            .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
            .accessibilityHidden(true)
    }
}

/// Yolda ilerideki duraklar; birine uğrayınca asıl yere sonra devam edilir.
private struct StopsAhead: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let stops: [(stop: Stop, km: Double)]
    @State private var filter: String?

    var body: some View {
        let all = stops
        let shown = all.filter { filter == nil || $0.stop.categories.contains(filter!) }
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    FilterBar(selection: $filter, categories: FacilityCategory.order.filter { c in all.contains { $0.stop.categories.contains(c) } })
                    LazyVStack(spacing: 10) {
                        ForEach(shown, id: \.stop.id) { item in
                            HStack(spacing: 12) {
                                SignPlate(category: filter ?? item.stop.mainCategory, size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.stop.title).font(.headline).lineLimit(2)
                                    Text(DriverFormat.ahead(km: item.km)).font(.body).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Button("Uğra") {
                                    dismiss()
                                    model.drive(to: Place(facility: item.stop.main.asMapFacility), thenContinue: true)
                                }
                                .buttonStyle(PrimaryButton()).frame(width: 92).accessibilityLabel("Uğra: \(item.stop.title)")
                            }
                            .padding(14).panel()
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.vertical, 12)
            }
            .background(Design.page)
            .navigationTitle("Yoldaki duraklar").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}
