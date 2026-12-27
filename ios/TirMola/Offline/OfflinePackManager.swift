import CryptoKit
import Foundation
import Observation

/// Premium çevrim dışı paket akışının prototipi: manifest → indirme → SHA-256 doğrulama → yerel PMTiles.
/// Üretimde arka plan URLSession, "yalnızca Wi-Fi" ve boş alan kontrolü eklenecek.
@Observable @MainActor
final class OfflinePackManager {
    struct Manifest: Decodable, Sendable {
        let file: String
        let size: Int64
        let sha256: String
        let version: String
    }

    enum State: Equatable {
        case idle
        case downloading(Double)
        case verifying
        case ready
        case failed(String)
    }

    private(set) var state: State = .idle
    private(set) var localFile: URL?
    private(set) var localSizeBytes: Int64?
    private(set) var lastDownloadSeconds: Double?

    static var directory: URL {
        // Boşluk içermeyen yol: pmtiles://file:///... adresinde sorun çıkmasın. Yedeklemeden hariç.
        var dir = URL.libraryDirectory.appendingPathComponent("OfflineMaps", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    func refreshLocalState(file: String) {
        let url = Self.directory.appendingPathComponent(file)
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) {
            localFile = url
            localSizeBytes = (attrs[.size] as? NSNumber)?.int64Value
            state = .ready
        } else {
            localFile = nil
            localSizeBytes = nil
        }
    }

    func download(base: URL, file: String) async {
        let started = Date()
        let staged = Self.directory.appendingPathComponent(file + ".part")
        do {
            let (data, _) = try await URLSession.shared.data(from: base.appendingPathComponent("manifest.json"))
            let manifests = try JSONDecoder().decode([Manifest].self, from: data)
            guard let manifest = manifests.first(where: { $0.file == file }) else { throw URLError(.fileDoesNotExist) }

            state = .downloading(0)
            let download = StagedDownload(from: base.appendingPathComponent(file), to: staged)
            // İlerleme dörtte bir saniyede bir okunur (üretimde arka plan oturumu + delegate).
            while !download.isFinished {
                state = .downloading(download.fractionCompleted)
                try await Task.sleep(for: .milliseconds(250))
            }
            try download.result()

            state = .verifying
            let digest = try await Self.sha256(of: staged)
            guard digest == manifest.sha256 else { throw CocoaError(.fileReadCorruptFile) }

            let dest = Self.directory.appendingPathComponent(file)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: staged, to: dest)
            lastDownloadSeconds = Date().timeIntervalSince(started)
            refreshLocalState(file: file)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            state = .failed(error.localizedDescription)
        }
    }

    func delete() {
        if let localFile { try? FileManager.default.removeItem(at: localFile) }
        localFile = nil
        localSizeBytes = nil
        state = .idle
    }

    nonisolated static func sha256(of url: URL) async throws -> String {
        try await Task.detached(priority: .utility) {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var hasher = SHA256()
            while let chunk = try handle.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        }.value
    }
}

/// Tamamlama bloğunda geçici dosyayı hedefe taşıyan indirme görevi (URLSession geçici dosyayı blok bitince siler).
private final class StagedDownload: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDownloadTask?
    private var finished = false
    private var error: Error?

    init(from source: URL, to destination: URL) {
        let task = URLSession.shared.downloadTask(with: source) { [weak self] tmp, response, error in
            var failure = error
            if failure == nil, let code = (response as? HTTPURLResponse)?.statusCode, code != 200 {
                failure = URLError(.badServerResponse)
            }
            if failure == nil, let tmp {
                do {
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.moveItem(at: tmp, to: destination)
                } catch { failure = error }
            }
            self?.lock.withLock { self?.finished = true; self?.error = failure }
        }
        lock.withLock { self.task = task }
        task.resume()
    }

    var isFinished: Bool { lock.withLock { finished } }
    var fractionCompleted: Double { lock.withLock { task?.progress.fractionCompleted ?? 0 } }
    func result() throws { if let e = lock.withLock({ error }) { throw e } }
}
