import SwiftUI

/// Tanıtımın arkasındaki sahne. TIR sabit durur, dünya sola kayar: uzak tepeler yavaş, yol kenarı hızlı.
struct JourneyScene: View {
    let page: Int

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let road = h * 0.65   // yolun üst kenarı
            let shift = -CGFloat(page) * w

            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Palette.night, Color(red: 0.25, green: 0.22, blue: 0.38), Palette.dusk],
                               startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.65))

                Hills(seed: 0).fill(Color(red: 0.22, green: 0.20, blue: 0.33))
                    .frame(width: w * 2, height: h * 0.16).offset(x: shift * 0.2, y: road - h * 0.16)
                Hills(seed: 1.7).fill(Color(red: 0.12, green: 0.15, blue: 0.24))
                    .frame(width: w * 2.6, height: h * 0.09).offset(x: shift * 0.5, y: road - h * 0.09)

                Rectangle().fill(Palette.asphalt).frame(height: h - road).offset(y: road)
                Rectangle().fill(.white.opacity(0.8)).frame(height: 3).offset(y: road + 8)
                HStack(spacing: 28) {
                    ForEach(0..<40, id: \.self) { _ in Rectangle().fill(.white.opacity(0.8)).frame(width: 36, height: 4) }
                }
                .fixedSize().offset(x: shift, y: road + 74)

                // Yol kenarı: her sayfanın konusu
                Group {
                    Post(height: 74) { HeightLimit() }.position(x: w * 0.84, y: road - 60)
                    HStack(alignment: .bottom, spacing: 6) {
                        Post(height: 60) { ServiceSign(symbol: "parkingsign") }
                        Post(height: 60) { ServiceSign(symbol: "fork.knife") }
                        Post(height: 60) { ServiceSign(symbol: "fuelpump.fill") }
                    }
                    .position(x: w * 1.79, y: road - 52)
                    Post(height: 66) {
                        Label("Varış", systemImage: "flag.checkered")
                            .font(.system(size: 21, weight: .bold).width(.condensed)).foregroundStyle(.white)
                            .padding(.horizontal, 12).frame(height: 46)
                            .background(Palette.sign, in: RoundedRectangle(cornerRadius: 7))
                            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.white, lineWidth: 2).padding(2) }
                    }
                    .fixedSize().position(x: w * 2.79, y: road - 56)
                }
                .offset(x: shift)

                Truck(wheelTurn: Double(page) * 900)
                    .frame(width: w * 0.54, height: w * 0.54 * 0.36)
                    .offset(x: w * 0.05, y: road + 52 - w * 0.54 * 0.36)
            }
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

private struct Hills: Shape {
    let seed: Double
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: r.maxY))
        for i in 0...60 {
            let t = Double(i) / 60
            let y = 0.5 + 0.28 * sin(t * 11 + seed) + 0.2 * sin(t * 23 + seed * 2)
            p.addLine(to: CGPoint(x: r.width * t, y: r.height * (1 - y)))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

private struct Post<Sign: View>: View {
    let height: CGFloat
    @ViewBuilder let sign: Sign
    var body: some View {
        VStack(spacing: 0) {
            sign
            Rectangle().fill(Color(white: 0.7)).frame(width: 5, height: height)
        }
    }
}

/// Yükseklik sınırı levhası.
private struct HeightLimit: View {
    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: 9))
            Text("4,0 m").font(.system(size: 19, weight: .bold).width(.condensed))
            Image(systemName: "arrowtriangle.up.fill").font(.system(size: 9))
        }
        .foregroundStyle(.black)
        .frame(width: 66, height: 66)
        .background(.white, in: Circle())
        .overlay { Circle().strokeBorder(.red, lineWidth: 7) }
    }
}

private struct ServiceSign: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Color(red: 0.05, green: 0.33, blue: 0.70), in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.white, lineWidth: 2).padding(2) }
    }
}

/// Çekici + yarı römork, yandan. Sağa gider.
private struct Truck: View {
    let wheelTurn: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let wheel = h * 0.25
            ZStack(alignment: .topLeading) {
                // Far ışığı
                LinearGradient(colors: [Palette.amber.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                    .clipShape(Beam()).frame(width: w * 0.42, height: h * 0.34).offset(x: w * 0.985, y: h * 0.60)
                Rectangle().fill(Color(white: 0.22)).frame(width: w * 0.95, height: h * 0.07).offset(x: w * 0.02, y: h * 0.77)
                // Dorse
                RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.95)).frame(width: w * 0.73, height: h * 0.72).offset(y: h * 0.04)
                Rectangle().fill(Palette.sign).frame(width: w * 0.73, height: h * 0.09).offset(y: h * 0.60)
                Text("TırMola").font(.system(size: h * 0.25, weight: .heavy).width(.condensed)).foregroundStyle(Palette.sign)
                    .frame(width: w * 0.73, height: h * 0.52).offset(y: h * 0.06)
                // Çekici
                UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 2, bottomTrailingRadius: 4, topTrailingRadius: h * 0.12)
                    .fill(Palette.amber).frame(width: w * 0.22, height: h * 0.72).offset(x: w * 0.765, y: h * 0.12)
                UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 2, topTrailingRadius: h * 0.08)
                    .fill(Color(red: 0.62, green: 0.80, blue: 0.90)).frame(width: w * 0.105, height: h * 0.24).offset(x: w * 0.87, y: h * 0.20)
                RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: w * 0.022, height: h * 0.09).offset(x: w * 0.963, y: h * 0.64)

                ForEach([0.05, 0.145, 0.24, 0.70, 0.88], id: \.self) { x in
                    Wheel().frame(width: wheel, height: wheel).rotationEffect(.degrees(wheelTurn))
                        .offset(x: w * x, y: h - wheel)
                }
            }
        }
    }
}

private struct Wheel: View {
    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.06))
            Circle().fill(Color(white: 0.7)).padding(5)
            Rectangle().fill(Color(white: 0.3)).frame(width: 2).padding(.vertical, 6)
            Rectangle().fill(Color(white: 0.3)).frame(height: 2).padding(.horizontal, 6)
        }
    }
}

private struct Beam: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: r.height * 0.15))
            p.addLine(to: CGPoint(x: r.maxX, y: 0))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: 0, y: r.height * 0.35))
            p.closeSubpath()
        }
    }
}
