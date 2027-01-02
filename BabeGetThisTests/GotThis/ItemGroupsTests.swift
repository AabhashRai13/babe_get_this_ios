import XCTest
@testable import BabeGetThis

/// Port of Android `ItemGroupsTest`.
final class ItemGroupsTests: XCTestCase {
    private let banana = KeyStat(key: "banana", purchases: 2, lastBoughtAt: 100)
    private let bannana = KeyStat(key: "bannana", purchases: 1, lastBoughtAt: 200)

    func testTyposShareAGroupLedByTheMostBoughtKey() {
        XCTAssertEqual(ItemGroups.build([bannana, banana]),
                       [ItemGroup(canonicalKey: "banana", keys: ["banana", "bannana"])])
    }

    func testAKeyTwoEditsFromTheCanonicalKeyGetsItsOwnGroup() {
        let groups = ItemGroups.build([banana, bannana, KeyStat(key: "bannanna", purchases: 1, lastBoughtAt: 50)])
        XCTAssertEqual(groups.map(\.canonicalKey), ["banana", "bannanna"])
        XCTAssertEqual(groups[0].keys, ["banana", "bannana"])
    }

    func testANameThatContainsAnotherIsASeparateGroup() {
        let groups = ItemGroups.build([KeyStat(key: "milk", purchases: 3, lastBoughtAt: 1),
                                       KeyStat(key: "coconut milk", purchases: 1, lastBoughtAt: 1)])
        XCTAssertEqual(groups.map(\.canonicalKey), ["milk", "coconut milk"])
    }

    func testTiesGoToTheMoreRecentKeyThenTheAlphabeticalOne() {
        let recent = ItemGroups.build([KeyStat(key: "banana", purchases: 1, lastBoughtAt: 100),
                                       KeyStat(key: "bannana", purchases: 1, lastBoughtAt: 200)])
        XCTAssertEqual(recent.map(\.canonicalKey), ["bannana"])
        let alphabetical = ItemGroups.build([KeyStat(key: "bannana", purchases: 1, lastBoughtAt: 100),
                                             KeyStat(key: "banana", purchases: 1, lastBoughtAt: 100)])
        XCTAssertEqual(alphabetical.map(\.canonicalKey), ["banana"])
    }

    func testGroupForFindsTheGroupWhoseCanonicalKeyMatches() {
        let groups = ItemGroups.build([banana, bannana])
        XCTAssertEqual(ItemGroups.group(for: "bananna", in: groups)?.canonicalKey, "banana")
        XCTAssertNil(ItemGroups.group(for: "kiwi", in: groups))
    }

    func testNoStatsMeansNoGroups() {
        XCTAssertTrue(ItemGroups.build([]).isEmpty)
    }
}
