import SwiftUI

/// Rota özeti ve yol üstündeki duraklar.
/// Hedef kullanıcı: telefonla az uğraşmış TIR şoförü. Kural: büyük yazı, kısa cümle, teknik terim yok.
struct RoutePanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.isPlanning {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.large)
                    Text("Yol hesaplanıyor…").font(.title3.weight(.semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            } else if let error = model.errorMessage {
                ErrorBox(message: error)
            } else if let plan = model.plan {
                Header(plan: plan)
                StopList(stops: plan.stops)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, 10)
    }
}

private struct Header: View {
    @Environment(AppModel.self) private var model
    let plan: RoutePlan

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(DriverFormat.duration(minutes: plan.route.durationMin))
                    .font(.largeTitle.weight(.bold))
                Text(DriverFormat.distance(km: plan.route.lengthKm))
                    .font(.title3).foregroundStyle(.secondary)
                if plan.route.hasToll { Note(text: "Ücretli yol var", symbol: "turkishlirasign.circle.fill", color: .orange) }
                if plan.route.hasFerry { Note(text: "Feribot var", symbol: "ferry.fill", color: .blue) }
                if !plan.appliedRestrictions.isEmpty {
                    Note(text: "Aracınıza uymayan yollardan kaçınıldı", symbol: "checkmark.shield.fill", color: .green)
                }
            }
            Spacer()
            Button { model.clearRoute() } label: {
                Image(systemName: "xmark")
                    .font(.title2.weight(.bold))
                    .frame(width: 60, height: 60)
                    .background(.thinMaterial, in: Circle())
            }
            .accessibilityLabel("Rotayı kapat")
        }
    }
}

private struct Note: View {
    let text: String, symbol: String, color: Color
    var body: some View {
        Label { Text(text) } icon: { Image(systemName: symbol).foregroundStyle(color) }
            .font(.body.weight(.semibold))
    }
}

private struct StopList: View {
    let stops: [Stop]

    var body: some View {
        if stops.isEmpty {
            Text("Bu yolda yakın durak bulunamadı.")
                .font(.body).foregroundStyle(.secondary)
        } else {
            Text("Yol üstündeki duraklar")
                .font(.headline)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(stops) { stop in
                        StopRow(stop: stop)
                        Divider()
                    }
                }
            }
            .frame(maxHeight: 260)
        }
    }
}

private struct StopRow: View {
    let stop: Stop

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: FacilityCategory.symbol(stop.mainCategory))
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(CategoryColor.color(stop.mainCategory), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(stop.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                if stop.services != stop.title {
                    Text(stop.services).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(DriverFormat.ahead(km: stop.kmAlongRoute)).font(.title3.weight(.bold))
                if stop.onRoute {
                    Text("Yol üstünde").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                } else if let km = stop.detourKm {
                    Text("+\(DriverFormat.distance(km: km)) sapma").font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 68)
        .accessibilityElement(children: .combine)
    }
}

private struct ErrorBox: View {
    @Environment(AppModel.self) private var model
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label { Text(message).font(.title3) } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            HStack(spacing: 12) {
                Button { Task { await model.planRoute() } } label: {
                    Text("Tekrar dene").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.borderedProminent)
                Button { model.clearRoute() } label: {
                    Text("Kapat").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

enum CategoryColor {
    static func color(_ c: String) -> Color { Color(uiColor: uiColor(c)) }
    static func uiColor(_ c: String) -> UIColor {
        switch c {
        case "akaryakit": .systemRed
        case "dinlenme_tesisi": .systemGreen
        case "mola_alani": .systemTeal
        case "tir_parki": .systemBlue
        default: .systemGray
        }
    }
}
