import SwiftUI

/// Tanıtım yalnızca ilk açılışta. Sonra üç sekme: Ana sayfa, Harita, Aracım. Yol açılınca üstlerini kaplar.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AccountModel.self) private var account
    @AppStorage("introVersionSeen") private var introVersionSeen = 0
    static let introVersion = 3

    var body: some View {
        if introVersionSeen < Self.introVersion {
            OnboardingView { withAnimation(.easeInOut(duration: 0.4)) { introVersionSeen = Self.introVersion } }
        } else {
            // Konum izni ve ağ istekleri tanıtım bitince başlar.
            main
                .task { await account.refresh() }
                .task { await model.start() }
        }
    }

    private var main: some View {
        @Bindable var model = model
        @Bindable var account = account
        return ZStack {
            TabView(selection: $model.tab) {
                HomeView().tabItem { Label("Ana sayfa", systemImage: "house.fill") }.tag(AppModel.Tab.home)
                MapTab().tabItem { Label("Harita", systemImage: "map.fill") }.tag(AppModel.Tab.map)
                VehicleTab().tabItem { Label("Aracım", systemImage: "truck.box.fill") }.tag(AppModel.Tab.vehicle)
            }
            .accessibilityHidden(model.destination != nil)
            if let nav = model.navigator {
                DriveScreen(nav: nav).id(ObjectIdentifier(nav)).transition(.opacity).zIndex(2)
            } else if model.destination != nil {
                RouteScreen().transition(.move(edge: .bottom)).zIndex(1)
            }
        }
        .animation(.snappy(duration: 0.35), value: model.destination != nil)
        .animation(.easeInOut(duration: 0.25), value: model.navigator != nil)
        .sheet(item: $model.searching) { SearchView(purpose: $0) }
        .sheet(item: $account.prompt, onDismiss: {
            if account.takeOpenSavedRequest() { model.homePath = [.saved] }
        }) { MembershipSheet(reason: $0) }
        .alert("Kaydedilemedi", isPresented: Binding(get: { account.saveError != nil }, set: { if !$0 { account.saveError = nil } })) {
            Button("Tamam") {}
        } message: { Text(account.saveError ?? "") }
        .preferredColorScheme(model.theme == .night ? .dark : .light)
    }
}
