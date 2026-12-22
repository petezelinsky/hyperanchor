import SwiftUI

/// The rhythm of sixteen weeks, up to the end of the period (or today), as a patch of sky like Speak's: a star a day, larger
/// and stronger the more got done on it, a quiet point when nothing did (Rhythm.tsx). Days still ahead, and days before the
/// first one, are small empty rings; today is ringed. Pointing at a star says what its day held; opening it goes there.
/// Stepping to another period moves the sky along by as many weeks; one with nothing in common comes in anew.
struct RhythmCard: View {
    let page: Stats.Page
    let today: DayKey
    let onOpen: (DayKey) -> Void
    /// The period's tasks are still on their way: the sky waits to come in.
    var blank = false
    @ScaledMetric(relativeTo: .caption2) private var row: CGFloat = 18

    var body: some View {
        let days = page.rhythm.flatMap(\.days)
        ChartCard {
            Text("Rhythm").analyticsTitle()
            Text(AnalyticsWords.rhythmNote(page)).analyticsNote()
        } plot: {
            HStack(spacing: 0) {
                weekdays
                VStack(spacing: 0) {
                    months
                    Stars(days: days)
                }
                .modifier(SkyComing(first: days[0].start, blank: blank))
                .overlay {
                    Pointed(label: "Tasks done each day over 16 weeks", marks: days.enumerated().map { i, day in
                        Mark(told: AnalyticsWords.told(day, today: today), done: day.tally.done, top: 1 - CGFloat(i % 7) / 7)
                    }, rows: 7, start: days.firstIndex { $0.when == .now } ?? days.count - 1, reach: .init(room: 88, radius: 7)) {
                        onOpen(days[$0].start)
                    }
                    .padding(.top, row)
                }
            }
            .type(Tokens.Typography.caption2)
            .foregroundStyle(.ink3)
            .padding(.top, 12)
        }
    }

    /// Every other weekday's letter, beside its row.
    private var weekdays: some View {
        let letters = Dates.weekdayNames(.letter)
        return VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: row)
            ForEach(0..<7, id: \.self) { i in
                Text(letters[i])
                    .opacity(i % 2 == 0 ? 1 : 0)
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(width: row, alignment: .leading)
        .accessibilityHidden(true)
    }

    /// The month that begins in a week, over its column.
    private var months: some View {
        HStack(spacing: 0) {
            ForEach(Array(page.rhythm.enumerated()), id: \.offset) { _, week in
                Text(week.month.map { Dates.monthsShort[$0 - 1] } ?? "")
                    .fixedSize()
                    .padding(.leading, 4)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(height: row, alignment: .top)
        .accessibilityHidden(true)
    }
}

/// The stars: a place a day, sixteen weeks by seven days across the whole card, each as large as the smaller side of its
/// place allows. The brightest twinkle, the latest few of them: a few are a sky, all of them a flicker.
private struct Stars: View {
    let days: [Stats.Unit]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// From nothing done to eight tasks or more: how much of its place a star takes, and its gray.
    private static let sizes: [CGFloat] = [0.2, 0.36, 0.5, 0.64, 0.8]
    private static let grays = [Tokens.rhythm0, Tokens.rhythm1, Tokens.rhythm2, Tokens.rhythm3, Tokens.rhythm4].map(\.color)
    private static let twinkling = 8

    var body: some View {
        let bright = Set(reduceMotion ? [] : days.indices.filter { days[$0].level == 4 }.suffix(Self.twinkling))
        TimelineView(.animation(minimumInterval: 1 / 20, paused: bright.isEmpty)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let cell = CGSize(width: size.width / CGFloat(Stats.rhythmWeeks), height: size.height / 7)
                for (i, day) in days.enumerated() {
                    let middle = CGPoint(x: (CGFloat(i / 7) + 0.5) * cell.width, y: (CGFloat(i % 7) + 0.5) * cell.height)
                    /// A circle in the middle of its place, taking `share` of it; `line`: the width of the ring drawn along it.
                    func circle(_ share: CGFloat, line: CGFloat = 0) -> Path {
                        let r = max(0, min(cell.width, cell.height) * share - line) / 2
                        return Path(ellipseIn: CGRect(x: middle.x - r, y: middle.y - r, width: 2 * r, height: 2 * r))
                    }
                    if let level = day.level {
                        let dim = bright.contains(i) ? Self.dimmed(i, at: now) : 0
                        context.opacity = 1 - 0.3 * dim
                        context.fill(circle(Self.sizes[level] * (1 - 0.12 * dim)), with: .color(Self.grays[level]))
                        context.opacity = 1
                    } else {
                        context.stroke(circle(0.24, line: 1), with: .color(.line2), lineWidth: 1)
                    }
                    if day.when == .now { context.stroke(circle(0.98, line: 1.5), with: .color(.ink), lineWidth: 1.5) }
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// How far a twinkling star has dimmed, 0 to 1: each at a pace of its own.
    private static func dimmed(_ i: Int, at now: TimeInterval) -> Double {
        let (pace, begin) = (4 + Double(i * 7 % 5) * 0.7, Double(i * 5 % 11) * 0.6)
        return (1 - cos(2 * .pi * (now + begin) / pace)) / 2
    }
}

/// How the sky comes: at first it is wiped in from the left, softly; one with weeks in common with the last moves along by
/// the weeks between. (Still with Reduce Motion.)
private struct SkyComing: ViewModifier {
    /// Its first day.
    let first: DayKey
    let blank: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The skies that have come, and how many weeks the last one moves by (0: it is wiped in).
    @State private var come = 0
    @State private var weeks = 0

    private struct Sky: Equatable {
        let first: DayKey
        let blank: Bool
    }

    /// How far it is on its way: 1, it is there.
    private struct Way {
        var wipe: CGFloat = 1
        var drift: CGFloat = 1
    }

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: Way(), trigger: come) { [weeks] sky, way in
                sky.visualEffect { sky, geo in
                    sky.offset(x: (1 - way.drift) * CGFloat(weeks) / CGFloat(Stats.rhythmWeeks) * geo.size.width)
                }
                .mask { Wipe(way: way.wipe) }
            } keyframes: { [weeks] _ in
                let curve = Tokens.Motion.outCurve
                let out = UnitCurve.bezier(startControlPoint: UnitPoint(x: curve.x1, y: curve.y1), endControlPoint: UnitPoint(x: curve.x2, y: curve.y2))
                KeyframeTrack(\.wipe) {
                    MoveKeyframe(weeks == 0 ? 0 : 1)
                    LinearKeyframe(1, duration: Tokens.Motion.data, timingCurve: out)
                }
                KeyframeTrack(\.drift) {
                    MoveKeyframe(weeks == 0 ? 1 : 0)
                    LinearKeyframe(1, duration: Tokens.Motion.move, timingCurve: out)
                }
            }
            .onChange(of: Sky(first: first, blank: blank), initial: true) { old, new in
                guard !blank, !reduceMotion else { return }
                let by = old.blank ? 0 : new.first.days(since: old.first) / 7
                weeks = abs(by) < Stats.rhythmWeeks ? by : 0
                come += 1
            }
    }
}

/// What shows of the sky as it comes in from the left, its edge soft.
private struct Wipe: View {
    let way: CGFloat

    var body: some View {
        GeometryReader { geo in
            LinearGradient(stops: [.init(color: .black, location: 1 / 3), .init(color: .clear, location: 0.6)], startPoint: .leading, endPoint: .trailing)
                .frame(width: geo.size.width * 3)
                .offset(x: -2 * geo.size.width * (1 - way))
        }
        .clipped()
        // (The last month's name reaches past the last week.)
        .padding(.trailing, -20)
    }
}
