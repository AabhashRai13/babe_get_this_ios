import Foundation

/// Calendar-day arithmetic on epoch days (days since 1970-01-01 in a time zone).
enum GotThisDays {
    static let dayMillis: Int64 = 86_400_000
    private static let hourMillis: Int64 = 3_600_000
    private static let thursday = 4

    static func epochDay(_ millis: Int64, in zone: TimeZone) -> Int {
        Int((millis + offset(of: zone, at: millis)).flooredDivision(by: dayMillis))
    }

    /// 1 = Monday ... 7 = Sunday. Epoch day 0 was a Thursday.
    static func weekday(_ epochDay: Int) -> Int {
        let daysSinceMonday = epochDay + thursday - 1
        return daysSinceMonday - daysSinceMonday.flooredDivision(by: 7) * 7 + 1
    }

    /// "2026-W46". The year of an ISO week is the year of its Thursday.
    static func isoWeek(_ millis: Int64, in zone: TimeZone) -> String {
        let day = epochDay(millis, in: zone)
        let weeksThursday = day + thursday - weekday(day)
        let (year, dayOfYear) = yearAndDay(of: weeksThursday)
        let week = dayOfYear / 7 + 1
        return "\(year)-W\(week < 10 ? "0" : "")\(week)"
    }

    /// The offset is looked up twice, so a day with a clock change still lands on the requested hour.
    static func millis(onDay epochDay: Int, atHour hour: Int, in zone: TimeZone) -> Int64 {
        let local = Int64(epochDay) * dayMillis + Int64(hour) * hourMillis
        let firstGuess = local - offset(of: zone, at: local)
        return local - offset(of: zone, at: firstGuess)
    }

    private static func offset(of zone: TimeZone, at millis: Int64) -> Int64 {
        Int64(zone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(millis) / 1000))) * 1000
    }

    private static func yearAndDay(of epochDay: Int) -> (year: Int, dayOfYear: Int) {
        let noon = Date(timeIntervalSince1970: (Double(epochDay) + 0.5) * 86_400)
        return (utcCalendar.component(.year, from: noon), utcCalendar.ordinality(of: .day, in: .year, for: noon)! - 1)
    }

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()
}

private extension BinaryInteger {
    func flooredDivision(by divisor: Self) -> Self {
        let (quotient, remainder) = quotientAndRemainder(dividingBy: divisor)
        return remainder < 0 ? quotient - 1 : quotient
    }
}
