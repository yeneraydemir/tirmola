import SwiftUI

/// Yol ekranı: üstte harita, altında süre, uzaklık, varış saati ve yol boyunca sırayla duraklar.
struct RouteScreen: View {
    @Environment(AppModel.self) private var model
    @State private var openStop: Int?
    @State private var focus: AppModel.Focus?
    @State private var filter: String?

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                map.frame(height: max(240, geo.size.height * 0.36))
                ScrollViewReader { scroll in
                    ScrollView { content.padding(.bottom, 32) }
                        .onChange(of: openStop) { _, id in if let id { withAnimation { scroll.scrollTo(id, anchor: .center) } } }
                }
                .background(Design.page)
            }
        }
        .background(Design.page)
        .ignoresSafeArea(edges: .top)
        .safeAreaInset(edge: .bottom, spacing: 0) { if model.plan != nil, !model.isPlanning { startBar } }
        .onChange(of: model.start != nil) { _, known in if known, model.plan == nil, !model.isPlanning { model.replan() } }
        .onChange(of: model.isPlanning) { openStop = nil; focus = nil; filter = nil } // yeni yolda aynı tür olmayabilir
        .onChange(of: filter) { open(nil) }
    }

    /// Yolun tek ana düğmesi, hep görünür.
    private var startBar: some View {
        VStack(spacing: 6) {
            if model.canUseLocation {
                Button { model.startDriving() } label: {
                    Label(model.isAtOrigin ? "Yola çık" : "Bulunduğum yerden yola çık", systemImage: "location.north.fill")
                }
                .buttonStyle(PrimaryButton())
                Text("Yoldaki levhalar her zaman önceliklidir.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Sesli yol tarifi için konumunuz gerekir.").font(.body).foregroundStyle(.secondary)
                if model.location.denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Konumu aç", destination: url).font(.body.weight(.semibold)).frame(minHeight: 44)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 4)
        .background(.bar)
    }

    private var map: some View {
        MapCanvas(
            plan: model.plan, stops: shownStops, markers: markers, selectedID: selectedFacility, focus: focus ?? waitingFocus,
            routePadding: UIEdgeInsets(top: 116, left: 44, bottom: 36, right: 44),
            onTap: { _ in open(nil) },
            onSelect: { id in open(allStops.first { $0.main.id == id }) }
        )
        .overlay(alignment: .topLeading) {
            Button { model.closeRoute() } label: {
                Label("Geri", systemImage: "chevron.left").font(.body.weight(.semibold))
                    .padding(.horizontal, 18).frame(minHeight: 48).contentShape(Capsule())
            }
            .floatingControl().padding(.leading, 16).padding(.top, 62)
        }
        .overlay(alignment: .bottomTrailing) { MapCredit().padding(8) }
    }

    /// Yol çizilene kadar harita varış yerini gösterir.
    private var waitingFocus: AppModel.Focus? {
        guard model.plan == nil, let to = model.destination else { return nil }
        return AppModel.Focus(number: -1, coordinate: to.coordinate, zoom: 9)
    }

    private var markers: [MapView.Marker] {
        var list: [MapView.Marker] = []
        if let o = model.origin { list.append(.init(coordinate: o.coordinate, title: "Çıkış")) }
        if let d = model.destination { list.append(.init(coordinate: d.coordinate, title: "Varış")) }
        return list
    }

    private var selectedFacility: Int? { openStop.flatMap { id in allStops.first { $0.id == id }?.main.id } }

    /// Varış yeri bir duraksa kendi yolunda ayrıca listelenmez.
    private var allStops: [Stop] {
        let end = model.destination?.facility?.id
        return (model.plan?.stops ?? []).filter { stop in !stop.facilities.contains { $0.id == end } }
    }
    private var shownStops: [Stop] { filter.map { f in allStops.filter { $0.categories.contains(f) } } ?? allStops }

    private func open(_ stop: Stop?) {
        withAnimation(.snappy(duration: 0.25)) { openStop = stop?.id }
        focus = stop.map { AppModel.Focus(number: (focus?.number ?? 0) + 1, coordinate: $0.coordinate, zoom: 13) }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if model.start == nil {
                if model.startProblem == nil { waiting("Konumunuz aranıyor…") }
                Button("Çıkış yerini yaz") { model.searching = .origin }.buttonStyle(PrimaryButton())
            } else if model.isPlanning {
                waiting("Aracınıza uygun yol aranıyor…")
            } else if let error = model.errorMessage {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Yol bulunamadı").font(.title3.weight(.bold))
                    Text(error).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                tollToggle
                Button("Tekrar dene") { model.replan() }.buttonStyle(PrimaryButton())
            } else if let plan = model.plan {
                Numbers(plan: plan)
                tollToggle
                ForEach(notes(plan), id: \.self) { Text($0).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
        .padding(.horizontal, 20).padding(.top, 16)
        if let plan = model.plan, !model.isPlanning { stops(plan) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Text(model.destination?.title ?? "").font(.title2.weight(.bold)).lineLimit(2).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let f = model.destination?.facility {
                    SaveButton(facility: f).font(.body.weight(.semibold)).frame(minHeight: 34)
                }
            }
            if let f = model.destination?.facility, let detail = model.detail(of: f) {
                Text(detail).font(.body).foregroundStyle(.secondary).lineLimit(1)
            }
            if let start = model.start {
                HStack(spacing: 6) {
                    Text("Çıkış: \(model.origin?.title ?? "bulunduğunuz yer")").foregroundStyle(.secondary).lineLimit(1)
                    Button("Değiştir") { model.searching = .origin }.fontWeight(.semibold).frame(minHeight: 44)
                }
                .font(.body).id(start.latitude)
            } else if let problem = model.startProblem {
                Text("\(problem.title). \(problem.text)").font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var tollToggle: some View {
        BigToggle(title: "Ücretli yoldan kaçın",
                  detail: model.plan.map { $0.route.hasToll ? "Bu yolda ücretli geçiş var." : "Bu yolda ücretli geçiş yok." },
                  isOn: model.avoidTolls) { model.avoidTolls.toggle(); model.replan() }
            .padding(.horizontal, 16).padding(.vertical, 12).panel()
    }

    private func notes(_ plan: RoutePlan) -> [String] {
        var n: [String] = []
        if plan.route.hasFerry { n.append("Bu yolda feribot var.") }
        if !plan.appliedRestrictions.isEmpty { n.append("Aracınıza uymayan yollardan kaçınıldı.") }
        return n
    }

    private func waiting(_ text: String) -> some View {
        HStack(spacing: 14) { ProgressView(); Text(text).font(.headline) }.padding(.vertical, 16)
    }

    @ViewBuilder private func stops(_ plan: RoutePlan) -> some View {
        let all = allStops
        VStack(alignment: .leading, spacing: 12) {
            Text("Yol üstündeki duraklar").font(.title2.weight(.bold)).padding(.horizontal, 20).accessibilityAddTraits(.isHeader)
            if all.isEmpty {
                Text("Bu yolun üstünde kayıtlı durak yok.").font(.body).foregroundStyle(.secondary).padding(.horizontal, 20)
            } else {
                let present = FacilityCategory.order.filter { c in all.contains { $0.categories.contains(c) } }
                if present.count > 1 { FilterBar(selection: $filter, categories: present) }
                LazyVStack(spacing: 0) {
                    RoadRow(km: nil, end: .top) { roadEnd("circle.fill") } label: { Text("Çıkış").font(.headline) }
                    ForEach(shownStops) { stop in
                        StopRow(stop: stop, category: filter, isOpen: openStop == stop.id) { open(openStop == stop.id ? nil : stop) }.id(stop.id)
                    }
                    RoadRow(km: plan.route.lengthKm, end: .bottom) { roadEnd("flag.checkered") } label: {
                        Text(model.destination?.title ?? "Varış").font(.headline).lineLimit(2)
                    }
                }
                .padding(.vertical, 6).panel().padding(.horizontal, 20)
            }
        }
        .padding(.top, 22)
    }

    private func roadEnd(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
            .frame(width: 32, height: 32).background(Design.signColor, in: Circle()).accessibilityHidden(true)
    }
}

/// Süre, uzaklık ve varış saati yan yana.
private struct Numbers: View {
    let plan: RoutePlan
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                item(DriverFormat.duration(minutes: plan.route.durationMin), "süre"); Spacer(minLength: 12)
                item(DriverFormat.distance(km: plan.route.lengthKm), "yol"); Spacer(minLength: 12)
                item(plan.arrival.formatted(date: .omitted, time: .shortened), arrivalLabel)
            }
            VStack(alignment: .leading, spacing: 8) {
                item(DriverFormat.duration(minutes: plan.route.durationMin), "süre")
                item(DriverFormat.distance(km: plan.route.lengthKm), "yol")
                item(plan.arrival.formatted(date: .omitted, time: .shortened), arrivalLabel)
            }
        }
    }
    private var arrivalLabel: String { Calendar.current.isDateInToday(plan.arrival) ? "varış" : "yarın varış" }
    private func item(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title.weight(.bold).monospacedDigit()).lineLimit(1).fixedSize()
            Text(label).font(.body).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Yol çizgisi üstünde bir satır: solda kaçıncı kilometre, ortada levha, sağda ad.
private struct RoadRow<Plate: View, Name: View>: View {
    enum End { case top, bottom }
    let km: Double?
    var end: End?
    @ViewBuilder let plate: Plate
    @ViewBuilder let label: Name

    var body: some View {
        HStack(spacing: 12) {
            Text(km.map(DriverFormat.aheadShort) ?? "").font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: 62, alignment: .trailing)
            plate.frame(width: 40)
            label
            Spacer(minLength: 0)
        }
        .padding(.leading, 8).padding(.trailing, 14).padding(.vertical, 10).frame(minHeight: 66)
        .background(alignment: .leading) {
            // Yol: satırdan satıra kesintisiz; uçlarda yarım.
            GeometryReader { geo in
                Rectangle().fill(Design.signColor.opacity(0.35))
                    .frame(width: 5, height: end == nil ? geo.size.height : geo.size.height / 2)
                    .offset(x: 8 + 62 + 12 + 20 - 2.5, y: end == .top ? geo.size.height / 2 : 0)
            }
        }
    }
}

private struct StopRow: View {
    @Environment(AppModel.self) private var model
    let stop: Stop, category: String?, isOpen: Bool
    let onTap: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onTap) {
                RoadRow(km: stop.kmAlongRoute) { SignPlate(category: category ?? stop.mainCategory, size: 40) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stop.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                        if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                    }
                }
            }
            .buttonStyle(RowButton())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(stop.title), \(DriverFormat.ahead(km: stop.kmAlongRoute)), \(subtitle ?? "")")
            .accessibilityAddTraits(.isButton)
            if isOpen {
                HStack(spacing: 10) {
                    Button("Buraya git") { model.go(to: Place(facility: stop.main.asMapFacility)) }.buttonStyle(PrimaryButton())
                    SaveButton(facility: stop.main.asMapFacility).buttonStyle(SecondaryButton())
                }
                .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 14)
            }
        }
        .background(isOpen ? Design.signColor.opacity(0.08) : .clear)
    }

    /// "TIR parkı · Akaryakıt" ya da adsız durakta yalnızca ilçesi; sapma varsa kaç km uzattığı.
    private var subtitle: String? {
        var parts: [String] = []
        if stop.services != stop.title { parts.append(stop.services) }
        else if let area = model.facilities.first(where: { $0.id == stop.main.id })?.area?.split(separator: ",").first { parts.append(String(area)) }
        if !stop.onRoute, let km = stop.detourKm { parts.append("yolu \(DriverFormat.distance(km: km)) uzatır") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
