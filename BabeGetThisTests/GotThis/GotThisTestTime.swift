import Foundation

/// Fixed points in time for the Got This tests, so none of them reads the real clock.
enum GotThisTestTime {
    static let utc = TimeZone(identifier: "UTC")!
    static let london = TimeZone(identifier: "Europe/London")!
    static let day: Int64 = 86_400_000
    static let hour: Int64 = 3_600_000
    /// 2026-11-01 12:00 UTC, a Sunday.
    static let now: Int64 = 1_793_534_400_000

    static func millis(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0,
                       in zone: TimeZone = utc) -> Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        return Int64(date.timeIntervalSince1970 * 1000)
    }

    static func localHour(of millis: Int64, in zone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.component(.hour, from: Date(timeIntervalSince1970: Double(millis) / 1000))
    }
}
