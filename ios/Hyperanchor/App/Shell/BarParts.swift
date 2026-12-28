import SwiftUI

// The pieces of the bar on top and the sidebar, drawn like the web's (Sidebar.tsx, Toolbar.tsx, ui.tsx): quiet outlined
// buttons, a segmented switch, the arrows in one frame.

/// A choice among a few, side by side (Day / Week / Month, Analytics' periods, Appearance and the week's first day in
/// Settings): the capsule of `GlassSegments`, the same everywhere.
struct SegmentedSwitch<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    /// Smaller, where room is short.
    var compact = false
    /// A set width, shared equally (Settings).
    var width: CGFloat?
    /// In the bar over a page: glass.
    var floats = false

    var body: some View {
        GlassSegments(label: label, options: options, selection: $selection, compact: compact, width: width, floats: floats)
    }
}

/// Lays its children out in a row, each as wide as the widest of them (sharing `minWidth` when that is wider, or with
/// `fills` all the room there is). It never takes less, whatever it is offered, so no child is ever cut.
struct EqualWidthHStack: Layout {
    var spacing: CGFloat = 0
    var minWidth: CGFloat = 0
    var fills = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let n = CGFloat(subviews.count)
        guard n > 0 else { return .zero }
        let gaps = spacing * (n - 1)
        let natural = (subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0) * n + gaps
        let width = max(natural, minWidth, fills ? proposal.width ?? 0 : 0)
        let column = max(0, (width - gaps) / n)
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let n = CGFloat(subviews.count)
        guard n > 0 else { return }
        let column = max(0, (bounds.width - spacing * (n - 1)) / n)
        for (i, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(i) * (column + spacing), y: bounds.minY), proposal: ProposedViewSize(width: column, height: bounds.height))
        }
    }
}

/// A rectangle reaching `by` points above and below the view: a 44 pt tap target for a control that is drawn smaller.
struct TallerShape: Shape {
    var by: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: 0, dy: -by))
    }
}

/// The arrows ‹ › (the web's Stepper): one glass capsule split in two, 48 by 44 points a side, as tall as every other
/// control of the bar.
struct StepperArrows: View {
    let prevLabel: String
    let nextLabel: String
    var prevDisabled = false
    var nextDisabled = false
    let onPrev: () -> Void
    let onNext: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            arrow(Icon.previous, prevLabel, disabled: prevDisabled, action: onPrev)
            arrow(Icon.next, nextLabel, disabled: nextDisabled, action: onNext)
        }
        .glassSurface(Capsule())
        .fixedSize()
    }

    private func arrow(_ symbol: String, _ label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        // Each step to another day, week, month or period is a pick: the selection tick.
        Button {
            Haptics.select()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.icon(Icon.barSize))
                .foregroundStyle(disabled ? .off : .ink)
                .frame(width: 48, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressStyle())
        .disabled(disabled)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
    }
}

/// The way back to the present (today, this week, this month, this period), shown only away from it: a round glass
/// button with an arrow that turns round. It pops in.
struct ReturnButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        GlassIconButton(symbol: Icon.back, label: label, size: 44) {
            Haptics.select()
            action()
        }
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: Icon.back) }
        .accessibilityIdentifier("bar.back")
    }
}

/// Focus's sign, wherever it stands: a stopwatch, one round of time for one task, drawn with the family's line (`Icon.line`),
/// the same as the symbols beside it.
struct FocusGlyph: View {
    var size: CGFloat = 15
    /// How thick its line is; nil: the family's for that size.
    var line: CGFloat?

    var body: some View {
        Watch()
            .stroke(style: StrokeStyle(lineWidth: line ?? Icon.line(size), lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    /// On a grid of 18: its face, the button on top, the hand.
    private struct Watch: Shape {
        func path(in rect: CGRect) -> Path {
            let s = rect.width / 18
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
            var path = Path(ellipseIn: CGRect(origin: p(3.8, 4.6), size: CGSize(width: 10.4 * s, height: 10.4 * s)))
            for line in [[(9, 4.6), (9, 2.5)], [(7.35, 2.45), (10.65, 2.45)], [(9, 9.8), (11.05, 7.8)]] as [[(CGFloat, CGFloat)]] {
                path.move(to: p(line[0].0, line[0].1))
                path.addLine(to: p(line[1].0, line[1].1))
            }
            return path
        }
    }
}

/// A light press: the control dims a little while held.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
    }
}

/// Quiet unless it matters (the web's SyncStatus): "Saving…" when a save takes a while, "Offline, 3 changes waiting"
/// without a connection, and "3 changes waiting" while the server can't take them (they go out by themselves once it
/// can); "3 waiting" where room is short. Tasks and goals together. Nothing at all otherwise, so it takes no room.
struct SyncStatus: View {
    var short = false
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals: GoalStore?
    @Environment(SyncState.self) private var sync: SyncState?

    var body: some View {
        let n = store.pendingCount + (goals?.pendingCount ?? 0)
        let trouble = store.trouble ?? goals?.trouble
        let waiting = short ? tr("{n} waiting", ["n": num(n)]) : trn(n, "{n} change waiting", "{n} changes waiting")
        if trouble == .offline {
            line { Text(n > 0 ? "\(tr("Offline")), \(waiting)" : tr("Offline")) }
        } else if trouble == .error, n > 0 {
            line { Text(waiting) }
        } else if sync?.slow == true {
            line {
                SavingDot()
                Text(tr("Saving…"))
            }
        }
    }

    private func line(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 6, content: content)
            .font(.token(Tokens.Typography.caption))
            .foregroundStyle(.ink3)
            .lineLimit(1)
            .fixedSize()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("syncStatus")
    }
}

/// Whether saving has been taking a while (700 ms with changes still going out): quick saves don't flash "Saving…".
/// MainView keeps it; every SyncStatus reads it.
@MainActor
@Observable
final class SyncState {
    var slow = false
}

/// The accent dot beside "Saving…", breathing (still with Reduce Motion).
private struct SavingDot: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(palette.accent)
            .frame(width: 6, height: 6)
            .opacity(dim ? 0.35 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

extension View {
    /// Answers taps `extra` points beyond the control on every side (44 pt around a 32 pt control) without taking more
    /// room, so the bar keeps its spacing (the web's `tap` utility).
    func tapArea(_ extra: CGFloat = 6) -> some View {
        contentShape(Rectangle().inset(by: -extra))
    }
}
