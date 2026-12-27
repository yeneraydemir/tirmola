import SwiftUI

/// Tanıtım yalnızca ilk açılışta; sonrasında harita. Üyelik burada istenmez (App Store 5.1.1(v)).
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AccountModel.self) private var account
    @AppStorage("introVersionSeen") private var introVersionSeen = 0
    static let introVersion = 2

    var body: some View {
        if introVersionSeen < Self.introVersion {
            OnboardingView { withAnimation(.easeInOut(duration: 0.4)) { introVersionSeen = Self.introVersion } }
        } else {
            // Konum izni ve ağ istekleri harita açılınca başlar.
            ContentView()
                .task { await account.refresh() }
                .task { await model.start() }
        }
    }
}
