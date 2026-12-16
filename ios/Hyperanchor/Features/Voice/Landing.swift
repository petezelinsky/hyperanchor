import Foundation

/// Speak on iPad: the words said become the tasks (src/components/voice/landing.ts). Each new task's title flies from
/// where its words were said to its row, and its day from the word that named it; what can't be traced back fades in.
/// `Landing.plan` works out where each task came from (pure, the web's `landings`, checked against its own output in
/// `SkyParityTests`); `SkyStage` plays it.
enum Landing {
    /// Where a task came from: the spoken words its title was said as (`words`), the first of them (`from`) and where
    /// it starts in the title (`at`, in UTF-16 units, as the web counts); the spoken word that named its day.
    struct Source: Equatable, Sendable {
        struct Title: Equatable, Sendable {
            let from: Int
            let at: Int
            let words: [Int]
        }

        let title: Title?
        let day: Int?
    }

    /// A word as it is compared: lower case, letters and digits only.
    static func key(_ word: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in word.lowercased().unicodeScalars where isLetterOrDigit(scalar) {
            out.append(scalar)
        }
        return String(out)
    }

    /// `\p{L}` and `\p{N}`: any letter, any number.
    private static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber:
            return true
        default:
            return false
        }
    }

    /// The same word, or the same stem of a longer one ("dentist" and "dentist's"): the web compares UTF-16 units.
    static func same(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let ua = Array(a.utf16)
        let ub = Array(b.utf16)
        return ua.count >= 5 && ub.count >= 5 && ua[0..<5] == ub[0..<5]
    }

    /// Whether `word` starts with `prefix`, unit by unit.
    private static func starts(_ word: String, with prefix: String) -> Bool {
        let w = Array(word.utf16)
        let p = Array(prefix.utf16)
        return w.count >= p.count && w[0..<p.count] == p[0...]
    }

    /// The web's `\s`: what separates words.
    static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
            return true
        default:
            return false
        }
    }

    /// The runs of `text` between spaces, with where each starts (UTF-16 units).
    static func runs(_ text: String) -> [(word: String, at: Int)] {
        var out: [(word: String, at: Int)] = []
        var current = String.UnicodeScalarView()
        var start = 0
        var offset = 0
        for scalar in text.unicodeScalars {
            if isSpace(scalar) {
                if !current.isEmpty {
                    out.append((String(current), start))
                    current = String.UnicodeScalarView()
                }
            } else {
                if current.isEmpty { start = offset }
                current.append(scalar)
            }
            offset += scalar.utf16.count
        }
        if !current.isEmpty { out.append((String(current), start)) }
        return out
    }

    /// The words of a sentence, as the screen shows them.
    static func words(_ text: String) -> [String] {
        runs(text).map { $0.word }
    }

    /// For each task, in order, the words it came from. Tasks are looked for one after another (each after the words
    /// of the one before, then anywhere), and a word said once is used once.
    static func plan(spoken: [String], tasks: [(title: String, day: String)]) -> [Source] {
        let keys = spoken.map(key)
        var used = [Bool](repeating: false, count: keys.count)
        var cursor = 0
        func find(_ k: String, from: Int) -> Int {
            var i = max(0, from)
            while i < keys.count {
                if !used[i], same(keys[i], k) { return i }
                i += 1
            }
            i = 0
            while i < min(from, keys.count) {
                if !used[i], same(keys[i], k) { return i }
                i += 1
            }
            return -1
        }
        var out: [Source] = []
        for task in tasks {
            let parts = runs(task.title).map { (k: key($0.word), at: $0.at) }
            var words: [Int] = []
            var lead = -1
            var last = -1
            for (j, part) in parts.enumerated() {
                // a lone letter ("a") is too common to place a title by
                if part.k.isEmpty || (part.k.utf16.count < 2 && lead < 0) { continue }
                let at = find(part.k, from: last >= 0 ? last + 1 : cursor)
                if at < 0 { continue }
                used[at] = true
                words.append(at)
                if lead < 0 { lead = j }
                last = max(last, at)
            }
            // the title starts earlier if the words before it were said right before it too ("a" in "a gift for Mia")
            var first = lead >= 0 ? words[0] : -1
            var j = lead - 1
            while j >= 0, first > 0, !parts[j].k.isEmpty, !used[first - 1], same(keys[first - 1], parts[j].k) {
                first -= 1
                used[first] = true
                words.append(first)
                lead = j
                j -= 1
            }
            // its day: a word near the title's that the day's label begins with ("Tue" in "Tuesday", "Today"), after it
            // first
            let label = key(firstToken(task.day))
            var dayAt: Int?
            if label.utf16.count >= 2 {
                let after = last >= 0 ? last + 1 : cursor
                let before = first >= 0 ? first : after
                let near = (0..<8).map { after + $0 } + (0..<4).map { before - 1 - $0 }
                if let hit = near.first(where: { $0 >= 0 && $0 < keys.count && !used[$0] && starts(keys[$0], with: label) }) {
                    used[hit] = true
                    dayAt = hit
                }
            }
            cursor = max(cursor, last + 1, dayAt.map { $0 + 1 } ?? 0)
            let title = lead >= 0 ? Source.Title(from: first, at: parts[lead].at, words: words) : nil
            out.append(Source(title: title, day: dayAt))
        }
        return out
    }

    /// The first part of a day's label, up to a space or a comma ("Tue" of "Tue, Dec 22").
    private static func firstToken(_ label: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in label.unicodeScalars {
            if isSpace(scalar) || scalar == "," { break }
            out.append(scalar)
        }
        return String(out)
    }

    /// `text` before and from `at` (UTF-16 units).
    static func split(_ text: String, at: Int) -> (before: String, rest: String) {
        let units = text.utf16
        guard at > 0, let index = units.index(units.startIndex, offsetBy: at, limitedBy: units.endIndex),
              let split = index.samePosition(in: text) else { return ("", text) }
        return (String(text[..<split]), String(text[split...]))
    }

    // MARK: Timing (ms in the web)

    /// A flight: how long, and its curve.
    static let flight: Double = 0.78
    static let ease = SkyBezier(0.62, 0, 0.18, 1)
    /// Each task a little after the one before.
    static let stagger: Double = 0.09
    /// When the row of task `i` settles around its title.
    static func settle(_ i: Int) -> Double { 0.64 + Double(i) * stagger }
}
