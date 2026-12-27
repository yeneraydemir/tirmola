import SwiftUI

/// Tanıtım: üç durakta tek bir yolculuk. Sayfa değiştikçe TIR yolda ilerler.
struct OnboardingView: View {
    /// true: kullanıcı zaten üye, doğrudan girişe geçilir.
    let onFinish: (_ hasAccount: Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0

    private struct Page { let title: String, text: String }
    private let pages = [
        Page(title: "TIR'ınıza uygun yol", text: "Yüksekliğinizi ve ağırlığınızı bir kez girin. Uygulama yolu ona göre seçsin."),
        Page(title: "Molanızı önceden görün", text: "Yolunuzun üstündeki TIR parkı, dinlenme tesisi ve akaryakıtı kaç kilometre sonra olduğuyla görün."),
        Page(title: "Dokunun, yola çıkın", text: "Haritada gideceğiniz yere dokunun, \"Buraya git\" deyin. Hepsi bu kadar."),
    ]
    private var isLast: Bool { page == pages.count - 1 }

    var body: some View {
        ZStack {
            JourneyScene(page: page).ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Text("TırMola").font(.title2.weight(.heavy)).foregroundStyle(.white)
                    Spacer()
                    if !isLast {
                        Button("Geç") { go(to: pages.count - 1) }
                            .font(.title3.weight(.semibold)).foregroundStyle(.white)
                            .frame(minWidth: 60, minHeight: 48)
                    }
                }
                .frame(minHeight: 48)
                .padding(.horizontal, 24)

                RoadSign(title: pages[page].title, text: pages[page].text)
                    .id(page)
                    .transition(.opacity)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                Spacer(minLength: 0)
                controls
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
            go(to: page + (drag.translation.width < 0 ? 1 : -1))
        })
        .preferredColorScheme(.dark)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(pages.indices, id: \.self) { i in
                    Capsule().fill(i == page ? Palette.amber : .white.opacity(0.3))
                        .frame(width: i == page ? 32 : 14, height: 6)
                }
            }
            .padding(.bottom, 6)
            .accessibilityElement()
            .accessibilityLabel("Sayfa \(page + 1) / \(pages.count)")

            Button { isLast ? onFinish(false) : go(to: page + 1) } label: {
                Text(isLast ? "Üye ol ve başla" : "Devam")
            }
            .buttonStyle(AmberButton())

            Button("Zaten üyeyim") { onFinish(true) }
                .font(.title3.weight(.semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
    }

    private func go(to target: Int) {
        let next = min(max(target, 0), pages.count - 1)
        guard next != page else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.1)) { page = next }
    }
}

/// Otoyol yön levhası: yeşil zemin, beyaz çerçeve.
private struct RoadSign: View {
    let title: String, text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(.largeTitle, weight: .bold).width(.condensed))
                .accessibilityAddTraits(.isHeader)
            Text(text).font(.title3)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Palette.sign, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white, lineWidth: 3).padding(5) }
        .fixedSize(horizontal: false, vertical: true)
    }
}

enum Palette {
    static let night = Color(red: 0.06, green: 0.10, blue: 0.19)
    static let dusk = Color(red: 0.90, green: 0.47, blue: 0.30)
    static let asphalt = Color(red: 0.13, green: 0.15, blue: 0.19)
    static let sign = Color(red: 0.00, green: 0.40, blue: 0.24)
    static let amber = Color(red: 1.00, green: 0.76, blue: 0.16)
}

struct AmberButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title2.weight(.bold))
            .foregroundStyle(Palette.night)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Palette.amber.opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.5), in: RoundedRectangle(cornerRadius: 18))
    }
}
