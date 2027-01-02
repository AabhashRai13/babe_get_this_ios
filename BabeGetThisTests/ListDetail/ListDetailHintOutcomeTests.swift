import XCTest
@testable import BabeGetThis

/// The list tells Got This what became of an item, once the write is safely in.
@MainActor
final class ListDetailHintOutcomeTests: XCTestCase {
    private let source = FakeListDetailItemsSource()
    private let outcomes = RecordingHintOutcomes()
    private let clock = ManualClock()
    private let recorded = TickResult(listId: "L1", ownerId: "u1", itemKey: "milk", changed: true, recorded: true)
    private var model: ListDetailViewModel!
    private var observation: Task<Void, Never>?

    override func setUp() async throws {
        model = ListDetailViewModel(listId: "L1", source: source, analytics: NoopListDetailAnalytics(),
                                    haptics: RecordingHapticPlayer(), clock: clock, hintOutcomes: outcomes)
        observation = Task { [model] in await model?.observeItems() }
        source.send([TestData.storedItem("a")])
        await listDetailEventually("items never arrived") { [model] in model?.items.count == 1 }
    }

    override func tearDown() async throws { observation?.cancel() }

    private func tick() async {
        model.tick("a")
        clock.advance(by: TickMoment.settleDelay)
        await listDetailEventually("the tick was never written") { [source] in source.toggled.count == 1 }
        for _ in 0..<20 { await Task.yield() }
    }

    func testATickReportsItsOutcomeAfterItIsSaved() async {
        source.toggleResult = .success(recorded)
        await tick()
        XCTAssertEqual(outcomes.ticked.map(\.itemId), ["a"])
        XCTAssertEqual(outcomes.ticked.map(\.tick), [recorded])
    }

    func testAFailedTickReportsNothing() async {
        source.toggleResult = .failure(.database())
        await tick()
        XCTAssertEqual(outcomes.ticked.count, 0)
    }

    func testAnUntickIsNotAnOutcome() async {
        source.send([TestData.storedItem("a", isPickedUp: true)])
        await listDetailEventually("never picked up") { [model] in model?.pickedUpCount == 1 }
        await tick()
        XCTAssertEqual(source.toggled.map(\.isPickedUp), [false])
        XCTAssertEqual(outcomes.ticked.count, 0)
    }

    func testADeleteReportsItsOutcomeUnlessItFailed() async {
        source.deleteResult = .failure(.database())
        await model.delete("a")
        XCTAssertEqual(outcomes.deleted, [])
        source.deleteResult = .success(())
        await model.delete("a")
        XCTAssertEqual(outcomes.deleted, ["a"])
    }
}

final class RecordingHintOutcomes: HintOutcomeRecording, @unchecked Sendable {
    private let lock = NSLock()
    private var _ticked: [(itemId: String, tick: TickResult?)] = []
    private var _deleted: [String] = []
    var ticked: [(itemId: String, tick: TickResult?)] { lock.withLock { _ticked } }
    var deleted: [String] { lock.withLock { _deleted } }

    func itemTicked(_ itemId: String, _ tick: TickResult?) async { lock.withLock { _ticked.append((itemId, tick)) } }
    func itemDeleted(_ itemId: String) async { lock.withLock { _deleted.append(itemId) } }
}
