import Foundation

/// Speak, acted out for `-demo` and the UI tests: phrase by phrase, with the waits a person would meet. There is no speech
/// model and no Claude here: a recording says what this device made of it (or the next phrase of the sample talk), and a
/// few plain rules sort the words into tasks.
extension DemoBackend {
    func speakLeft() async throws -> Int {
        try await roundTrip()
        return max(0, tokenLimit - tokensUsed)
    }

    func speak(_ ask: SpeakAsk, audio: Recording?) async throws -> AsyncThrowingStream<SpeakEvent, Error> {
        guard AIGate.isOpen else { throw AIFailure.notConfigured }
        do { try await roundTrip() } catch { throw AIFailure.offline }
        let left = try spend((ask.sort ? 600 : 0) + (audio.map { Int($0.seconds * 20) } ?? 0))
        let moment = latency
        return AsyncThrowingStream { continuation in
            let acting = Task {
                var words = ask.words
                if audio != nil {
                    words = ask.guess.isEmpty ? Self.sample(after: ask.earlier) : ask.guess
                    try await Task.sleep(for: moment * 3)
                    continuation.yield(.text(words))
                }
                for change in ask.sort ? Self.changes(ask, words) : [] {
                    try await Task.sleep(for: moment * 2)
                    continuation.yield(change)
                }
                continuation.yield(.done(left: left, open: ""))
                continuation.finish()
            }
            continuation.onTermination = { _ in acting.cancel() }
        }
    }

    /// What a recording is taken to say: the sample talk's phrase after the ones said before.
    private static func sample(after earlier: String) -> String {
        SimulatedVoice.phrases.first { !earlier.contains($0) } ?? ""
    }

    /// "Tomorrow" and weekdays are understood and go on until another day is named; what follows a comma is a note; "no, on
    /// Thursday" moves the last task, "forget the dentist" takes one back out.
    private static func changes(_ ask: SpeakAsk, _ words: String) -> [SpeakEvent] {
        var day = ask.day
        for sentence in sentences(ask.earlier) { day = named(in: sentence, ask.today)?.day ?? day }
        var changes: [SpeakEvent] = []
        for sentence in sentences(words) {
            var rest = sentence
            if let forget = rest.range(of: "^(no,? )?forget (about )?(the )?", options: [.regularExpression, .caseInsensitive]) {
                let what = rest[forget.upperBound...].lowercased()
                if let n = ask.list.lastIndex(where: { $0.title.lowercased().contains(what) }) { changes.append(.remove(n: n + 1)) }
                continue
            }
            if let no = rest.range(of: "^(no|actually),? ", options: [.regularExpression, .caseInsensitive]), var last = ask.list.last,
               let named = named(in: String(rest[no.upperBound...]), ask.today) {
                last.date = named.day
                changes.append(.change(n: ask.list.count, last))
                continue
            }
            if let named = named(in: rest, ask.today) { (day, rest) = named }
            var note = ""
            if let comma = rest.lastIndex(of: ",") {
                note = trimmed(rest[rest.index(after: comma)...])
                rest = String(rest[..<comma])
            }
            for part in rest.components(separatedBy: " and ") {
                let title = trimmed(part.replacing(#/^and\s/#.ignoresCase(), with: ""))
                guard title.count > 2 else { continue }
                changes.append(.add(TaskDraft(title: title.prefix(1).uppercased() + title.dropFirst(), notes: note.prefix(1).uppercased() + note.dropFirst(), date: day)))
            }
        }
        return changes
    }

    private static func sentences(_ text: String) -> [String] {
        text.split { ".!?\n".contains($0) }.map(trimmed).filter { !$0.isEmpty }
    }

    /// The day a sentence names, and the sentence without it.
    private static func named(in sentence: String, _ today: DayKey) -> (day: DayKey, rest: String)? {
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        guard let found = sentence.range(of: "\\b(today|tomorrow|(on )?(\(names.joined(separator: "|"))))\\b", options: [.regularExpression, .caseInsensitive]),
              let word = sentence[found].lowercased().split(separator: " ").last.map(String.init) else { return nil }
        let day = switch word {
        case "today": today
        case "tomorrow": today.adding(days: 1)
        default: (0..<7).map { today.adding(days: $0) }.first { $0.dayOfWeek == names.firstIndex(of: word) } ?? today
        }
        return (day, trimmed(sentence.replacingCharacters(in: found, with: "")).replacing("  ", with: " "))
    }

    private static func trimmed(_ text: some StringProtocol) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters.subtracting(CharacterSet(charactersIn: "()\"“”'’"))))
    }
}
