import Foundation
import Testing
@testable import TirMola

struct OfflinePolicyTests {
    @Test func onlineAlwaysFullMap() {
        #expect(OfflinePolicy.mode(isPremium: false, online: true, hasLocalPack: false) == .online)
        #expect(OfflinePolicy.mode(isPremium: true, online: true, hasLocalPack: true) == .online)
    }

    @Test func freeUserOfflineSeesOnlyLastViewedArea() {
        let mode = OfflinePolicy.mode(isPremium: false, online: false, hasLocalPack: true)
        #expect(mode == .lastSeenOnly)
        #expect(mode.showsPremiumBanner)
        #expect(!mode.allowsRouting)
    }

    @Test func premiumWithPackWorksOffline() {
        let mode = OfflinePolicy.mode(isPremium: true, online: false, hasLocalPack: true)
        #expect(mode == .offlinePack)
        #expect(!mode.showsPremiumBanner)
    }

    @Test func premiumWithoutPackFallsBackToLastSeen() {
        #expect(OfflinePolicy.mode(isPremium: true, online: false, hasLocalPack: false) == .lastSeenOnly)
    }
}

struct ThemeClockTests {
    private func istanbul(_ hour: Int, _ minute: Int = 0) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = ThemeClock.istanbul
        return c.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: hour, minute: minute))!
    }

    @Test(arguments: [(5, MapTheme.night), (6, .day), (12, .day), (19, .day), (20, .night), (23, .night)])
    func themeByIstanbulHour(hour: Int, expected: MapTheme) {
        #expect(ThemeClock.theme(at: istanbul(hour)) == expected)
        #expect(ThemeClock.theme(at: istanbul(hour, 59)) == expected)
    }

    @Test func nextBoundary() {
        #expect(ThemeClock.secondsUntilNextBoundary(from: istanbul(19, 30)) == 30 * 60)
        #expect(ThemeClock.secondsUntilNextBoundary(from: istanbul(23)) == 7 * 3600)
    }
}
