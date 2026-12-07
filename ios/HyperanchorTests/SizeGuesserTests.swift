import XCTest
@testable import Hyperanchor

/// Claude's guess of a new task's size as it is written: asked once the words rest, never twice for the same words,
/// quiet when the server can't guess, and the person's pick wins.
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
            return SizeGuess(size: answers[title] ?? .m, like: nil, left: nil)
        }

        func fail(with failure: AIFailure?) { self.failure = failure }
        func answer(_ title: String, _ size: TaskSize) { answers[title] = size }
    }

    private func guesser(_ server: Server, allowed: Bool = true) -> SizeGuesser {
        let guesser = SizeGuesser(pause: .milliseconds(30), allowed: { allowed })
        guesser.use(account: "demo:a") { try await server.guess($0) }
        return guesser
    }

    /// What a task added before its guess came was given.
    @MainActor
    private final class Given {
        var size: TaskSize?
    }

    /// Waits for `condition` (up to two seconds).
    private func until(_ condition: () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private func settle() async {
        try? await Task.sleep(for: .milliseconds(150))
    }

    func testTheWordsAreAskedAboutOnceTheyRest() async {
        let server = Server()
        let g = guesser(server)
        for prefix in ["Ca", "Cal", "Call", "Call the", "Call the accountant"] { g.write(prefix) }
        XCTAssertNil(g.guess)
        await until { g.guess != nil }
        XCTAssertEqual(g.size, .m)
        let asked = await server.asked
        XCTAssertEqual(asked, ["Call the accountant"])
    }

    func testTheSameWordsAreNeverAskedTwice() async {
        let server = Server()
        let g = guesser(server)
        g.write("Water the plants")
        await until { g.guess != nil }
        g.write("Water the plants and")
        g.write("Water  the plants ")
        await settle()
        XCTAssertEqual(g.size, .m)
        let asked = await server.asked
        XCTAssertEqual(asked, ["Water the plants"])
    }

    func testNothingIsAskedUnderThreeLettersOrWhereTheServerDoesntGuess() async {
        let server = Server()
        let g = guesser(server)
        g.write("Go")
        let quiet = guesser(server, allowed: false)
        quiet.write("Write the About page")
        await settle()
        XCTAssertNil(g.guess)
        XCTAssertNil(quiet.guess)
        let asked = await server.asked
        XCTAssertEqual(asked, [])
    }

    func testAnAnswerForWordsChangedSinceIsKeptButNotShown() async {
        let server = Server(delay: .milliseconds(120))
        await server.answer("Write the About page", .xl)
        let g = guesser(server)
        g.write("Write the About page")
        // Asked (after the pause); the words change while the answer is on its way.
        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertNil(g.guess)
        g.write("Gym")
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(g.guess?.size, .m)
        // Back to the first words: their answer is known, shown at once, not asked again.
        g.write("Write the About page")
        XCTAssertEqual(g.guess?.size, .xl)
        let asked = await server.asked
        XCTAssertEqual(asked, ["Write the About page", "Gym"])
    }

    func testThePersonsPickWinsUntilTheTaskIsAdded() async {
        let server = Server()
        let g = guesser(server)
        g.write("Prepare the slides")
        await until { g.guess != nil }
        g.pick(.xl)
        XCTAssertEqual(g.size, .xl)
        // Words still being written keep the pick.
        g.write("Prepare the slides for Monday")
        await settle()
        XCTAssertEqual(g.size, .xl)
        // Added: the next task starts afresh.
        g.added("Prepare the slides for Monday", sized: true) { _ in XCTFail("a sized task gets no guess") }
        XCTAssertNil(g.size)
        XCTAssertNil(g.picked)
        // Emptied: the pick goes too.
        g.write("Call")
        g.pick(.s)
        g.write("")
        XCTAssertNil(g.picked)
    }

    func testATaskAddedBeforeItsGuessCameGetsItWhenItComes() async {
        let server = Server(delay: .milliseconds(80))
        await server.answer("Review the pull request", .l)
        let g = guesser(server)
        g.write("Review the pull request")
        let given = Given()
        // Return before the words rested.
        g.added("Review the pull request", sized: false) { given.size = $0 }
        XCTAssertNil(g.guess)
        await until { given.size != nil }
        XCTAssertEqual(given.size, .l)
        let asked = await server.asked
        XCTAssertEqual(asked, ["Review the pull request"])
    }

    func testItStopsAskingOnceTheServerSaysNoForGood() async {
        let server = Server()
        await server.fail(with: .limit)
        let g = guesser(server)
        g.write("Book the dentist")
        await settle()
        XCTAssertNil(g.guess)
        await server.fail(with: nil)
        g.write("Book the dentist for Tuesday")
        await settle()
        XCTAssertNil(g.guess)
        let asked = await server.asked
        XCTAssertEqual(asked, ["Book the dentist"])
        // Another account starts afresh.
        g.use(account: "demo:b") { try await server.guess($0) }
        g.write("Book the dentist for Tuesday")
        await until { g.guess != nil }
        XCTAssertEqual(g.size, .m)
    }

    func testOfflineIsQuietAndTriesAgainForOtherWords() async {
        let server = Server()
        await server.fail(with: .offline)
        let g = guesser(server)
        g.write("Pay the electricity bill")
        await settle()
        XCTAssertNil(g.guess)
        await server.fail(with: nil)
        g.write("Pay the electricity bill today")
        await until { g.guess != nil }
        XCTAssertEqual(g.size, .m)
    }
}
