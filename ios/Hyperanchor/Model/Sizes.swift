import Foundation

/// How big a task is (src/lib/sizes.ts): six sizes, XS to XXL, kept as 0 to 5 (`TaskItem.size`). The person picks one,
/// or Claude guesses it from the title (`TaskItem.sizeBy`). A size is effort, not a timer: the times are only a feel
/// for each step.
enum Sizes {
    static let names = ["XS", "S", "M", "L", "XL", "XXL"]
    /// What each size feels like, in a word or two.
    static let words = ["A minute", "Light", "Some effort", "Real work", "Hard", "A big push"]
    /// About how long each size takes.
    static let times = ["under 5 min", "under 30 min", "about an hour", "a few hours", "half a day", "a day or more"]
    /// The largest size, 5 (XXL).
    static let largest = names.count - 1
    /// The most tasks sized in one request (`Backend.guessSizes`).
    static let batch = 40

    /// A size, 0…5.
    static func isSize(_ value: Int) -> Bool { (0...largest).contains(value) }

    /// "XS" … "XXL" for 0…5 (out of range: the nearest).
    static func name(_ size: Int) -> String { names[max(0, min(largest, size))] }

    /// The size for a number of minutes (a step the AI suggests for a goal comes with its minutes): `minutesToSize`.
    static func size(forMinutes minutes: Double) -> Int {
        guard minutes.isFinite, minutes > 5 else { return 0 }
        if minutes <= 30 { return 1 }
        if minutes <= 90 { return 2 }
        if minutes <= 240 { return 3 }
        if minutes <= 480 { return 4 }
        return 5
    }

    /// A title the way two writings of it are told to be the same: case, spaces and punctuation aside (`sameTitle`).
    static func sameTitle(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        var gap = false
        for scalar in s.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars {
            if isLetterOrNumber(scalar) {
                if gap && !out.isEmpty { out.append(" ") }
                gap = false
                out.append(scalar)
            } else {
                gap = true
            }
        }
        return String(out)
    }

    /// `\p{L}` or `\p{N}`, as JavaScript's regular expressions read them.
    private static func isLetterOrNumber(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber:
            true
        default:
            false
        }
    }
}
