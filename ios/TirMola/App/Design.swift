import SwiftUI

/// Görsel dil yol levhalarından gelir: tek renk (levha mavisi), kare levha simgeler, büyük ve düz yazı.
enum Design {
    static let sign = UIColor(red: 0.043, green: 0.310, blue: 0.702, alpha: 1)
    static let signColor = Color(uiColor: sign)
    static let ink = Color(red: 0.067, green: 0.086, blue: 0.122)   // gece haritasının zemini
    static let page = adaptive(UIColor(red: 0.945, green: 0.953, blue: 0.965, alpha: 1), UIColor(red: 0.067, green: 0.086, blue: 0.122, alpha: 1))
    static let card = adaptive(.white, UIColor(red: 0.118, green: 0.149, blue: 0.208, alpha: 1))
    static let radius: CGFloat = 20

    private static func adaptive(_ day: UIColor, _ night: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? night : day })
    }
}

extension View {
    /// Harita üstündeki kontroller: iOS 26'da Liquid Glass, öncesinde sistem malzemesi.
    @ViewBuilder func floatingControl(in shape: some Shape = Capsule()) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.regularMaterial, in: shape).shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        }
    }

    func panel() -> some View { background(Design.card, in: RoundedRectangle(cornerRadius: Design.radius, style: .continuous)) }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(Design.signColor.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
    }
}

struct SecondaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold)).foregroundStyle(Color.accentColor)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(Color.accentColor.opacity(configuration.isPressed ? 0.2 : 0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// Dokununca hafifçe solan satır ve kutucuk.
struct RowButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// Yoldaki hizmet levhası: TIR parkı mavi zeminde P, diğerleri mavi çerçevede beyaz zemin.
struct SignPlate: View {
    let category: String
    var size: CGFloat = 44

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
        let parking = category == "tir_parki"
        Image(systemName: FacilityCategory.symbol(category))
            .font(.system(size: size * (parking ? 0.52 : 0.4), weight: parking ? .heavy : .semibold))
            .foregroundStyle(parking ? .white : Design.ink)
            .frame(width: size, height: size)
            .background(parking ? Design.signColor : .white, in: shape)
            .overlay { shape.strokeBorder(Design.signColor, lineWidth: parking ? 0 : size * 0.09) }
            .overlay { if parking { shape.inset(by: size * 0.055).strokeBorder(.white.opacity(0.9), lineWidth: size * 0.035) } }
            .accessibilityHidden(true)
    }

    /// Haritadaki aynı levha.
    @MainActor static func image(_ category: String, size: CGFloat) -> UIImage {
        let renderer = ImageRenderer(content: SignPlate(category: category, size: size)
            .padding(1.5).background(.white, in: RoundedRectangle(cornerRadius: size * 0.2 + 1.5, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5).padding(3))
        renderer.scale = 3
        return renderer.uiImage ?? UIImage()
    }
}

/// "Hepsi · TIR parkı · …": aynı anda tek seçim.
struct FilterBar: View {
    @Binding var selection: String?
    var categories = FacilityCategory.order

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("Hepsi", nil)
                ForEach(categories, id: \.self) { chip(FacilityCategory.title($0), $0) }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ title: String, _ value: String?) -> some View {
        let on = selection == value
        return Button { selection = value } label: {
            Text(title).font(.body.weight(.semibold)).foregroundStyle(on ? .white : .primary)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(on ? Design.signColor : Design.card, in: Capsule())
                .overlay { Capsule().strokeBorder(.primary.opacity(on ? 0 : 0.12)) }
        }
        .buttonStyle(RowButton()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Satırın her yerine dokununca değişen anahtar.
struct BigToggle: View {
    let title: String
    var detail: String?
    let isOn: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Color(uiColor: .label))
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(Color(uiColor: .secondaryLabel)) }
                }
                Spacer(minLength: 0)
                Toggle("", isOn: .constant(isOn)).labelsHidden().tint(Design.signColor).allowsHitTesting(false)
            }
            .frame(minHeight: 48)
        }
        .buttonStyle(RowButton())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, detail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(isOn ? "Açık" : "Kapalı").accessibilityAddTraits(.isToggle)
    }
}

struct SaveButton: View {
    @Environment(AccountModel.self) private var account
    let facility: MapFacility

    var body: some View {
        let saved = account.isSaved(facility)
        Button { if account.requireMember(for: .save(facility)) { account.toggleSaved(facility) } } label: {
            Label(saved ? "Kayıtlı" : "Kaydet", systemImage: saved ? "bookmark.fill" : "bookmark")
        }
    }
}

struct OfflineNotice: View {
    let mode: OfflinePolicy.MapMode

    var body: some View {
        if mode != .online {
            HStack(spacing: 14) {
                Image(systemName: "wifi.slash").font(.title3.weight(.semibold)).foregroundStyle(.orange).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("İnternet yok").font(.headline)
                    Text(mode == .offlinePack ? "İndirdiğiniz harita kullanılıyor." : "Yalnızca son baktığınız yerler görünür.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(16).panel().accessibilityElement(children: .combine)
        }
    }
}
