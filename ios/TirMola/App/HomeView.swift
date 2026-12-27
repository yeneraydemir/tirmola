import SwiftUI

/// Ana sayfa: nereye gidileceğini yaz ya da en yakın durağı bul. Harita bilmek gerekmez.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(AccountModel.self) private var account

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.homePath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Nereye gidiyorsunuz?").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                        searchField
                        OriginNotice()
                        OfflineNotice(mode: model.mapMode)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        heading("En yakını bul")
                        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                            GridRow { tile("tir_parki"); tile("dinlenme_tesisi") }
                            GridRow { tile("akaryakit"); tile("mola_alani") }
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        heading("Yerlerim")
                        places
                    }
                }
                .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 32)
            }
            .background(Design.page)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: AppModel.HomePage.self) { page in
                switch page {
                case .nearby(let category): NearbyView(category: category)
                case .saved: SavedStopsView()
                }
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
    }

    private var searchField: some View {
        Button { model.searching = .destination } label: {
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass").font(.title3.weight(.bold))
                Text("Yer adı yazın").font(.title3.weight(.semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20).frame(minHeight: 66)
            .background(Design.signColor, in: RoundedRectangle(cornerRadius: Design.radius, style: .continuous))
        }
        .buttonStyle(RowButton())
    }

    private func tile(_ category: String) -> some View {
        Button { model.homePath = [.nearby(category)] } label: {
            VStack(alignment: .leading, spacing: 14) {
                SignPlate(category: category, size: 52)
                Text(FacilityCategory.title(category)).font(.headline).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16).panel()
        }
        .buttonStyle(RowButton())
        .accessibilityLabel("En yakın \(FacilityCategory.title(category))")
    }

    private var places: some View {
        VStack(spacing: 0) {
            Button { if account.requireMember(for: .openSaved) { model.homePath = [.saved] } } label: {
                PlaceRow(symbol: "bookmark.fill", title: "Kayıtlı duraklarım",
                         detail: account.saved.isEmpty ? nil : "\(account.saved.count) durak")
            }
            ForEach(model.search.recent.prefix(4)) { hit in
                Divider().padding(.leading, 56)
                Button { model.go(to: hit.place) } label: { PlaceRow(symbol: "clock", title: hit.name, detail: hit.subtitle) }
            }
        }
        .buttonStyle(RowButton()).panel()
    }
}

private struct PlaceRow: View {
    let symbol: String, title: String, detail: String?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.accentColor).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 64)
    }
}

/// Konum bilinmiyorsa nedenini söyler ve çıkış yerini yazdırır; elle seçildiyse onu gösterir.
struct OriginNotice: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let origin = model.origin {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Çıkış yeri").font(.subheadline).foregroundStyle(.secondary)
                    Text(origin.title).font(.headline).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button("Değiştir") { model.searching = .origin }.font(.body.weight(.semibold)).frame(minHeight: 44)
            }
            .padding(.horizontal, 16).padding(.vertical, 10).panel()
        } else if let problem = model.startProblem {
            VStack(alignment: .leading, spacing: 4) {
                Text(problem.title).font(.headline)
                Text(problem.text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 24) {
                    Button("Çıkış yerini yaz") { model.searching = .origin }
                    if model.location.denied {
                        Button("Konumu aç") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                    }
                }
                .font(.body.weight(.semibold)).frame(minHeight: 44)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4).panel()
        }
    }
}
