import Foundation

/// Çevrim dışı harita kuralı (docs/PROTOTYPE.md → Prototipte verilen kararlar).
enum OfflinePolicy {
    // MARK: Telefonda kaplanan alan
    //
    // Ürün kuralı (27 Ara 2026): uygulama telefonda hiçbir zaman 500 MB'ı geçmez.
    // 100 MB uygulamaya (~12 MB) ve geçici kayıtlara ayrılır; indirilen haritaların toplamı kalanı geçemez.
    static let totalLimitBytes: Int64 = 500_000_000
    static let reservedBytes: Int64 = 100_000_000
    static let packBudgetBytes = totalLimitBytes - reservedBytes
    static let ambientCacheBytes: UInt = 50 * 1024 * 1024
    static let urlCacheBytes = 10 * 1024 * 1024

    enum PackDecision: Equatable, Sendable {
        case allowed
        /// Güncelleme: eski sürümle yenisi birlikte sığmaz, önce eskisi silinir.
        case replaceFirst
        /// Başka haritalar silinirse sığar.
        case needsSpace
        /// Tek başına bile sınırı aşar.
        case tooLarge
    }

    /// - others: diğer indirilmiş haritaların toplamı · existing: aynı haritanın telefondaki eski sürümü
    static func decide(packBytes: Int64, others: Int64, existing: Int64, budget: Int64 = packBudgetBytes) -> PackDecision {
        if packBytes <= 0 || packBytes > budget { return .tooLarge }
        if others + packBytes > budget { return .needsSpace }
        return others + existing + packBytes > budget ? .replaceFirst : .allowed
    }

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
