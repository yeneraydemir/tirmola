import Testing
@testable import TirMola

struct AppScreenTests {
    @Test func mapIsOnlyForMembers() {
        #expect(AppScreen.current(isMember: false, onboardingDone: false) == .onboarding)
        #expect(AppScreen.current(isMember: false, onboardingDone: true) == .membership)
        #expect(AppScreen.current(isMember: true, onboardingDone: false) == .map)
        #expect(AppScreen.current(isMember: true, onboardingDone: true) == .map)
    }
}

struct MemberFormTests {
    @Test func acceptsValidSignUp() {
        #expect(MemberForm.problem(name: "Ali", email: " ali@ornek.com ", password: "uzun bir sifre") == nil)
    }

    @Test(arguments: [("", "a@b.com", "0123456789"), ("Ali", "ali.com", "0123456789"), ("Ali", "", "0123456789"), ("Ali", "a@b.com", "kisa")])
    func explainsProblems(name: String, email: String, password: String) {
        #expect(MemberForm.problem(name: name, email: email, password: password) != nil)
    }

    @Test func loginDoesNotAskForNameOrLength() {
        #expect(MemberForm.problem(name: nil, email: "a@b.com", password: "kisa") == nil)
        #expect(MemberForm.problem(name: nil, email: "a@b.com", password: "") != nil)
    }
}
