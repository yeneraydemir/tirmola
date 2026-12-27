import Foundation

/// Paketteki stil şablonuna PMTiles adresini yazar ve MapLibre'nin okuyacağı geçici bir dosya üretir.
/// Sonuç tema + kaynak çiftine göre önbelleklenir: SwiftUI her yeniden çizimde bunu çağırır ve
/// dosyayı her seferinde yazmak ana iş parçacığında ~50 ms tutuyordu.
@MainActor
enum MapStyle {
    private static var cache: [String: URL] = [:]

    static func styleURL(theme: MapTheme, pmtiles: URL) throws -> URL {
        let cacheKey = "\(theme.rawValue)|\(pmtiles.absoluteString)"
        if let cached = cache[cacheKey] { return cached }
        guard let template = Bundle.main.url(forResource: theme.styleResource, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let json = try String(contentsOf: template, encoding: .utf8)
            .replacingOccurrences(of: "__PMTILES_URL__", with: pmtiles.absoluteString)
        let out = URL.cachesDirectory.appendingPathComponent("style-\(theme.rawValue)-\(cache.count).json")
        try json.write(to: out, atomically: true, encoding: .utf8)
        cache[cacheKey] = out
        return out
    }
}
