import Foundation

/// Neyin ne zaman söyleneceği. TIR geç yavaşlar ve şerit değiştirmesi uzun sürer: hızlı yolda 2 km ve 700 m önce,
/// şehir içinde 400 m önce, sonra dönüşe birkaç saniye kala bir kez daha.
struct Announcer: Sendable {
    private enum Stage: Int { case none, far, middle, now }
    private var stepNumber = -1
    private var stage = Stage.none

    mutating func reset() { stepNumber = -1; stage = .none }

    mutating func next(_ p: RouteTracker.Progress, speed: Double) -> String? {
        let isNew = p.stepNumber != stepNumber
        if isNew { stepNumber = p.stepNumber; stage = .none }
        let fast = speed > 19 // ~70 km/sa
        let now = max(45, speed * 8), middle = fast ? 700.0 : 400.0
        // İlk uyarı zaten geç kaldıysa tek cümle söylenir; yoksa ikincisi ilkini yarıda keserdi.
        let margin = stage == .none ? speed * 6 : 0
        let reached: Stage = p.distance <= now * 1.6 + margin ? .now : p.distance <= middle ? .middle : fast && p.distance <= 2000 ? .far : .none
        guard reached.rawValue > stage.rawValue else {
            return isNew && p.distance > 3000 ? "\(Self.spoken(p.distance)) bu yolda devam edin." : nil
        }
        stage = reached
        if p.step.kind == "arrive" {
            return reached == .now ? nil : "\(Self.spoken(p.distance)) sonra varış yerinize ulaşacaksınız." // varınca ayrıca söylenir
        }
        // 80 metreden yakında uzaklık söylemek geciktirir.
        var text = p.distance < 80 ? p.step.text : "\(Self.spoken(p.distance)) sonra \(Self.lowercasedFirst(p.step.text))"
        text += "."
        if let d = p.step.spokenDetail { text += " \(d)." }
        if reached == .now, let f = p.following, f.gap < 200, f.step.kind != "arrive" { text += " Ardından \(Self.lowercasedFirst(f.step.text))." }
        return text
    }

    /// 1480 → "1 buçuk kilometre", 640 → "600 metre"
    static func spoken(_ m: Double) -> String {
        if m >= 950 {
            let half = m < 9500 ? Int((m / 500).rounded()) : Int((m / 1000).rounded()) * 2
            return half % 2 == 0 ? "\(half / 2) kilometre" : "\(half / 2) buçuk kilometre"
        }
        let unit = m >= 300 ? 100.0 : 50.0
        return "\(max(50, Int((m / unit).rounded() * unit))) metre"
    }

    private static func lowercasedFirst(_ s: String) -> String {
        s.prefix(1).lowercased(with: Locale(identifier: "tr_TR")) + s.dropFirst()
    }
}
