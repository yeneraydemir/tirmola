import CryptoKit
import Foundation
import Testing
@testable import TirMola

struct StorageRuleTests {
    @Test func budgetNeverExceeds500MB() {
        #expect(OfflinePolicy.packBudgetBytes + OfflinePolicy.reservedBytes == 500_000_000)
        #expect(Int64(OfflinePolicy.ambientCacheBytes) + Int64(OfflinePolicy.urlCacheBytes) < OfflinePolicy.reservedBytes)
    }

    @Test func realPackSizes() {
        let marmara: Int64 = 239_392_062
        #expect(OfflinePolicy.decide(packBytes: marmara, others: 0, existing: 0) == .allowed)
        #expect(OfflinePolicy.decide(packBytes: marmara, others: marmara, existing: 0) == .needsSpace)
        #expect(OfflinePolicy.decide(packBytes: marmara, others: 0, existing: marmara) == .replaceFirst)
        #expect(OfflinePolicy.decide(packBytes: 861_000_000, others: 0, existing: 0) == .tooLarge) // tüm Türkiye z14
        #expect(OfflinePolicy.decide(packBytes: 462_000_000, others: 0, existing: 0) == .tooLarge) // tüm Türkiye z13
        #expect(OfflinePolicy.decide(packBytes: -1, others: 0, existing: 0) == .tooLarge)
    }
}

/// Küçük dosyalarla gerçek indirme akışı (bütçe 1000 bayt).
@MainActor
struct PackDownloadTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("packs-\(UUID().uuidString)")
    private var server: URL { root.appendingPathComponent("server", isDirectory: true) }
    private var phone: URL { root.appendingPathComponent("phone", isDirectory: true) }

    init() throws {
        for d in [server, phone] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }

    private func publish(_ file: String, bytes: Int, claimed: Int? = nil) throws {
        let data = Data((0..<bytes).map { UInt8($0 % 251) })
        try data.write(to: server.appendingPathComponent(file))
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try Data(#"[{"file":"\#(file)","size":\#(claimed ?? bytes),"sha256":"\#(hash)","version":"1"}]"#.utf8)
            .write(to: server.appendingPathComponent("manifest.json"))
    }
    private func onPhone() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: phone.path)) ?? []).sorted() }

    @Test func downloadsWithinBudgetThenRefusesNext() async throws {
        let m = OfflinePackManager(directory: phone, budget: 1000)
        try publish("a.pmtiles", bytes: 600)
        await m.download(base: server, file: "a.pmtiles")
        #expect(m.state == .ready)
        try publish("b.pmtiles", bytes: 600)
        await m.download(base: server, file: "b.pmtiles")
        #expect(m.state == .failed(OfflinePackManager.PackError.needsSpace.localizedDescription))
        #expect(onPhone() == ["a.pmtiles"])
        #expect(m.usedBytes == 600)
    }

    @Test func updateReplacesOldInsteadOfExceeding() async throws {
        let m = OfflinePackManager(directory: phone, budget: 1000)
        try publish("a.pmtiles", bytes: 600)
        await m.download(base: server, file: "a.pmtiles")
        try publish("a.pmtiles", bytes: 700)
        await m.download(base: server, file: "a.pmtiles")
        #expect(m.state == .ready)
        #expect(m.usedBytes == 700)
    }

    @Test func rejectsOversizedAndMisreportedFiles() async throws {
        let m = OfflinePackManager(directory: phone, budget: 1000)
        try publish("big.pmtiles", bytes: 1001)
        await m.download(base: server, file: "big.pmtiles")
        #expect(m.state == .failed(OfflinePackManager.PackError.tooLarge.localizedDescription))
        try publish("liar.pmtiles", bytes: 5000, claimed: 100)
        await m.download(base: server, file: "liar.pmtiles")
        #expect(m.state == .failed(OfflinePackManager.PackError.sizeMismatch.localizedDescription))
        #expect(onPhone().isEmpty)
    }

    @Test func launchCleansLeftoversAndExcess() throws {
        for (name, size, age) in [("old.pmtiles", 700, 200.0), ("new.pmtiles", 700, 10.0), ("x.pmtiles.part", 50, 5.0)] {
            let url = phone.appendingPathComponent(name)
            try Data(count: size).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: url.path)
        }
        let m = OfflinePackManager(directory: phone, budget: 1000)
        #expect(onPhone() == ["new.pmtiles"])
        #expect(m.usedBytes == 700)
    }
}
