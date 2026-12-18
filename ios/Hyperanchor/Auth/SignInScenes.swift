import SwiftUI

// The sign-in showcase's scenes: pieces of the app's own iPhone screens, drawn with the app's own parts (the task
// cards, the composer bar in glass, Speak's sky, buttons and sheet, Analytics' cards and the AI summary's sheet), playing
// out what happens on them. The web's showcase plays the same three stories (src/components/landing/scenes.ts), and the
// timings are its own. Each scene is drawn from its clock `t` (ms since it began) in a screen `width` wide (440 at most)
// and `height` tall (`SceneScreen.height` on a phone), which the showcase scales to the room it has. The words are English, as on the web.

private func during(_ t: Int, _ from: Int, _ ms: Int) -> Bool { t >= from && t < from + ms }
private func reached(_ times: [Int], _ t: Int) -> Int { times.filter { t >= $0 }.count }

/// The app's curves.
private enum Curve {
    static func out(_ d: Double) -> Animation { .timingCurve(0.2, 0.7, 0.2, 1, duration: d) }
    /// A sheet coming up or going down.
    static let sheet = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.5)
}

/// A piece of the phone's screen: the app's page, standing on the sign-in screen's own color.
enum SceneScreen {
    /// A phone's: on iPad the screen may be taller (as tall as the panel allows, up to `tallest`).
    static let height: CGFloat = 420
    static let tallest: CGFloat = 640
    /// A small iPhone's: the scenes keep to it.
    static let shortest: CGFloat = 340
}

private extension View {
    /// The scene on the sign-in screen's own color, no frame: its top and bottom edges melt into the page, so what is
    /// cut off there (a sheet's foot, the sky moving up) fades rather than stops at a line.
    func screen(width: CGFloat, height: CGFloat) -> some View {
        frame(width: width, height: height, alignment: .top)
            .background(.surface)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18)
                }
            }
            .allowsHitTesting(false)
    }

    /// The app's glass (iOS 26), or its material with a hairline before it.
    func glass<S: Shape>(_ shape: S) -> some View {
        modifier(SceneGlass(shape: shape))
    }
}

private struct SceneGlass<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(reduceTransparency ? AnyShapeStyle(Color.surface) : AnyShapeStyle(.regularMaterial), in: shape)
                .overlay(shape.stroke(Color.line2, lineWidth: 1))
        }
    }
}

/// A sheet from the bottom of the screen, as the app's: its rounded top, its handle, its hairline.
private struct SceneSheet<Content: View>: View {
    var fill: Color = .elevated
    @ViewBuilder let content: Content

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.line2)
                .frame(width: 40, height: 5)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .bottom)
            content
        }
        .background(fill, in: shape)
        .overlay(shape.stroke(Color.line, lineWidth: 1).padding(.bottom, -2))
    }
}

/// Pressed for a moment, as a finger would.
private struct Pressed: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(on ? 0.94 : 1)
            .opacity(on ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: on)
    }
}

/// A row coming up into its place.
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

// MARK: - 1 · Speak

/// When the voice is heard and what follows (the web's `SPEAK`, ms).
enum SpeakTimes {
    static let listen = 400
    static let phrases = [(910, 2110), (2410, 3110), (3470, 4410)]
    static let words = [1265, 1527, 1654, 1927, 2204, 2783, 2910, 3204, 3699, 3881, 4074, 4219, 4507]
    static let done = 5050, think = 5250, found = 6550, add = 8550, added = 8750, end = 10300
}

/// What is said, a phrase at a time.
private let said: [[String]] = [
    ["Email", "Dana", "the", "slides", "today,"],
    ["dentist", "on", "Tuesday,"],
    ["plan", "next", "week", "on", "Monday."],
]

/// The tasks found in it, with their days.
private let found: [(title: String, day: String)] = [
    ("Email Dana the slides", "Today"),
    ("Book the dentist", "Tuesday"),
    ("Plan next week", "Monday"),
]

/// Speak, the app's screen: the sky listens and the words come under it, quiet while still being said; Done, and the
/// sheet comes up finding the tasks, then lists them, each on its day; Add, and they are added.
struct SpeakScene: View {
    let t: Int
    let width: CGFloat
    var height = SceneScreen.height

    private enum Phase { case listen, think, found, added }

    @State private var sky = SkyEngine()
    @State private var voice = Voice()

    /// Whether the voice is talking, for the sky's closure to read each frame.
    @MainActor private final class Voice {
        var talking = false
    }

    private var phase: Phase {
        t < SpeakTimes.think ? .listen : t < SpeakTimes.found ? .think : t < SpeakTimes.added ? .found : .added
    }
    private var skyMode: SkyMode {
        t < SpeakTimes.listen ? .rest : t < SpeakTimes.think ? .voice : t < SpeakTimes.found ? .think : .found
    }
    private var heard: Int { phase == .listen ? reached(SpeakTimes.words, t) : SpeakTimes.words.count }
    private var talking: Bool { SpeakTimes.phrases.contains { t >= $0.0 && t < $0.1 } }
    /// The sheet is up: working, then with the tasks.
    private var sheetUp: Bool { phase == .think || phase == .found }

    /// A short screen (a small iPhone): a smaller sky, a tighter sheet.
    private var short: Bool { height < 400 }
    private var skyRoom: CGFloat { short ? 150 : height > 520 ? 240 : 196 }
    /// The sky and the words under it stand in the middle of the room above Done, as on Speak's screen.
    private var topPad: CGFloat { max(18, (height - 84 - (skyRoom + 82)) / 2) }
    private var rowHeight: CGFloat { short ? 46 : 52 }
    private var footHeight: CGFloat { short ? 56 : 64 }
    /// With the sheet up the sky takes the room above it, smaller, as on Speak's screen.
    private var sheetHeight: CGFloat { 24 + 56 + rowHeight * 3 + footHeight + 8 }
    private var skyUp: (offset: CGFloat, size: Double) {
        let room = max(0, height - sheetHeight)
        return (room / 2 - (topPad + skyRoom / 2), min(0.55, Double(room * 0.84 / skyRoom)))
    }

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                SkyView(engine: sky, mode: skyMode, size: sheetUp ? skyUp.size : 1)
                    .frame(width: skyRoom, height: skyRoom)
                    .offset(y: sheetUp ? skyUp.offset : 0)
                    .animation(.timingCurve(0.65, 0, 0.15, 1, duration: 0.85), value: sheetUp)
                Group {
                    caption.padding(.top, 4)
                    words.padding(.top, 8)
                }
                .opacity(sheetUp ? 0 : 1)
                .animation(.easeOut(duration: 0.25), value: sheetUp)
            }
            .padding(.top, topPad)
            .padding(.horizontal, 20)

            foot
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 20)

            sheet
                .frame(maxHeight: .infinity, alignment: .bottom)
                .offset(y: sheetUp ? 0 : 330)
                .animation(Curve.sheet, value: sheetUp)
        }
        .screen(width: width, height: height)
        .onAppear {
            sky.listen = { [voice] in voice.talking ? SkyMath.murmur(CACurrentMediaTime()) : nil }
        }
        .onChange(of: talking, initial: true) { _, on in voice.talking = on }
    }

    /// Under the sky: what's happening, and while listening the time spoken so far.
    private var caption: some View {
        let seconds = max(0, (t - SpeakTimes.listen) / 1000)
        let text: String = switch phase {
        case .listen: t < SpeakTimes.listen ? " " : "Listening · 0:0\(seconds)"
        case .added: " "
        default: "Finding tasks…"
        }
        return Text(verbatim: text)
            .type(Tokens.Typography.caption)
            .monospacedDigit()
            .foregroundStyle(Color.ink3)
            .frame(minHeight: 18)
    }

    /// What was heard: a phrase still being said is quiet; one that's over, black. Before the first word, what to say;
    /// once the tasks are added, that they are.
    private var words: some View {
        Group {
            if phase == .added {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(.ink)
                    Text(verbatim: "3 tasks added").type(Tokens.Typography.callout).foregroundStyle(.ink2)
                }
                .transition(.opacity.animation(.easeOut(duration: 0.35).delay(0.3)))
            } else if heard == 0 {
                VStack(spacing: 6) {
                    Text(verbatim: "Say what you’re going to do, and when.")
                        .type(Tokens.Typography.callout)
                        .foregroundStyle(.ink2)
                    Text(verbatim: "“Call the bank tomorrow morning, book the dentist on Friday.”")
                        .type(Tokens.Typography.footnote)
                        .foregroundStyle(.ink3)
                }
                .opacity(t < SpeakTimes.listen ? 0 : 1)
                .animation(.easeOut(duration: 0.3), value: t < SpeakTimes.listen)
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
            } else {
                heardText
                    .font(.token(Tokens.Typography.headline, weight: .medium))
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .top)
    }

    private var heardText: Text {
        var text = Text(verbatim: "")
        var n = 0
        for (j, phrase) in said.enumerated() {
            let over = t >= SpeakTimes.phrases[j].1
            for word in phrase where n < heard {
                text = text + Text(verbatim: (n > 0 ? " " : "") + word).foregroundColor(over ? .ink : .ink3)
                n += 1
            }
        }
        return text
    }

    /// Cancel and Done while it listens (the app's buttons, in glass).
    private var foot: some View {
        HStack(spacing: 8) {
            VoiceButton("Cancel", variant: .secondary) {}
            VoiceButton("Done", variant: .primary) {}
                .modifier(Pressed(on: during(t, SpeakTimes.done, ShowcaseSlide.press)))
        }
        .opacity(phase == .listen ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: phase == .listen)
    }

    /// Speak's sheet: finding the tasks, then the tasks to add, each with its day and a way to leave it out.
    private var sheet: some View {
        let busy = phase == .think
        return SceneSheet {
            HStack(spacing: 12) {
                if busy { RingSpinner() }
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: busy ? "Finding tasks…" : "3 tasks to add")
                        .font(.token(Tokens.Typography.headline, weight: .semibold))
                        .foregroundStyle(.ink)
                    if !busy {
                        Text(verbatim: "Edit a task, change its day, or leave it out.")
                            .type(Tokens.Typography.caption)
                            .foregroundStyle(.ink3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                SheetCloseButton {}
            }
            .lineLimit(1)
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .frame(minHeight: 56)

            ZStack(alignment: .top) {
                if busy {
                    SkeletonRows()
                        .transition(.opacity.animation(.easeOut(duration: 0.2)))
                } else {
                    VStack(spacing: 0) {
                        ForEach(found.indices, id: \.self) { j in
                            draftRow(j, last: j == found.count - 1)
                                .transition(.modifier(active: ComingUp(on: false), identity: ComingUp(on: true))
                                    .animation(Curve.out(0.45).delay(Double(j) * 0.09)))
                        }
                    }
                }
            }
            .frame(height: rowHeight * 3, alignment: .top)
            .clipped()
            .hairline(.top)

            HStack(spacing: 8) {
                VoiceButton(variant: .secondary, fill: true, action: {}) { SkyLabel(text: "Speak more") }
                VoiceButton(variant: .primary, fill: true, action: {}) { Text(verbatim: "Add 3 tasks") }
                    .modifier(Pressed(on: during(t, SpeakTimes.add, ShowcaseSlide.press)))
            }
            .opacity(busy ? 0.4 : 1)
            .padding(.horizontal, 20)
            .frame(height: footHeight)
            .hairline(.top)
            .padding(.bottom, 8)
        }
    }

    /// A task found, as the sheet lists it: its words, its day, the cross that leaves it out.
    private func draftRow(_ j: Int, last: Bool) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: found[j].title)
                .font(.callout)
                .foregroundStyle(.ink)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                Text(verbatim: found[j].day)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.ink3)
            }
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(.ink)
            .lineLimit(1)
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(minHeight: 28)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous).strokeBorder(Color.line2, lineWidth: 1) }
            .fixedSize()
            Image(systemName: Icon.close)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.ink2)
                .frame(width: 28, height: 28)
        }
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .frame(height: rowHeight)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(Color.line).frame(height: 1) }
        }
    }
}

// MARK: - 2 · A size on every task

enum SizesTimes {
    static let think = 2240, guess = 3540, added = 4940, tick = 6290, end = 7800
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

/// Today's list under the new task; the third gets done.
private let todayList: [(title: String, goal: String?, size: TaskSize)] = [
    ("Send the proposal to Dana", "Studio site", .s),
    ("Gym, 45 minutes", "Half marathon", .m),
    ("Call the bank", nil, .xs),
    ("Pick up flowers for Sam", nil, .xs),
    ("Reply to Marta", nil, .s),
    ("Book the flights for March", "Lisbon in spring", .m),
    ("Water the plants", nil, .xs),
    ("Read the lease before Friday", nil, .l),
]

/// The day's page: a new task is typed in the bar at the bottom, Claude's guess of its size comes in at the field's
/// end, Return puts it at the top of the list (Today counts it), and one more task gets done.
struct SizesScene: View {
    let t: Int
    let width: CGFloat
    var height = SceneScreen.height

    private var typedCount: Int { reached(SizesTimes.keys, t) }
    private var added: Bool { t >= SizesTimes.added }
    private var typing: Bool { typedCount > 0 && !added }
    private var guessed: Bool { typing && t >= SizesTimes.guess }
    private var lit: Bool { added && t < SizesTimes.added + 1500 }
    private var ticked: Bool { t >= SizesTimes.tick }

    private static let date = Date.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                header
                VStack(spacing: TaskCard.gap) {
                    if added {
                        row(SizesTimes.typed, goal: nil, size: .xl, done: false, picked: lit)
                            .transition(.modifier(active: ComingUp(on: false), identity: ComingUp(on: true)).animation(Curve.out(0.4)))
                    }
                    ForEach(todayList.indices, id: \.self) { i in
                        row(todayList[i].title, goal: todayList[i].goal, size: todayList[i].size, done: i == 2 && ticked, picked: false)
                    }
                }
                .animation(.timingCurve(0.3, 0.9, 0.3, 1, duration: 0.44), value: added)
                .padding(.horizontal, TaskCard.margin)
                Spacer(minLength: 0)
            }
            bar
        }
        .screen(width: width, height: height)
    }

    /// The day's title and how far along it is.
    private var header: some View {
        let done = ticked ? 3 : 2
        let total = added ? 11 : 10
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
        .padding(.horizontal, 22)
        .frame(height: 52)
    }

    /// A task's card, as the list draws it: its box, its words with the goal under them, its size.
    private func row(_ title: String, goal: String?, size: TaskSize, done: Bool, picked: Bool) -> some View {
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
        .background { TaskCardFace(done: done, picked: picked) }
        .animation(.easeOut(duration: 0.3), value: done)
        .animation(.easeOut(duration: 0.5), value: picked)
    }

    // The composer bar, as at the bottom of the app's Tasks page: Focus, the field, Speak (the arrow once there are
    // words); while writing, Focus steps aside.
    private var bar: some View {
        let height: CGFloat = 50
        return HStack(alignment: .bottom, spacing: 10) {
            if !typing {
                FocusGlyph(size: 20)
                    .foregroundStyle(.ink)
                    .frame(width: height, height: height)
                    .glass(Circle())
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            HStack(spacing: 12) {
                ZStack {
                    Image(systemName: Icon.plus)
                        .font(.system(size: 15))
                        .foregroundStyle(.ink2)
                        .opacity(typing ? 0 : 1)
                        .scaleEffect(typing ? 0.6 : 1)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(.checkRing, lineWidth: 1.5)
                        .frame(width: 20, height: 20)
                        .opacity(typing ? 1 : 0)
                        .scaleEffect(typing ? 1 : 0.6)
                }
                .frame(width: 20, height: 20)
                Group {
                    if typing {
                        HStack(spacing: 1) {
                            Text(verbatim: String(SizesTimes.typed.prefix(typedCount)))
                                .lineLimit(1)
                                .truncationMode(.head)
                            Caret()
                        }
                    } else {
                        Text(verbatim: "New task").foregroundStyle(.ink3)
                    }
                }
                .type(Tokens.Typography.callout)
                .foregroundStyle(.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                if guessed {
                    SizeTag(size: .xl)
                        .transition(.scale(scale: 0.8).combined(with: .opacity).animation(.spring(response: 0.3, dampingFraction: 0.6)))
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 18)
            .frame(maxWidth: .infinity, minHeight: height)
            .glass(Capsule())
            Group {
                if typing {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.onPrimary)
                        .frame(width: height, height: height)
                        .background(Color.primaryFill, in: Circle())
                        .modifier(Pressed(on: during(t, SizesTimes.added - ShowcaseSlide.press, ShowcaseSlide.press)))
                } else {
                    SkyMark(size: 22)
                        .foregroundStyle(.ink)
                        .frame(width: height, height: height)
                        .glass(Circle())
                }
            }
            .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
        .animation(.snappy(duration: 0.25), value: typing)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .background {
            VStack(spacing: 0) {
                LinearGradient(colors: [Color.surface.opacity(0), .surface], startPoint: .top, endPoint: .bottom)
                    .frame(height: 32)
                Color.surface
            }
            .padding(.top, -24)
        }
    }
}

/// The text field's caret, blinking.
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

enum WeekTimes {
    /// (later than the web's: here the summary comes up in its sheet over the chart, so the chart has its time first)
    static let come = 250, think = 3700, written = 5200, end = 9200
    static let done = 41
}

/// This week, a bar a day: the tasks done, and those left open.
private let bars = [(7, 0), (8, 0), (8, 0), (8, 0), (5, 3), (3, 0), (2, 1)]
private let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

/// Analytics, the app's cards: the week's number counts up and the days rise as bars; then the AI summary's sheet comes
/// up and Claude writes a line about the week.
struct WeekScene: View {
    let t: Int
    let width: CGFloat
    var height = SceneScreen.height

    private enum Summary { case closed, wait, on }

    private var shown: Bool { t >= WeekTimes.come }
    private var count: Int {
        let q = min(1, max(0, Double(t - WeekTimes.come) / 900))
        return Int((Double(WeekTimes.done) * (1 - pow(1 - q, 3))).rounded())
    }
    private var summary: Summary { t >= WeekTimes.written ? .on : t >= WeekTimes.think ? .wait : .closed }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 10) {
                result
                chart
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            summarySheet
                .offset(y: summary == .closed ? 220 : 0)
                .animation(Curve.sheet, value: summary == .closed)
        }
        .screen(width: width, height: height)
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
        let plot: CGFloat = 116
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

    /// The AI summary's sheet: its spark breathing while Claude writes, then the line about the week.
    private var summarySheet: some View {
        SceneSheet(fill: .sheetGray) {
            HStack(spacing: 10) {
                SparkMark(filled: summary == .on, breathing: summary == .wait)
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.ink)
                    .frame(width: 20, height: 20)
                Text(verbatim: "AI summary")
                    .type(Tokens.Typography.callout, weight: .semibold)
                    .foregroundStyle(.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SheetCloseButton {}
            }
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .frame(minHeight: 52)

            ZStack(alignment: .topLeading) {
                if summary == .on {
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
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 70, alignment: .topLeading)
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
    }
}
