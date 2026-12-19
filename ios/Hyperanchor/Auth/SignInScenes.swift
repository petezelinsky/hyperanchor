import SwiftUI

// The sign-in screen's illustration (SignInShowcase.swift): three small stories told with the app's own pieces — task
// cards, the check, size tags, Speak's sky and words, Analytics' cards and the AI summary — the stories of the web's
// showcase (src/components/landing/scenes.ts), with its timings, except Speak's: here it says three whole sentences, a
// line each, so that each line can become its own card. It is a picture, not a screen: no buttons, no fields, no
// sheets, nothing that looks as if it could be tapped; what happens is told by movement alone. Each scene is a few of
// the app's cards in the middle of the room it is given (`width` × `height`, which the showcase scales to fit), at
// most `SceneRoom.column` wide, on the page's own color, its top and bottom fading into the page. Each is drawn from
// its clock `t` (ms since it began). The words are English, as on the web.

private func reached(_ times: [Int], _ t: Int) -> Int { times.filter { t >= $0 }.count }

/// The picture's curves.
private enum Curve {
    static func out(_ d: Double) -> Animation { .timingCurve(0.2, 0.7, 0.2, 1, duration: d) }
    static func glide(_ d: Double) -> Animation { .timingCurve(0.2, 0.8, 0.2, 1, duration: d) }
    /// Something moving to its new place in the picture.
    static let move = Animation.timingCurve(0.65, 0, 0.15, 1, duration: 0.85)
}

/// The room a scene is drawn in.
enum SceneRoom {
    /// A phone's scene is this wide at most, an iPad's `wide` (and then it grows with the panel).
    static let width: CGFloat = 400
    static let wide: CGFloat = 440
    /// The height an iPad's growth is measured against.
    static let height: CGFloat = 420
    /// A small iPhone's: the scenes keep to it rather than shrinking whole.
    static let shortest: CGFloat = 340
    static let tallest: CGFloat = 640
    /// The scene's column of cards, at most.
    static let column: CGFloat = 360

    static func column(in width: CGFloat) -> CGFloat { min(column, width - 24) }
}

private extension View {
    /// The scene in its room: on the page's own color with nothing behind it, its top and bottom melting into the
    /// page, and nothing in it answering a touch.
    func picture(width: CGFloat, height: CGFloat) -> some View {
        frame(width: width, height: height)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 24)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24)
                }
            }
            .allowsHitTesting(false)
    }
}

/// A scene's column in the middle of the room when it fits. When it doesn't (a small iPhone) it keeps its top in view,
/// or its foot once `foot` is on (where the newest card comes in). `key` is what changes the column: when it does, the
/// column moves to its new place rather than jumping.
private struct Stage<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    var foot = false
    var key = 0
    @ViewBuilder let content: Content
    @State private var tall: CGFloat = 0

    var body: some View {
        let fits = tall <= height
        content
            .padding(.vertical, 16)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in
                if tall == 0 {
                    var still = Transaction()
                    still.disablesAnimations = true
                    withTransaction(still) { tall = new }
                } else {
                    withAnimation(Curve.glide(0.6)) { tall = new }
                }
            }
            .frame(width: width, height: height, alignment: fits ? .center : foot ? .bottom : .top)
            .animation(Curve.glide(0.6), value: key)
    }
}

/// A card coming up into its place.
private struct ComingUp: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .offset(y: on ? 0 : 8)
    }
}

/// Words coming into focus.
private struct Focusing: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .offset(y: on ? 0 : 6)
            .blur(radius: on ? 0 : 6)
    }
}

/// A word heard comes into focus as it arrives.
private struct WordIn: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .blur(radius: on ? 0 : 6)
            .offset(y: on ? 0 : 4)
    }
}

// MARK: - 1 · Speak

/// When the voice is heard and what follows (ms): it listens (what to say shows until the first word); three sentences
/// are said, a word at a time; it stops and sorts them, a line after another (the words that make each task stand out,
/// its day a little quieter, the rest fading back); the tasks are found: each line becomes its task's card; they are
/// added.
enum SpeakTimes {
    static let listen = 300
    static let phrases = [(1500, 2900), (3150, 4300), (4500, 5700)]
    static let words = [1650, 1830, 1960, 2180, 2450, 2650, 3300, 3480, 3620, 3920, 4120, 4650, 4830, 5000, 5300, 5520]
    static let think = 6100, found = 7300, added = 8900, end = 11000
    /// While it sorts: the next line this much later (ms).
    static let sort = 280
}

/// What is said, a sentence a line: the words that make the task, the little word before its day, the day, and the
/// size Claude gives the task.
private let said: [(task: [String], by: String, day: String, size: TaskSize)] = [
    (["Email", "Dana", "the", "slides"], "by", "Friday", .xs),
    (["Book", "the", "dentist"], "on", "Tuesday", .xs),
    (["Plan", "next", "week"], "on", "Monday", .m),
]

/// Speak: the sky listens and the day said out loud is written under it, a sentence a line, each word where it stays;
/// it sorts the lines; then each line becomes its task's card where it is: a card comes up around its words and opens
/// out to a card's size, the words settle into the card's title, the day into its place at the end, the check and the
/// size come in, while the sky draws back, small, above the three cards.
struct SpeakScene: View {
    let t: Int
    let width: CGFloat
    let height: CGFloat

    private enum Phase { case listen, think, found }
    private enum Part { case task, by, day }
    /// A line's sentence: being said, said, or sorted into its task, its day and the little words.
    private enum Tone { case saying, said, sorted }

    @State private var sky = SkyEngine()
    @State private var voice = Voice()
    /// Each line has become its card (a line just after another).
    @State private var landed = [false, false, false]
    /// Each line as it is laid out: how wide it is (where its card starts from), and where its task and its day stand
    /// in it (where they start from).
    @State private var lines = [Measure](repeating: Measure(), count: 3)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Whether the voice is talking, for the sky's closure to read each frame.
    @MainActor private final class Voice {
        var talking = false
    }

    private struct Measure: Equatable {
        var width: CGFloat = 0
        var task = CGRect.zero
        var day = CGRect.zero
    }

    /// The lines are drawn at the app's size for words heard; a card's title is 15 points, its day 13.
    private static let lineFont = Font.token(Tokens.Typography.headline)
    private static let lineSize: CGFloat = 17
    /// The cards start this long after the tasks are found, once the little words and the caption are gone, and the
    /// next line's this much later (s).
    private static let start = 0.1
    private static let stagger = 0.08

    private var phase: Phase {
        t < SpeakTimes.think ? .listen : t < SpeakTimes.found ? .think : .found
    }
    private var skyMode: SkyMode {
        t < SpeakTimes.listen ? .rest : t < SpeakTimes.think ? .voice : t < SpeakTimes.found ? .think : .found
    }
    private var heard: Int { phase == .listen ? reached(SpeakTimes.words, t) : SpeakTimes.words.count }
    private var talking: Bool { SpeakTimes.phrases.contains { t >= $0.0 && t < $0.1 } }
    private var up: Bool { phase == .found }
    private var added: Bool { t >= SpeakTimes.added }
    private var hinting: Bool { phase == .listen && t >= SpeakTimes.listen && heard == 0 }

    // Where things stand. Listening: the sky, the caption under it, the three lines; found: the sky smaller and a
    // little higher, the three cards under it, "3 tasks added". Both moments together stand in the middle of the room,
    // so each line has only a short way up to its card.
    private var column: CGFloat { SceneRoom.column(in: width) }
    private var skyRoom: CGFloat { min(220, (height * 0.42).rounded()) }
    private var radius: CGFloat { skyRoom / 2 }
    /// How far the sky rises as it draws back.
    private var rise: CGFloat { radius / 4 }
    /// How far below the sky's middle things reach: listening (the caption and three lines), found (the cards and the
    /// note).
    private var listenBelow: CGFloat { radius + 112 }
    private var foundBelow: CGFloat { -rise + radius / 2 + 210 }
    /// The sky's middle while it listens.
    private var skyBase: CGFloat { (height - max(listenBelow, foundBelow) + radius) / 2 }
    private var skyY: CGFloat { up ? skyBase - rise : skyBase }
    private var captionY: CGFloat { skyBase + radius + 13 }
    private func lineY(_ i: Int) -> CGFloat { skyBase + radius + 46 + CGFloat(i) * 28 }
    private var cardsTop: CGFloat { skyBase - rise + radius / 2 + 18 }
    private func cardY(_ j: Int) -> CGFloat { cardsTop + 25 + CGFloat(j) * (50 + TaskCard.gap) }
    private var addedY: CGFloat { cardsTop + 3 * 50 + 2 * TaskCard.gap + 21 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            SkyView(engine: sky, mode: skyMode, size: up ? 0.5 : 1)
                .frame(width: skyRoom, height: skyRoom)
                .position(x: width / 2, y: skyY)
                .animation(Curve.move, value: up)
            caption
                .position(x: width / 2, y: captionY)
            hint
                .position(x: width / 2, y: lineY(1))
            ForEach(0..<3, id: \.self) { j in
                line(j).position(x: width / 2, y: lineY(j))
            }
            ForEach(0..<3, id: \.self) { j in
                face(j)
            }
            ForEach(0..<3, id: \.self) { j in
                words(j)
            }
            addedNote
                .position(x: width / 2, y: addedY)
        }
        .picture(width: width, height: height)
        .onAppear {
            sky.listen = { [voice] in voice.talking ? SkyMath.murmur(CACurrentMediaTime()) : nil }
        }
        .onChange(of: talking, initial: true) { _, on in voice.talking = on }
        .onChange(of: up, initial: true) { was, now in
            if now, !was, !reduceMotion {
                for j in 0..<3 {
                    withAnimation(Curve.move.delay(Self.start + Double(j) * Self.stagger)) { landed[j] = true }
                }
            } else {
                landed = [now, now, now]
            }
        }
    }

    /// Under the sky: listening and for how long, then working.
    private var caption: some View {
        let seconds = max(0, (t - SpeakTimes.listen) / 1000)
        let text = phase == .listen ? (t < SpeakTimes.listen ? "" : "Listening · 0:0\(seconds)") : "Finding tasks…"
        return Text(verbatim: text)
            .type(Tokens.Typography.caption)
            .monospacedDigit()
            .foregroundStyle(Color.ink3)
            .opacity(up ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: up)
    }

    /// Before the first word: what to say.
    private var hint: some View {
        Text(verbatim: "Say what you’re going to do, and when.")
            .type(Tokens.Typography.callout)
            .foregroundStyle(.ink2)
            .multilineTextAlignment(.center)
            .frame(width: column)
            .opacity(hinting ? 1 : 0)
            .animation(hinting ? .easeOut(duration: 0.35) : .easeOut(duration: 0.15), value: hinting)
    }

    /// The words said before line `j`.
    private static func before(_ j: Int) -> Int { said[..<j].reduce(0) { $0 + $1.task.count + 2 } }

    private func tone(_ j: Int) -> Tone {
        if phase == .listen { return t >= SpeakTimes.phrases[j].1 ? .said : .saying }
        return phase == .found || t >= SpeakTimes.think + j * SpeakTimes.sort ? .sorted : .said
    }

    /// A part of a line: quiet while its sentence is being said, black once it's over; sorted, the task black, its day
    /// a little quieter, the little words fading back. (Animations follow the `Tone`, never the color: the app's
    /// colors are made afresh each time they are asked for, so two of them never compare equal.)
    private static func color(_ tone: Tone, _ part: Part) -> Color {
        switch (tone, part) {
        case (.saying, _): .ink3
        case (.said, _), (.sorted, .task): .ink
        case (.sorted, .day): .ink2
        case (.sorted, .by): .ink4
        }
    }

    /// Words of line `j`, from its `from`th, each in focus once it is heard.
    private func run(_ list: [String], line j: Int, from: Int) -> some View {
        let shown = heard - Self.before(j)
        return HStack(spacing: 0) {
            ForEach(list.indices, id: \.self) { i in
                let on = from + i < shown
                Text(verbatim: (i > 0 ? " " : "") + list[i])
                    .modifier(WordIn(on: on))
                    .animation(.easeOut(duration: 0.35), value: on)
            }
        }
    }

    /// Line `j` as it is said, laid out whole from the start, so each word comes into focus where it stays and
    /// nothing shifts as the line fills. Its task and day are drawn by `words` (they move on into the card); here they
    /// only hold their places. The little word and the full stop are the line's own and fade as the card comes up.
    private func line(_ j: Int) -> some View {
        let s = said[j]
        let tone = tone(j)
        let little = Self.color(tone, .by)
        return HStack(spacing: 0) {
            run(s.task, line: j, from: 0)
                .opacity(0)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.lineSpace)) } action: { lines[j].task = $0 }
            Text(verbatim: " ")
            run([s.by], line: j, from: s.task.count)
                .foregroundStyle(little)
                .opacity(up ? 0 : 1)
            Text(verbatim: " ")
            run([s.day], line: j, from: s.task.count + 1)
                .opacity(0)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.lineSpace)) } action: { lines[j].day = $0 }
            run(["."], line: j, from: s.task.count + 1)
                .foregroundStyle(little)
                .opacity(up ? 0 : 1)
        }
        .coordinateSpace(.named(Self.lineSpace))
        .font(Self.lineFont)
        .lineLimit(1)
        .fixedSize()
        .animation(.easeOut(duration: 0.15), value: up)
        .animation(.easeOut(duration: 0.35), value: tone)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { lines[j].width = $0 }
    }

    private static let lineSpace = "line"

    /// Where line `j`'s task and day stand: in the line while it is said (its words where the line has them), in its
    /// card once it is one (the title's left edge after the check, the day's right edge before the size). The middle
    /// of each, as the words are laid out at the line's size (the card draws them smaller from those edges).
    private func places(_ j: Int) -> (task: CGPoint, day: CGPoint) {
        let m = lines[j]
        if landed[j] {
            let left = width / 2 - column / 2
            return (CGPoint(x: left + 12 + 30 + m.task.width / 2, y: cardY(j)),
                    CGPoint(x: left + column - 12 - 32 - 12 - m.day.width / 2, y: cardY(j)))
        }
        let left = width / 2 - m.width / 2
        return (CGPoint(x: left + m.task.midX, y: lineY(j)), CGPoint(x: left + m.day.midX, y: lineY(j)))
    }

    /// Line `j`'s card: unseen around the line while it is said; when the tasks are found it comes up around the words
    /// and opens out to a card's size and place, and the check and the size come in at its ends.
    private func face(_ j: Int) -> some View {
        let on = landed[j]
        let lag = Double(j) * Self.stagger
        let pop: (Double) -> Animation? = { reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.72).delay($0) }
        let quick: Animation? = reduceMotion ? nil : .easeOut(duration: 0.15)
        // (each animation only for what it is for: the card's size and place move with the lines, `Curve.move`)
        return TaskCardFace(done: false, picked: false)
            .overlay(alignment: .leading) {
                CheckCircle(checked: false, size: 18)
                    .padding(.leading, 12)
                    .animation(on ? pop(Self.start + 0.4 + lag) : quick) {
                        $0.opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.5)
                    }
            }
            .overlay(alignment: .trailing) {
                SizeTag(size: said[j].size)
                    .padding(.trailing, 12)
                    .animation(on ? pop(Self.start + 0.48 + lag) : quick) {
                        $0.opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.5)
                    }
            }
            .animation(on ? (reduceMotion ? nil : .easeOut(duration: 0.3).delay(Self.start + lag)) : quick) {
                $0.opacity(on ? 1 : 0)
            }
            .frame(width: on ? column : lines[j].width + 24, height: on ? 50 : 28)
            .position(x: width / 2, y: on ? cardY(j) : lineY(j))
    }

    /// Line `j`'s task and day: in the line while it is said; then the words settle into the card's title (the
    /// card's size: 15 points, from the left) and the day into its place at the card's end (13 points, quieter).
    private func words(_ j: Int) -> some View {
        let s = said[j]
        let on = landed[j]
        let at = places(j)
        let tone = tone(j)
        return ZStack {
            run(s.task, line: j, from: 0)
                .foregroundStyle(Self.color(tone, .task))
                .fixedSize()
                .scaleEffect(on ? 15 / Self.lineSize : 1, anchor: .leading)
                .position(at.task)
            run([s.day], line: j, from: s.task.count + 1)
                .foregroundStyle(Self.color(tone, .day))
                .fixedSize()
                .scaleEffect(on ? 13 / Self.lineSize : 1, anchor: .trailing)
                .position(at.day)
        }
        .font(Self.lineFont)
        .animation(.easeOut(duration: 0.35), value: tone)
    }

    private var addedNote: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
            Text(verbatim: "3 tasks added").type(Tokens.Typography.footnote)
        }
        .foregroundStyle(.ink2)
        .opacity(added ? 1 : 0)
        .offset(y: added || reduceMotion ? 0 : 4)
        .animation(Curve.out(0.5), value: added)
    }
}

// MARK: - 2 · A size on every task

/// The new card comes in; its words are typed; Claude reads them, then its guess of the size lands; Return makes it a
/// task; one more task gets done (ms).
enum SizesTimes {
    static let start = 400, think = 2240, guess = 3540, added = 4940, tick = 6290, end = 7800
    static let typed = "Write the About page"
    /// When each letter is typed: unevenly, the way a person types.
    static let keys: [Int] = {
        var at = 650
        return (0..<typed.count).map { k in
            at += 45 + (k % 4) * 18
            return at
        }
    }()
}

/// Today's tasks under the new one; the third gets done. (The fourth only where there is room for it.)
private let todayList: [(title: String, goal: String?, size: TaskSize)] = [
    ("Send the proposal to Dana", "Studio site", .s),
    ("Gym, 45 minutes", "Half marathon", .m),
    ("Call the bank", nil, .xs),
    ("Pick up flowers for Sam", nil, .xs),
]

/// A size on every task: today's cards; a new one comes in at the top and is written in place, Claude's guess of its
/// size lands at its end, it becomes a task like the others (Today counts it), and one more task gets done.
struct SizesScene: View {
    let t: Int
    let width: CGFloat
    let height: CGFloat

    private var started: Bool { t >= SizesTimes.start }
    private var typedCount: Int { reached(SizesTimes.keys, t) }
    private var written: Bool { t >= SizesTimes.added }
    private var reading: Bool { t >= SizesTimes.think && t < SizesTimes.guess }
    private var guessed: Bool { t >= SizesTimes.guess }
    private var ticked: Bool { t >= SizesTimes.tick }
    private var column: CGFloat { SceneRoom.column(in: width) }
    private var listed: Int { height < 420 ? 3 : 4 }

    private static let date = Date.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())

    var body: some View {
        Stage(width: width, height: height, key: started ? 1 : 0) {
            VStack(spacing: 0) {
                header
                VStack(spacing: TaskCard.gap) {
                    if started {
                        newCard
                            .transition(.modifier(active: ComingUp(on: false), identity: ComingUp(on: true)))
                    }
                    ForEach(0..<listed, id: \.self) { i in
                        row(todayList[i].title, goal: todayList[i].goal, size: todayList[i].size, done: i == 2 && ticked)
                    }
                }
            }
            .frame(width: column)
        }
        .picture(width: width, height: height)
    }

    /// The day's title and how far along it is.
    private var header: some View {
        let done = ticked ? 3 : 2
        let total = written ? 8 : 7
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "Today")
                .font(.token(Tokens.Typography.headline, weight: .semibold))
                .foregroundStyle(.ink)
            Text(verbatim: Self.date)
                .type(Tokens.Typography.body)
                .foregroundStyle(.ink3)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                ProgressRing(value: Double(done) / Double(total), size: 14, lineWidth: 1.75)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                Text(verbatim: "\(done)/\(total)")
                    .type(Tokens.Typography.caption)
                    .monospacedDigit()
                    .foregroundStyle(.ink2)
                    .contentTransition(.numericText())
            }
            .animation(.easeOut(duration: 0.3), value: done + total)
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
    }

    /// The new task, written in its card (a shade darker with a firm edge, as a task being edited): its box, the words
    /// with the caret, Claude's guess at its end. Return: it's a task like the others.
    private var newCard: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(.checkRing, lineWidth: 1.5)
                    .frame(width: 18, height: 18)
                    .opacity(written ? 0 : 1)
                    .scaleEffect(written ? 0.6 : 1)
                CheckCircle(checked: false, size: 18)
                    .opacity(written ? 1 : 0)
                    .scaleEffect(written ? 1 : 0.6)
            }
            .frame(width: 30, alignment: .leading)
            HStack(spacing: 1) {
                Text(verbatim: String(SizesTimes.typed.prefix(typedCount)))
                    .lineLimit(1)
                if !written { Caret() }
            }
            .font(.token(Tokens.Typography.callout))
            .foregroundStyle(.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                if guessed {
                    SizeTag(size: .xl)
                        .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity)
                            .animation(.spring(response: 0.34, dampingFraction: 0.55)))
                } else if reading {
                    ReadingTag()
                        .transition(AnyTransition.opacity.animation(.easeOut(duration: 0.25)))
                }
            }
            .frame(width: 44, height: 50)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: 50)
        .background { TaskCardFace(done: false, picked: !written) }
        .animation(Curve.out(0.4), value: written)
    }

    /// A task's card, as the list draws it: its check, its words with the goal under them, its size.
    private func row(_ title: String, goal: String?, size: TaskSize, done: Bool) -> some View {
        HStack(spacing: 0) {
            CheckCircle(checked: done, size: 18)
                .frame(width: 30, alignment: .leading)
            TaskLine(title: title, goal: goal, done: done, goalBelow: true)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            SizeTag(size: size, done: done)
                .frame(width: 44)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: 50)
        .background { TaskCardFace(done: done, picked: false) }
        .animation(.easeOut(duration: 0.3), value: done)
    }
}

/// Claude reading the new task: the tag's outline, empty, breathing until the size lands in it.
private struct ReadingTag: View {
    @State private var breathe = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .strokeBorder(Color.line2, lineWidth: 1)
            .frame(width: 32, height: 18)
            .opacity(reduceMotion || breathe ? 1 : 0.3)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { breathe = true }
            }
    }
}

/// The caret of the words being written, blinking.
private struct Caret: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.53)) { timeline in
            let on = reduceMotion || Int(timeline.date.timeIntervalSinceReferenceDate / 0.53) % 2 == 0
            Rectangle().fill(.ink).frame(width: 1.5, height: 19).opacity(on ? 1 : 0)
        }
        .frame(width: 1.5, height: 19)
    }
}

// MARK: - 3 · Analytics, the week

/// The week comes up; Claude starts on a few words about it; they are written (ms).
enum WeekTimes {
    static let come = 250, think = 3700, written = 5200, end = 9200
    static let done = 41
}

/// This week, a bar a day: the tasks done, and those left open.
private let bars = [(7, 0), (8, 0), (8, 0), (8, 0), (5, 3), (3, 0), (2, 1)]
private let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

/// Analytics: the week's number counts up and the days rise as bars; then the AI summary's card comes in under them and
/// Claude writes a line about the week.
struct WeekScene: View {
    let t: Int
    let width: CGFloat
    let height: CGFloat

    private var shown: Bool { t >= WeekTimes.come }
    private var count: Int {
        let q = min(1, max(0, Double(t - WeekTimes.come) / 900))
        return Int((Double(WeekTimes.done) * (1 - pow(1 - q, 3))).rounded())
    }
    private var asking: Bool { t >= WeekTimes.think }
    private var written: Bool { t >= WeekTimes.written }
    private var column: CGFloat { SceneRoom.column(in: width) }
    /// The chart's plot: shorter on a small iPhone, so the three cards fit there too.
    private var plot: CGFloat { min(116, max(72, height - 400)) }

    var body: some View {
        Stage(width: width, height: height, foot: asking, key: asking ? 1 : 0) {
            VStack(spacing: 10) {
                result
                chart
                if asking {
                    summary
                        .transition(.modifier(active: ComingUp(on: false), identity: ComingUp(on: true)))
                }
            }
            .frame(width: column)
        }
        .picture(width: width, height: height)
    }

    /// "This week", the number done, and the one comparison (the app's result card).
    private var result: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "This week")
                .type(Tokens.Typography.footnote, weight: .medium)
                .foregroundStyle(.ink3)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: "\(count)")
                    .font(.system(size: 48, weight: .light))
                    .tracking(-0.055 * 48)
                    .monospacedDigit()
                    .foregroundStyle(.ink)
                Text(verbatim: "tasks done")
                    .type(Tokens.Typography.callout)
                    .foregroundStyle(.ink2)
            }
            .padding(.leading, -3)
            .padding(.top, 2)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TrendArrow()
                    .stroke(.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 10, height: 10)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                Text(verbatim: "20 more than this time last week")
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.top, 4)
            .opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: 0.4).delay(0.7), value: shown)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .analyticsCard()
    }

    /// Done per day: the app's chart, its scale, the bars, the week's average.
    private var chart: some View {
        let top: CGFloat = 8
        let plot = plot
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Text(verbatim: "Done per day").analyticsTitle()
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    legend("Done", Color.ink)
                    legend("Open", Tokens.chartOpen.color)
                }
            }
            .padding(.leading, 6)
            .padding(.bottom, 14)
            GeometryReader { geo in
                let w = geo.size.width
                let slot = w / 7
                let avg = plot * (1 - 5.9 / top)
                ZStack(alignment: .topLeading) {
                    ForEach([0, 2, 4, 6, 8], id: \.self) { tick in
                        let y = plot * (1 - CGFloat(tick) / top)
                        Rectangle()
                            .fill(tick == 0 ? Color.line2 : .line)
                            .frame(width: w, height: 1)
                            .position(x: w / 2, y: y - 0.5)
                        Text(verbatim: "\(tick)")
                            .type(Tokens.Typography.caption2)
                            .foregroundStyle(.ink3)
                            .fixedSize()
                            .frame(width: 0, height: 0, alignment: .trailing)
                            .position(x: -10, y: y)
                    }
                    ForEach(bars.indices, id: \.self) { i in
                        barStack(bars[i], width: min(28, slot * 0.6), unit: plot / top)
                            .scaleEffect(x: 1, y: shown ? 1 : 0.001, anchor: .bottom)
                            .animation(Curve.out(0.62).delay(Double(i) * 0.055), value: shown)
                            .frame(width: slot, height: plot, alignment: .bottom)
                            .position(x: slot * (CGFloat(i) + 0.5), y: plot / 2)
                        Text(verbatim: days[i])
                            .type(Tokens.Typography.caption, weight: i == 6 ? .semibold : .medium)
                            .foregroundStyle(i == 6 ? .ink : .ink3)
                            .fixedSize()
                            .frame(width: 0, height: 0, alignment: .top)
                            .position(x: slot * (CGFloat(i) + 0.5), y: plot + 10)
                    }
                    Group {
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: avg))
                            p.addLine(to: CGPoint(x: w, y: avg))
                        }
                        .stroke(Color.ink3, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        Text(verbatim: "avg 5.9")
                            .type(Tokens.Typography.caption2, weight: .semibold)
                            .foregroundStyle(.ink2)
                            .fixedSize()
                            .frame(width: 0, height: 0, alignment: .leading)
                            .position(x: w + 8, y: avg)
                    }
                    .opacity(shown ? 1 : 0)
                    .animation(.easeOut(duration: 0.5).delay(0.55), value: shown)
                }
            }
            .frame(height: plot)
            .padding(.leading, 30)
            .padding(.trailing, 44)
            .padding(.top, 8)
            .padding(.bottom, 30)
        }
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .analyticsCard()
    }

    private func legend(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 10, height: 10)
            Text(verbatim: name).type(Tokens.Typography.caption).foregroundStyle(.ink2)
        }
    }

    private func barStack(_ day: (Int, Int), width: CGFloat, unit: CGFloat) -> some View {
        let (done, open) = day
        let corner: CGFloat = 5
        return VStack(spacing: 2) {
            if open > 0 {
                UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
                    .fill(Tokens.chartOpen.color)
                    .frame(height: CGFloat(open) * unit - 2)
            }
            UnevenRoundedRectangle(topLeadingRadius: open > 0 ? 0 : corner, topTrailingRadius: open > 0 ? 0 : corner, style: .continuous)
                .fill(.ink)
                .frame(height: CGFloat(done) * unit)
        }
        .frame(width: width)
    }

    /// The AI summary, as a card under the chart: its spark breathing while Claude writes, then the line about the week.
    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SparkMark(filled: written, breathing: !written)
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.ink)
                Text(verbatim: "AI summary")
                    .type(Tokens.Typography.callout, weight: .semibold)
                    .foregroundStyle(.ink)
            }
            ZStack(alignment: .topLeading) {
                if written {
                    Text(verbatim: "A strong week: \(WeekTimes.done) done, twice last week’s, and most of it before Friday.")
                        .font(.token(Tokens.Typography.headline, weight: .medium))
                        .foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.modifier(active: Focusing(on: false), identity: Focusing(on: true)).animation(Curve.out(0.62)))
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Skeleton(radius: 6).frame(height: 12)
                        Skeleton(radius: 6, delay: 0.1).frame(height: 12).padding(.trailing, 90)
                    }
                    .padding(.top, 6)
                    .transition(AnyTransition.opacity.animation(.easeOut(duration: 0.2)))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .analyticsCard()
    }
}
