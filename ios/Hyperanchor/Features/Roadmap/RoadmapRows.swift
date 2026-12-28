import SwiftUI

/// Everything that stands on the road, over the roads themselves (Way.tsx): each line at the height the map gives it, from
/// the farthest goal down to the first thing done. A name opens what it names, a ring ticks its step off, a long press has
/// the task's own menu. Where there is nothing a double tap comes nearer, and a tap puts the open goal away.
struct RoadmapRows: View {
    let scene: RoadmapScene?
    let map: RoadmapMap

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { map.nudge(1, at: $0.y) }
                .onTapGesture { map.tapNothing() }
                .accessibilityHidden(true)
            if let scene {
                if let weeks = scene.weeks { RoadmapWeeks(weeks: weeks, F: scene.F, k: scene.k, map: map) }
                ForEach(scene.rows) { row in
                    RoadmapLine(face: row.face, F: scene.F, k: scene.k, map: map)
                        .equatable()
                        // (Its words may be on their way to another tone: they stand where the line does all the while.)
                        .geometryGroup()
                        .frame(width: scene.F.W * scene.k, height: 0, alignment: .topLeading)
                        // (About its place on the road.)
                        .scaleEffect(row.size, anchor: UnitPoint(x: scene.F.X / max(1, scene.F.W), y: 0))
                        .offset(y: row.y * scene.k)
                        .opacity(row.o)
                        .allowsHitTesting(!row.face.leaving)
                        // (A line's words and its ring apart: else the one that was there first would go for all of it.)
                        .accessibilityElement(children: .contain)
                        .outOfReach(row.face.under || row.face.leaving)
                        // (VoiceOver goes down the road as it is seen, whatever came onto it last.)
                        .accessibilitySortPriority(-row.y)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // (The map's own words grow with `k`, and no further than this: nor does the button among them.)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// One line of the map. Drawn again only when something of it has changed, not for every step of the way it moves.
private struct RoadmapLine: View, Equatable {
    typealias Layout = RoadmapLayout

    let face: RoadmapRow.Face
    let F: Layout.Frame
    /// The screen's points to one of the map's.
    let k: Double
    let map: RoadmapMap

    nonisolated static func == (a: RoadmapLine, b: RoadmapLine) -> Bool { a.face == b.face && a.F == b.F && a.k == b.k }

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch (face.what, face.x) {
            case (.next(let tick), let x?): next(x, tick: tick)
            case (.goal(let tone, let bold, let up, let low), let x?): goal(x, tone, bold: bold, up: up, low: low)
            case (.step(let many, let up, let low, let words), let x?): step(x, many: many, up: up, low: low, words: words)
            case (.fold, let x?): fold(x)
            case (.won(let open), let x?): won(x, open: open)
            case (.mark(let name), _): mark(name)
            default: you
            }
        }
    }

    // MARK: Lines

    private func goal(_ x: Layout.Placed, _ tone: RoadmapRow.Tone, bold: Bool, up: Double, low: Double) -> some View {
        // (At the end of a route a finger finds it from its sign on.)
        let left = F.mid ? F.X - 24 : F.phone ? F.X + 14 : F.M, right = F.phone ? F.W : F.c2 + 330
        return Group {
            Button { map.tap(x) } label: {
                Color.clear
                    .frame(width: max(0, min(right, F.W) - left) * k, height: max(0, up + low) * k)
                    .overlay(alignment: .topLeading) { called(x, weight: bold ? 600 : 500, tone, up: up).offset(x: (F.c2 - left) * k) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .offset(x: left * k, y: -up * k)
            .accessibilityLabel(spoken(x))
            .accessibilityHint(F.mid ? tr("Shows the goal") : tr("Opens the goal"))
            .accessibilityIdentifier("roadmap.goal")
            if !F.phone || F.mid { day(x, tone == .ink ? .soft : .quiet).allowsHitTesting(false).accessibilityHidden(true) }
            // (How far it is, as on a road sign: where the steps have their days.)
            if !x.cast.far.isEmpty, F.phone, !F.mid { day(x.cast.far, .quiet).allowsHitTesting(false).accessibilityHidden(true) }
            small(x, left: F.c2, more: F.phone && !F.mid ? 18 : 0)
            // The route arrives: the goal's own sign, where the road ends.
            if face.end, F.route > 0.02 {
                RoadmapEnd(r: RoadmapRow.end * k, edge: 2.6 * k)
                    .scaleEffect(face.sign)
                    .opacity(min(1, F.route * 4))
                    .offset(x: (F.X - RoadmapRow.end) * k, y: -RoadmapRow.end * k)
                    .allowsHitTesting(false)
            }
        }
    }


    private func next(_ x: Layout.Placed, tick: Bool) -> some View {
        /// On a route with nothing on it yet the banner has these words, next to the same ring.
        let words = (tick ? 1 : 1 - F.route) * face.said
        /// (On its way down the road to being the next one, it grows from a step's size.)
        let turn = face.turn, ring = max(0.001, face.least + (1 - face.least) * turn), type = 15 / x.name.size + (1 - 15 / x.name.size) * turn
        return Group {
            name(x, .ink, up: 24, low: 24 + under(x.name) + (F.phone ? Double(x.small.count) * Layout.smallLead : 0), size: type)
                .opacity(words)
                .allowsHitTesting(words > 0.5)
                .outOfReach(words <= 0.5)
            day(x, .quiet).allowsHitTesting(false).accessibilityHidden(true)
            // (A phone has whose step it is under it, always.)
            small(x, left: F.step, more: 3, always: F.phone)
                .opacity(face.said * (turn < 1 ? max(0, turn * 2 - 1) : 1))
            Button { map.ring(x) } label: {
                RoadmapRingLabel(kind: tick ? .tick : .plus, ticked: face.ticked, r: F.ring * k, edge: bigEdge)
                    .scaleEffect(ring)
                    .modifier(Room(up: 26, low: 26, k: k))
            }
            .buttonStyle(RoadmapRingStyle())
            .modifier(RingWords(x: x, task: face.task))
            .offset(x: (F.X - Room.width / 2) * k, y: -26 * k)
        }
    }

    /// The edge of the next step's ring.
    private var bigEdge: Double { (F.phone ? 4.5 : 5) * k }

    private func step(_ x: Layout.Placed, many: Bool, up: Double, low: Double, words: Double) -> some View {
        let seen = face.seen, says = seen.words > 0.03
        /// The one step left behind says so with what can be done about it, in its day's place.
        let pill = x.kind == .late && (!F.phone || !many)
        return Group {
            if says || seen.some {
                ZStack(alignment: .topLeading) {
                    name(x, x.kind == .done ? .quiet : x.kind == .idea ? .soft : .ink, up: up, low: words, short: pill)
                    if !(F.phone && pill) { day(x, .quiet).allowsHitTesting(false).accessibilityHidden(true) }
                    small(x, left: F.step, more: 0)
                    if pill { catchUp(x) }
                }
                .opacity(seen.words)
                .animation(face.moving ? nil : .easeOut(duration: Tokens.Motion.fast), value: seen.words)
                .allowsHitTesting(says)
                .outOfReach(!says)
            }
            sign(x, up: up, low: low)
                .scaleEffect(seen.dot, anchor: UnitPoint(x: 0.5, y: up / max(1, up + low)))
                .offset(x: (F.X - Room.width / 2) * k, y: -up * k)
                // (Small still: something to see, not to touch.)
                .allowsHitTesting(seen.dot > 0.6)
                .outOfReach(seen.dot <= 0.6)
        }
    }

    private func fold(_ x: Layout.Placed) -> some View {
        Group {
            name(x, .ink, up: 24, low: 24, short: true)
            if !F.phone { day(x, .quiet).allowsHitTesting(false).accessibilityHidden(true) }
            catchUp(x)
            Button { map.tap(x) } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5 * k, weight: .bold))
                    .foregroundStyle(.surface)
                    .frame(width: 17 * k, height: 17 * k)
                    .background(.roadDone, in: Circle())
                    .modifier(Room(up: 22, low: 22, k: k))
            }
            .buttonStyle(PressableStyle())
            .offset(x: (F.X - Room.width / 2) * k, y: -22 * k)
            .accessibilityHidden(true)
        }
    }

    private func won(_ x: Layout.Placed, open: Bool) -> some View {
        let left = F.X + 26, height: Double = F.phone ? 48 : 36
        return Group {
            Button { map.tap(x) } label: {
                Color.clear
                    .frame(width: max(0, F.W - left) * k, height: height * k)
                    .overlay(alignment: .topLeading) { called(x, weight: x.name.weight, open ? .ink : .quiet, up: 17).offset(x: (F.c2 - left) * k) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .offset(x: left * k, y: -17 * k)
            .accessibilityLabel(spoken(x))
            .accessibilityHint(tr("Opens the goal"))
            .accessibilityIdentifier("roadmap.won")
            if !F.phone { day(x, .quiet).allowsHitTesting(false).accessibilityHidden(true) }
            small(x, left: F.c2, more: F.phone ? 18 : 0)
        }
    }

    /// A month along a route: its name in the days' column, quieter than they are.
    private func mark(_ name: String) -> some View {
        Text(verbatim: name)
            .font(.system(size: 12 * k))
            .foregroundStyle(.ink3)
            .fixedSize()
            .frame(width: F.c1 * k, alignment: .trailing)
            .offset(y: -RoadmapFont.middle * 12 * k)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// You, today: the arrow is drawn over the road it stands on.
    private var you: some View {
        let today = tr("Today"), s = RoadmapType.Setting(text: today, size: Layout.small, weight: 600, lines: [today])
        return Group {
            if F.phone, !F.mid {
                words(s, weight: 600, .ink).offset(x: F.step * k, y: -RoadmapFont.middle * s.size * k)
            } else {
                words(s, weight: 600, .ink)
                    .frame(width: F.c1 * k, alignment: .trailing)
                    .offset(y: -RoadmapFont.middle * s.size * k)
            }
        }
        .opacity(face.seen.date)
        .allowsHitTesting(false)
        .accessibilityLabel(tr("You are here, today"))
    }

    // MARK: Signs

    /// What stands for a thing on the road.
    @ViewBuilder
    private func sign(_ x: Layout.Placed, up: Double, low: Double) -> some View {
        switch x.kind {
        case .snag:
            Button { map.tap(x) } label: {
                RoadmapStone(r: 7 * k).modifier(Room(up: up, low: low, k: k))
            }
            .buttonStyle(PressableStyle())
            .accessibilityHidden(true)
        case .idea:
            RoadmapDashes(r: Layout.dot * k, edge: 2 * k)
                .modifier(Room(up: up, low: low, k: k))
                .allowsHitTesting(false)
        default:
            let done = x.kind == .done
            Button { map.ring(x) } label: {
                RoadmapRingLabel(kind: done ? .done : x.kind == .late ? .late : .tick, ticked: face.ticked, r: (done ? Layout.dot - 0.5 : Layout.dot) * k, edge: 2.4 * k)
                    .modifier(Room(up: up, low: low, k: k))
            }
            .buttonStyle(RoadmapRingStyle())
            .modifier(RingWords(x: x, task: face.task))
        }
    }

    // MARK: Words

    /// A name that opens what it names: its line answers from the ring to the edge, as high as there is room for.
    private func name(_ x: Layout.Placed, _ tone: RoadmapRow.Tone, up: Double, low: Double, short: Bool = false, size: Double = 1) -> some View {
        let left = F.X + 22, right = F.phone ? F.W - (short && !F.mid ? 150 : 0) : F.step + widest(x.name) + 12
        return Button { map.tap(x) } label: {
            Color.clear
                .frame(width: max(0, right - left) * k, height: (up + max(low, under(x.name) + min(low, 12))) * k)
                .overlay(alignment: .topLeading) {
                    words(x.name, weight: x.name.weight, tone)
                        .scaleEffect(size, anchor: UnitPoint(x: 0, y: RoadmapFont.middle / (F.lead * Double(max(1, x.name.lines.count)))))
                        .opacity(F.mid && face.cut ? 0 : 1)
                        .offset(x: (F.step - left) * k, y: (up - RoadmapFont.middle * x.name.size) * k)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .modifier(StepMenu(task: face.task, x: x, map: map))
        .offset(x: left * k, y: -up * k)
        .accessibilityLabel(spoken(x))
        .accessibilityIdentifier("roadmap.\(x.kind.rawValue)")
        // (What it is, then its ring.)
        .accessibilitySortPriority(1)
    }

    private func widest(_ s: RoadmapType.Setting) -> Double {
        s.lines.map { RoadmapFont.shared.width($0, s.size, s.weight) }.max() ?? 0
    }

    /// How far under its first line a text's last line is.
    private func under(_ s: RoadmapType.Setting) -> Double { Double(s.lines.count - 1) * s.size * F.lead }

    private func words(_ s: RoadmapType.Setting, weight: Int, _ tone: RoadmapRow.Tone) -> some View {
        Text(verbatim: s.lines.joined(separator: "\n"))
            .font(.system(size: s.size * k, weight: RoadmapFont.weight(weight)))
            .foregroundStyle(tone == .quiet ? .ink3 : .ink)
            .opacity(tone == .soft ? 0.8 : 1)
            .multilineTextAlignment(.leading)
            .fixedSize()
    }

    /// Small lines, from one to the next as far apart as the map leaves room for.
    private func lines(_ list: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line)
                    .font(.system(size: Layout.small * k))
                    .foregroundStyle(.ink3)
                    .fixedSize()
                    .frame(height: Layout.smallLead * k)
            }
        }
    }

    private struct Voice: Equatable {
        let tone: RoadmapRow.Tone
        let lines: [String]
    }

    /// A goal's name, so far under the top of what it is pressed by; a phone has its date under it.
    private func called(_ x: Layout.Placed, weight: Int, _ tone: RoadmapRow.Tone, up: Double) -> some View {
        ZStack(alignment: .topLeading) {
            words(x.name, weight: weight, tone)
                // (Set another way, one setting fades into the other: the words don't run across each other to their new places.)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: Tokens.Motion.fast), value: Voice(tone: tone, lines: x.name.lines))
                .geometryGroup()
                .offset(y: (up - RoadmapFont.middle * x.name.size) * k)
            if F.phone, !F.mid { lines([x.cast.date]).offset(y: (up + under(x.name) + 11) * k).opacity(face.seen.date) }
        }
    }

    /// The small lines under a name, once you are close by.
    @ViewBuilder
    private func small(_ x: Layout.Placed, left: Double, more: Double, always: Bool = false) -> some View {
        let o = always ? face.seen.date : face.seen.small
        if !x.small.isEmpty, o > 0.02 {
            lines(x.small)
                .offset(x: left * k, y: (under(x.name) + more + 12) * k)
                .opacity(o)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Its day: at the end of the line on a phone, in a column left of the road where there is room for one (and on a route,
    /// which has the road in the middle).
    private func day(_ x: Layout.Placed, _ tone: RoadmapRow.Tone) -> some View { day(x.cast.date, tone) }

    @ViewBuilder
    private func day(_ date: String, _ tone: RoadmapRow.Tone) -> some View {
        if !date.isEmpty, F.mid || !face.cut {
            words(.init(text: date, size: Layout.small, weight: 400, lines: [date]), weight: 400, tone)
                .monospacedDigit()
                .frame(width: (F.phone && !F.mid ? F.W - F.M : F.c1) * k, alignment: .trailing)
                .offset(y: -RoadmapFont.middle * Layout.small * k)
                .opacity(face.seen.date)
        }
    }

    /// What was left behind goes to today: at the end of the line on a phone (on a route, in the days' column), else right
    /// after its name.
    private func catchUp(_ x: Layout.Placed) -> some View {
        // (Over nothing, as high as the line: the system's glass brings alignments of its own, which would move the rest.)
        Color.clear
            .frame(width: (F.mid ? F.c1 : F.phone ? F.W - F.M : 0) * k, height: 0)
            .overlay(alignment: F.phone ? .trailing : .leading) {
                Group {
                    DayMoveButton(label: tr("Today|move")) { map.catchUp(x) }
                        .offset(x: F.phone ? QuietButtonStyle.inset : -QuietButtonStyle.inset)
                        .accessibilityLabel(tr("Move “{title}” to today", ["title": x.cast.title]))
                }
                .fixedSize()
                .opacity(face.seen.date)
                .accessibilityIdentifier("roadmap.moveToToday")
            }
            .offset(x: F.phone ? 0 : (F.step + widest(x.name) + 14) * k)
    }

    /// What VoiceOver says of it: its day too, where the map has it once for all that is on it.
    private func spoken(_ x: Layout.Placed) -> String {
        var day = x.cast.date
        if day.isEmpty, face.task != nil || x.kind == .snag || x.kind == .idea, let off = x.cast.real ?? x.cast.days, let now = map.world?.now {
            day = RoadmapWords.lineDay(now + off, now: now)
        }
        return ([x.cast.title, day] + x.cast.more).filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

// MARK: - Pieces

/// A sign on the road in as much room as a finger needs round it, but no more than there is to the next one.
private struct Room: ViewModifier {
    static let width = 48.0

    let up: Double
    let low: Double
    let k: Double

    func body(content: Content) -> some View {
        content
            .offset(y: (up - low) / 2 * k)
            .frame(width: Self.width * k, height: max(0, up + low) * k)
            .contentShape(Rectangle())
    }
}

/// A ring that gives a little under the finger, inside a button with `RoadmapRingStyle`.
struct RoadmapRingLabel: View {
    let kind: RoadmapRing.Kind
    let ticked: Bool
    let r: Double
    let edge: Double
    @Environment(\.ringPressed) private var pressed

    var body: some View { RoadmapRing(kind: kind, ticked: ticked, pressed: pressed, r: r, edge: edge) }
}

struct RoadmapRingStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.environment(\.ringPressed, configuration.isPressed)
    }
}

extension EnvironmentValues {
    @Entry fileprivate var ringPressed = false
}

/// What VoiceOver says of a ring.
private struct RingWords: ViewModifier {
    let x: RoadmapLayout.Placed
    let task: TaskItem?

    func body(content: Content) -> some View {
        if let task {
            content
                .accessibilityLabel(task.done ? tr("Mark “{title}” as open", ["title": x.cast.title]) : tr("Mark “{title}” as done", ["title": x.cast.title]))
                .accessibilityValue(task.done ? tr("Done") : tr("Open"))
                .accessibilityIdentifier("roadmap.ring")
        } else {
            // (No step yet: the words beside it say the same, and do.)
            content.accessibilityHidden(true)
        }
    }
}

/// A long press on a step has the same menu its task has everywhere, over what is known about it.
private struct StepMenu: ViewModifier {
    let task: TaskItem?
    let x: RoadmapLayout.Placed
    let map: RoadmapMap

    func body(content: Content) -> some View {
        if let task, let items = map.menu?(task) {
            content.contextMenu {
                items
            } preview: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(x.cast.title).type(Tokens.Typography.headline, weight: .semibold).foregroundStyle(.ink)
                    ForEach(x.cast.more, id: \.self) { Text($0).type(Tokens.Typography.footnote).foregroundStyle(.ink3) }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(minWidth: 220, maxWidth: 340, alignment: .leading)
                .background(.elevated)
            }
        } else {
            content
        }
    }
}

/// iPad, from afar: the weeks behind you, each a tap on the road.
private struct RoadmapWeeks: View {
    let weeks: RoadmapScene.Weeks
    let F: RoadmapLayout.Frame
    let k: Double
    let map: RoadmapMap

    var body: some View {
        let step = RoadmapLayout.week
        Color.clear
            .frame(width: 84 * k, height: Double(weeks.count + 1) * step * k)
            .contentShape(Rectangle())
            .onTapGesture { point in
                let i = ((Double(point.y) / k - step) / step).rounded()
                map.tapWeek(max(0, min(weeks.count - 1, Int(i))))
            }
            .offset(x: (F.X - 60) * k, y: (weeks.top - step) * k)
            .accessibilityElement()
            .accessibilityLabel(tr("Weeks behind you"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { map.tapWeek(0) }
    }
}
