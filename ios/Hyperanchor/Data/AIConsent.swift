import Foundation
import Observation
import os

/// The person's consent to the AI (the web's AiConsent.tsx). Size guesses, Speak, "Plan with AI" and the AI summary send
/// their words to Anthropic's Claude, and Speak's recording to OpenAI to be written down; nothing goes to either until
/// they allow it (App Store Review Guideline 5.1.2(i)). The question is asked once, when the app opens with the AI on
/// offer and nothing was answered yet; Speak, Summarize and "Plan with AI" ask again when used while it is off; Settings →
/// AI features changes the answer. It is kept on this device for each account: another account signing in here is asked
/// afresh, and a deleted account's answer goes with it.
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

    @ObservationIgnored private var defaults: UserDefaults
    @ObservationIgnored private(set) var account: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The person allowed the AI on this device.
    var granted: Bool { answer == .yes }

    /// The first question is due: someone is signed in and hasn't answered.
    var unanswered: Bool { account != nil && answer == nil }

    /// The signed-in account (nil: signed out), and where answers are kept. `fixed`: an answer for this launch only
    /// (`-aiConsent` with `-demo`: tests and screenshots), `.some(nil)` to be asked.
    func use(account: String?, defaults: UserDefaults, fixed: Answer?? = nil) {
        self.defaults = defaults
        self.account = account
        if let fixed {
            answer = account == nil ? nil : fixed
        } else {
            answer = account.flatMap { Self.stored(in: defaults)[$0] }.flatMap(Answer.init)
        }
        AIGate.set(granted)
    }

    /// Allow: the AI features work from now on.
    func allow() { set(.yes) }

    /// Not now (or turned off in Settings): nothing goes to the AI; the features ask again when used.
    func decline() { set(.no) }

    /// The account is gone: its answer goes with it.
    func forget(account: String) {
        var all = Self.stored(in: defaults)
        all[account] = nil
        defaults.set(all, forKey: Self.key)
        if account == self.account { answer = nil }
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

    private static func stored(in defaults: UserDefaults) -> [String: String] {
        defaults.dictionary(forKey: key) as? [String: String] ?? [:]
    }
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
