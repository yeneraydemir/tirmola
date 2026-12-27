import Foundation

/// Çevrim dışı harita kuralı (docs/PROTOTYPE.md → Prototipte verilen kararlar).
enum OfflinePolicy {
    static let ambientCacheBytes: UInt = 50 * 1024 * 1024

    enum MapMode: Equatable, Sendable {
        /// İnternet var: tam harita CDN'den.
        case online
        /// Premium + indirilmiş paket: çevrim dışıyken de tam harita.
        case offlinePack
        /// Ücretsiz veya paketsiz: yalnızca son görüntülenen bölge (ortam önbelleği), Premium bandı.
        case lastSeenOnly

        var allowsRouting: Bool { self == .online }
        var showsPremiumBanner: Bool { self == .lastSeenOnly }
    }

    static func mode(isPremium: Bool, online: Bool, hasLocalPack: Bool) -> MapMode {
        if online { return .online }
        return isPremium && hasLocalPack ? .offlinePack : .lastSeenOnly
    }
}
