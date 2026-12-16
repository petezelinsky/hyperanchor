import XCTest
@testable import Hyperanchor

/// A change keeps each field's three states (left alone, set, cleared) on the wire and on disk; tasks and changes saved
/// by an older version of the app still read.
final class TaskPatchTests: XCTestCase {
    private let day = DayKey("2026-10-22")!
    private let parts = [TaskPart(id: "p1", title: "One", size: 1), TaskPart(id: "p2", title: "Two", done: true)]
    private let offer = [SplitPart(title: "List it", size: 1), SplitPart(title: "Do it", size: 3), SplitPart(title: "Check it", size: 1)]

    private func json(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func roundTrip(_ patch: TaskPatch) throws -> TaskPatch {
        try JSONDecoder().decode(TaskPatch.self, from: JSONEncoder().encode(patch))
    }

    // MARK: On the wire

    func testOnlyWhatChangesIsSentAndClearingIsNull() throws {
        let body = try json(TaskPatch(title: "T", goalID: .cleared, size: .set(TaskSize(3)), parts: .set(parts), partsBase: .cleared))
        XCTAssertEqual(body["title"] as? String, "T")
        XCTAssertTrue(body["goalId"] is NSNull)
        XCTAssertEqual(body["size"] as? Int, 3)
        XCTAssertEqual(body["sizeBy"] as? String, "me")
        XCTAssertNil(body["restore"], "the person's pick needs no restore")
        XCTAssertEqual((body["parts"] as? [[String: Any]])?.count, 2)
        XCTAssertTrue(body["partsBase"] is NSNull)
        XCTAssertEqual(Set(body.keys), ["title", "goalId", "size", "sizeBy", "parts", "partsBase"])
    }

    func testAPartIsWrittenAsTheWebWritesIt() throws {
        let open = try json(TaskPart(id: "p9", title: "Nine"))
        XCTAssertTrue(open["size"] is NSNull)
        XCTAssertNil(open["withTask"])
        let along = try json(TaskPart(id: "p9", title: "Nine", size: 2, done: true, withTask: true))
        XCTAssertEqual(along["withTask"] as? Bool, true)
        XCTAssertEqual(TaskPart(id: "p9", title: "Nine", withTask: true).withTask, false, "only a ticked part is ticked along")
        XCTAssertEqual(TaskPart.newID().count, 8)
    }

    func testAClearedSizeSendsBothNulls() throws {
        let body = try json(TaskPatch(size: .cleared))
        XCTAssertTrue(body["size"] is NSNull)
        XCTAssertTrue(body["sizeBy"] is NSNull)
        XCTAssertEqual(body.count, 2)
    }

    func testClaudesGuessGoesBackAsARestore() throws {
        let body = try json(TaskPatch(size: .set(TaskSize(2, by: .ai))))
        XCTAssertEqual(body["sizeBy"] as? String, "ai")
        XCTAssertEqual(body["restore"] as? Bool, true)
    }

    func testABaseGoesOnlyWithParts() throws {
        let body = try json(TaskPatch(done: true, partsBase: .set(parts)))
        XCTAssertEqual(Set(body.keys), ["done"])
        XCTAssertTrue(TaskPatch(partsBase: .set(parts)).isEmpty, "a base on its own says nothing")
    }

    func testEveryStateComesBackFromDisk() throws {
        let patches = [
            TaskPatch(),
            TaskPatch(title: "A", notes: "B", date: day, done: false, position: 12.5),
            TaskPatch(goalID: .set("00000000-0000-4000-9000-000000000001")),
            TaskPatch(goalID: .cleared),
            TaskPatch(size: .set(TaskSize(5, by: .ai))),
            TaskPatch(size: .set(TaskSize(0))),
            TaskPatch(size: .cleared),
            TaskPatch(parts: parts, from: nil),
            TaskPatch(parts: nil, from: parts),
            TaskPatch(parts: [], from: parts),
            TaskPatch(split: .set(offer)),
            TaskPatch(split: .cleared),
        ]
        for patch in patches {
            XCTAssertEqual(try roundTrip(patch), patch)
        }
        XCTAssertEqual(TaskPatch(parts: [], from: parts).parts, .cleared, "no parts is back in one piece")
        XCTAssertEqual(TaskPatch(parts: parts, from: nil).partsBase, .cleared, "made from no parts")
    }

    func testGoalChangesOnTheWire() throws {
        let cleared = try json(GoalChange(due: .cleared))
        XCTAssertTrue(cleared["due"] is NSNull)
        XCTAssertTrue(cleared["dueKind"] is NSNull)
        XCTAssertEqual(cleared.count, 2)
        let set = try json(GoalChange(title: "Run", due: .set(Due(date: day, kind: .month)), reached: true))
        XCTAssertEqual(set["due"] as? String, "2026-10-22")
        XCTAssertEqual(set["dueKind"] as? String, "month")
        XCTAssertEqual(set["reached"] as? Bool, true)
        XCTAssertEqual(Set(set.keys), ["title", "due", "dueKind", "reached"])
        let changes = [GoalChange(), GoalChange(notes: "Why"), GoalChange(due: .cleared), GoalChange(due: .set(Due(date: day, kind: .year)), ai: true),
                       GoalChange(reached: false)]
        for change in changes {
            XCTAssertEqual(try JSONDecoder().decode(GoalChange.self, from: JSONEncoder().encode(change)), change)
        }
    }

    func testANewGoalAndANewTaskAsTheServerTakesThem() throws {
        let goal = Goal(id: "g", title: "Run", notes: "Far", due: Due(date: day, kind: .day), ai: true, createdAt: "x", updatedAt: "x")
        let g = try json(HTTPBackend.NewGoal(goal: goal))
        XCTAssertEqual(Set(g.keys), ["id", "title", "description", "due", "dueKind", "ai"])
        XCTAssertEqual(g["dueKind"] as? String, "day")
        let none = try json(HTTPBackend.NewGoal(goal: Goal(id: "g", title: "Run", createdAt: "x", updatedAt: "x")))
        XCTAssertTrue(none["due"] is NSNull)

        let task = TaskItem(id: "t", date: day, title: "Run", notes: "", done: false, createdAt: "x", updatedAt: "x", goalID: "g", size: 2,
                            sizeBy: .ai, parts: parts, split: nil)
        let t = try json(HTTPBackend.NewTask(task: task, stepID: "s"))
        XCTAssertEqual(t["goalId"] as? String, "g")
        XCTAssertEqual(t["size"] as? Int, 2)
        XCTAssertEqual(t["sizeBy"] as? String, "ai")
        XCTAssertEqual(t["stepId"] as? String, "s")
        XCTAssertEqual((t["parts"] as? [[String: Any]])?.count, 2)
        XCTAssertNil(t["split"])
        let plain = try json(HTTPBackend.NewTask(task: TaskItem(id: "t", date: day, title: "Run", notes: "", done: false, createdAt: "x", updatedAt: "x"),
                                                 stepID: nil))
        XCTAssertEqual(Set(plain.keys), ["id", "title", "description", "date", "done"], "as before goals, sizes and parts")
    }

    func testAQueryOfItsOwnStaysInThePath() {
        let backend = HTTPBackend(baseURL: URL(string: "https://example.com")!)
        XCTAssertEqual(backend.url("api/tasks/abc?step=back").absoluteString, "https://example.com/api/tasks/abc?step=back")
        XCTAssertEqual(backend.url("api/goals", query: [URLQueryItem(name: "from", value: "2026-08-03")]).absoluteString,
                       "https://example.com/api/goals?from=2026-08-03")
        XCTAssertEqual(backend.url("api/summaries").absoluteString, "https://example.com/api/summaries")
    }

    // MARK: Changes made together, and taken back

    func testChangesWaitingTogetherKeepTheFirstBase() {
        let first = TaskPatch(parts: [parts[0]], from: parts)
        let then = TaskPatch(parts: [], from: [parts[0]])
        let merged = first.merged(with: then)
        XCTAssertEqual(merged.parts, .cleared)
        XCTAssertEqual(merged.partsBase, .set(parts))
        XCTAssertEqual(TaskPatch(title: "X").merged(with: TaskPatch(parts: [parts[1]], from: parts)).partsBase, .set(parts))
        XCTAssertEqual(TaskPatch(goalID: .set("g")).merged(with: TaskPatch(goalID: .cleared)).goalID, .cleared)
        XCTAssertEqual(TaskPatch(size: .cleared).merged(with: TaskPatch(title: "t")).size, .cleared, "a later change says nothing of the size")
    }

    func testRestoringBringsBackGoalSizePartsAndOffer() {
        let old = TaskItem(id: "t", date: day, title: "Plan", notes: "", done: false, createdAt: "2026-10-22T09:00:00.000Z",
                           updatedAt: "2026-10-22T09:00:00.000Z", goalID: "g", size: 4, sizeBy: .ai, split: offer)
        var now = old
        now.goalID = nil
        now.size = 2
        now.sizeBy = .me
        now.split = nil
        now.parts = parts
        let back = TaskPatch.restoring(old, from: now)
        XCTAssertEqual(back.goalID, .set("g"))
        XCTAssertEqual(back.size, .set(TaskSize(4, by: .ai)))
        XCTAssertEqual(back.split, .set(offer))
        XCTAssertEqual(back.parts, .cleared)
        XCTAssertEqual(back.partsBase, .set(parts))
        let restored = back.applied(to: now)
        XCTAssertEqual(restored.goalID, "g")
        XCTAssertEqual(restored.sized, TaskSize(4, by: .ai))
        XCTAssertEqual(restored.split, offer)
        XCTAssertNil(restored.parts)
        XCTAssertEqual(TaskPatch.restoring(old, from: old), TaskPatch())
    }

    func testGoalChangesMergeAndApply() {
        let goal = Goal(id: "g", title: "Run", due: Due(date: day, kind: .day), createdAt: "2026-10-01T09:00:00.000Z",
                        updatedAt: "2026-10-01T09:00:00.000Z")
        let merged = GoalChange(title: "Run far", due: .cleared).merged(with: GoalChange(ai: true))
        XCTAssertEqual(merged, GoalChange(title: "Run far", due: .cleared, ai: true))
        let applied = merged.applied(to: goal)
        XCTAssertNil(applied.due)
        XCTAssertTrue(applied.ai)
        XCTAssertEqual(applied.title, "Run far")
        let reached = GoalChange(reached: true).applied(to: goal, now: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(reached.reachedAt, "1970-01-01T00:00:00.000Z")
        XCTAssertEqual(GoalChange(reached: true).applied(to: reached).reachedAt, reached.reachedAt, "reached already: the moment stays")
        XCTAssertNil(GoalChange(reached: false).applied(to: reached).reachedAt)
        XCTAssertTrue(GoalChange().isEmpty)
        XCTAssertFalse(GoalChange(due: .cleared).isEmpty)
    }

    // MARK: Saved by an older version

    func testTasksReadLeniently() throws {
        let json = """
        [{"id":"a","date":"2026-10-22","title":"Old","description":"","done":false,"createdAt":"2026-10-22T09:00:00.000Z","updatedAt":"2026-10-22T09:00:00.000Z"},
         {"id":"b","date":"2026-10-22","title":"Odd","done":true,"createdAt":"2026-10-22T09:00:00.000Z","goalId":7,"size":9,"sizeBy":"me","parts":[],"split":"nope"},
         {"id":"c","date":"2026-10-22","title":"New","description":"n","done":false,"position":null,"createdAt":"2026-10-22T09:00:00.000Z",
          "updatedAt":"2026-10-22T10:00:00.000Z","goalId":"00000000-0000-4000-9000-000000000001","size":4,
          "parts":[{"id":"p1","title":"One","size":null,"done":true,"withTask":true},{"id":"p2","title":"Two","size":2,"done":false,"withTask":true}],
          "split":[{"title":"A","size":1},{"title":"B","size":2},{"title":"C","size":3}]}]
        """
        let tasks = try JSONDecoder().decode([TaskItem].self, from: Data(json.utf8))
        XCTAssertEqual(tasks.count, 3)
        for t in tasks.prefix(2) {
            XCTAssertNil(t.goalID, t.id)
            XCTAssertNil(t.size, t.id)
            XCTAssertNil(t.sizeBy, t.id)
            XCTAssertNil(t.parts, t.id)
            XCTAssertNil(t.split, t.id)
        }
        XCTAssertEqual(tasks[1].notes, "")
        XCTAssertEqual(tasks[1].updatedAt, tasks[1].createdAt)
        let c = tasks[2]
        XCTAssertNil(c.position)
        XCTAssertEqual(c.goalID, "00000000-0000-4000-9000-000000000001")
        XCTAssertEqual(c.sized, TaskSize(4), "a size without who gave it is the person's")
        XCTAssertEqual(c.parts?.map(\.withTask), [true, false], "only a ticked part is ticked along")
        XCTAssertEqual(c.split?.count, 3)
        XCTAssertEqual(try JSONDecoder().decode(TaskItem.self, from: JSONEncoder().encode(c)), c)
    }

    /// What an older version of the app left on disk, its outbox too, opens and goes out.
    func testAnOlderCacheStillReads() throws {
        let json = """
        {"version":1,
         "tasks":[{"id":"a","date":"2026-10-22","title":"Call Dad","description":"","done":true,"createdAt":"2026-10-22T09:00:00.000Z","updatedAt":"2026-10-22T09:00:00.000Z"}],
         "outbox":[
          {"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","taskID":"a","kind":{"update":{"_0":{"title":"Call Dad","done":true}}},"attempts":0},
          {"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E60","taskID":"b","kind":{"create":{"_0":{"id":"b","date":"2026-10-23","title":"Gym","description":"",
           "done":false,"position":5,"createdAt":"2026-10-22T10:00:00.000Z","updatedAt":"2026-10-22T10:00:00.000Z"}}},"attempts":1},
          {"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E61","taskID":"c","kind":{"delete":{}},"attempts":0}]}
        """
        let snapshot = try JSONDecoder().decode(TaskCache.Snapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snapshot.outbox.count, 3)
        guard case .update(let patch) = snapshot.outbox[0].kind else { return XCTFail("not an update") }
        XCTAssertEqual(patch, TaskPatch(title: "Call Dad", done: true))
        guard case .create(let task) = snapshot.outbox[1].kind else { return XCTFail("not a create") }
        XCTAssertEqual(task.position, 5)
        XCTAssertNil(task.size)
        XCTAssertTrue(snapshot.outbox[2].kind.isDelete)
        XCTAssertTrue(snapshot.outbox.allSatisfy { $0.stepID == nil && $0.stepBack == nil })
    }
}
