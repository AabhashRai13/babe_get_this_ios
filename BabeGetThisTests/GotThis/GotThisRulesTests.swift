import XCTest
@testable import BabeGetThis

/// Port of Android `GotThisRulesTest`.
final class GotThisRulesTests: XCTestCase {
    func testEveryDefaultCategoryButOtherSitsInExactlyOneGroup() {
        for category in DefaultCategories.all {
            let groups = GotThisRules.categoryGroups.filter { $0.categoryIds.contains(category.id) }
            XCTAssertEqual(groups.count, category.id == "cat-other" ? 0 : 1, category.id)
        }
    }

    func testGroupsHoldOnlyDefaultCategories() {
        let known = Set(DefaultCategories.all.map(\.id))
        XCTAssertEqual(Set(GotThisRules.categoryGroups.flatMap(\.categoryIds)).subtracting(known), [])
    }

    func testSpotValuesOfTheWindowTable() {
        let windows = ["cat-meat-seafood": 3, "cat-dairy-eggs": 5, "cat-snacks": 14,
                       "cat-household-cleaning": 30, "cat-clothing": 90, "cat-other": 7, "custom-1": 7]
        for (id, days) in windows { XCTAssertEqual(GotThisRules.categoryWindowDays(id), days, id) }
        XCTAssertEqual(GotThisRules.categoryWindowDays(nil), 7)
    }
}
