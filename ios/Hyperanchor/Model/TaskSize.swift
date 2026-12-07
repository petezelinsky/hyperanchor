import Foundation

/// How big a task is, as on a clothes tag (`SIZES` in src/lib/sizes.ts): how long it takes this person. Claude guesses
/// it as the task is written; the person's pick always wins. On the wire it is the number, 0 (XS) … 5 (XXL).
enum TaskSize: Int, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case xs, s, m, l, xl, xxl

    var id: Int { rawValue }

    /// The tag: "XS" … "XXL".
    var tag: String { ["XS", "S", "M", "L", "XL", "XXL"][rawValue] }
    /// The word for it: "A minute" … "A big push".
    var word: String { ["A minute", "Light", "Some effort", "Real work", "Hard", "A big push"][rawValue] }
    /// The time it stands for: "under 5 min" … "a day or more".
    var time: String { ["under 5 min", "under 30 min", "about an hour", "a few hours", "half a day", "a day or more"][rawValue] }
    /// The same in a sentence: "a minute" … "a big push" (lowercase, as it reads after "Some effort ·").
    var phrase: String { word.prefix(1).lowercased() + word.dropFirst() }

    /// What it counts for in the effort of a stretch (Analytics): XS 0 … XXL 5.
    var effort: Int { rawValue }
    /// Its weight on the Roadmap's road behind you: 1 for XS–S, 2 for M–L, 3 for XL–XXL.
    var weight: Int { rawValue / 2 + 1 }
}

/// Claude's guess of a new task's size (`POST /api/tasks/size`): the size, and the person's past task it is most like.
struct SizeGuess: Codable, Hashable, Sendable {
    struct Like: Codable, Hashable, Sendable {
        var title: String
        var size: TaskSize
        var date: DayKey
    }

    var size: TaskSize
    var like: Like?
    /// Tokens left today.
    var left: Int?
}
