import SwiftUI

/// İlk açılış, iki ekran: uygulama ne yapar, aracınız hangisi. Üyelik istemez.
struct OnboardingView: View {
    let onFinish: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    @State private var drawn = false
    @State private var stopsVisible = false

    var body: some View {
        ZStack {
            Design.ink.ignoresSafeArea()
            if step == 0 { welcome.transition(.opacity) } else { vehicle.transition(.opacity) }
        }
        .foregroundStyle(.white)
        .tint(Color(red: 0.478, green: 0.69, blue: 1))
        .preferredColorScheme(.dark)
        .onAppear { withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.8).delay(0.3)) { drawn = true } }
        .task { try? await Task.sleep(for: .seconds(reduceMotion ? 0 : 1.6)); stopsVisible = true }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeroMap(drawn: drawn, showsStops: stopsVisible)
            VStack(alignment: .leading, spacing: 12) {
                Text("TIR'ınıza uygun yol,\nyol üstünde duraklar").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                Text("Gideceğiniz yeri yazın. Yolu, TIR parklarını, yemek ve akaryakıt duraklarını sırayla görün.")
                    .font(.title3).foregroundStyle(.white.opacity(0.75))
            }
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 24)
            footer(button: "Başla", note: "Üye olmadan kullanabilirsiniz.") {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) { step = 1 }
            }
        }
        .ignoresSafeArea(edges: .top)
    }

    private var vehicle: some View {
        @Bindable var model = model
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Aracınız hangisi?").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                    Text("Yol, aracınızın ölçülerine göre seçilir.").font(.title3).foregroundStyle(.white.opacity(0.75))
                    VehiclePicker(vehicle: $model.vehicle).padding(.top, 16)
                    VStack(spacing: 0) { VehicleRows(vehicle: $model.vehicle) }
                        .padding(.horizontal, 16).padding(.vertical, 6).panel()
                }
                .padding(.horizontal, 24).padding(.top, 36)
            }
            .scrollBounceBehavior(.basedOnSize)
            footer(button: "Tamam", note: "Aracım sekmesinden değiştirebilirsiniz.", action: onFinish)
        }
    }

    private func footer(button: String, note: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Button(button, action: action).buttonStyle(PrimaryButton())
            Text(note).font(.subheadline).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 12)
    }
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
                            SignPlate(category: stop.category, size: 32)
                            Text(stop.label).font(.subheadline.weight(.semibold)).foregroundStyle(Design.ink).padding(.trailing, 12)
                        }
                        .padding(4).background(.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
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
