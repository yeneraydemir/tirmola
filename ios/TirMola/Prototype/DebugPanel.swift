import SwiftUI

/// Prototip ölçüm ve deneme paneli. Üretim uygulamasına girmez.
struct DebugPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
                Section("Harita kaynağı") {
                    LabeledContent("PMTiles", value: model.pmtilesURL.isFileURL ? "Yerel dosya" : "CDN (HTTP aralık)")
                    Text(model.pmtilesURL.absoluteString).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                    if let ms = model.lastStyleLoadMs { LabeledContent("Stil yükleme", value: "\(ms) ms") }
                    LabeledContent("Mod", value: modeTitle(model.mapMode))
                }

                Section("Yetki ve bağlantı") {
                    Toggle("Premium (deneme)", isOn: $model.isPremium)
                    Toggle("Çevrim dışı simülasyonu (bant ve kurallar)", isOn: $model.simulateOffline)
                    LabeledContent("Ağ", value: model.isOnline ? "Bağlı" : "Bağlı değil")
                    Text("Gerçek çevrim dışı testi: Mac'in Wi-Fi'ını kapatın. Simülasyon yalnızca arayüz kurallarını değiştirir; ağ istekleri yine gider.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Çevrim dışı paket (Premium)") {
                    OfflinePackRow()
                }

                Section("Rota üstü tesisler") {
                    Picker("Koridor", selection: $model.maxDistanceKm) {
                        ForEach([1, 5, 10, 20], id: \.self) { Text("\($0) km").tag($0) }
                    }
                    Picker("Sorgu", selection: $model.queryVariant) {
                        Text("Parçalı").tag("subdivided")
                        Text("Doğrudan").tag("naive")
                    }
                    if let t = model.plan?.timings {
                        ForEach(t.sorted(by: { $0.key < $1.key }), id: \.key) { LabeledContent($0.key, value: "\($0.value) ms") }
                    }
                    Button("Rotayı yeniden hesapla") { model.replan() }
                        .disabled(model.destination == nil)
                }

                Section("Tema") {
                    Picker("Tema", selection: $model.themeOverride) {
                        Text("Saate göre (06–20)").tag(MapTheme?.none)
                        ForEach(MapTheme.allCases, id: \.self) { Text($0.title).tag(MapTheme?.some($0)) }
                    }
                }

                Section("Sunucular") {
                    LabeledContent("API", value: model.apiBase.absoluteString)
                    LabeledContent("Tile", value: model.tileBase.absoluteString)
                }
        }
        .navigationTitle("Prototip")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func modeTitle(_ m: OfflinePolicy.MapMode) -> String {
        switch m {
        case .online: "Çevrim içi"
        case .offlinePack: "Çevrim dışı · paket"
        case .lastSeenOnly: "Çevrim dışı · son görülen bölge"
        }
    }
}

private struct OfflinePackRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let pack = model.offlinePack
        LabeledContent("Kullanılan alan", value: "\(pack.usedBytes.formatted(.byteCount(style: .file))) / \(OfflinePolicy.packBudgetBytes.formatted(.byteCount(style: .file)))")
        switch pack.state {
        case .idle, .failed:
            if case .failed(let message) = pack.state {
                Label(message, systemImage: "xmark.octagon").foregroundStyle(.red).font(.footnote)
            }
            Button("\(model.regionFile) indir") {
                Task { await pack.download(base: model.tileBase, file: model.regionFile) }
            }
        case .downloading(let p):
            ProgressView(value: p) { Text("İndiriliyor %\(Int(p * 100))") }
        case .verifying:
            HStack { ProgressView(); Text("SHA-256 doğrulanıyor…") }
        case .ready:
            if let size = pack.localSizeBytes {
                LabeledContent("Boyut", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
            }
            if let s = pack.lastDownloadSeconds {
                LabeledContent("İndirme + doğrulama", value: "\(Int(s)) sn")
            }
            Button("Paketi sil", role: .destructive) { pack.delete() }
        }
    }
}
