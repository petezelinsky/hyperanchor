import XCTest
@testable import Hyperanchor

/// A big task in parts: the calculations against the web's own (`settleParts`, `mergeParts` in src/lib/parts.ts, run by
/// scripts/ios-fixtures.mjs), what goes over the wire, and the store's changes with their Undo.
@MainActor
final class TaskPartsTests: XCTestCase {
    // MARK: The web's numbers

    /// A change as the fixtures say it: a key that is there with null is not a key that is missing.
    private struct Change: Decodable {
        var done: Bool?
        var parts: [TaskPart]??

        enum CodingKeys: String, CodingKey { case done, parts }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            done = try c.decodeIfPresent(Bool.self, forKey: .done)
            parts = c.contains(.parts) ? .some(try c.decodeIfPresent([TaskPart].self, forKey: .parts)) : nil
        }
    }

    private struct Was: Decodable {
        var done: Bool
        var parts: [TaskPart]?
    }

    private struct SettleCase: Decodable {
        var was: Was
        var change: Change
        var result: Change
    }

    private struct MergeCase: Decodable {
        var now: [TaskPart]?
        var base: [TaskPart]?
        var next: [TaskPart]?
        var result: [TaskPart]?
    }

    private struct Fixtures: Decodable {
        struct Cases: Decodable {
            var settle: [SettleCase]
            var merge: [MergeCase]
        }

        var parts: Cases
    }

    private static let fixtures: Fixtures = {
        let url = Bundle(for: TaskPartsTests.self).url(forResource: "web-fixtures", withExtension: "json")!
        return try! JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }()

    func testSettlingMatchesTheWeb() {
        let cases = Self.fixtures.parts.settle
        XCTAssertGreaterThan(cases.count, 8)
        for (i, c) in cases.enumerated() {
            let got = Parts.settle(wasDone: c.was.done, wasParts: c.was.parts, done: c.change.done, parts: c.change.parts)
            XCTAssertEqual(got.done, c.result.done, "case \(i): done")
            XCTAssertEqual(got.parts, c.result.parts, "case \(i): parts")
        }
    }

    func testMergingMatchesTheWeb() {
        let cases = Self.fixtures.parts.merge
        XCTAssertGreaterThan(cases.count, 8)
        for (i, c) in cases.enumerated() {
            XCTAssertEqual(Parts.merge(now: c.now, base: c.base, next: c.next), c.result, "case \(i)")
        }
    }

    // MARK: The task and the wire

    private let today = DayKey("2026-12-07")!

    private func part(_ id: String, _ title: String, done: Bool = false) -> TaskPart {
        TaskPart(id: id, title: title, size: .m, done: done)
    }

    private func task(parts: [TaskPart]? = nil, split: [SplitPart]? = nil, size: TaskSize? = .xl, done: Bool = false) -> TaskItem {
        TaskItem(id: "t", date: today, title: "Move house", notes: "", done: done, size: size, sizeBy: .ai, parts: parts, split: split,
                 createdAt: "2026-12-07T08:00:00.000Z", updatedAt: "2026-12-07T08:00:00.000Z")
    }

    func testProgressAndTheOffer() {
        let offer = [SplitPart(title: "Pack", size: .m), SplitPart(title: "Book movers", size: .s), SplitPart(title: "Clean", size: .l)]
        XCTAssertNil(Parts.progress(task()))
        XCTAssertEqual(Parts.progress(task(parts: [part("a", "A", done: true), part("b", "B"), part("c", "C"), part("d", "D")])), 0.25)
        XCTAssertEqual(Parts.offer(task(split: offer)), offer)
        // Only on an open task that is still big and in one piece.
        XCTAssertNil(Parts.offer(task(split: offer, size: .l)))
        XCTAssertNil(Parts.offer(task(split: offer, done: true)))
        XCTAssertNil(Parts.offer(task(parts: [part("a", "A")], split: offer)))
        XCTAssertEqual(Parts.from(offer).map(\.title), ["Pack", "Book movers", "Clean"])
        XCTAssertTrue(Parts.from(offer).allSatisfy { !$0.done && $0.id.count == 8 })
        XCTAssertEqual(Parts.clean("  Pack   the\n books "), "Pack the books")
        XCTAssertEqual(Parts.clean(String(repeating: "x", count: 300)).count, Parts.titleMax)
    }

    func testAPatchSendsThePartsWithTheListTheyWereMadeFrom() throws {
        let a = part("a", "A"), b = part("b", "B", done: true)
        var patch = TaskPatch(parts: PartsChange(next: [a, b], base: [a]))
        patch.split = .cleared
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(patch)) as? [String: Any])
        XCTAssertEqual((json["parts"] as? [[String: Any]])?.count, 2)
        XCTAssertEqual((json["partsBase"] as? [[String: Any]])?.count, 1)
        XCTAssertTrue(json["split"] is NSNull)
        // None: null, and a base of none is null too.
        let none = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(TaskPatch(parts: PartsChange(next: [], base: nil)))) as? [String: Any])
        XCTAssertTrue(none["parts"] is NSNull)
        XCTAssertTrue(none["partsBase"] is NSNull)
        // And back (the outbox keeps its patches on disk).
        XCTAssertEqual(try JSONDecoder().decode(TaskPatch.self, from: JSONEncoder().encode(patch)), patch)
    }

    func testATaskReadsItsPartsAndAnOfferItCannotReadIsNone() throws {
        let json = """
        {"id":"t","date":"2026-12-07","title":"Move house","description":"","done":false,"size":4,"sizeBy":"ai",
         "parts":[{"id":"a","title":"Pack","size":null,"done":true,"withTask":true}],"split":[{"title":42}],
         "createdAt":"2026-12-07T08:00:00.000Z","updatedAt":"2026-12-07T08:00:00.000Z"}
        """
        let t = try JSONDecoder().decode(TaskItem.self, from: Data(json.utf8))
        XCTAssertEqual(t.parts, [TaskPart(id: "a", title: "Pack", size: nil, done: true, withTask: true)])
        XCTAssertNil(t.split)
    }

    // MARK: The store

    private func makeStore() -> TaskStore {
        TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
    }

    func testTickingTheLastPartFinishesTheTaskAndUndoOpensItAgain() {
        let store = makeStore()
        let t = store.create(title: "Move house", date: today, size: .xl)
        store.addPart(t.id, words: "Pack")
        store.addPart(t.id, words: " Book   the movers ")
        let parts = store.task(t.id)!.parts!
        XCTAssertEqual(parts.map(\.title), ["Pack", "Book the movers"])
        XCTAssertFalse(store.togglePart(t.id, part: parts[0].id).finished)
        let last = store.togglePart(t.id, part: parts[1].id)
        XCTAssertTrue(last.finished)
        XCTAssertTrue(store.task(t.id)!.done)
        XCTAssertEqual(store.undoLast(), "“Book the movers” is open again")
        XCTAssertFalse(store.task(t.id)!.done)
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.done), [true, false])
    }

    func testTickingTheTaskTicksItsOpenPartsAndOpeningItGivesThemBack() {
        let store = makeStore()
        let t = store.create(title: "Move house", date: today, size: .xl)
        store.addPart(t.id, words: "Pack")
        store.addPart(t.id, words: "Clean")
        let first = store.task(t.id)!.parts![0]
        store.togglePart(t.id, part: first.id)
        store.toggle(t.id)
        XCTAssertTrue(store.task(t.id)!.done)
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.done), [true, true])
        store.toggle(t.id)
        XCTAssertFalse(store.task(t.id)!.done)
        // The part done on its own stays done.
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.done), [true, false])
    }

    /// Undo ticks a part as it was ticked: along with its task. So the tick of the task taken back too, nothing stays ticked.
    func testUndoingTwiceLeavesNoPartTicked() {
        let store = makeStore()
        let t = store.create(title: "Move house", date: today, size: .xl)
        for words in ["Pack", "Clean"] { store.addPart(t.id, words: words) }
        store.toggle(t.id)
        XCTAssertTrue(store.togglePart(t.id, part: store.task(t.id)!.parts![0].id).reopened)
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.done), [false, true])
        store.undoLast()
        XCTAssertTrue(store.task(t.id)!.done)
        store.toggle(t.id)
        XCTAssertFalse(store.task(t.id)!.done)
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.done), [false, false])
    }

    /// Words still on the line for a next part when their task is ticked: they are kept, ticked along with it. A task
    /// finished part by part has one more to do then.
    func testWordsLeftOnTheLineAsTheTaskIsTicked() {
        let store = makeStore()
        let t = store.create(title: "Move house", date: today, size: .xl)
        store.toggle(t.id)
        store.addPart(t.id, words: "Pack")
        XCTAssertTrue(store.task(t.id)!.done)
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.withTask), [true])
        store.addPart(t.id, words: "Clean")
        XCTAssertTrue(store.task(t.id)!.done)
        store.toggle(t.id)
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.done), [false, false])

        for part in store.task(t.id)!.parts! { store.togglePart(t.id, part: part.id) }
        XCTAssertTrue(store.task(t.id)!.done)
        XCTAssertTrue(store.addPart(t.id, words: "Keys").reopened)
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.done), [true, true, false])
    }

    func testRemovingAPartSaysSoAndUndoBringsItBack() {
        let store = makeStore()
        let t = store.create(title: "Move house", date: today, size: .xl)
        store.addPart(t.id, words: "Pack")
        store.addPart(t.id, words: "Clean")
        let clean = store.task(t.id)!.parts![1]
        let outcome = store.removePart(t.id, part: clean.id)
        XCTAssertEqual(outcome.notice?.message, "Part removed")
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.title), ["Pack"])
        XCTAssertEqual(store.undoLast(), "Part brought back")
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.title), ["Pack", "Clean"])
        // Words cleared: the part goes, as removed.
        XCTAssertEqual(store.renamePart(t.id, part: clean.id, to: "  ").notice?.message, "Part removed")
        XCTAssertEqual(store.renamePart(t.id, part: store.task(t.id)!.parts![0].id, to: "Pack the books").notice?.message, nil)
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.title), ["Pack the books"])
        XCTAssertEqual(store.undoLast(), "Edit undone")
    }

    /// Undo takes back its own change alone: what was done to the parts since stays done.
    func testUndoLeavesWhatWasDoneToTheOtherPartsSince() {
        let store = makeStore()
        let t = store.create(title: "Move house", date: today, size: .xl)
        for words in ["Pack", "Clean", "Keys"] { store.addPart(t.id, words: words) }
        let parts = store.task(t.id)!.parts!
        let removed = store.removePart(t.id, part: parts[1].id).notice!.undo!
        store.togglePart(t.id, part: parts[0].id)
        XCTAssertTrue(store.undo(removed))
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.title), ["Pack", "Clean", "Keys"])
        XCTAssertEqual(store.task(t.id)!.parts!.map(\.done), [true, false, false])
    }

    /// With its last open part taken out a task is done, and that is what is said.
    func testTakingOutTheLastOpenPartFinishesTheTask() {
        let store = makeStore()
        let t = store.create(title: "Move house", date: today, size: .xl)
        store.addPart(t.id, words: "Pack")
        store.addPart(t.id, words: "Clean")
        let parts = store.task(t.id)!.parts!
        store.togglePart(t.id, part: parts[0].id)
        let outcome = store.removePart(t.id, part: parts[1].id)
        XCTAssertTrue(outcome.finished)
        XCTAssertEqual(outcome.notice?.message, "“Move house” is done")
        XCTAssertTrue(store.task(t.id)!.done)
        XCTAssertEqual(store.undoLast(), "Part brought back")
        XCTAssertFalse(store.task(t.id)!.done)
        // Its only part taken out leaves a task in one piece, as open as it was.
        let u = store.create(title: "Sell the car", date: today, size: .xl)
        store.addPart(u.id, words: "Photos")
        XCTAssertEqual(store.removePart(u.id, part: store.task(u.id)!.parts![0].id).notice?.message, "Part removed")
        XCTAssertNil(store.task(u.id)!.parts)
        XCTAssertFalse(store.task(u.id)!.done)
    }

    func testTheOfferTakenOrWavedAway() {
        let store = makeStore()
        let offer = [SplitPart(title: "Pack", size: .m), SplitPart(title: "Book movers", size: .s), SplitPart(title: "Clean", size: .l)]
        let t = store.create(title: "Move house", date: today, size: .xl, sizeBy: .ai, split: offer)
        XCTAssertEqual(Parts.offer(store.task(t.id)!), offer)
        store.split(t.id)
        XCTAssertEqual(store.task(t.id)!.parts?.map(\.title), ["Pack", "Book movers", "Clean"])
        XCTAssertNil(store.task(t.id)!.split)
        XCTAssertEqual(store.undoLast(), "Split undone")
        XCTAssertNil(store.task(t.id)!.parts)
        XCTAssertEqual(store.task(t.id)!.split, offer)

        let notice = store.keepWhole(t.id)
        XCTAssertEqual(notice?.message, "Kept as one task")
        XCTAssertNil(Parts.offer(store.task(t.id)!))
        XCTAssertEqual(store.undoLast(), "Split offer is back")
        XCTAssertEqual(Parts.offer(store.task(t.id)!), offer)

        // Parts written by hand answer the offer too: it goes for good.
        store.addPart(t.id, words: "Sell the sofa")
        XCTAssertNil(store.task(t.id)!.split)
        // A task too small for an offer never keeps one.
        XCTAssertNil(store.create(title: "Call the movers", date: today, size: .s, split: offer).split)
    }

    func testAChangeToThePartsMergesIntoWhatTheTaskHasNow() {
        let a = part("a", "A"), b = part("b", "B"), x = part("x", "X")
        // Made from [a, b], while another device added x: x stays.
        let t = task(parts: [a, x, b])
        let p = TaskPatch(parts: PartsChange(next: [a, part("b", "B", done: true)], base: [a, b]))
        let after = p.applied(to: t)
        XCTAssertEqual(after.parts?.map(\.id), ["a", "x", "b"])
        XCTAssertEqual(after.parts?.map(\.done), [false, false, true])
        XCTAssertFalse(after.done)
        // Two changes queued together go as one, measured from the first one's list.
        let first = TaskPatch(parts: PartsChange(next: [a, b, x], base: [a, b]))
        let then = TaskPatch(parts: PartsChange(next: [a, x], base: [a, b, x]))
        XCTAssertEqual(first.merged(with: then).parts, PartsChange(next: [a, x], base: [a, b]))
    }
}
