import Foundation
import os

/// Prototip tanılama: süre damgalı loglar ve ana iş parçacığı takılma izleyicisi.
/// Okuma: xcrun simctl spawn booted log show --last 5m --predicate 'subsystem == "com.artegama.rota.proto"'
enum DebugLog {
    static let logger = Logger(subsystem: "com.artegama.rota.proto", category: "diag")
    static let start = ContinuousClock.now

    static func mark(_ message: String) {
        let ms = (ContinuousClock.now - start).components
        let t = Double(ms.seconds) * 1000 + Double(ms.attoseconds) / 1e15
        logger.notice("[\(Int(t), privacy: .public) ms] \(message, privacy: .public)")
    }

    /// Arka plandan ana iş parçacığına 100 ms'de bir sinyal gönderir; 250 ms'den uzun gecikmeleri loglar.
    static func startHangMonitor() {
        let thread = Thread {
            while true {
                let sent = ContinuousClock.now
                let sem = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { sem.signal() }
                if sem.wait(timeout: .now() + 30) == .timedOut {
                    mark("ANA İŞ PARÇACIĞI 30 sn+ KİLİTLİ")
                }
                let lag = ContinuousClock.now - sent
                if lag > .milliseconds(250) {
                    mark("ana iş parçacığı \(lag.components.seconds * 1000 + Int64(lag.components.attoseconds / 1_000_000_000_000_000)) ms gecikti")
                }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
        thread.name = "hang-monitor"
        thread.start()
    }
}
