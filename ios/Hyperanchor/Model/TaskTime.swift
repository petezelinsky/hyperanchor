import Foundation

/// The time of day a task's own words name: "Dentist at 10:00", or "Call Martha" with "At 3 pm" in its note. There is no field for it
/// and no need of one: it is written, or said, the way people say it. Only a time that is plain is taken: "in the evening" is none.
enum TaskTime {
    /// Minutes after midnight; nil: its words name no time.
    static func of(_ task: TaskItem) -> Int? { find(in: task.title) ?? find(in: String(task.notes.prefix { !$0.isNewline })) }

    static func find(in words: String) -> Int? {
        let text = words.lowercased()
        if let m = text.firstMatch(of: withHalf), let hour = Int(m.output.1) { return minutes(hour, 0, half: m.output.2) }
        if let m = text.firstMatch(of: figures), let hour = Int(m.output.2), let minute = Int(m.output.3) {
            if let half = m.output.4 { return minutes(hour, minute, half: half) }
            // "2:30" by itself may be how long something takes. After "at" it is a time, and one in the afternoon.
            guard hour > 0, hour < 6, !m.output.2.hasPrefix("0") else { return hour * 60 + minute }
            return m.output.1 == nil ? nil : (hour + 12) * 60 + minute
        }
        if let m = text.firstMatch(of: said), let hour = Int(m.output.1), hour < 24 {
            guard let part = m.output.2 ?? m.output.3 else { return (hour > 0 && hour < 6 ? hour + 12 : hour) * 60 }
            return hourOf(hour, part: String(part)) * 60
        }
        return text.contains(noon) ? 12 * 60 : nil
    }

    // MARK: How it is written

    nonisolated(unsafe) private static let withHalf = #/(?:^|[^\d:.,\p{L}])(1[0-2]|0?[1-9])\s?(am|pm|a\.m\.|p\.m\.)(?!\p{L})/#
    nonisolated(unsafe) private static let figures = #/(?:(?:^|[^\p{L}])(at|by|before|until|till|from|after|around|about|в|к|до|с|после|около|o|od|do|przed|po|około|а|у|да|з|пасля|каля)\s+|^|[^\d:.,])([01]?\d|2[0-3]):([0-5]\d)(?![\d:])\s?(am|pm|a\.m\.|p\.m\.)?/#
    nonisolated(unsafe) private static let said = #/(?:^|[^\p{L}])(?:в|к|до|после|а|у|да|пасля|o)\s+(?:godz(?:inie|\.)\s*)?([01]?\d|2[0-3])(?:-?й)?\s*(?:(?:час(?:а|ов)?|гадзін(?:е|ы|у|а)?)(?:\s+(утра|дня|вечера|ночи|раніцы|вечара|ночы))?|(утра|дня|вечера|ночи|раніцы|вечара|ночы|rano|wieczorem|po południu|w nocy))(?!\p{L})/#
    nonisolated(unsafe) private static let noon = #/(?:^|[^\p{L}])(?:noon|midday|в полдень|w południe|апоўдні)(?!\p{L})/#

    private static func minutes(_ hour: Int, _ minute: Int, half: Substring) -> Int? {
        guard (1...12).contains(hour) else { return hour * 60 + minute }
        return (hour % 12 + (half.hasPrefix("p") ? 12 : 0)) * 60 + minute
    }

    /// "8 in the evening", in the languages that say it so.
    private static func hourOf(_ hour: Int, part: String) -> Int {
        switch part {
        case "дня", "вечера", "вечара", "wieczorem", "po południu": hour < 12 ? hour + 12 : hour
        case "ночи", "ночы", "w nocy": hour == 12 ? 0 : hour > 8 && hour < 12 ? hour + 12 : hour
        default: hour
        }
    }
}
