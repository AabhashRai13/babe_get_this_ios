import CryptoKit
import Foundation

/// Ids made from what they name, so the same tick has the same id on every phone and on the
/// server (`got_this_private.tick_id`). Written like a UUID, without version bits.
enum GotThisIds {
    /// The guest's `accountId` in the tables whose key can't hold NULL.
    static let guestStateId = ""

    static func tickId(itemId: String, tickedAt: Int64) -> String {
        hashedId("\(itemId):\(tickedAt)")
    }

    static func purchaseId(userId: String, tickId: String) -> String {
        hashedId("\(userId):\(tickId)")
    }

    static func guestPurchaseId(tickId: String) -> String {
        hashedId("guest:\(tickId)")
    }

    /// 0...99, the same for an account on every phone.
    static func holdoutNumber(accountId: String) -> Int {
        let firstFourBytes = md5(accountId).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return Int(firstFourBytes % 100)
    }

    private static func md5(_ text: String) -> Insecure.MD5Digest {
        Insecure.MD5.hash(data: Data(text.utf8))
    }

    private static func hashedId(_ text: String) -> String {
        let bytes = Array(md5(text))
        return NSUUID(uuidBytes: bytes).uuidString.lowercased()
    }
}
