import ActivityKit
import Foundation

/// Keeps Focus outside the app (`FocusActivity`) as it is inside: it comes up as Focus opens, goes along with the task in hand and the
/// round, and goes with Focus. Changes are told one after another, the latest only.
@MainActor
final class LiveFocus {
    static let shared = LiveFocus()

    typealias State = FocusActivity.ContentState
    /// The UI tests have none.
    var on = true
    private var wanted: State?
    private var told: State?
    private var work: Task<Void, Never>?

    /// What is outside now, from this run of the app or from one iOS has ended meanwhile.
    var state: State? { wanted ?? Activity<FocusActivity>.activities.first { $0.activityState == .active || $0.activityState == .stale }?.content.state }

    func show(_ state: State?) {
        guard on, state != wanted || (state == nil && !Activity<FocusActivity>.activities.isEmpty) else { return }
        wanted = state
        let before = work
        work = Task {
            await before?.value
            await tell()
        }
    }

    /// Everything said so far has been told.
    func settled() async { await work?.value }

    private func tell() async {
        let state = wanted
        guard state != told || state == nil else { return }
        told = state
        await Self.tell(state)
    }

    /// (Away from the main thread: iOS's own object for it is not to be passed between the two.)
    private nonisolated static func tell(_ state: State?) async {
        let running = Activity<FocusActivity>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        guard let state else {
            for activity in running { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }
        // When the round is up iOS draws it once more by itself, with nobody awake to say so.
        let content = ActivityContent(state: state, staleDate: state.round?.upperBound, relevanceScore: 100)
        if state.finished {
            for activity in running { await activity.end(content, dismissalPolicy: .after(.now + 20)) }
        } else if let activity = running.first {
            await activity.update(content)
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            _ = try? Activity.request(attributes: FocusActivity(), content: content)
        }
    }
}
