import CoreLocation
import SwiftUI

/// Yakındaki durak; süre yalnızca sunucu yolu hesaplayabildiyse vardır.
struct NearbyStop: Identifiable, Equatable, Sendable {
    let facility: MapFacility
    let km: Double
    let minutes: Int?
    var id: Int { facility.id }

    /// Sunucuya ulaşılamazsa: telefondaki listeden kuş uçuşu en yakınlar.
    static func straight(from: CLLocationCoordinate2D, in all: [MapFacility], category: String) -> [NearbyStop] {
        let here = CLLocation(latitude: from.latitude, longitude: from.longitude)
        return all.filter { $0.category == category }
            .map { NearbyStop(facility: $0, km: here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lon)) / 1000, minutes: nil) }
            .sorted { $0.km < $1.km }.prefix(12).map { $0 }
    }
}

/// Seçilen türün en yakın durakları. Satıra dokununca yol açılır.
struct NearbyView: View {
    @Environment(AppModel.self) private var model
    let category: String
    @State private var stops: [NearbyStop]?
    @State private var attempt = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                OriginNotice()
                if model.start == nil {
                    if model.startProblem == nil { waiting("Konumunuz aranıyor…") }
                } else if let stops {
                    if stops.isEmpty {
                        Text("Yakınınızda kayıtlı \(FacilityCategory.title(category).lowercased(with: Locale(identifier: "tr_TR"))) yok.").font(.body).foregroundStyle(.secondary)
                        Button("Tekrar dene") { attempt += 1 }.buttonStyle(SecondaryButton())
                    } else {
                        Text(stops[0].minutes == nil ? "Sunucuya ulaşılamadı. Uzaklıklar kuş uçuşu, yol daha uzundur." : "Gitmek istediğinize dokunun.")
                            .font(.body).foregroundStyle(.secondary)
                        LazyVStack(spacing: 0) {
                            ForEach(stops) { stop in
                                Button { model.go(to: Place(facility: stop.facility)) } label: { row(stop) }.buttonStyle(RowButton())
                                if stop.id != stops.last?.id { Divider().padding(.leading, 16) }
                            }
                        }
                        .panel()
                    }
                } else {
                    waiting("Yakındaki duraklar aranıyor…")
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 32)
        }
        .background(Design.page)
        .navigationTitle(FacilityCategory.title(category)).navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Haritada gör") { model.filter = category; model.tab = .map; model.recenter(zoom: 9) }
            }
        }
        .task(id: "\(attempt)|\(model.start != nil)|\(model.origin?.id ?? "")") {
            guard let start = model.start else { return }
            stops = nil
            let found = await model.nearby(category, from: start)
            if !Task.isCancelled { stops = found }
        }
    }

    private func waiting(_ text: String) -> some View {
        HStack(spacing: 14) { ProgressView(); Text(text).font(.body).foregroundStyle(.secondary) }.padding(.vertical, 24)
    }

    private func row(_ stop: NearbyStop) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(stop.facility.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                if let area = stop.facility.area { Text(area).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(DriverFormat.distance(km: stop.km)).font(.title3.weight(.bold).monospacedDigit())
                if let m = stop.minutes { Text(DriverFormat.duration(minutes: m)).font(.subheadline).foregroundStyle(.secondary) }
            }
            .fixedSize()
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 72)
        .accessibilityElement(children: .combine)
    }
}

/// Üyenin kaydettiği duraklar.
struct SavedStopsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AccountModel.self) private var account

    var body: some View {
        Group {
            if account.saved.isEmpty {
                ContentUnavailableView("Henüz kayıtlı durak yok", systemImage: "bookmark",
                                       description: Text("Bir durağın yolunu açın ve Kaydet'e dokunun."))
            } else {
                List {
                    ForEach(account.saved) { f in
                        Button { model.go(to: Place(facility: f)) } label: {
                            HStack(spacing: 14) {
                                SignPlate(category: f.category)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.title).font(.headline).foregroundStyle(Color(uiColor: .label))
                                    if let d = model.detail(of: f) { Text(d).font(.subheadline).foregroundStyle(Color(uiColor: .secondaryLabel)) }
                                }
                            }
                            .frame(minHeight: 56)
                        }
                        .listRowBackground(Design.card)
                    }
                    .onDelete { offsets in for f in offsets.map({ account.saved[$0] }) { account.toggleSaved(f) } }
                }
                .scrollContentBackground(.hidden)
                .toolbar { EditButton() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Design.page)
        .navigationTitle("Kayıtlı duraklarım").navigationBarTitleDisplayMode(.inline)
    }
}
