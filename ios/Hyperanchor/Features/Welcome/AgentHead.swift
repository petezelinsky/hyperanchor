import SwiftUI

/// The agent, large, and what it says: a gray line, a strong one, and a small one under them. It meets a person like this where
/// they have nothing yet (Tasks, Goals), and on its own page it always stands there. The first time a page shows it, it wakes: the
/// face comes up asleep, opens its eyes, and says it.
struct AgentHead: View {
    struct Words: Equatable {
        /// Said first, in gray: who it speaks to, or what this is about.
        var lead = ""
        var says: String
        /// What it asks about that, as large and in gray.
        var asks = ""
        var note = ""

        /// The lines that say something else in `next`.
        func turned(to next: Words) -> Set<Line> {
            var lines: Set<Line> = []
            if lead != next.lead { lines.insert(.lead) }
            // (It goes up or down with the gray line over it.)
            if says != next.says || lead.isEmpty != next.lead.isEmpty { lines.insert(.says) }
            if asks != next.asks { lines.insert(.asks) }
            if note != next.note { lines.insert(.note) }
            return lines
        }
    }

    enum Line { case lead, says, asks, note }

    let words: Words
    var look: AgentLooks.Look = .around
    var size: CGFloat = 76
    /// The page it stands on: it wakes there once.
    let page: Router.Page
    /// Its words go out, and the face is on its way to somewhere else (`Greeting`).
    var leaves = false
    /// The lines that are out for a moment, and come back with other words.
    var turns: Set<Line> = []
    var place: (CGRect) -> Void = { _ in }
    /// How high its words are.
    var tall: (CGFloat) -> Void = { _ in }
    @Environment(\.launched) private var launched
    @Environment(\.wakesSoon) private var soon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false
    @State private var awake = false

    /// From the face to the words, and from the strong line to the small one.
    static let gap: CGFloat = 18, small: CGFloat = 7

    /// How large the face is where it greets someone: as the page has room for it.
    static func greets(_ height: CGFloat) -> CGFloat { height < 520 ? 66 : height < 660 ? 80 : 96 }

    var body: some View {
        VStack(spacing: Self.gap) {
            AgentLooks(look: look, size: size, asleep: !awake)
                .foregroundStyle(.ink)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place($0) }
                .scaleEffect(up || reduceMotion ? 1 : 0.3, anchor: .bottomLeading)
                .opacity(up ? 1 : 0)
                // (The one on its way takes over at once.)
                .opacity(leaves ? 0 : 1)
                .animation(nil, value: leaves)
            VStack(spacing: Self.small) {
                VStack(spacing: 0) {
                    if !words.lead.isEmpty { line(.lead, words.lead).foregroundStyle(.ink3) }
                    line(.says, words.says).foregroundStyle(.ink)
                    if !words.asks.isEmpty { line(.asks, words.asks).foregroundStyle(.ink3) }
                }
                .type(Tokens.Typography.title)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .modifier(ComesIn(page: page, after: 0.3))
                if !words.note.isEmpty {
                    line(.note, words.note)
                        .type(Tokens.Typography.callout)
                        .foregroundStyle(.ink3)
                        .modifier(ComesIn(page: page, after: 0.42))
                        .transition(.identity)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall($0) }
            .multilineTextAlignment(.center)
            .blur(radius: leaves ? 5 : 0)
            .opacity(leaves ? 0 : 1)
            .animation(.easeOut(duration: 0.16), value: leaves)
        }
        .frame(maxWidth: 344)
        .onChange(of: launched, initial: true) { _, ready in if ready { wake() } }
    }

    /// (Other words are another text, there at once in its own place.)
    private func line(_ line: Line, _ said: String) -> some View {
        ZStack { EvenLines { Text(said).fixedSize(horizontal: false, vertical: true) }.id(said).transition(.identity) }
            .blur(radius: turns.contains(line) ? 5 : 0)
            .opacity(turns.contains(line) ? 0 : 1)
            .transition(.identity)
    }

    private func wake() {
        guard !up else { return }
        if Self.met.contains(page) || reduceMotion {
            Self.met.insert(page)
            return (up, awake) = (true, true)
        }
        withAnimation(.spring(duration: 0.5, bounce: 0.32)) { up = true }
        Task {
            try? await Task.sleep(for: .seconds(soon ? 0.2 : 0.34))
            awake = true
            try? await Task.sleep(for: .seconds(1.6))
            Self.met.insert(page)
        }
    }

    /// The pages it has woken on since the app was opened.
    @MainActor private(set) static var met: Set<Router.Page> = []

    /// What it says, and what it offers, comes into focus one after the other.
    struct ComesIn: ViewModifier {
        let page: Router.Page
        /// Seconds after the page is there.
        let after: Double
        @Environment(\.launched) private var launched
        @Environment(\.wakesSoon) private var soon
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var there = false

        func body(content: Content) -> some View {
            content
                .blur(radius: there || reduceMotion ? 0 : 6)
                .opacity(there ? 1 : 0)
                .offset(y: there || reduceMotion ? 0 : 10)
                .onChange(of: launched, initial: true) { _, ready in
                    guard ready, !there else { return }
                    if AgentHead.met.contains(page) { return there = true }
                    withAnimation(reduceMotion ? .easeOut(duration: Tokens.Motion.reduced) : .smooth(duration: soon ? 0.36 : 0.46).delay(soon ? after * 0.3 : after)) { there = true }
                }
        }
    }
}

/// A text of several lines, all of them about as long: none is left with a word of its own.
struct EvenLines: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let whole = text.sizeThatFits(.unspecified), room = min(proposal.width ?? .infinity, whole.width)
        let size = text.sizeThatFits(.init(width: room, height: nil))
        guard size.height > whole.height * 1.5 else { return size }
        // As narrow as it gets without another line.
        var least = size.width * 0.5, most = size.width
        while most - least > 3 {
            let width = (least + most) / 2
            if text.sizeThatFits(.init(width: width, height: nil)).height <= size.height + 0.5 { most = width } else { least = width }
        }
        return CGSize(width: most.rounded(.up), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

extension EnvironmentValues {
    /// The launch's sign is out of the way: what greets the person begins.
    @Entry var launched = true
    /// The page is known already: it wakes, and all of it is there with it.
    @Entry var wakesSoon = false
}

/// The agent in a line of its own: a small face over the tasks' boxes, what it says, something to do about it, and a cross where
/// it can be sent away.
struct AgentLine: View {
    let says: String
    var act: (word: String, do: () -> Void)?
    var close: (() -> Void)?
    var glad = false
    /// Its face is still on its way here, and its words come with it.
    var waits = false
    /// Its words are out for a moment, and come back as others.
    var turns = false
    var place: (CGRect) -> Void = { _ in }

    static let face: CGFloat = 28

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            AgentLooks(look: glad ? .glad : .around, size: Self.face)
                .foregroundStyle(.ink)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place($0) }
                .opacity(waits ? 0 : 1)
                .transaction { $0.animation = nil }
                .frame(width: TaskCard.column + (Self.face - TaskCard.box) / 2, alignment: .leading)
            Group {
                VStack(alignment: .leading, spacing: 2) {
                    // (Other words are another text, there at once in its own place.)
                    Text(says)
                        .type(Tokens.Typography.callout)
                        .foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .id(says)
                        .transition(.identity)
                        .padding(.top, 3)
                    if let act {
                        WordCapsule(word: act.word, acts: true, sign: { Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.ink) }, action: act.do)
                            .transition(.identity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .blur(radius: turns ? 5 : 0)
                .opacity(turns ? 0 : 1)
                .animation(turns ? .easeOut(duration: 0.1) : .smooth(duration: 0.3), value: turns)
                if let close {
                    Button(action: close) {
                        Image(systemName: Icon.close)
                            .font(.icon(12))
                            .foregroundStyle(.ink3)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.top, -8)
                    .padding(.trailing, -4)
                    .accessibilityLabel(tr("Close"))
                }
            }
            .blur(radius: waits ? 5 : 0)
            .opacity(waits ? 0 : 1)
            .animation(.smooth(duration: 0.34), value: waits)
        }
        .padding(.leading, -(Self.face - TaskCard.box) / 2)
        .accessibilityElement(children: .contain)
    }
}
