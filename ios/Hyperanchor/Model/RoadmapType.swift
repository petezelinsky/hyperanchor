import Foundation

/// The Roadmap's words are set by hand, as on a sign (src/components/roadmap/type.ts): the map has to know how wide they
/// come out, and in how many lines, before it can place anything. Everything here works from one question, "how wide is
/// this?" (`Measure`), which the map answers with the font it really has and a test may guess at.
enum RoadmapType {
    /// How wide a line comes out.
    typealias Measure = (_ text: String, _ size: Double, _ weight: Int) -> Double

    /// A text at a size, in the lines it takes.
    struct Setting: Sendable, Hashable {
        var text: String
        var size: Double
        var weight: Int
        var lines: [String]
    }

    /// The words of a text (what a no-break space joins is one word, as a date).
    private static func words(_ text: String) -> [Substring] { text.split { $0.isWhitespace && $0 != "\u{a0}" } }

    /// Words that fill a line, then the next: a word wider than a whole line is broken where it has to be. Past `most`
    /// lines it stops (there are too many, however many).
    private static func fill(_ text: String, _ size: Double, _ weight: Int, _ max: Double, _ m: Measure, most: Int) -> [String] {
        var out: [String] = []
        var line = ""
        for word in words(text) {
            if out.count > most { return out }
            let next = line.isEmpty ? String(word) : "\(line) \(word)"
            if m(next, size, weight) <= max {
                line = next
                continue
            }
            if !line.isEmpty { out.append(line) }
            line = String(word)
            while out.count <= most, line.count > 1, m(line, size, weight) > max {
                // As many of its letters as fit.
                var n = 1, b = line.count - 1
                while n < b {
                    let at = (n + b + 1) / 2
                    if m(String(line.prefix(at)), size, weight) <= max { n = at } else { b = at - 1 }
                }
                out.append(String(line.prefix(n)))
                line = String(line.dropFirst(n))
            }
        }
        if !line.isEmpty { out.append(line) }
        return out.isEmpty ? [""] : out
    }

    /// A text in the fewest lines `max` points allow, `most` at the most (what doesn't fit then ends in "…"). `even`: in
    /// lines of about the same length; else each is filled to its end. Either way no word is left alone on the last one.
    static func wrap(_ text: String, size: Double, weight: Int, max: Double, most: Int, even: Bool = true, _ m: Measure) -> [String] {
        let lines = fill(text, size, weight, max, m, most: most)
        if lines.count > most {
            var kept = Array(lines.prefix(most))
            var last = kept[most - 1]
            while last.count > 1, m("\(last)…", size, weight) > max { last.removeLast() }
            while last.last?.isWhitespace == true { last.removeLast() }
            kept[most - 1] = "\(last)…"
            return kept
        }
        if lines.count == 1 { return lines }
        if !even {
            // (The word before it comes along.)
            let line = lines[lines.count - 2], end = lines[lines.count - 1]
            guard let cut = line.lastIndex(of: " "), !end.contains(" ") else { return lines }
            let both = "\(line[line.index(after: cut)...]) \(end)"
            return m(both, size, weight) > max ? lines : lines.dropLast(2) + [String(line[..<cut]), both]
        }
        // (Never narrower than its longest word: that one would be broken.)
        let longest = words(text).map { m(String($0), size, weight) }.max() ?? 0
        var a = min(max, Swift.max(longest, max / Double(lines.count))), b = max
        func at(_ w: Double) -> [String] { fill(text, size, weight, w, m, most: lines.count) }
        if at(a).count <= lines.count { return at(a) }
        for _ in 0..<9 {
            let w = (a + b) / 2
            if at(w).count > lines.count { a = w } else { b = w }
        }
        return at(b)
    }
}
