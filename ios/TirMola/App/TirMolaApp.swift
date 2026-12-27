import SwiftUI

@main
struct TirMolaApp: App {
    @State private var model: AppModel
    @State private var account: AccountModel

    init() {
        DebugLog.mark("App.init başladı")
        #if DEBUG
        DebugLog.startHangMonitor()
        #endif
        let account = AccountModel(base: AppModel.apiBase)
        _account = State(initialValue: account)
        _model = State(initialValue: AppModel())
        DebugLog.mark("App.init bitti")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(account)
                #if DEBUG
                .task { await HeroExporter.runIfRequested(model: model) }
                #endif
        }
    }
}
