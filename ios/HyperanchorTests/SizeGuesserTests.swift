import XCTest
@testable import Hyperanchor

/// Claude's guess of a new task's size as it is written (the web's `ComposerSize`): asked once the words rest, the same
/// words never asked about twice, a guess for words since changed shown faintly and not taken, the person's pick winning
/// for good, and every guess held off a while after the server says no.
@MainActor
final class SizeGuesserTests: XCTestCase {
    /// The server, as the guesser sees it: answers after `delay`, and remembers what it was asked.
    private actor Server {
        var asked: [String] = []
        var failure: AIFailure?
        var answers: [String: TaskSize] = [:]
        let delay: Duration

        init(delay: Duration = .milliseconds(20)) { self.delay = delay }

        func guess(_ title: String) async throws -> SizeGuess {
            asked.append(title)
            try? await Task.sleep(for: delay)
            if let failure { throw failure }
            return SizeGuess(size: answers[title] ?? .m, like: nil)
        }

        func fail(with failure: AIFailure?) { self.failure = failure }
        func answer(_ title: String, _ size: TaskSize) { answers[title] = size }
    }

    /// Whether Claude may guess, as Settings and the server say.
    @MainActor
    private final class Gate {
        var on = true
    }

    override func setUp() async throws {
        SizeHold.reset()
    }

    override func tearDown() async throws {
        SizeHold.reset()
    }

    private func guesser(_ server: Server, gate: Gate = Gate()) -> SizeGuesser {
        let guesser = SizeGuesser(pause: .milliseconds(30))
        guesser.use(account: "demo:a", sizing: { gate.on }) { try await server.guess($0) }
        return guesser
    }

    /// Waits for `condition` (up to two seconds).
    private func until(_ condition: () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Waits for the server to have been asked `count` times (up to two seconds).
    private func asked(_ server: Server, _ count: Int) async {
        for _ in 0..<200 {
            if await server.asked.count >= count { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private func settle() async {
        try? await Task.sleep(for: .milliseconds(150))
    }

    func testTheWordsAreAskedAboutOnceTheyRest() async {
        let server = Server()
        let g = guesser(server)
        for prefix in ["Ca", "Cal", "Call", "Call the", "Call the accountant "] { g.write(prefix) }
        XCTAssertNil(g.guess)
        await until { g.guess != nil }
        XCTAssertEqual(g.size, .m)
        XCTAssertTrue(g.fresh)
        XCTAssertEqual(g.taken, .to(.m, by: .ai))
        // Asked with the words trimmed.
        let asked = await server.asked
        XCTAssertEqual(asked, ["Call the accountant"])
    }

    func testTheSameWordsAreNeverAskedAboutTwice() async {
        let server = Server()
        let g = guesser(server)
        g.write("Water the plants")
        await until { g.guess != nil }
        // Case, spaces and punctuation aside, these are the same words.
        g.write("water the plants!")
        g.write("Water the plants and")
        g.write("Water  the plants ")
        await settle()
        XCTAssertTrue(g.fresh)
        // Words asked about before are answered from memory.
        g.write("Gym session")
        await until { g.guessFor == "gym session" }
        g.write("Water the plants")
        await until { g.guessFor == "water the plants" }
        XCTAssertEqual(g.size, .m)
        let asked = await server.asked
        XCTAssertEqual(asked, ["Water the plants", "Gym session"])
    }

    func testNothingIsAskedUnderThreeLettersOrWhereClaudeMayNotGuess() async {
        let server = Server()
        let g = guesser(server)
        g.write("Go")
        let off = Gate()
        off.on = false
        let quiet = guesser(server, gate: off)
        quiet.write("Write the About page")
        await settle()
        XCTAssertNil(g.guess)
        XCTAssertNil(quiet.guess)
        let asked = await server.asked
        XCTAssertEqual(asked, [])
    }

    func testTurnedOffTheGuessNoLongerShowsNorGoesWithTheTask() async {
        let server = Server()
        let gate = Gate()
        let g = guesser(server, gate: gate)
        g.write("Water the plants")
        await until { g.guess != nil }
        gate.on = false
        XCTAssertNil(g.size)
        XCTAssertNil(g.taken)
        XCTAssertNil(g.footer)
    }

    func testAGuessForWordsSinceChangedShowsUntilTheirsComesButIsntTaken() async {
        let server = Server(delay: .milliseconds(60))
        await server.answer("Write the About page", .xl)
        let g = guesser(server)
        g.write("Write the About page")
        await until { g.guess != nil }
        XCTAssertEqual(g.taken, .to(.xl, by: .ai))
        g.write("Write the About page and the FAQ")
        // Still shown (faintly), but a task added now would be sized in the background instead.
        XCTAssertEqual(g.size, .xl)
        XCTAssertFalse(g.fresh)
        XCTAssertNil(g.taken)
        await until { g.fresh }
        XCTAssertEqual(g.taken, .to(.m, by: .ai))
    }

    func testAnAnswerForWordsChangedSinceIsDropped() async {
        let server = Server(delay: .milliseconds(200))
        await server.answer("Write the About page", .xl)
        let g = guesser(server)
        g.write("Write the About page")
        // Asked; the words change while the answer is on its way.
        await asked(server, 1)
        g.write("Gym")
        await asked(server, 2)
        await until { g.guess != nil }
        XCTAssertEqual(g.guess?.size, .m)
        XCTAssertEqual(g.guessFor, "gym")
        await settle()
        XCTAssertEqual(g.guess?.size, .m)
    }

    func testThePersonsPickWinsForGood() async {
        let server = Server()
        let g = guesser(server)
        g.write("Prepare the slides")
        await until { g.guess != nil }
        g.pick(.xl)
        XCTAssertEqual(g.size, .xl)
        XCTAssertEqual(g.taken, .to(.xl, by: .me))
        XCTAssertEqual(g.footer, "Your pick. Claude guessed some effort.")
        // Nothing is asked after a pick, whatever the words become.
        g.write("Prepare the slides for Monday")
        await settle()
        XCTAssertEqual(g.size, .xl)
        let asked = await server.asked
        XCTAssertEqual(asked, ["Prepare the slides"])
        // Added: the next task starts afresh.
        g.clear()
        XCTAssertNil(g.size)
        XCTAssertNil(g.taken)
        // An emptied field lets a pick go too.
        g.write("Call")
        g.pick(.s)
        g.write("")
        XCTAssertNil(g.picked)
    }

    func testATaskAddedBeforeItsGuessCameTakesNone() async {
        let server = Server(delay: .milliseconds(80))
        let g = guesser(server)
        g.write("Review the pull request")
        // Return before the words rested: the task goes without a size (the background sizes it).
        XCTAssertNil(g.taken)
        g.clear()
        await settle()
        XCTAssertNil(g.guess)
        let asked = await server.asked
        XCTAssertEqual(asked, [])
    }

    func testTheDaysGuessesUsedUpHoldEveryGuessOff() async {
        let server = Server()
        await server.fail(with: .limit)
        let g = guesser(server)
        g.write("Book the dentist")
        await asked(server, 1)
        await until { SizeHold.holding }
        XCTAssertTrue(SizeHold.holding)
        XCTAssertNil(g.guess)
        await server.fail(with: nil)
        g.write("Book the dentist for Tuesday")
        await settle()
        XCTAssertNil(g.guess)
        var asked = await server.asked
        XCTAssertEqual(asked, ["Book the dentist"])
        // Once the hold is over, guesses come again.
        SizeHold.reset()
        g.write("Book the dentist for Wednesday")
        await until { g.guess != nil }
        asked = await server.asked
        XCTAssertEqual(asked, ["Book the dentist", "Book the dentist for Wednesday"])
    }

    func testOfflineOrAFailedGuessIsQuietAndHoldsNothing() async {
        let server = Server()
        let g = guesser(server)
        for failure in [AIFailure.offline, .failed, .refused] {
            await server.fail(with: failure)
            g.write("Pay the electricity bill (\(failure.rawValue))")
            await settle()
            XCTAssertNil(g.guess)
            XCTAssertFalse(SizeHold.holding)
        }
        await server.fail(with: nil)
        g.write("Pay the electricity bill today")
        await until { g.guess != nil }
        XCTAssertEqual(g.size, .m)
    }

    func testAnotherAccountStartsAfresh() async {
        let server = Server()
        let g = guesser(server)
        g.write("Water the plants")
        await until { g.guess != nil }
        g.use(account: "demo:b", sizing: { true }) { try await server.guess($0) }
        XCTAssertNil(g.guess)
        // Its own words are its own: asked again.
        g.write("Water the plants")
        await until { g.guess != nil }
        let asked = await server.asked
        XCTAssertEqual(asked, ["Water the plants", "Water the plants"])
    }
}
