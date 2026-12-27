import SwiftUI

/// İlk açılış: gerçek haritanın üstünde iki kısa ekran ve araç ölçüleri. Her an atlanabilir, üyelik istemez.
struct OnboardingView: View {
    let onFinish: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    @State private var drawn = false

    var body: some View {
        ZStack {
            Design.ink.ignoresSafeArea()
            if step < 2 { story } else { vehicle }
        }
        .foregroundStyle(.white)
        .tint(Color(red: 0.36, green: 0.61, blue: 1))
        .preferredColorScheme(.dark)
        .onAppear { withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.8).delay(0.3)) { drawn = true } }
    }

    private var story: some View {
        VStack(spacing: 0) {
            HeroMap(drawn: drawn, showsStops: step == 1)
                .overlay(alignment: .topTrailing) {
                    Button("Atla") { onFinish() }
                        .font(.body.weight(.semibold)).frame(minWidth: 64, minHeight: 44)
                        .floatingControl().padding(.trailing, 16).padding(.top, 60)
                }
            // İki metin üst üste: alanın yüksekliği adımla değişmez, harita ve rota yerinden oynamaz.
            ZStack(alignment: .topLeading) {
                caption("TIR'ınıza uygun yol", "Aracınızın yüksekliğine, ağırlığına ve ağır vasıta yasaklarına göre rota.", visible: step == 0)
                caption("Duraklar yolunuzda", "TIR parkı, dinlenme tesisi ve akaryakıta kaç kilometre kaldığını görün.", visible: step == 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            footer(button: "Devam", note: "Üye olmadan kullanabilirsiniz.") { advance() }
        }
        .ignoresSafeArea(edges: .top)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
            if drag.translation.width < 0 { advance() } else if step > 0 { withAnimation { step -= 1 } }
        })
    }

    private func caption(_ title: String, _ text: String, visible: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text(text).font(.title3).foregroundStyle(.white.opacity(0.72))
        }
        .fixedSize(horizontal: false, vertical: true)
        .opacity(visible ? 1 : 0).accessibilityHidden(!visible)
    }

    private var vehicle: some View {
        @Bindable var model = model
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Aracınızın ölçüleri").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                    Text("Yol bu ölçülere göre seçilir. Standart TIR ölçüleri hazır; farklıysa değiştirin.")
                        .font(.title3).foregroundStyle(.white.opacity(0.72))
                    VStack(spacing: 0) { VehicleRows(vehicle: $model.vehicle) }
                        .padding(.horizontal, 18).padding(.vertical, 6)
                        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .padding(.top, 18)
                }
                .padding(.horizontal, 24).padding(.top, 36)
            }
            .scrollBounceBehavior(.basedOnSize)
            footer(button: "Haritayı aç", note: "Ayarlardan istediğiniz zaman değiştirebilirsiniz.") { onFinish() }
        }
        .transition(.opacity)
    }

    private func footer(button: String, note: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(.white.opacity(i == step ? 1 : 0.28)).frame(width: 7, height: 7)
                }
            }
            .accessibilityElement().accessibilityLabel("Adım \(step + 1) / 3")
            Button(button, action: action).buttonStyle(PrimaryButton())
            Text(note).font(.subheadline).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 12)
    }

    private func advance() { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) { step += 1 } }
}

/// Uygulamanın kendi gece haritası (HeroExporter üretir) ve üstünde çizilen gerçek bir rota.
private struct HeroMap: View {
    let drawn: Bool, showsStops: Bool

    private struct Overlay: Decodable {
        struct Stop: Decodable { let x: Double; let y: Double; let category: String; let label: String }
        let aspect: Double; let route: [[Double]]; let stops: [Stop]
    }
    private static let overlay: Overlay? = Bundle.main.url(forResource: "hero", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Overlay.self, from: $0) }

    var body: some View {
        GeometryReader { geo in
            if let overlay = Self.overlay {
                // Görsel alanı doldurur; rota noktaları aynı ölçekle yerleşir.
                let scale = max(geo.size.width / overlay.aspect, geo.size.height)
                let size = CGSize(width: scale * overlay.aspect, height: scale)
                ZStack(alignment: .topLeading) {
                    Image("Hero").resizable().frame(width: size.width, height: size.height)
                    line(overlay.route, size).trim(to: drawn ? 1 : 0)
                        .stroke(Design.ink, style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
                    line(overlay.route, size).trim(to: drawn ? 1 : 0)
                        .stroke(Color(red: 0.36, green: 0.61, blue: 1), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    if let a = overlay.route.first { dot.position(x: a[0] * size.width, y: a[1] * size.height) }
                    if let b = overlay.route.last {
                        Image(systemName: "flag.checkered").font(.system(size: 15, weight: .bold)).foregroundStyle(Design.ink)
                            .frame(width: 34, height: 34).background(.white, in: Circle())
                            .scaleEffect(drawn ? 1 : 0.2).opacity(drawn ? 1 : 0)
                            .position(x: b[0] * size.width, y: b[1] * size.height)
                    }
                    ForEach(Array(overlay.stops.enumerated()), id: \.offset) { i, stop in
                        HStack(spacing: 8) {
                            CategoryIcon(category: stop.category, size: 32)
                            Text(stop.label).font(.subheadline.weight(.semibold)).foregroundStyle(Design.ink).padding(.trailing, 12)
                        }
                        .background(.white, in: Capsule())
                        .fixedSize()
                        .scaleEffect(showsStops ? 1 : 0.7).opacity(showsStops ? 1 : 0)
                        .animation(.spring(duration: 0.45).delay(showsStops ? 0.12 * Double(i) : 0), value: showsStops)
                        .position(x: stop.x * size.width, y: stop.y * size.height)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
        }
        .geometryGroup()
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [.clear, Design.ink], startPoint: .top, endPoint: .bottom).frame(height: 130)
        }
        .overlay(alignment: .bottomTrailing) {
            Text("© OpenStreetMap").font(.caption2).foregroundStyle(.white.opacity(0.45)).padding(.trailing, 24).padding(.bottom, 6)
        }
        .accessibilityHidden(true)
    }

    private var dot: some View {
        Circle().fill(Color(red: 0.36, green: 0.61, blue: 1)).frame(width: 16, height: 16).padding(4).background(.white, in: Circle())
    }

    private func line(_ points: [[Double]], _ size: CGSize) -> Path {
        Path { p in p.addLines(points.map { CGPoint(x: $0[0] * size.width, y: $0[1] * size.height) }) }
    }
}
