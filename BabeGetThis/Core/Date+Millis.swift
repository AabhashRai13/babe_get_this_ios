import Foundation

extension Date {
    /// Now, as the database and Android count it: whole milliseconds since 1970.
    @Sendable static func nowMillis() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000).rounded())
    }
}
