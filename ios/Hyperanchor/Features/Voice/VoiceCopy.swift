import Foundation

/// The voice screen's words, as the web says them (VoiceScreen.tsx), each failure in the words of the step it happened
/// in (writing down, or sorting). Where the web points at the address bar, the app points at Settings.
enum VoiceCopy {
    /// Today's tokens ran out on the way, and when speaking is back (said beside the tasks already sorted).
    static var limit: String {
        let (time, tomorrow) = backAgain()
        return tomorrow
            ? "That’s all of today’s AI tokens. Speaking is back tomorrow at \(time)."
            : "That’s all of today’s AI tokens. Speaking is back at \(time)."
    }
    /// Speaking is over for today: said once, calmly, where the words would be.
    static let usedUp = "Today’s AI tokens are used up"
    /// Under it: when speaking is back, and what can be done meanwhile.
    static var untilThen: String {
        let (time, tomorrow) = backAgain()
        return tomorrow
            ? "Speaking is back tomorrow at \(time). Until then, add tasks by hand."
            : "Speaking is back at \(time). Until then, add tasks by hand."
    }
    static let offline = "You’re offline. What you said is kept: try again when you’re back."
    static let nothingHeard = "Nothing was heard. Try again a little closer to the microphone."
    static let noTasks = "No tasks in that. Say what you need to do, and when."
    static let tooMuch = "That’s too much for one go. Sort it in two or three parts."

    /// Sorting into tasks didn't work.
    static func sorting(_ failure: AIFailure) -> String {
        switch failure {
        case .limit: limit
        case .notConfigured: "Sorting into tasks isn’t set up on this server yet."
        case .refused: "That couldn’t be sorted into tasks. Try saying it another way."
        case .busy: "The sorter is busy right now."
        case .offline: offline
        case .failed, .tooLong: "That couldn’t be sorted into tasks."
        }
    }

    /// Nothing came of what was said: it wasn't sorted (`refused`), nothing was heard (`silent`), or there is no task in it.
    static func nothing(refused: Bool, silent: Bool) -> String {
        refused ? sorting(.refused) : silent ? nothingHeard : noTasks
    }

    /// Writing down what was said didn't work.
    static func hearing(_ failure: AIFailure) -> String {
        switch failure {
        case .limit: limit
        case .notConfigured: "Listening isn’t set up on this server yet. Type instead."
        case .tooLong: "That was too long to write down at once. Say it in two or three parts."
        case .busy: "Couldn’t write that down right now. Try again in a moment."
        case .offline: offline
        case .failed, .refused: "That couldn’t be written down. Try again."
        }
    }

    /// Listening ended with nothing to go on.
    static func stopped(_ reason: ListenStop) -> String {
        switch reason {
        case .denied: "The microphone is blocked for Hyperanchor. Allow it in Settings, or type instead."
        case .recognitionDenied: "Speech recognition is blocked for Hyperanchor. Allow it in Settings, or type instead."
        case .noMicrophone: "No microphone was found. Connect one, or type instead."
        case .network: "Listening needs a connection. Try again, or type instead."
        case .error: "Listening didn’t start. Try again, or type instead."
        case .stopped, .silence, .limit: nothingHeard
        }
    }

    /// When the day's tokens start over (midnight UTC) on this device's clock, and whether that's tomorrow here.
    private static func backAgain() -> (time: String, tomorrow: Bool) {
        let at = Speaking.resets()
        return (at.formatted(date: .omitted, time: .shortened), !Calendar.current.isDateInToday(at))
    }

    /// "1 task", "3 tasks".
    static func tasks(_ n: Int) -> String {
        "\(n) \(n == 1 ? "task" : "tasks")"
    }

    /// "1 task added", "3 tasks added": said once they are tasks.
    static func added(_ n: Int) -> String {
        "\(tasks(n)) added"
    }
}
