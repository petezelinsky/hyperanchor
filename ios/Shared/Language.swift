import Foundation
import Observation
import os
import WidgetKit

// The interface in the web's four languages (src/lib/i18n.ts). The words in the code are the English ones, and they are the
// key as well: `tr("Add task")` gives "Add task" in English and looks the same sentence up in the Russian, the Polish or
// the Belarusian list otherwise; a sentence a list doesn't have stays English. So nothing has to be named twice, and the
// code still reads as what it says.
//
// - `tr("Good morning, {name}", ["name": name])`: a sentence, with values put in.
// - `trn(n, "{n} task", "{n} tasks")`: a count. English has two forms; the others have three (1 задача, 2 задачи, 5 задач),
//   kept as a list of three under the singular sentence.
// - `tr("Open|action")`: a note after a bar tells two meanings of one English word apart; it is never shown.
//
// The lists (`words-ru.json`, …) are made of the web's own (src/lib/locales) and of what only the app says (ios/Locales) by
// `node scripts/ios-words.mjs`, which also checks that every sentence in the app is in every one of them.
//
// Which language: the device's, or the one chosen in Settings (the app's own, or iOS's page for the app: it is one choice).
// Whatever is drawn with `tr` is drawn anew at once when it changes.

enum Lang: String, CaseIterable, Sendable {
    case en, ru, pl, be

    /// Each by its own name, as Settings offers them.
    var name: String {
        switch self {
        case .en: "English"
        case .ru: "Русский"
        case .pl: "Polski"
        case .be: "Беларуская"
        }
    }

    /// How numbers and times are written. (Belarusian writes them just as Russian does.)
    var locale: Locale {
        switch self {
        case .en: Locale(identifier: "en_US")
        case .ru, .be: Locale(identifier: "ru_RU")
        case .pl: Locale(identifier: "pl_PL")
        }
    }

    /// Which of the three forms a count takes (0: one, 1: a few, 2: many).
    func form(_ n: Int) -> Int {
        let n = abs(n), ten = n % 10, hundred = n % 100
        if self == .pl ? n == 1 : ten == 1 && hundred != 11 { return 0 }
        return (2...4).contains(ten) && !(12...14).contains(hundred) ? 1 : 2
    }
}

/// The language on screen, and its words.
final class Language: Observable, Sendable {
    static let shared = Language()

    /// A sentence in one language; for a count, its three forms.
    enum Entry: Decodable, Sendable {
        case one(String)
        case forms([String])

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let one = try? c.decode(String.self) { self = .one(one) } else { self = .forms(try c.decode([String].self)) }
        }
    }

    private struct Spoken: Sendable {
        var lang = Lang.en
        var words: [String: Entry] = [:]
    }

    private let registrar = ObservationRegistrar()
    private let spoken: OSAllocatedUnfairLock<Spoken>

    private static let key = "AppleLanguages", shared_ = "language"

    private init() {
        let lang = Self.asked ?? (Self.isApp ? Self.preferred : Self.appChose ?? Self.preferred)
        spoken = OSAllocatedUnfairLock(initialState: Spoken(lang: lang, words: Self.list(lang)))
        if Self.isApp { Self.tellWidget(lang) }
    }

    var current: Lang {
        registrar.access(self, keyPath: \.current)
        return spoken.withLock { $0.lang }
    }

    /// Changes it everywhere at once, and keeps the choice: it is the same one iOS keeps for the app. The device's own
    /// language needs no keeping: the app goes on following the device.
    @MainActor
    func choose(_ lang: Lang) {
        if lang == Self.device { UserDefaults.standard.removeObject(forKey: Self.key) } else { UserDefaults.standard.set([lang.rawValue], forKey: Self.key) }
        guard lang != spoken.withLock({ $0.lang }) else { return }
        let next = Spoken(lang: lang, words: Self.list(lang))
        registrar.withMutation(of: self, keyPath: \.current) { spoken.withLock { $0 = next } }
        Self.tellWidget(lang)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The widget: the app may have changed it since this process began.
    func follow() {
        guard !Self.isApp, let lang = Self.appChose, lang != spoken.withLock({ $0.lang }) else { return }
        let next = Spoken(lang: lang, words: Self.list(lang))
        spoken.withLock { $0 = next }
    }

    /// The sentence in the language on screen (unfilled).
    fileprivate func word(_ text: String) -> String {
        registrar.access(self, keyPath: \.current)
        return spoken.withLock { spoken -> String? in
            if case .one(let word)? = spoken.words[text] { word } else { nil }
        } ?? Self.bare(text)
    }

    /// The form of a counted sentence that suits `n`.
    fileprivate func counted(_ n: Int, _ one: String, _ other: String) -> String {
        registrar.access(self, keyPath: \.current)
        return spoken.withLock { spoken -> String? in
            switch spoken.words[one] {
            case .one(let word)?: word
            case .forms(let forms)? where forms.count == 3: forms[spoken.lang.form(n)]
            default: nil
            }
        } ?? Self.bare(n == 1 ? one : other)
    }

    /// A sentence without its note: "Open|action" → "Open".
    private static func bare(_ text: String) -> String {
        guard let bar = text.lastIndex(of: "|"), text[text.index(after: bar)...].allSatisfy({ $0.isLetter || $0 == "-" }) else { return text }
        return String(text[..<bar])
    }

    // MARK: Where it comes from

    private static let isApp = Bundle.main.bundleURL.pathExtension == "app"

    /// The one the app is in: chosen for it (here or in iOS's settings), or the first of the device's that it has.
    private static var preferred: Lang { Bundle.main.preferredLocalizations.lazy.compactMap(Lang.init(tag:)).first ?? .en }

    /// The one it would be in if none was chosen.
    private static var device: Lang {
        let asked = CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? []
        return Bundle.preferredLocalizations(from: Lang.allCases.map(\.rawValue), forPreferences: asked).lazy.compactMap(Lang.init(tag:)).first ?? .en
    }

    /// `-lang ru`: for this launch only.
    private static var asked: Lang? {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "-lang").flatMap { arguments.indices.contains($0 + 1) ? Lang(rawValue: arguments[$0 + 1]) : nil }
    }

    /// The widget speaks as the app does.
    private static var appChose: Lang? {
        UserDefaults(suiteName: WidgetSnapshot.appGroup)?.string(forKey: shared_).flatMap(Lang.init(rawValue:))
    }

    private static func tellWidget(_ lang: Lang) {
        guard let shared = UserDefaults(suiteName: WidgetSnapshot.appGroup), shared.string(forKey: shared_) != lang.rawValue else { return }
        shared.set(lang.rawValue, forKey: shared_)
    }

    private static func list(_ lang: Lang) -> [String: Entry] {
        guard lang != .en, let url = Bundle.main.url(forResource: "words-\(lang.rawValue)", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }
}

private extension Lang {
    init?(tag: String) { self.init(rawValue: String(tag.prefix { $0 != "-" && $0 != "_" }).lowercased()) }
}

// MARK: - In the code

/// A sentence in the language on screen, with values put in where it has {them}.
func tr(_ text: String, _ vars: KeyValuePairs<String, any CustomStringConvertible> = [:]) -> String {
    fill(Language.shared.word(text), vars)
}

/// A count: `trn(3, "{n} task", "{n} tasks")`.
func trn(_ n: Int, _ one: String, _ other: String, _ vars: KeyValuePairs<String, any CustomStringConvertible> = [:]) -> String {
    let text = fill(Language.shared.counted(n, one, other), vars)
    return text.contains("{n}") ? text.replacingOccurrences(of: "{n}", with: num(n)) : text
}

/// Marks a sentence kept as data (a list of options, a label worked out elsewhere); `tr` translates it when it is shown.
func mark(_ text: String) -> String { text }

/// A number the way the language writes it: 10,000 / 10 000.
func num(_ n: Int) -> String { n.formatted(.number.locale(Language.shared.current.locale)) }
func num(_ n: Double) -> String { n.formatted(.number.locale(Language.shared.current.locale)) }

/// Puts values in, each once: what a value says is never read as a place for another.
func fill(_ text: String, _ vars: KeyValuePairs<String, any CustomStringConvertible>) -> String {
    guard !vars.isEmpty, text.contains("{") else { return text }
    var out = "", rest = text[...]
    while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
        let name = rest[rest.index(after: open)..<close]
        out += rest[..<open]
        out += vars.first { $0.key == name }.map { $0.value.description } ?? String(rest[open...close])
        rest = rest[rest.index(after: close)...]
    }
    return out + rest
}
