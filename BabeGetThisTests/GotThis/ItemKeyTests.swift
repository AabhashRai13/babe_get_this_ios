import XCTest
@testable import BabeGetThis

/// Port of Android `ItemKeyTest`.
final class ItemKeyTests: XCTestCase {
    func testKeysAreNormalised() {
        let keys = [
            ("Milk", "milk"),
            ("  2 bags of Rice ", "rice"),
            ("milk 2l", "milk"),
            ("milk 2 l", "milk"),
            ("Tomatoes", "tomato"),
            ("Berries", "berry"),
            ("Fresh Organic Bananas", "banana"),
            ("Crème fraîche", "creme fraiche"),
            ("Boxes", "box"),
            ("Glass", "glass"),
            ("Hummus", "hummus"),
            ("1/2 dozen eggs", "egg"),
            ("Coconut-Milk!", "coconut milk"),
            ("2 kg", "2 kg"),
            ("!!!", "!!!"),
            ("دودھ", "دودھ"),
            ("दूध", "दूध"),
            ("كِتَاب", "كِتَاب"),
            ("Dozen eggs", "dozen egg"),
            ("Apple 3 pack", "apple"),
            ("Peaches", "peach"),
            ("Dishes", "dish"),
            ("3 of", "3 of"),
            ("2 of rice", "rice"),
            ("Pack 2 chips", "pack 2 chip"),
        ]
        for (name, key) in keys { XCTAssertEqual(ItemKey.of(name), key, name) }
    }

    func testVersionIsOne() {
        XCTAssertEqual(ItemKey.version, 1)
    }

    func testKeysMatch() {
        let pairs = [
            ("milk", "milk", true),
            ("banana", "bannana", true),
            ("banana", "bananna", true),
            ("milk", "silk", false),
            ("milk", "coconut milk", false),
            ("green apple", "green aple", true),
            ("bannana", "bannanna", true),
            ("banana", "bannanna", false),
            ("tomato", "tomtao", true),
            ("tomato", "tomota", false),
            ("green apple", "greenapple s", false),
            ("banana", "bananaaaa", false),
            ("banana", "banane", true),
            ("banana", "bonono", false),
            ("a", "a", true),
            ("ab", "ac", false),
        ]
        for (a, b, expected) in pairs {
            XCTAssertEqual(ItemKey.matches(a, b), expected, "\(a) / \(b)")
            XCTAssertEqual(ItemKey.matches(b, a), expected, "\(b) / \(a)")
        }
    }
}
