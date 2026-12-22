import XCTest
@testable import Hyperanchor

/// Speak, as the app holds it (`SpeakModel`; the web's useSpeak.ts): what is said goes into the list while the person
/// talks, at its top and in the order it was said; Done leaves at once and the rest catches up; one Undo takes back
/// everything; and the person is back where they were when nothing came of it.
@MainActor
final class SpeakModelTests: XCTestCase {
    private let today = DayKey("2026-12-21")!
    private var tomorrow: DayKey { today.adding(days: 1) }
    private var server: TalkServer!
    private var store: TaskStore!
    private var router: Router!
    private var toaster: Toaster!
    private var speak: SpeakModel!

    override func setUp() async throws {
        make()
    }

    override func tearDown() async throws {
        speak.stop()
    }

    private func make(tab: Router.Tab = .day) {
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        server = TalkServer(today: today)
        store = TaskStore(backend: backend, cache: nil)
        router = Router(today: today, tab: tab)
        toaster = Toaster()
        var pace = SpeakModel.Pace()
        pace.talk.againAfter = [.milliseconds(10)]
        pace.more = .milliseconds(30)
        pace.stay = .milliseconds(80)
        pace.apart = .milliseconds(10)
        pace.held = .milliseconds(30)
        pace.leave = .milliseconds(40)
        speak = SpeakModel(backend: backend, store: store, router: router, toaster: toaster, clock: TodayClock(fixed: today),
                           prefs: Preferences(defaults: UserDefaults(suiteName: "SpeakModelTests")!), simulated: true, pace: pace) { [server] ask, audio in
            try await server!.send(ask, audio)
        }
    }

    /// Waits until something is so (or gives up after two seconds).
    private func until(_ what: String = "", line: UInt = #line, _ isSo: () -> Bool) async {
        for _ in 0..<400 where !isSo() { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(isSo(), "waited in vain \(what)", line: line)
    }

    private var calls: [TalkServer.Call] { server.calls }
    private var titles: [String] { store.openInOrder(on: today).map(\.title) }

    /// A phrase is over, and the person talks on (or not: `last`).
    private func say(_ words: String, last: Bool = false) {
        speak.hear(.written(words), last: last, in: speak.session)
    }

    /// Done, with nothing more to come.
    private func done() {
        speak.done(coming: false)
        speak.finish(in: speak.session)
    }

    // MARK: The screen and the list

    func testWithTheFirstPhraseTheListComesOnWithAPlaceKeptForItsTask() async {
        speak.open()
        XCTAssertEqual(speak.stage, .sky)
        XCTAssertTrue(router.showSpeak)
        XCTAssertNil(speak.spoken)
        say("call mom")
        XCTAssertEqual(speak.spoken, Spoken(day: today, ids: [], waiting: true))
        await until { speak.stage == .list }
        XCTAssertFalse(speak.rising)
        calls[0].add("Call mom")
        await until { titles == ["Call mom"] }
        XCTAssertEqual(speak.spoken?.ids.count, 1)
        XCTAssertEqual(speak.spoken?.waiting, false, "it takes the place kept for it")
        await until("for the place of one more") { speak.spoken?.waiting == true }
        calls[0].done()
        await until { speak.spoken?.waiting == false }
    }

    func testWhatIsSaidStandsAtTheTopInTheOrderItWasSaid() async {
        store.create(title: "Water the plants", date: today)
        speak.open()
        say("call mom, buy bread")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].add("Buy bread")
        calls[0].done()
        say("and milk")
        await until { calls.count == 2 }
        calls[1].add("Buy milk")
        calls[1].done()
        await until { titles.count == 4 }
        XCTAssertEqual(titles, ["Call mom", "Buy bread", "Buy milk", "Water the plants"])
        XCTAssertEqual(speak.spoken?.ids.compactMap { store.task($0)?.title }, ["Call mom", "Buy bread", "Buy milk"])
    }

    func testDoneLeavesAtOnceAndTheLastPhraseCatchesUp() async {
        speak.open()
        say("call mom")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done()
        await until { speak.stage == .list && speak.spoken?.waiting == false }
        // The listener still has the last words in hand.
        speak.done(coming: true)
        XCTAssertEqual(speak.stage, .leaving)
        XCTAssertFalse(router.showSpeak, "the page is the person's again")
        XCTAssertEqual(speak.spoken?.waiting, true)
        XCTAssertTrue(speak.unfinished)
        await until { speak.stage == .off }
        XCTAssertNil(speak.screen)
        say("and buy bread", last: true)
        speak.finish(in: speak.session)
        await until { calls.count == 2 }
        XCTAssertTrue(calls[1].ask.last)
        XCTAssertNil(toaster.current)
        calls[1].add("Buy bread", tomorrow)
        calls[1].done()
        await until { toaster.current != nil }
        XCTAssertEqual(toaster.current?.message, "Added 2 tasks")
        XCTAssertEqual(toaster.current?.actionLabel, "Undo")
        XCTAssertFalse(speak.unfinished)
    }

    func testTheMessageNamesTheDayWhenThereIsJustOne() async {
        speak.open()
        say("tomorrow call mom", last: true)
        done()
        await until { calls.count == 1 }
        calls[0].add("Call mom", tomorrow)
        calls[0].done()
        await until { toaster.current != nil }
        XCTAssertEqual(toaster.current?.message, "Added 1 task for tomorrow")
    }

    // MARK: What the person does meanwhile

    func testACorrectionChangesTheTaskAndAChangeByHandWinsOverIt() async throws {
        speak.open()
        say("call mom and the dentist")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].add("Call the dentist")
        calls[0].done()
        await until { titles.count == 2 }
        let (mom, dentist) = (store.openInOrder(on: today)[0].id, store.openInOrder(on: today)[1].id)
        say("no, both tomorrow")
        await until { calls.count == 2 }
        store.edit(mom, TaskPatch(title: "Call Mom at noon"))
        calls[1].change(1, "Call mom", tomorrow)
        calls[1].change(2, "Call the dentist", tomorrow)
        calls[1].done()
        await until { store.task(dentist)?.date == tomorrow }
        XCTAssertEqual(store.task(mom)?.title, "Call Mom at noon")
        XCTAssertEqual(store.task(mom)?.date, today)
        XCTAssertEqual(speak.spoken?.ids, [mom, dentist], "it stays where it was said")
        // The next request knows of the change.
        say("forget mom")
        await until { calls.count == 3 }
        XCTAssertEqual(calls[2].ask.list.map(\.title), ["Call Mom at noon", "Call the dentist"])
        calls[2].remove(1)
        calls[2].done()
        await until { store.task(mom) == nil }
        XCTAssertEqual(speak.spoken?.ids, [dentist])
        XCTAssertEqual(speak.count, 1)
    }

    func testAWordBeingChangedByHandIsLeftAlone() async {
        speak.open()
        say("call mom")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done()
        await until { titles.count == 1 }
        let id = store.openInOrder(on: today)[0].id
        say("I mean dad")
        await until { calls.count == 2 }
        speak.editing = id
        calls[1].change(1, "Call dad", today)
        calls[1].done()
        await until { speak.spoken?.waiting == false }
        XCTAssertEqual(store.task(id)?.title, "Call mom")
    }

    func testATaskMovedByHandGoesWhereItIsPut() async {
        store.create(title: "Water the plants", date: today)
        speak.open()
        say("tomorrow call mom, buy bread")
        await until { calls.count == 1 }
        calls[0].add("Call mom", tomorrow)
        calls[0].add("Buy bread")
        calls[0].done()
        await until { titles.count == 2 }
        let (mom, bread, plants) = (speak.spoken!.ids[0], speak.spoken!.ids[1], store.openInOrder(on: today)[1].id)
        XCTAssertTrue(speak.put(store.task(mom)!))
        // Put before another one said, it stands among them; under them all, in its own day.
        speak.moved(plants, before: bread)
        XCTAssertEqual(speak.spoken?.ids, [mom, plants, bread])
        speak.moved(mom, before: nil)
        XCTAssertEqual(speak.spoken?.ids, [plants, bread, mom])
        // Sent to another day by hand, it is there already.
        store.edit(mom, TaskPatch(date: tomorrow.adding(days: 3)))
        XCTAssertFalse(speak.put(store.task(mom)!))
    }

    func testOneUndoTakesBackEverythingWithWhatIsStillOnItsWay() async {
        speak.open()
        say("call mom, buy bread")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].add("Buy bread")
        calls[0].done()
        await until { titles.count == 2 }
        say("and milk", last: true)
        done()
        await until { calls.count == 2 }
        XCTAssertEqual(store.undoLast(), "2 tasks removed")
        XCTAssertTrue(titles.isEmpty)
        XCTAssertNil(speak.spoken)
        calls[1].add("Buy milk")
        calls[1].done()
        try? await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(titles.isEmpty, "what was on its way doesn't come after it")
        XCTAssertNil(toaster.current)
    }

    func testTakenBackWhileThePersonTalksTheNextPhraseStartsAnew() async {
        speak.open()
        say("call mom")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done()
        await until { titles.count == 1 && speak.stage == .list }
        XCTAssertEqual(store.undoLast(), "Task removed")
        XCTAssertEqual(speak.spoken, Spoken(day: today, ids: [], waiting: false))
        say("buy bread", last: true)
        done()
        await until { calls.count == 2 }
        XCTAssertTrue(calls[1].ask.list.isEmpty)
        XCTAssertEqual(calls[1].ask.earlier, "")
        calls[1].add("Buy bread")
        calls[1].done()
        await until { toaster.current?.message == "Added 1 task for today" }
        XCTAssertEqual(titles, ["Buy bread"])
    }

    // MARK: Once it is over

    func testTasksOfOtherDaysLeaveTheListAMomentLater() async {
        speak.open()
        say("call mom, tomorrow buy bread", last: true)
        done()
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].add("Buy bread", tomorrow)
        calls[0].done()
        await until { toaster.current != nil }
        let bread = store.openInOrder(on: tomorrow)[0].id
        XCTAssertEqual(speak.spoken?.ids.last, bread, "it can be seen first")
        await until { speak.leaving[bread] == 1 }
        await until { speak.spoken == nil }
        XCTAssertEqual(speak.leaving[bread], 1, "its row doesn't come back as the list closes up")
        speak.open()
        XCTAssertTrue(speak.leaving.isEmpty)
    }

    func testATaskTheyHaveTakenUpWaitsForThem() async {
        speak.open()
        say("tomorrow buy bread", last: true)
        done()
        await until { calls.count == 1 }
        calls[0].add("Buy bread", tomorrow)
        calls[0].done()
        await until { toaster.current != nil }
        router.selectedTask = store.openInOrder(on: tomorrow)[0].id
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertNotNil(speak.spoken)
        router.selectedTask = nil
        await until { speak.spoken == nil }
    }

    // MARK: Where the person was

    func testFromAnotherPageTheDayComesOnAndBackWhenNothingCameOfIt() async {
        make(tab: .week)
        router.selected = tomorrow
        speak.open()
        XCTAssertEqual(router.tab, .week, "not before something is said")
        say("well")
        XCTAssertEqual(router.tab, .day)
        XCTAssertEqual(router.selected, today, "today, from a page that is no day")
        await until { speak.stage == .list }
        done()
        await until { calls.count == 1 }
        calls[0].done()
        await until { toaster.current != nil }
        XCTAssertEqual(toaster.current?.message, "No tasks in that. Say what you need to do, and when.")
        XCTAssertEqual(toaster.current?.actionLabel, "Speak again")
        XCTAssertEqual(router.tab, .week)
        XCTAssertEqual(router.selected, tomorrow)
    }

    func testTasksSaidWithoutADayAreForTheDayOnScreenUnlessItIsGone() async {
        router.selected = tomorrow
        speak.open()
        say("call mom", last: true)
        await until { calls.count == 1 }
        XCTAssertEqual(calls[0].ask.day, tomorrow)
        XCTAssertEqual(calls[0].ask.today, today)
        make()
        router.selected = today.adding(days: -1)
        speak.open()
        say("call mom", last: true)
        await until { calls.count == 1 }
        XCTAssertEqual(calls[0].ask.day, today)
    }

    func testFromFocusBackToFocus() async {
        router.focus = true
        speak.open()
        XCTAssertFalse(router.focus, "the screen isn't behind it")
        speak.cancel()
        await until { speak.stage == .off }
        XCTAssertTrue(router.focus)
        XCTAssertNil(speak.spoken)
    }

    func testOnAnotherPageWhatWasSaidStandsWhereItBelongs() async {
        speak.open()
        say("call mom")
        await until { speak.stage == .list && calls.count == 1 }
        router.tab = .goals
        speak.pageChanged()
        XCTAssertNil(speak.spoken)
        calls[0].add("Call mom")
        calls[0].done()
        await until { titles == ["Call mom"] }
        done()
        await until { speak.stage == .off }
        XCTAssertEqual(router.tab, .goals, "they stay there")
    }

    // MARK: What stands in the way

    func testWhatCantGetThroughIsSaidByTheScreenAndThenByTheList() async {
        speak.open()
        say("call mom")
        await until { calls.count == 1 }
        calls[0].refuse(.busy)
        await until { calls.count == 2 }
        calls[1].refuse(.busy)
        await until { speak.trouble == .busy }
        XCTAssertNil(toaster.current, "the screen says it itself")
        done()
        XCTAssertEqual(toaster.current?.message, "The sorter is busy right now.")
        XCTAssertEqual(toaster.current?.actionLabel, "Try again")
        XCTAssertEqual(speak.spoken?.waiting, true, "it is kept")
        toaster.runAction()
        await until { calls.count == 3 }
        calls[2].add("Call mom")
        calls[2].done()
        await until { toaster.current?.message == "Added 1 task for today" }
        XCTAssertNil(speak.trouble)
    }

    func testBackOnTheNetworkItGoesOnByItself() async {
        speak.networkChanged(available: false)
        speak.open()
        say("call mom")
        await until { calls.count == 1 }
        calls[0].refuse(APIError.offline)
        await until { speak.trouble == .offline }
        done()
        XCTAssertEqual(toaster.current?.actionLabel, "Try again")
        speak.networkChanged(available: true)
        XCTAssertNil(toaster.current, "nothing stands in the way any more")
        await until { calls.count == 2 }
        XCTAssertEqual(calls[1].ask.words, "call mom")
    }

    func testWithTodaysTokensUsedUpTheScreenLeavesAndTheListSaysWhy() async {
        speak.open()
        say("call mom")
        await until { speak.stage == .list && calls.count == 1 }
        calls[0].refuse(.limit)
        await until { speak.stage == .leaving }
        XCTAssertEqual(toaster.current?.message, VoiceCopy.limit)
        XCTAssertNil(speak.spoken)
        await until { speak.stage == .off }
    }

    // MARK: Opened again

    func testOpenedAgainBeforeTheLastTasksHaveComeTheSameTalkGoesOn() async {
        speak.open()
        let first = speak.session
        say("call mom")
        await until { calls.count == 1 }
        speak.done(coming: true)
        speak.open()
        XCTAssertEqual(speak.stage, .sky)
        // What the first opening still sends doesn't end the talk.
        speak.hear(.written("and dad"), last: true, in: first)
        speak.finish(in: first)
        calls[0].add("Call mom")
        calls[0].done()
        await until { calls.count == 2 }
        XCTAssertFalse(calls[1].ask.last)
        calls[1].add("Call dad")
        calls[1].done()
        await until { titles.count == 2 }
        XCTAssertNil(toaster.current)
        say("buy bread", last: true)
        done()
        await until { calls.count == 3 }
        calls[2].add("Buy bread")
        calls[2].done()
        await until { toaster.current?.message == "Added 3 tasks for today" }
        XCTAssertEqual(store.undoLast(), "3 tasks removed")
    }

    func testTheAppGoingToTheBackgroundEndsListeningAsDoneWould() async {
        speak.open()
        let screen = speak.screen!
        await screen.start()
        await until("for the first words") { !screen.words.isEmpty }
        XCTAssertTrue(speak.movedToBackground())
        XCTAssertEqual(speak.stage, .leaving)
        await until("for the phrase") { calls.count == 1 }
        XCTAssertTrue(calls[0].ask.last)
        XCTAssertTrue(speak.unfinished)
        calls[0].text("tomorrow")
        calls[0].done()
        await until { !speak.unfinished }
    }

    // MARK: The screen's own steps

    func testTheScreenListensAPhraseAtATimeAndLetsGoOfTheWordsThatAreTasks() async {
        speak.open()
        let screen = speak.screen!
        XCTAssertEqual(screen.step(over: false), .listen)
        await screen.start()
        await until("for the first phrase") { calls.count == 1 }
        XCTAssertEqual(calls[0].ask.guess, SimulatedVoice.phrases[0])
        XCTAssertEqual(screen.words.map(\.text).joined(separator: " "), SimulatedVoice.phrases[0], "they stay until they are tasks")
        await until { speak.stage == .list }
        calls[0].text(SimulatedVoice.phrases[0])
        calls[0].add("Call the dentist about the crown", tomorrow)
        calls[0].done()
        await until { screen.words.first?.text != "Tomorrow" }
        await until("for the next phrase") { calls.count == 2 }
        screen.done()
        XCTAssertEqual(speak.stage, .leaving)
        XCTAssertFalse(screen.listening)
        calls[1].text(SimulatedVoice.phrases[1])
        calls[1].add("Buy oat milk", tomorrow)
        calls[1].done()
        await until { toaster.current?.message == "Added 2 tasks for tomorrow" }
    }

    func testDoneBeforeAnythingWasSaidSaysSoAndCanGoOn() async {
        speak.open()
        let screen = speak.screen!
        await screen.start()
        screen.done()
        await until { screen.problem != nil }
        XCTAssertEqual(speak.stage, .sky)
        XCTAssertEqual(screen.problem?.message, "Nothing was heard. Try again a little closer to the microphone.")
        XCTAssertEqual(screen.step(over: false), .idle)
        screen.listen()
        XCTAssertNil(screen.problem)
        XCTAssertEqual(screen.step(over: false), .listen)
        speak.cancel()
        await until { speak.stage == .off }
        XCTAssertTrue(calls.isEmpty)
    }

    func testWhatIsTypedGoesTheSameWay() async {
        speak.open(typing: true)
        let screen = speak.screen!
        XCTAssertEqual(screen.step(over: false), .type)
        speak.typed = "call mom"
        screen.send()
        XCTAssertEqual(speak.stage, .leaving)
        await until { calls.count == 1 }
        XCTAssertNil(calls[0].audio)
        XCTAssertEqual(calls[0].ask.words, "call mom")
        XCTAssertTrue(calls[0].ask.last)
        calls[0].done()
        await until { toaster.current?.actionLabel == "Try again" }
        XCTAssertEqual(speak.typed, "call mom", "there to say another way")
        toaster.runAction()
        XCTAssertEqual(speak.screen?.typing, true)
        speak.screen?.send()
        await until { calls.count == 2 }
        calls[1].add("Call mom")
        calls[1].done()
        await until { titles == ["Call mom"] }
        XCTAssertEqual(speak.typed, "")
    }
}
