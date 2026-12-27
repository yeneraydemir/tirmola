import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AccountModel.self) private var account
    @Environment(\.dismiss) private var dismiss
    @AppStorage("introVersionSeen") private var introVersionSeen = 0
    let lastStyleLoadMs: Int?

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    VehicleRows(vehicle: $model.vehicle)
                    Toggle("Tehlikeli madde taşıyorum (ADR)", isOn: $model.vehicle.hazmat).frame(minHeight: 44)
                } header: { Text("Aracım") } footer: {
                    Text("Bu ölçülere uymadığı bilinen köprü, tünel ve yollardan kaçınılır. Yoldaki levhalar her zaman önceliklidir.")
                }

                Section {
                    Toggle("Ücretli yollara girme", isOn: $model.avoidTolls).frame(minHeight: 44)
                } header: { Text("Yol") } footer: { Text("Otoyol ve köprü ücreti ödenmez, yol uzayabilir.") }

                Section("Hesap") {
                    if let member = account.member {
                        NavigationLink { AccountView() } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(member.name).font(.headline)
                                Text(member.email).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 48)
                        }
                    } else {
                        Button("Giriş yap veya üye ol") { dismiss(); account.askLater(.account) }.frame(minHeight: 44)
                    }
                }

                Section {
                    Button("Tanıtımı yeniden göster") { dismiss(); introVersionSeen = 0 }
                    NavigationLink("Prototip ayarları") { DebugPanel(lastStyleLoadMs: lastStyleLoadMs, styleError: nil) }
                } header: { Text("Uygulama") } footer: { Text("Harita verisi © OpenStreetMap katkıda bulunanlar") }
            }
            .navigationTitle("Ayarlar").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
        }
    }
}

private struct AccountView: View {
    @Environment(AccountModel.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
        Form {
            if let member = account.member {
                Section { LabeledContent("Ad", value: member.name); LabeledContent("E-posta", value: member.email) }
            }
            Section { Button("Çıkış yap") { account.logout(); dismiss() } }
            Section {
                Button("Hesabımı sil", role: .destructive) { confirmDelete = true }.disabled(account.isBusy)
            } footer: {
                if let error = account.errorMessage { Text(error).foregroundStyle(.red) }
                else { Text("Adınız, e-postanız ve kaydettiğiniz duraklar kalıcı olarak silinir.") }
            }
        }
        .navigationTitle("Hesap").navigationBarTitleDisplayMode(.inline)
        .alert("Hesabınız silinsin mi?", isPresented: $confirmDelete) {
            Button("Hesabı sil", role: .destructive) { Task { if await account.deleteAccount() { dismiss() } } }
            Button("Vazgeç", role: .cancel) {}
        } message: { Text("Bu işlem geri alınamaz.") }
    }
}

/// Yükseklik, ağırlık, uzunluk. Tanıtımda ve ayarlarda aynı satırlar.
struct VehicleRows: View {
    @Binding var vehicle: VehicleProfile
    var body: some View {
        NumberRow(title: "Yükseklik", value: $vehicle.height, unit: "m", step: 0.1, range: 2.5...4.8, digits: 1)
        NumberRow(title: "Ağırlık", value: $vehicle.weight, unit: "ton", step: 1, range: 3.5...60, digits: 0)
        NumberRow(title: "Uzunluk", value: $vehicle.length, unit: "m", step: 0.5, range: 5...25, digits: 1)
    }
}

private struct NumberRow: View {
    let title: String
    @Binding var value: Double
    let unit: String, step: Double, range: ClosedRange<Double>, digits: Int

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(title).lineLimit(1); Spacer(minLength: 12); controls }
            VStack(alignment: .leading) { Text(title); controls }
        }
        .font(.body).frame(minHeight: 62)
        .accessibilityElement()
        .accessibilityLabel(title).accessibilityValue(text)
        .accessibilityAdjustableAction { change($0 == .increment ? step : -step) }
    }

    private var text: String { "\(value.formatted(.number.precision(.fractionLength(digits)))) \(unit)" }

    private var controls: some View {
        HStack(spacing: 4) {
            button("minus", -step).disabled(value <= range.lowerBound)
            Text(text).font(.body.weight(.semibold).monospacedDigit()).frame(minWidth: 72)
            button("plus", step).disabled(value >= range.upperBound)
        }
        .fixedSize()
    }

    private func button(_ symbol: String, _ delta: Double) -> some View {
        Button { change(delta) } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 46, height: 46)
                .background(Color(uiColor: .secondarySystemFill), in: Circle())
        }
        .buttonStyle(.borderless)
    }

    private func change(_ delta: Double) {
        let p = pow(10, Double(digits))
        value = min(range.upperBound, max(range.lowerBound, ((value + delta) * p).rounded() / p))
    }
}
