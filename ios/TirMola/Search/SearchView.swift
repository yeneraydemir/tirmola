import CoreLocation
import SwiftUI

/// Sunucunun bulduğu yer. Son aramalar için telefonda da saklanır.
struct SearchHit: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let kind: String
    let context: String
    let lat: Double
    let lon: Double
    let facilityId: Int?

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    var facility: MapFacility? { facilityId.map { MapFacility(id: $0, name: name, category: kind, area: context.isEmpty ? nil : context, lon: lon, lat: lat) } }
    var place: Place { Place(coordinate: coordinate, facility: facility, name: name, note: subtitle) }

    var kindTitle: String {
        switch kind {
        case "il": "İl merkezi"
        case "ilce": "İlçe"
        case "mahalle": "Mahalle"
        case "koy": "Köy"
        case "sanayi": "Sanayi bölgesi"
        case "isletme": "İşletme"
        case "liman": "Liman"
        case "iskele": "İskele"
        case "sinir_kapisi": "Sınır kapısı"
        default: FacilityCategory.title(kind)
        }
    }
    var symbol: String {
        switch kind {
        case "il", "ilce": "building.2.fill"
        case "mahalle", "koy": "house.fill"
        case "sanayi", "isletme": "shippingbox.fill"
        case "liman", "iskele": "ferry.fill"
        case "sinir_kapisi": "flag.fill"
        default: FacilityCategory.symbol(kind)
        }
    }
    var subtitle: String { context.isEmpty ? kindTitle : "\(kindTitle) · \(context)" }
}

@Observable @MainActor
final class SearchModel {
    enum State: Equatable { case idle, searching, results([SearchHit]), nothing, failed }

    private(set) var state: State = .idle
    private(set) var recent: [SearchHit]
    @ObservationIgnored private let base: URL
    @ObservationIgnored private let store: UserDefaults
    private static let key = "recentSearches"

    init(base: URL, store: UserDefaults = .standard) {
        self.base = base
        self.store = store
        recent = store.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([SearchHit].self, from: $0) } ?? []
    }

    /// Her tuşta çağrılır; önceki istek SwiftUI tarafından iptal edilir. Yazarken eski sonuçlar ekranda kalır.
    func search(_ text: String, near: CLLocationCoordinate2D?) async {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { state = .idle; return }
        if case .results = state {} else { state = .searching }
        try? await Task.sleep(for: .milliseconds(220))
        guard !Task.isCancelled else { return }
        struct Point: Encodable { let lat: Double; let lon: Double }
        struct Body: Encodable { let q: String; let near: Point? }
        var request = URLRequest(url: base.appendingPathComponent("v1/search"), timeoutInterval: 10)
        request.httpMethod = "POST"
        request.httpBody = try? JSONEncoder().encode(Body(q: q, near: near.map { Point(lat: $0.latitude, lon: $0.longitude) }))
        let reply = try? await URLSession.shared.data(for: request)
        guard !Task.isCancelled else { return }
        guard let (data, response) = reply, (response as? HTTPURLResponse)?.statusCode == 200,
              let hits = try? JSONDecoder().decode([SearchHit].self, from: data) else { state = .failed; return }
        state = hits.isEmpty ? .nothing : .results(hits)
    }

    func reset() { state = .idle }

    func remember(_ hit: SearchHit) {
        recent = Array(([hit] + recent.filter { $0.id != hit.id }).prefix(8))
        store.set(try? JSONEncoder().encode(recent), forKey: Self.key)
    }

    func clearRecent() {
        recent = []
        store.removeObject(forKey: Self.key)
    }
}

/// Yaz, dokun: gidilecek yerse yol hemen açılır. Boşken son aramalar.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let purpose: Purpose
    enum Purpose: String, Identifiable { case destination, origin; var id: String { rawValue } }
    @State private var text = ""
    @State private var attempt = 0
    @FocusState private var focused: Bool

    private var search: SearchModel { model.search }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField(purpose == .origin ? "Nereden çıkıyorsunuz?" : "Nereye gidiyorsunuz?", text: $text)
                        .focused($focused).autocorrectionDisabled().submitLabel(.search)
                        .onSubmit { if case .results(let hits) = search.state, let first = hits.first { choose(first) } }
                    if !text.isEmpty {
                        Button { text = ""; focused = true } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Color(uiColor: .tertiaryLabel)).frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain).accessibilityLabel("Yazıyı sil")
                    }
                }
                .font(.title3).padding(.leading, 16).padding(.trailing, 4).frame(minHeight: 58)
                .background(Design.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle()).onTapGesture { focused = true }
                Button("Vazgeç") { dismiss() }.font(.body).frame(minWidth: 72, minHeight: 48)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.top, 20).padding(.bottom, 10)
            content
        }
        .background(Design.page)
        .task(id: "\(attempt)|\(text)") { await search.search(text, near: model.start) }
        .onAppear { search.reset(); focused = true }
    }

    @ViewBuilder private var content: some View {
        switch search.state {
        case .idle:
            List {
                if purpose == .origin, model.canUseLocation {
                    Button { model.setOrigin(nil); dismiss() } label: {
                        Label("Bulunduğum yer", systemImage: "location.fill").font(.headline).frame(minHeight: 56)
                    }
                    .listRowBackground(Design.page)
                }
                if !search.recent.isEmpty {
                    Section {
                        ForEach(search.recent) { row($0, recent: true) }
                    } header: {
                        HStack {
                            Text("Son aramalar")
                            Spacer()
                            Button("Temizle") { withAnimation { search.clearRecent() } }.font(.subheadline)
                        }
                    }
                } else {
                    Text("İlçe, mahalle, sanayi bölgesi, liman ya da tesis adı yazın.\nÖrneğin: Gebze, Hadımköy, Ambarlı limanı")
                        .font(.body).foregroundStyle(.secondary).listRowSeparator(.hidden).listRowBackground(Design.page)
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
        case .searching:
            ProgressView().frame(maxWidth: .infinity).padding(.top, 48)
            Spacer()
        case .results(let hits):
            List(hits) { row($0, recent: false) }.listStyle(.plain).scrollContentBackground(.hidden).scrollDismissesKeyboard(.immediately)
        case .nothing:
            message("Bulunamadı", "Farklı yazmayı deneyin. Şimdilik yalnızca Marmara bölgesi var.")
        case .failed:
            message("Arama yapılamadı", "İnternet bağlantınızı kontrol edin.") {
                Button("Tekrar dene") { attempt += 1 }.buttonStyle(SecondaryButton()).frame(maxWidth: 220)
            }
        }
    }

    private func message(_ title: String, _ text: String, @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.title3.weight(.bold))
            Text(text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            action().padding(.top, 10)
            Spacer()
        }
        .padding(.horizontal, 32).padding(.top, 48).frame(maxWidth: .infinity)
    }

    private func row(_ hit: SearchHit, recent: Bool) -> some View {
        Button { choose(hit) } label: {
            HStack(spacing: 14) {
                if hit.facilityId != nil { SignPlate(category: hit.kind, size: 40) } else {
                    Image(systemName: recent ? "clock" : hit.symbol).font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .secondaryLabel)).frame(width: 40, height: 40)
                        .background(Color(uiColor: .secondarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous)).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.name).font(.headline).lineLimit(2)
                    Text(hit.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
            }
            .frame(minHeight: 52).contentShape(Rectangle())
        }
        .buttonStyle(RowButton()).listRowBackground(Design.page)
        .accessibilityElement(children: .combine)
    }

    private func choose(_ hit: SearchHit) {
        if purpose == .origin { model.setOrigin(hit.place) } else { search.remember(hit); model.go(to: hit.place) }
        dismiss()
    }
}
