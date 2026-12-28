import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Focus on the Lock Screen and in the Dynamic Island (`FocusActivity`): the task in hand as it stands in the app's list, its round box
/// that ticks it, and what is left of the round with a line under it that fills as the time goes. iOS draws the time by itself; when it
/// is up it draws the whole once more, and that is how it is known here (`isStale`).
struct FocusLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivity.self) { context in
            FocusCard(state: context.state, over: context.isStale)
                .activityBackgroundTint(Color("WidgetBackground"))
                .activitySystemActionForegroundColor(Ink.main)
                .widgetURL(FocusActivity.url)
        } dynamicIsland: { context in
            let state = context.state, over = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    FocusPlace(state: state, over: over, quiet: .white.opacity(0.55))
                        .padding(.leading, 6)
                        .frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let round = state.round, !state.finished {
                        FocusTime(round: round, over: over, size: 20, width: 80, weight: .medium)
                            .foregroundStyle(.white)
                            .padding(.trailing, 6)
                            .frame(maxHeight: .infinity)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        FocusTitle(state: state, ink: .white, lines: 1)
                        if let round = state.round, !state.finished { FocusLine(round: round, over: over, ink: .white, track: .white.opacity(0.22)) }
                        if !state.finished {
                            HStack(spacing: 8) {
                                if state.count > state.n {
                                    Button(intent: FocusLaterIntent(task: state.id)) { FocusKey(words: tr("Later"), filled: false) }
                                }
                                Button(intent: FocusDoneIntent(task: state.id)) { FocusKey(words: tr("Done"), filled: true) }
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                FocusRing(state: state, over: over)
            } compactTrailing: {
                if let round = state.round {
                    FocusTime(round: round, over: over, size: 14, width: 44, weight: .medium)
                } else {
                    Text(verbatim: "\(num(state.n))/\(num(state.count))").font(.system(size: 14, weight: .medium)).monospacedDigit().foregroundStyle(.white)
                }
            } minimal: {
                FocusRing(state: state, over: over)
            }
            .keylineTint(.white.opacity(0.4))
            .widgetURL(FocusActivity.url)
        }
    }
}

/// On the Lock Screen: a row of the app's list, grown a little.
private struct FocusCard: View {
    let state: FocusActivity.ContentState
    let over: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                FocusBox(state: state, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    FocusTitle(state: state, ink: Ink.main, lines: 2)
                    FocusPlace(state: state, over: over, quiet: Ink.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let round = state.round, !state.finished {
                    FocusTime(round: round, over: over, size: 28, width: 92).foregroundStyle(Ink.main)
                }
            }
            if let round = state.round, !state.finished {
                FocusLine(round: round, over: over, ink: Ink.main, track: Ink.track)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 18)
    }
}

/// The task's words.
private struct FocusTitle: View {
    let state: FocusActivity.ContentState
    let ink: Color
    let lines: Int

    var body: some View {
        Text(state.finished ? tr("All done") : state.title)
            .font(.system(size: 17, weight: .semibold))
            .tracking(-0.3)
            .foregroundStyle(ink)
            .lineLimit(lines)
            .contentTransition(.opacity)
    }
}

/// Where the day stands; when the round is up, that.
private struct FocusPlace: View {
    let state: FocusActivity.ContentState
    let over: Bool
    let quiet: Color

    var body: some View {
        Text(over && state.round != nil && !state.finished ? trn(state.minutes, "{n} minute is up", "{n} minutes are up")
             : tr("{done} of {total}", ["done": num(state.n), "total": num(state.count)]))
            .font(.system(size: 14))
            .monospacedDigit()
            .foregroundStyle(quiet)
            .lineLimit(1)
            .contentTransition(.numericText())
    }
}

/// The round box: a tap ticks the task, and the tick shows at once.
private struct FocusBox: View {
    let state: FocusActivity.ContentState
    let size: CGFloat

    var body: some View {
        Toggle(isOn: state.done || state.finished, intent: FocusDoneIntent(task: state.id)) { Text(tr("Done")) }
            .toggleStyle(Look(size: size))
            .disabled(state.finished)
    }

    private struct Look: ToggleStyle {
        let size: CGFloat
        @Environment(\.colorScheme) private var scheme

        func makeBody(configuration: Configuration) -> some View {
            ZStack {
                if configuration.isOn {
                    Circle().fill(scheme == .dark ? .white : Ink.main)
                    Image(systemName: "checkmark").font(.system(size: size * 0.46, weight: .bold)).foregroundStyle(scheme == .dark ? .black : .white)
                } else {
                    Circle().strokeBorder(Ink.box, lineWidth: 1.75)
                }
            }
            .frame(width: size, height: size)
            // (A finger's room round it.)
            .padding(9)
            .contentShape(Circle())
            .padding(-9)
        }
    }
}

/// What is left, a second at a time.
private struct FocusTime: View {
    let round: ClosedRange<Date>
    let over: Bool
    let size: CGFloat
    let width: CGFloat
    var weight = Font.Weight.regular

    var body: some View {
        Group {
            if over { Text(verbatim: "0:00") } else { Text(timerInterval: round, countsDown: true) }
        }
        .font(.system(size: size, weight: weight))
        .tracking(size > 20 ? -0.5 : 0)
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: width, alignment: .trailing)
    }
}

/// How far the round is, as a line that fills.
private struct FocusLine: View {
    let round: ClosedRange<Date>
    let over: Bool
    let ink: Color
    let track: Color

    var body: some View {
        Group {
            if over { ProgressView(value: 1) } else { ProgressView(timerInterval: round, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() }) }
        }
        .progressViewStyle(.linear)
        .tint(ink)
        // (As thin as the app's own lines, whatever iOS makes of it.)
        .frame(height: 4)
        .background(track)
        .clipShape(Capsule())
    }
}

/// In the island: the box, and the round running round it.
private struct FocusRing: View {
    let state: FocusActivity.ContentState
    let over: Bool

    var body: some View {
        ZStack {
            if state.done || state.finished {
                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
            } else if let round = state.round {
                if over {
                    Circle().stroke(.white, lineWidth: 2.5).padding(2)
                } else {
                    ProgressView(timerInterval: round, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                        .progressViewStyle(.circular)
                        .tint(.white)
                }
            } else {
                Circle().stroke(.white, lineWidth: 1.75).padding(2)
            }
        }
        .frame(width: 20, height: 20)
    }
}

/// Done and Later, as they stand in Focus: two capsules of one width, the filled one on the right.
private struct FocusKey: View {
    let words: String
    let filled: Bool

    var body: some View {
        Text(words)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(filled ? .black : .white)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(filled ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.16)), in: Capsule())
            .contentShape(Capsule())
    }
}
