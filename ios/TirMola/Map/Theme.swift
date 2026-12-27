import Foundation

enum MapTheme: String, CaseIterable, Sendable {
    case day, night

    var styleResource: String { self == .day ? "style-day" : "style-night" }
    var title: String { self == .day ? "Gündüz" : "Gece" }
}

/// Türkiye 2016'dan beri sürekli UTC+3; yine de saat dilimi kimliğiyle hesaplanır.
enum ThemeClock {
    static let istanbul = TimeZone(identifier: "Europe/Istanbul")!
    static let dayStartHour = 6
    static let nightStartHour = 20

    static func theme(at date: Date = .now) -> MapTheme {
        let hour = calendar.component(.hour, from: date)
        return (dayStartHour..<nightStartHour).contains(hour) ? .day : .night
    }

    static func secondsUntilNextBoundary(from date: Date = .now) -> Double {
        let candidates = [dayStartHour, nightStartHour].compactMap {
            calendar.nextDate(after: date, matching: DateComponents(hour: $0, minute: 0, second: 0), matchingPolicy: .nextTime)
        }
        let next = candidates.min() ?? date.addingTimeInterval(3600)
        return max(1, next.timeIntervalSince(date))
    }

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = istanbul
        return c
    }
}
