import SwiftUI

/// Aracım sekmesi: araç türü ve ölçüleri, yol tercihi, hesap.
struct VehicleTab: View {
    @Environment(AppModel.self) private var model
    @Environment(AccountModel.self) private var account
    @AppStorage("introVersionSeen") private var introVersionSeen = 0

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    VehiclePicker(vehicle: $model.vehicle).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                Section {
                    VehicleRows(vehicle: $model.vehicle)
                    BigToggle(title: "Tehlikeli madde (ADR)", isOn: model.vehicle.hazmat) { model.vehicle.hazmat.toggle() }
                } header: { Text("Ölçüler") } footer: {
                    Text("Bu ölçülere uymadığı bilinen köprü, tünel ve yollardan kaçınılır. Yoldaki levhalar her zaman önceliklidir.")
                }
                .listRowBackground(Design.card)

                Section {
                    BigToggle(title: "Ücretli yoldan kaçın", isOn: model.avoidTolls) { model.avoidTolls.toggle() }
                } footer: { Text("Otoyol ve köprü ücreti ödenmez, yol uzayabilir.") }
                .listRowBackground(Design.card)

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
                        Button("Giriş yap veya üye ol") { account.prompt = .account }.frame(minHeight: 48)
                    }
                }
                .listRowBackground(Design.card)

                Section {
                    Button("Tanıtımı yeniden göster") { introVersionSeen = 0 }.frame(minHeight: 44)
                    NavigationLink("Prototip ayarları") { DebugPanel() }.frame(minHeight: 44)
                } footer: { Text("Harita verisi © OpenStreetMap katkıda bulunanlar") }
                .listRowBackground(Design.card)
            }
            .tint(Color.accentColor)
            .scrollContentBackground(.hidden).background(Design.page)
            .navigationTitle("Aracım")
        }
    }
}

/// Araç türü: seçince ölçüler dolar.
struct VehiclePicker: View {
    @Binding var vehicle: VehicleProfile

    var body: some View {
        HStack(spacing: 10) {
            ForEach(VehicleProfile.Kind.allCases, id: \.self) { kind in
                let on = vehicle.kind == kind
                Button { vehicle.apply(kind) } label: {
                    VStack(spacing: 10) {
                        VehicleShape(kind: kind).frame(height: 30)
                        Text(kind.rawValue).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
                    }
                    .foregroundStyle(on ? .white : .primary)
                    .frame(maxWidth: .infinity).padding(.horizontal, 6).padding(.top, 18).padding(.bottom, 8)
                    .background(on ? Design.signColor : Design.card, in: RoundedRectangle(cornerRadius: Design.radius, style: .continuous))
                }
                .buttonStyle(RowButton()).accessibilityLabel(kind.rawValue).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// Yandan araç çizimi: kasa(lar), kabin ve tekerlekler. Boy oranları gerçeğe yakın.
private struct VehicleShape: View {
    let kind: VehicleProfile.Kind

    var body: some View {
        Canvas { c, size in
            let color = GraphicsContext.Shading.foreground
            // Birim: metre. Ön taraf sağda.
            let boxes: [CGRect], wheels: [CGFloat], total: CGFloat
            switch kind {
            case .tir: total = 16.5; boxes = [CGRect(x: 0, y: 0, width: 13.4, height: 2.9)]; wheels = [2, 3.4, 4.8, 12, 15.4]
            case .trailer: total = 18.75; boxes = [CGRect(x: 0, y: 0, width: 7.6, height: 2.9), CGRect(x: 8.6, y: 0, width: 7.4, height: 2.9)]; wheels = [2, 5.6, 10, 11.4, 17.6]
            case .truck: total = 12; boxes = [CGRect(x: 0, y: 0, width: 9, height: 2.9)]; wheels = [1.8, 3.2, 10.8]
            }
            let k = min(size.width / 18.75, size.height / 4), x0 = (size.width - total * k) / 2, y0 = (size.height - 4 * k) / 2
            func r(_ q: CGRect) -> CGRect { CGRect(x: x0 + q.minX * k, y: y0 + q.minY * k, width: q.width * k, height: q.height * k) }
            for b in boxes { c.fill(Path(roundedRect: r(b), cornerRadius: 0.3 * k), with: color) }
            c.fill(Path(roundedRect: r(CGRect(x: total - 2.5, y: 0.6, width: 2.5, height: 2.5)), cornerRadius: 0.5 * k), with: color)
            c.fill(Path(r(CGRect(x: 0.4, y: 2.8, width: total - 0.8, height: 0.35))), with: color)
            for w in wheels { c.fill(Path(ellipseIn: r(CGRect(x: w - 0.6, y: 2.8, width: 1.2, height: 1.2))), with: color) }
        }
        .accessibilityHidden(true)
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

/// Yükseklik, ağırlık, uzunluk.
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
            HStack { Text(title).font(.headline).lineLimit(1); Spacer(minLength: 12); controls }
            VStack(alignment: .leading) { Text(title).font(.headline); controls }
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
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 48, height: 48)
                .background(Color(uiColor: .secondarySystemFill), in: Circle())
        }
        .buttonStyle(.borderless)
    }

    private func change(_ delta: Double) {
        let p = pow(10, Double(digits))
        value = min(range.upperBound, max(range.lowerBound, ((value + delta) * p).rounded() / p))
    }
}
