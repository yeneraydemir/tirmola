import SwiftUI

/// Rota özeti ve yol üstündeki duraklar. Büyük yazı, kısa cümle, teknik terim yok.
struct RoutePanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.isPlanning {
                HStack(spacing: 14) {
                    ProgressView()
                    Text("Aracınıza uygun yol aranıyor…").font(.headline)
                    Spacer()
                    CloseButton(label: "Vazgeç") { model.clearRoute() }
                }
            } else if let error = model.errorMessage {
                ErrorBox(message: error)
            } else if let plan = model.plan {
                Header(plan: plan)
                StopList(stops: plan.stops)
            }
        }
        .card()
    }
}

private struct Header: View {
    @Environment(AppModel.self) private var model
    let plan: RoutePlan

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    if let name = model.destinationName { Text(name).font(.headline).lineLimit(1) }
                    Text(DriverFormat.duration(minutes: plan.route.durationMin)).font(.title.weight(.bold))
                    Text("\(DriverFormat.distance(km: plan.route.lengthKm)) · varış \(plan.arrival.formatted(date: .omitted, time: .shortened))")
                        .font(.body).foregroundStyle(.secondary)
                }
                Spacer()
                CloseButton(label: "Rotayı kapat") { model.clearRoute() }
            }
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(notes, id: \.0) { text, symbol in
                        Label { Text(text) } icon: { Image(systemName: symbol).foregroundStyle(.secondary) }.font(.subheadline.weight(.medium))
                    }
                }
            }
        }
    }

    private var notes: [(String, String)] {
        var n: [(String, String)] = []
        if plan.route.hasToll { n.append(("Ücretli yol var", "turkishlirasign.circle")) }
        if plan.route.hasFerry { n.append(("Feribot var", "ferry")) }
        if !plan.appliedRestrictions.isEmpty { n.append(("Aracınıza uymayan yollardan kaçınıldı", "checkmark.shield")) }
        return n
    }
}

private struct StopList: View {
    @Environment(AppModel.self) private var model
    let stops: [Stop]

    var body: some View {
        Divider().padding(.horizontal, -20)
        if stops.isEmpty {
            Text("Bu yolun üstünde kayıtlı durak yok.").font(.body).foregroundStyle(.secondary)
        } else {
            Text("Yol üstündeki duraklar").font(.headline)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(stops) { stop in
                        Button { model.select(facility: stop.main.asMapFacility, focus: false) } label: { StopRow(stop: stop) }
                            .buttonStyle(.plain)
                        if stop.id != stops.last?.id { Divider().padding(.leading, 58) }
                    }
                }
            }
            .frame(maxHeight: 236)
            .padding(.bottom, -12)
        }
    }
}

private struct StopRow: View {
    let stop: Stop

    var body: some View {
        HStack(spacing: 14) {
            CategoryIcon(category: stop.mainCategory)
            VStack(alignment: .leading, spacing: 2) {
                Text(stop.title).font(.headline).lineLimit(2)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(DriverFormat.aheadShort(km: stop.kmAlongRoute)).font(.headline.monospacedDigit())
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stop.title), \(DriverFormat.ahead(km: stop.kmAlongRoute)), \(subtitle)")
        .accessibilityAddTraits(.isButton)
    }

    private var subtitle: String {
        var parts = stop.services == stop.title ? [] : [stop.services]
        if stop.onRoute { parts.append("yol üstünde") } else if let km = stop.detourKm { parts.append("yolu \(DriverFormat.distance(km: km)) uzatır") }
        let s = parts.joined(separator: " · ")
        return s.prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + s.dropFirst()
    }
}

private struct ErrorBox: View {
    @Environment(AppModel.self) private var model
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Yol bulunamadı").font(.title3.weight(.bold))
                Text(message).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button("Tekrar dene") { model.replanIfNeeded() }.buttonStyle(PrimaryButton())
                Button("Kapat") { model.clearRoute() }.buttonStyle(SecondaryButton())
            }
        }
    }
}
