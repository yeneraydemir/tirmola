import CoreLocation
import Foundation
import Testing
@testable import TirMola

@MainActor
struct GuestAccessTests {
    private let stop = MapFacility(id: 1, name: nil, category: "tir_parki", lon: 29, lat: 41)

    @Test func savingAsksGuestToJoinAndSaysWhy() {
        let account = AccountModel(base: URL(string: "http://127.0.0.1:1")!)
        account.logout()
        #expect(account.requireMember(for: .save(stop)) == false)
        #expect(account.prompt == .save(stop))
        #expect(account.saved.isEmpty)
    }

    @Test func routingNeedsNoAccount() {
        let model = AppModel()
        model.manualStart = .init(latitude: 40.83, longitude: 29.3)
        model.select(facility: stop, focus: false)
        model.confirmSelection()
        #expect(model.from != nil && model.to != nil)
        model.clearRoute()
        #expect(model.hasRoute == false)
    }

    @Test func filterShowsOneThenAll() {
        let model = AppModel()
        model.toggleCategory("tir_parki")
        #expect(model.categories == ["tir_parki"])
        model.toggleCategory("tir_parki")
        #expect(model.categories.count == FacilityCategory.order.count)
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
