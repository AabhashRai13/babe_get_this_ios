import XCTest
@testable import BabeGetThis

/// Port of Android `GotThisViewModelTest`, over a real database.
@MainActor
final class GotThisViewModelTests: XCTestCase {
    private let day = GotThisTestTime.day
    private let clock = GotThisTestClock()
    private let zone = TestZone(GotThisTestTime.utc)
    private let prefs = FakeGotThisPrefs()
    private let analytics = RecordingAnalytics()
    private let flags = FakeFeatureFlags(["got_this": true])
    private var database: AppDatabase!
    private var switches: GotThisSwitches!
    private var model: GotThisViewModel!
    private var observation: Task<Void, Never>?
    private var added: [UsualItem] = []
    private var canAdd = true

    override func setUp() async throws {
        database = try AppDatabase.inMemory()
        try await database.insert([TestData.listEntity(id: "L1")])
    }

    override func tearDown() async throws { observation?.cancel() }

    private func open() {
        switches = GotThisSwitches(prefs: prefs, flags: flags)
        let safeCall = SafeCall(reporter: SilentAppErrorReporter())
        model = GotThisViewModel(
            listId: "L1",
            repository: GotThisRepository(database: database, prefs: prefs, syncKicker: CountingSyncKicker(),
                                          safeCall: safeCall, now: clock.read),
            switches: switches,
            tracker: HintTracker(writer: database.writer, analytics: analytics, switches: switches, prefs: prefs,
                                 safeCall: safeCall, now: clock.read, zone: zone.read),
            prefs: prefs, analytics: analytics, notifications: FakeNotificationGate(), onHeadsUpAllowed: {},
            addItem: { [weak self] in
                self?.added.append($0)
                return self?.canAdd ?? false
            },
            now: clock.read, zone: zone.read)
        observation = Task { [model] in await model?.observe() }
    }

    private func eventually(_ message: String, line: UInt = #line, _ condition: () -> Bool) async {
        await listDetailEventually(message, line: line, condition)
    }

    /// Long enough for a snapshot that should change nothing to have arrived.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(80)) }

    private func buy(_ name: String, daysAgo: Int..., category: String? = "cat-dairy-eggs") async throws {
        try await database.insert(daysAgo.map {
            TestData.purchase("\(name)-\($0)", accountId: nil, itemKey: ItemKey.of(name), name: name, categoryId: category,
                              boughtAt: clock.now - Int64($0) * day)
        })
    }

    private func list(_ name: String, id: String = "i1", isPickedUp: Bool = false) async throws {
        try await database.insert([TestData.itemEntity(id: id, listId: "L1", name: name, isPickedUp: isPickedUp)])
    }

    /// Item 0 is the most overdue.
    private func makeDue(_ count: Int) async throws {
        let names = ["Eggs", "Milk", "Bread", "Rice", "Coffee", "Butter", "Apples", "Pasta"]
        for (index, name) in names.prefix(count).enumerated() {
            try await buy(name, daysAgo: 29 - index, 22 - index, 15 - index)
        }
    }

    // MARK: - Hints

    func testAnItemBoughtTwoDaysAgoShowsAHintAndIsCounted() async throws {
        try await list("Milk")
        try await buy("Milk", daysAgo: 2)
        open()
        await eventually("no hint") { model.hintsByItemId["i1"]?.daysAgo == 2 }
        await eventually("not counted") { analytics.events == [.gotThisHintShown(source: .category, daysAgo: 2, holdout: false)] }
    }

    func testAPickedUpItemShowsNoHint() async throws {
        try await list("Milk", isPickedUp: true)
        try await buy("Milk", daysAgo: 2)
        open()
        try await settle()
        XCTAssertEqual(model.hintsByItemId, [:])
    }

    func testInTheHoldoutHintsAreCountedButNotShown() async throws {
        prefs.holdoutOn = true
        prefs.guestHoldoutNumber = 0
        try await list("Milk")
        try await buy("Milk", daysAgo: 2)
        open()
        await eventually("not counted") { analytics.events == [.gotThisHintShown(source: .category, daysAgo: 2, holdout: true)] }
        XCTAssertEqual(model.hintsByItemId, [:])
    }

    func testTurningHintsOffHidesThemAtOnce() async throws {
        try await list("Milk")
        try await buy("Milk", daysAgo: 2)
        open()
        await eventually("no hint") { !model.hintsByItemId.isEmpty }
        switches.hintsEnabled = false
        XCTAssertEqual(model.hintsByItemId, [:])
    }

    func testHintsAppearOnceTheFlagArrives() async throws {
        prefs.killed = true
        try await list("Milk")
        try await buy("Milk", daysAgo: 2)
        open()
        try await settle()
        XCTAssertEqual(model.hintsByItemId, [:])
        _ = await switches.loadFlagsIfNeeded()
        XCTAssertEqual(model.hintsByItemId["i1"]?.daysAgo, 2)
    }

    func testMutingAHintTakesItAway() async throws {
        try await list("Milk")
        try await buy("Milk", daysAgo: 2)
        open()
        await eventually("no hint") { !model.hintsByItemId.isEmpty && !analytics.events.isEmpty }
        await model.muteHint(itemId: "i1")
        await eventually("still there") { model.hintsByItemId.isEmpty }
        XCTAssertEqual(analytics.events.last, .gotThisHintOutcome(.muted, holdout: false))
    }

    func testBoughtTodayBecomesYesterdayOnReturnAfterMidnight() async throws {
        try await list("Milk")
        try await buy("Milk", daysAgo: 0)
        open()
        await eventually("no hint") { model.hintsByItemId["i1"]?.daysAgo == 0 }
        clock.now += day
        await model.resumed()
        XCTAssertEqual(model.hintsByItemId["i1"]?.daysAgo, 1)
    }

    func testAChangedTimeZoneIsUsedOnReturn() async throws {
        try await list("Milk")
        try await buy("Milk", daysAgo: 0)
        clock.now += 6 * GotThisTestTime.hour
        open()
        await eventually("no hint") { model.hintsByItemId["i1"]?.daysAgo == 0 }
        zone.zone = TimeZone(identifier: "Asia/Tokyo")!
        await model.resumed()
        XCTAssertEqual(model.hintsByItemId["i1"]?.daysAgo, 1, "in Tokyo it is already tomorrow")
    }

    // MARK: - Usuals

    func testNothingDueMeansNoRow() async throws {
        open()
        try await settle()
        XCTAssertNil(model.usuals)
        XCTAssertEqual(analytics.events, [])
    }

    func testEightDueItemsShowSixAndTheRestOnRequest() async throws {
        try await makeDue(8)
        open()
        await eventually("no row") { model.usuals != nil }
        XCTAssertEqual(model.usuals?.chips.map(\.name), ["Eggs", "Milk", "Bread", "Rice", "Coffee", "Butter"])
        XCTAssertEqual(model.usuals?.more, 2)
        await eventually("not counted") { analytics.events == [.gotThisUsualsShown(count: 8, holdout: false)] }
        model.expandUsuals()
        XCTAssertEqual(model.usuals?.chips.count, 8)
        XCTAssertEqual(model.usuals?.more, 0)
    }

    func testADoubleTapOnAChipAddsOneItem() async throws {
        try await makeDue(2)
        open()
        await eventually("no row") { model.usuals?.chips.count == 2 }
        let eggs = try XCTUnwrap(model.usuals?.chips.first)
        let taps = (0..<2).map { _ in Task { [model] in await model!.addUsual(eggs) } }
        for tap in taps { await tap.value }
        XCTAssertEqual(added, [eggs])
        XCTAssertEqual(model.usuals?.chips.map(\.name), ["Milk"])
        XCTAssertEqual(analytics.events.filter { $0 == .gotThisUsualAdded }.count, 1)
    }

    func testAChipThatCouldNotBeAddedStaysAndIsNotCounted() async throws {
        canAdd = false
        try await makeDue(1)
        open()
        await eventually("no row") { model.usuals != nil }
        await model.addUsual(try XCTUnwrap(model.usuals?.chips.first))
        XCTAssertEqual(model.usuals?.chips.map(\.name), ["Eggs"])
        XCTAssertFalse(analytics.events.contains(.gotThisUsualAdded))
    }

    func testAnItemAddedAndDeletedAgainIsSuggestedAgain() async throws {
        try await makeDue(1)
        open()
        await eventually("no row") { model.usuals != nil }
        await model.addUsual(try XCTUnwrap(model.usuals?.chips.first))
        try await list("Eggs", id: "new")
        try await settle()
        XCTAssertNil(model.usuals)
        try await database.items.deleteItem(id: "new")
        await eventually("never came back") { model.usuals?.chips.map(\.name) == ["Eggs"] }
    }

    func testNotNowHidesTheRowForADayOnEveryList() async throws {
        try await makeDue(3)
        open()
        await eventually("no row") { model.usuals != nil }
        model.hideUsualsForNow()
        XCTAssertNil(model.usuals)
        XCTAssertEqual(prefs.usualsHiddenUntil, clock.now + day)
        clock.now += day - 1
        await model.resumed()
        XCTAssertNil(model.usuals)
        clock.now += 1
        await model.resumed()
        XCTAssertEqual(model.usuals?.chips.count, 3)
    }

    func testARowHiddenFromAnotherListIsNeitherShownNorCounted() async throws {
        prefs.usualsHiddenUntil = clock.now + 1
        try await makeDue(3)
        open()
        try await settle()
        XCTAssertNil(model.usuals)
        XCTAssertEqual(analytics.events, [])
    }

    func testInTheHoldoutTheRowIsCountedButNotShown() async throws {
        prefs.holdoutOn = true
        prefs.guestHoldoutNumber = 0
        try await makeDue(3)
        open()
        await eventually("not counted") { analytics.events == [.gotThisUsualsShown(count: 3, holdout: true)] }
        XCTAssertNil(model.usuals)
    }

    func testTurningRunningLowOffHidesTheRowAtOnce() async throws {
        try await makeDue(3)
        open()
        await eventually("no row") { model.usuals != nil }
        switches.runningLowEnabled = false
        XCTAssertNil(model.usuals)
    }
}

final class TestZone: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: TimeZone

    init(_ zone: TimeZone) { stored = zone }

    var zone: TimeZone {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
    var read: @Sendable () -> TimeZone { { self.zone } }
}
