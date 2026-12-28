import Foundation

/// Speak, acted out for `-demo` and the UI tests: phrase by phrase, with the waits a person would meet. There is no speech
/// model and no Claude here: a recording says what the made-up voice said in it, and the rules this device reads by (`SaidTasks`) sort the
/// words into tasks.
///
/// To see how Speak bears with a real server: `-server live` (the network 60 ms, writing a phrase down 0.7 s, sorting it a second, as
/// measured on a bench), `slow`, `refuses` (Claude says no to every call) or `gone` (nothing can be reached); and `-hears "phrase|phrase"`:
/// what the server hears in place of what this device has heard.
extension DemoBackend {
    func speakLeft() async throws -> Int {
        try await roundTrip()
        return max(0, tokenLimit - tokensUsed)
    }

    func speak(_ ask: SpeakAsk, audio: Recording?) async throws -> AsyncThrowingStream<SpeakEvent, Error> {
        guard AIGate.isOpen else { throw AIFailure.notConfigured }
        do { try await roundTrip() } catch { throw AIFailure.offline }
        let server = Server.asked, waits = server?.waits ?? .init(hears: latency * 3, sorts: latency * 2, next: latency * 2)
        if server == .gone { throw AIFailure.offline }
        let left = try spend((ask.sort ? 600 : 0) + (audio.map { Int($0.seconds * 20) } ?? 0))
        return AsyncThrowingStream { continuation in
            let acting = Task {
                do {
                    var words = ask.words, sorts = waits.sorts
                    if audio != nil {
                        words = Self.heard(ask)
                        try await Task.sleep(for: waits.hears)
                        // (the real one begins to sort with this device's words, and is that much sooner where they are right)
                        if server != nil, words == ask.guess { sorts = max(.milliseconds(50), sorts - waits.hears) }
                        continuation.yield(.text(words))
                    }
                    for (i, change) in (ask.sort ? Self.changes(ask, words) : []).enumerated() {
                        try await Task.sleep(for: i == 0 ? sorts : waits.next)
                        if server == .refuses { throw AIFailure.failed }
                        continuation.yield(change)
                    }
                    continuation.yield(.done(left: left, open: ""))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in acting.cancel() }
        }
    }

    /// `-server`: how it behaves.
    private enum Server: String {
        case live, slow, refuses, gone

        static let asked = argument("-server").flatMap(Server.init)

        /// To write a phrase down, to sort its first task, and each one after it.
        struct Waits { let hears, sorts, next: Duration }
        var waits: Waits {
            switch self {
            case .live: .init(hears: .milliseconds(860), sorts: .milliseconds(1000), next: .milliseconds(250))
            case .slow: .init(hears: .milliseconds(2660), sorts: .seconds(4), next: .milliseconds(500))
            case .refuses, .gone: .init(hears: .milliseconds(860), sorts: .milliseconds(300), next: .zero)
            }
        }
    }

    private static func argument(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    /// `-hears`: the voice's phrases as the server hears them.
    private static let hears = argument("-hears")?.split(separator: "|").map(String.init) ?? []

    /// What a recording is taken to say: the phrase of the made-up voice this device heard in it, or else the one after those said before.
    private static func heard(_ ask: SpeakAsk) -> String {
        let phrases = SimulatedVoice.phrases
        guard let i = phrases.firstIndex(of: ask.guess) ?? (ask.guess.isEmpty ? phrases.firstIndex { !ask.earlier.contains($0) } : nil) else { return ask.guess }
        return hears.indices.contains(i) ? hears[i] : phrases[i]
    }

    /// What the words change in the list. (Nobody reads them after this: nothing is left out.)
    private static func changes(_ ask: SpeakAsk, _ words: String) -> [SpeakEvent] {
        let before = SaidTasks.read(ask.earlier, today: ask.today, day: ask.day, weekStart: ask.weekStart, last: true, alone: true)
        let said = SaidTasks.read(words, after: ask.open, today: ask.today, day: before.day, weekStart: ask.weekStart, before: ask.list.last?.title, last: true, alone: true)
        var changes = said.tasks.map { SpeakEvent.add(noted($0)) }
        if said.bends, let last = ask.list.last { changes.insert(.change(n: ask.list.count, said.bent(last)), at: 0) }
        if let back = said.takesBack, let i = SaidTasks.meant(by: back, in: ask.list) { changes.append(.remove(n: i + 1)) }
        return changes
    }

    /// "Book the flights for March, window seat": what follows goes beside the task.
    private static func noted(_ task: TaskDraft) -> TaskDraft {
        var task = task
        let parts = task.title.split(separator: ", ", omittingEmptySubsequences: false)
        if parts.count == 2, task.notes.isEmpty, task.title.hasPrefix("Book ") { (task.title, task.notes) = (String(parts[0]), parts[1].prefix(1).uppercased() + parts[1].dropFirst()) }
        return task
    }
}
