import Foundation

extension TaskDraft {
    /// What the sorter found, as it is saved, in the order it was said: each title on one line with its spaces tidied,
    /// no longer than a title may be; notes trimmed; a draft with no title is skipped.
    static func tidy(_ drafts: [TaskDraft]) -> [TaskDraft] {
        drafts.compactMap { d in
            let title = String(d.title.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces).prefix(TaskItem.titleMax))
            guard !title.isEmpty else { return nil }
            let notes = String(d.notes.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TaskItem.notesMax))
            return TaskDraft(title: title, notes: notes, date: d.date)
        }
    }
}

/// The day a spoken task went to, in words.
enum DraftDays {
    /// "Today", "Tomorrow" or "Sun, Nov 15".
    static func label(_ date: DayKey, today: DayKey) -> String {
        Dates.relative(date, today: today) ?? Dates.medium(date)
    }
}
