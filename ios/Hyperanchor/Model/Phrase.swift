import Foundation

/// Facts about one thing, said one after another in a line, the way a person writes them: with commas.
enum Phrase {
    /// "Every day, 30 days", "127 days, on time so far": what there is of them. All but the first are within the sentence, and begin small.
    static func of(_ parts: [String?]) -> String {
        parts.compactMap(\.self).filter { !$0.isEmpty }.enumerated().map { $0 == 0 ? $1 : inner($1) }.joined(separator: ", ")
    }
    static func of(_ parts: String?...) -> String { of(parts) }

    /// Words within a sentence: "On time" is "on time" there. (Not for names, and not for days: `day`.)
    static func inner(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }

    /// A day within a sentence: "today", "Sunday" («воскресенье»), "Dec 27".
    static func day(_ s: String) -> String {
        let today = DayKey.today()
        return (-1...1).contains { Dates.relative(today.adding(days: $0), today: today) == s } ? s.lowercased() : Dates.midSentence(s)
    }
}

extension String {
    /// Several lines on one: each goes on after a comma, unless it ends with a mark of its own.
    var onOneLine: String {
        components(separatedBy: .newlines).map { $0.withoutBullet.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.reduce(into: "") { line, next in
            guard let end = line.last else { return line = next }
            line += (end.isLetter || end.isNumber || ")”»’\"%".contains(end) ? ", " : " ") + next
        }
    }

    /// Without the dot or the dash a line of a list begins with.
    var withoutBullet: String { replacing(/^\s*[•·∙▪◦*–—-]\s+/, with: "") }

    /// What the AI wrote, with no dots in it: none before its lines, and none between its words.
    var withoutDots: String {
        components(separatedBy: "\n").map(\.withoutBullet).joined(separator: "\n").replacing(/\s+[·•]\s+/, with: ", ")
    }
}
