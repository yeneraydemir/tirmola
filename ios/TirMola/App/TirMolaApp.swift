import MapLibre
import SwiftUI

@main
struct TirMolaApp: App {
    @State private var model = AppModel()

    init() {
        DebugLog.mark("App.init başladı")
        #if DEBUG
        DebugLog.startHangMonitor()
        #endif
        // Ücretsiz kullanıcı çevrim dışıyken yalnızca son görüntülediği bölgeyi görür:
        // MapLibre ortam önbelleği 50 MB ile sınırlı, en eski tile'lar atılır.
        DebugLog.mark("ortam önbelleği ayarı çağrılıyor")
        MLNOfflineStorage.shared.setMaximumAmbientCacheSize(OfflinePolicy.ambientCacheBytes) { _ in DebugLog.mark("ortam önbelleği ayarı tamam") }
        DebugLog.mark("App.init bitti")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .task { await model.start() }
        }
    }
}
