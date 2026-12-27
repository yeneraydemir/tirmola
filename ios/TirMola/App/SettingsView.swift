import SwiftUI

/// Sürücünün göreceği ayarlar: yalnızca aracı ve ücretli yol tercihi.
/// Prototip ölçümleri ayrı bir sayfada (üretimde kaldırılacak).
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(AccountModel.self) private var account
    let lastStyleLoadMs: Int?
    @State private var confirmDelete = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    NumberRow(title: "Yükseklik", value: $model.vehicle.height, unit: "m", step: 0.1, range: 2.5...4.8, digits: 1)
                    NumberRow(title: "Ağırlık", value: $model.vehicle.weight, unit: "ton", step: 1, range: 3.5...60, digits: 0)
                    NumberRow(title: "Uzunluk", value: $model.vehicle.length, unit: "m", step: 0.5, range: 5...25, digits: 1)
                    Toggle(isOn: $model.vehicle.hazmat) {
                        Text("Tehlikeli madde taşıyorum (ADR)").font(.title3)
                    }
                    .frame(minHeight: 56)
                } header: {
                    Text("Aracım").font(.headline)
                } footer: {
                    Text("Bu ölçülere uymayan köprü, tünel ve yollardan kaçınılır.").font(.body)
                }

                Section {
                    Toggle(isOn: $model.avoidTolls) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ücretli yollara girme").font(.title3)
                            Text("Otoyol ve köprü ücreti ödenmez, yol uzayabilir.").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: 64)
                } header: {
                    Text("Yol").font(.headline)
                }

                Section {
                    if let member = account.member {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(member.name).font(.title3.weight(.semibold))
                            Text(member.email).font(.body).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 56)
                    }
                    Button("Çıkış yap") { account.logout() }.font(.title3).frame(minHeight: 48)
                    Button("Hesabımı sil", role: .destructive) { confirmDelete = true }
                        .font(.title3).frame(minHeight: 48).disabled(account.isBusy)
                    if let error = account.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                } header: {
                    Text("Hesabım").font(.headline)
                }

                Section {
                    NavigationLink("Prototip ayarları") {
                        DebugPanel(lastStyleLoadMs: lastStyleLoadMs, styleError: nil)
                    }
                } footer: {
                    Text("Geliştirici için. Üretim sürümünde yer almaz.")
                }
            }
            .alert("Hesabınız silinsin mi?", isPresented: $confirmDelete) {
                Button("Hesabımı kalıcı olarak sil", role: .destructive) { Task { _ = await account.deleteAccount() } }
                Button("Vazgeç", role: .cancel) {}
            } message: {
                Text("Adınız ve e-postanız sunucudan silinir. Bu işlem geri alınamaz.")
            }
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tamam") { dismiss() }.font(.title3.weight(.semibold))
                }
            }
        }
    }
}

/// Büyük − / + düğmeli sayı satırı (küçük Stepper yerine).
private struct NumberRow: View {
    let title: String
    @Binding var value: Double
    let unit: String
    let step: Double
    let range: ClosedRange<Double>
    let digits: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3)
            HStack(spacing: 12) {
                RoundButton(symbol: "minus", label: "\(title) azalt") { value = max(range.lowerBound, (value - step).rounded(to: digits)) }
                    .disabled(value <= range.lowerBound)
                Text("\(value.formatted(.number.precision(.fractionLength(digits)))) \(unit)")
                    .font(.title2.weight(.bold).monospacedDigit())
                    .frame(maxWidth: .infinity)
                RoundButton(symbol: "plus", label: "\(title) artır") { value = min(range.upperBound, (value + step).rounded(to: digits)) }
                    .disabled(value >= range.upperBound)
            }
        }
        .padding(.vertical, 4)
        .frame(minHeight: 60)
        .accessibilityElement(children: .contain)
    }
}

private struct RoundButton: View {
    let symbol: String, label: String, action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3.weight(.bold)).frame(width: 48, height: 48)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .accessibilityLabel(label)
    }
}

private extension Double {
    func rounded(to digits: Int) -> Double {
        let p = pow(10, Double(digits))
        return (self * p).rounded() / p
    }
}
