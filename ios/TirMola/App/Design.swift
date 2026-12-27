import SwiftUI

/// Ortak görsel dil. Kontroller sistemin malzemesini kullanır; içerik (liste, yazı) düz zeminde durur.
enum Design {
    static let cardRadius: CGFloat = 28
    /// Gündüz beyaz, gece harita zemininden bir ton açık.
    static let cardColor = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.12, green: 0.15, blue: 0.205, alpha: 1) : .white })
    static let ink = Color(red: 0.067, green: 0.086, blue: 0.122)   // gece haritasının zemini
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

    /// Alttaki içerik kartı: okunurluk için opak zemin.
    func card() -> some View {
        padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Design.cardColor, in: RoundedRectangle(cornerRadius: Design.cardRadius, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 18, y: 4)
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    /// Gece de aynı mavi: beyaz yazıyla karşıtlık yeterli kalsın.
    var tint = Color(red: 0.04, green: 0.37, blue: 0.91)
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(tint.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
    }
}

struct SecondaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).foregroundStyle(Color.accentColor)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Color.accentColor.opacity(configuration.isPressed ? 0.2 : 0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
    }
}

struct CloseButton: View {
    let label: String, action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.subheadline.weight(.bold)).foregroundStyle(Color(uiColor: .secondaryLabel))
                .frame(width: 34, height: 34).background(Color(uiColor: .secondarySystemFill), in: Circle())
                .frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, -8).padding(.trailing, -8)
        .accessibilityLabel(label)
    }
}

struct CategoryIcon: View {
    let category: String
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: FacilityCategory.symbol(category))
            .font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(CategoryColor.color(category), in: Circle())
            .accessibilityHidden(true)
    }
}

enum CategoryColor {
    static func color(_ c: String) -> Color { Color(uiColor: uiColor(c)) }
    static func uiColor(_ c: String) -> UIColor {
        switch c {
        case "tir_parki": UIColor(red: 0.04, green: 0.37, blue: 0.91, alpha: 1)
        case "dinlenme_tesisi": UIColor(red: 0.80, green: 0.36, blue: 0.05, alpha: 1)
        case "akaryakit": UIColor(red: 0.76, green: 0.15, blue: 0.22, alpha: 1)
        case "mola_alani": UIColor(red: 0.05, green: 0.47, blue: 0.44, alpha: 1)
        default: .systemGray
        }
    }
}
