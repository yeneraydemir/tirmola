import SwiftUI

/// Uygulamanın kapısı: tanıtım → üyelik → harita.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AccountModel.self) private var account
    @AppStorage("onboardingDone") private var onboardingDone = false
    @State private var startWithLogin = false

    var body: some View {
        Group {
            switch AppScreen.current(isMember: account.member != nil, onboardingDone: onboardingDone) {
            case .onboarding:
                OnboardingView { hasAccount in
                    startWithLogin = hasAccount
                    onboardingDone = true
                }
            case .membership:
                MembershipView(isLogin: startWithLogin || account.notice != nil) { onboardingDone = false }
            case .map:
                // Konum izni ve ağ istekleri ancak burada, üye içerideyken başlar.
                ContentView()
                    .task { await account.refresh() }
                    .task { await model.start() }
            }
        }
        .animation(.easeInOut(duration: 0.35), value: account.member)
        .animation(.easeInOut(duration: 0.35), value: onboardingDone)
        .onChange(of: account.member) { _, member in
            if member == nil {
                model.resetForSignOut()
                startWithLogin = true
            }
        }
    }
}
