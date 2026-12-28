import Foundation

/// How big a task is, as on a clothes tag (`SIZES` in src/lib/sizes.ts): how long it takes this person. Claude guesses
/// it as the task is written; the person's pick always wins. On the wire it is the number, 0 (XS) … 5 (XXL).
enum TaskSize: Int, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case xs, s, m, l, xl, xxl

    var id: Int { rawValue }

    /// The tag: "XS" … "XXL".
    var tag: String { ["XS", "S", "M", "L", "XL", "XXL"][rawValue] }
    /// The word for it: "A minute" … "A big push".
    var word: String { tr(["A minute", "Light|size", "Some effort", "Real work", "Hard", "A big push"][rawValue]) }
    /// The time it stands for: "under 5 min" … "a day or more".
    var time: String { tr(["under 5 min", "under 30 min", "about an hour", "a few hours", "half a day", "a day or more"][rawValue]) }
    /// The same in a sentence: "a minute" … "a big push" (lowercase, as it reads after "Some effort,").
    var phrase: String { word.prefix(1).lowercased() + word.dropFirst() }

    /// What it counts for in the effort of a stretch (Analytics): XS 0 … XXL 5.
    var effort: Int { rawValue }
    /// Its weight on the Roadmap's road behind you: 1 for XS–S, 2 for M–L, 3 for XL–XXL.
    var weight: Int { rawValue / 2 + 1 }

    /// The size for a number of minutes (`minutesToSize`): a step the AI suggested for a goal comes with its minutes.
    init(minutes: Int) {
        switch minutes {
        case ...5: self = .xs
        case ...30: self = .s
        case ...90: self = .m
        case ...240: self = .l
        case ...480: self = .xl
        default: self = .xxl
        }
    }

    /// The most tasks sized in one request (`SIZE_BATCH`).
    static let batch = 40
}

/// Who gave a task its size (`SizeBy` in src/lib/types.ts): the person, or Claude's guess from the title.
enum SizeBy: String, Codable, Hashable, Sendable {
    case me, ai
}

/// Claude's guess of a size for a task being written (`POST /api/tasks/size` with `{ title }`): the size, and a task of
/// the person's of the same size that reads like it, if there is one. Nothing is saved on the server.
struct SizeGuess: Codable, Hashable, Sendable {
    struct Like: Codable, Hashable, Sendable {
        var title: String
        var date: DayKey
    }

    var size: TaskSize
    var like: Like?
    /// For a big task (XL, XXL) that is several different jobs: the parts Claude offers (3 to 5, L at most). It goes with
    /// the task when it is added, and shows as "Split into 4" while the task stays big, open and in one piece.
    var split: [SplitPart]?
}

extension SizeGuess {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        size = try c.decode(TaskSize.self, forKey: .size)
        like = try c.decodeIfPresent(Like.self, forKey: .like)
        // An offer this app can't read is no offer, never a failed guess.
        split = ((try? c.decodeIfPresent([SplitPart].self, forKey: .split)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Claude's guesses for tasks that have no size yet (`POST /api/tasks/size` with `{ ids }`): the server keeps each as
/// Claude's guess (never over a size the person picked) and answers with the ones it kept. `error`: why the rest weren't
/// (`limit`, `busy`, …), when some were.
struct SizeBatch: Decodable, Sendable {
    var sizes: [String: TaskSize]
    /// The parts Claude offers for the big tasks it sized that are several jobs, kept on them by the server.
    var splits: [String: [SplitPart]] = [:]
    var error: String?

    enum CodingKeys: String, CodingKey { case sizes, splits, error }

    init(sizes: [String: TaskSize], splits: [String: [SplitPart]] = [:], error: String? = nil) {
        self.sizes = sizes
        self.splits = splits
        self.error = error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decodeIfPresent([String: Int].self, forKey: .sizes) ?? [:]
        sizes = raw.compactMapValues(TaskSize.init(rawValue:))
        splits = ((try? c.decodeIfPresent([String: [SplitPart]].self, forKey: .splits)) ?? nil) ?? [:]
        error = try c.decodeIfPresent(String.self, forKey: .error)
    }
}
