import Foundation
import Observation
import os

/// The person's consent to the AI (the web's AiConsent.tsx). Size guesses, Speak, "Plan with AI", the AI summary, the
/// obstacles on the Roadmap and the Agent send their words to Anthropic's Claude, and Speak's recording to OpenAI to be written down; nothing goes to either until
/// they allow it (App Store Review Guideline 5.1.2(i)). The question is asked once, when the app opens with the AI on
/// offer and nothing was answered yet (on someone's first visit not before they use it: `FirstSteps.justCame`); Speak, Summarize and "Plan with AI" ask again when used while it is off; Settings →
/// AI features changes the answer. It is kept on this device for each account: another account signing in here is asked
/// afresh, and a deleted account's answer goes with it.
///
/// Up to version 1.0.1 the app had no Roadmap and no Agent, and the question didn't speak of them: whoever allowed the AI by
/// then is asked about each once more, apart, as it is first used (as the web asks about the words shown while speaking).
@MainActor
@Observable
final class AIConsent {
    enum Answer: String, Sendable {
        case yes, no
    }

    /// The app's, set up with the signed-in account (`AppModel`).
    static let shared = AIConsent()

    /// The signed-in account's answer on this device; nil: not asked yet (or no one is signed in).
    private(set) var answer: Answer?
    /// The account knows what the obstacles on the Roadmap send, and has answered: with the question itself, or asked apart.
    private(set) var knowsObstacles = false
    /// The same of the Agent, and what it sends.
    private(set) var knowsAgent = false

    @ObservationIgnored private var defaults: UserDefaults
    @ObservationIgnored private(set) var account: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The person allowed the AI on this device.
    var granted: Bool { answer == .yes }

    /// The first question is due: someone is signed in and hasn't answered.
    var unanswered: Bool { account != nil && answer == nil }

    /// The obstacles are still to be asked about, apart.
    var obstaclesUnasked: Bool { granted && !knowsObstacles }
    /// The Agent is, too.
    var agentUnasked: Bool { granted && !knowsAgent }

    /// The signed-in account (nil: signed out), and where answers are kept. `fixed`: an answer for this launch only
    /// (`-aiConsent` with `-demo`: tests and screenshots), `.some(nil)` to be asked; `early`: one given before the question
    /// spoke of the obstacles.
    func use(account: String?, defaults: UserDefaults, fixed: Answer?? = nil, early: Bool = false) {
        self.defaults = defaults
        self.account = account
        if let fixed {
            answer = account == nil ? nil : fixed
            knowsObstacles = answer != nil && !early
            knowsAgent = knowsObstacles
        } else {
            answer = account.flatMap { Self.stored(in: defaults)[$0] }.flatMap(Answer.init)
            knowsObstacles = account.map { Self.told(Self.toldKey, in: defaults).contains($0) } ?? false
            knowsAgent = account.map { Self.told(Self.agentKey, in: defaults).contains($0) } ?? false
        }
        AIGate.set(granted)
    }

    /// Allow: the AI features work from now on, the obstacles and the Agent among them (the question names them).
    func allow() {
        set(.yes)
        answeredObstacles()
        allowedAgent()
    }

    /// The question about the obstacles alone is answered, either way (whether they are looked for is a setting of its own).
    func answeredObstacles() {
        guard !knowsObstacles else { return }
        knowsObstacles = true
        tell(Self.toldKey)
    }

    /// The Agent alone is allowed. (Not now leaves it off, and it asks again when used.)
    func allowedAgent() {
        guard !knowsAgent else { return }
        knowsAgent = true
        tell(Self.agentKey)
    }

    private func tell(_ key: String) {
        guard let account else { return }
        defaults.set(Self.told(key, in: defaults).filter { $0 != account } + [account], forKey: key)
    }

    /// Not now (or turned off in Settings): nothing goes to the AI; the features ask again when used.
    func decline() { set(.no) }

    /// The account is gone: its answer goes with it.
    func forget(account: String) {
        var all = Self.stored(in: defaults)
        all[account] = nil
        defaults.set(all, forKey: Self.key)
        for key in [Self.toldKey, Self.agentKey] { defaults.set(Self.told(key, in: defaults).filter { $0 != account }, forKey: key) }
        if account == self.account { (answer, knowsObstacles, knowsAgent) = (nil, false, false) }
        AIGate.set(granted)
    }

    private func set(_ new: Answer) {
        answer = new
        AIGate.set(granted)
        guard let account else { return }
        var all = Self.stored(in: defaults)
        all[account] = new.rawValue
        defaults.set(all, forKey: Self.key)
    }

    private static let key = "aiConsent"
    private static let toldKey = "aiConsentObstacles", agentKey = "aiConsentAgent"

    private static func stored(in defaults: UserDefaults) -> [String: String] {
        defaults.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    private static func told(_ key: String, in defaults: UserDefaults) -> [String] { defaults.stringArray(forKey: key) ?? [] }
}

/// What the backend checks before anything goes to an AI (`HTTPBackend`, and the demo's in-memory one alike): shut
/// until the person allows it. The screens ask first and never call while it is shut; this is the last guard, in case
/// one forgot.
enum AIGate {
    private static let open = OSAllocatedUnfairLock(initialState: false)

    static var isOpen: Bool { open.withLock { $0 } }

    static func set(_ on: Bool) { open.withLock { $0 = on } }

    /// Throws where the person hasn't allowed the AI: to the screens it is the AI not being there, which they word already.
    static func check() throws {
        guard isOpen else { throw AIFailure.notConfigured }
    }
}
