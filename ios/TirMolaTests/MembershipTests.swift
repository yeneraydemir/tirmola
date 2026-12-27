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
        model.setOrigin(Place(coordinate: .init(latitude: 40.83, longitude: 29.3)))
        model.go(to: Place(facility: stop))
        #expect(model.destination != nil && model.start != nil)
        model.closeRoute()
        #expect(model.destination == nil && !model.isPlanning)
    }

    @Test func nearbyFallsBackToPhoneListNearestFirst() {
        let far = MapFacility(id: 2, name: nil, category: "tir_parki", lon: 30, lat: 41)
        let fuel = MapFacility(id: 3, name: nil, category: "akaryakit", lon: 29, lat: 41)
        let found = NearbyStop.straight(from: .init(latitude: 41, longitude: 29.01), in: [far, fuel, stop], category: "tir_parki")
        #expect(found.map(\.id) == [1, 2])
        #expect(found.allSatisfy { $0.minutes == nil })
    }

    @Test func vehicleKindFillsLegalSizesAndKeepsHazmat() {
        var v = VehicleProfile.tir
        v.hazmat = true
        for kind in VehicleProfile.Kind.allCases {
            v.apply(kind)
            #expect(v.kind == kind && v.hazmat)
        }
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
