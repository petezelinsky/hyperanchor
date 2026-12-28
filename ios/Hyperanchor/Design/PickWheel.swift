import SwiftUI

/// How the wheel looks: how large the middle one's type is, how far one stands from the next, and how much further from the middle one.
struct PickWheelLook: Sendable {
    var size: CGFloat, step: CGFloat, apart: CGFloat = 0

    static let height: CGFloat = 88
    /// How small the others are beside the one in the middle.
    static let small: CGFloat = 0.42

    /// Large figures stand closer together than words do.
    var close: CGFloat { -(size > 60 ? 0.055 : 0.03) * size }

    /// How wide some words are, in the middle.
    func wide(_ words: String) -> CGFloat {
        NSAttributedString(string: words, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .light), .kern: close]).size().width
    }
}

/// Which one is in the middle, and whether it stands right there.
private struct WheelPlace<ID: Hashable & Sendable>: Equatable, Sendable { var one: ID?, still = false }

/// Things in a row to pick one of: the one in the middle large and thin, like the number on a goal's card, the others small and paler
/// the further they are. Pushed along with a finger, or tapped, another one comes to the middle and grows. One of them may be a thing of its
/// own (`aside`): a word among figures, which doesn't grow and has something else to show once it stands in the middle.
///
/// What stands in the middle is what is picked: it is read off the row as it is laid out, never off what the scroll view says of its place.
/// Until the row has been put where it begins, and while it goes somewhere by itself, nothing that passes there is anyone's pick.
struct PickWheel<ID: Hashable & Sendable, Aside: View>: View {
    @Binding var picked: ID
    let all: [ID]
    let words: (ID) -> String
    /// `narrow`: the same on a small phone.
    let look: PickWheelLook, narrow: PickWheelLook
    /// The one that is a thing of its own, and what it shows: whether it stands right in the middle.
    var word: ID?
    let aside: (Bool) -> Aside
    /// The others are out of sight for now.
    var alone = false
    /// What is picked from outside is there at once, without a way to it.
    var jumps = false
    /// It has come to rest on one, or one was tapped.
    var rests: (ID) -> Void = { _ in }
    /// The one in the middle was tapped.
    var own: () -> Void = {}

    private typealias Place = WheelPlace<ID>
    @State private var place = Place()
    @State private var placed = false
    @State private var going: ID?
    @State private var trip: Task<Void, Never>?
    @State private var pause: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { room in row(room.size.width, room.size.width < 360 ? narrow : look) }
            .frame(height: PickWheelLook.height)
    }

    private func row(_ width: CGFloat, _ look: PickWheelLook) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(all, id: \.self) { one in
                        Group { if one == word { aside(place == Place(one: one, still: true)) } else { figure(one, look) } }
                            .modifier(Grows(look: look, grows: one != word))
                            .opacity(alone && one != picked ? 0 : 1)
                            .animation(.easeOut(duration: Tokens.Motion.base), value: alone)
                            .frame(width: look.step, height: PickWheelLook.height)
                            .zIndex(one == picked ? 1 : 0)
                            .id(one)
                    }
                }
                .scrollTargetLayout()
                // (One comes among the others, or goes, without a way.)
                .transaction(value: all) { $0.animation = nil }
                // (The scroll view counts from where its margin ends: the row's own edge is as far off as the middle is in it.)
                .onGeometryChange(for: WheelPlace<ID>.self) { [all, step = look.step] in
                    let at = -$0.frame(in: .scrollView(axis: .horizontal)).minX / step, i = Int(at.rounded())
                    return WheelPlace(one: all.isEmpty ? nil : all[min(all.count - 1, max(0, i))], still: abs(at - CGFloat(i)) < 0.01)
                } action: { came($0) }
                // (One tap for all of the row: a long name reaches over the places beside it.)
                .contentShape(Rectangle())
                .onTapGesture { tapped($0, look) }
            }
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            // (It opens with the picked one in the middle, whatever the scroll view makes of its first place.)
            .defaultScrollAnchor(UnitPoint(x: CGFloat(all.firstIndex(of: picked) ?? 0) / CGFloat(max(1, all.count - 1)), y: 0.5))
            .onAppear { go(to: picked, proxy, atOnce: true) }
            .onChange(of: picked) { _, now in if now != place.one || going != nil { go(to: now, proxy, atOnce: jumps) } }
            // (One's own comes among the others only once it is written: only then is there a place to go to.)
            .onChange(of: all) { go(to: picked, proxy, atOnce: true) }
            // (As wide as it is now, the middle is elsewhere: what is picked goes along.)
            .onChange(of: width) { go(to: picked, proxy, atOnce: true) }
            .contentMargins(.horizontal, max(0, (width - look.step) / 2), for: .scrollContent)
            .scrollIndicators(.hidden)
            .mask { Fade(part: 24 / max(48, width)) }
        }
    }

    // MARK: Where it stands

    private func go(to one: ID, _ proxy: ScrollViewProxy, atOnce: Bool) {
        going = one
        trip?.cancel()
        if !atOnce, !reduceMotion {
            withAnimation(.smooth(duration: 0.38)) { proxy.scrollTo(one, anchor: .center) }
            trip = Task {
                // (A finger may have stopped it on the way: then it is where it is.)
                try? await Task.sleep(for: .milliseconds(480))
                guard !Task.isCancelled, going == one else { return }
                going = nil
                came(place)
            }
            return
        }
        proxy.scrollTo(one, anchor: .center)
        trip = Task {
            for _ in 0..<8 {
                await NextFrame.drawn()
                guard !Task.isCancelled else { return }
                if place == Place(one: one, still: true) { break }
                proxy.scrollTo(one, anchor: .center)
            }
            (placed, going) = (true, nil)
            rests(one)
        }
    }

    private func came(_ now: Place) {
        place = now
        pause?.cancel()
        guard placed, let one = now.one else { return }
        if let there = going {
            guard there == one, now.still else { return }
            trip?.cancel()
            going = nil
            return rests(one)
        }
        if one != picked { picked = one }
        guard now.still else { return }
        // (Pushed fast, it may stand right at one for a frame.)
        pause = Task {
            try? await Task.sleep(for: .milliseconds(110))
            if !Task.isCancelled { rests(one) }
        }
    }

    private func tapped(_ at: CGPoint, _ look: PickWheelLook) {
        guard placed, let here = all.firstIndex(of: picked) else { return }
        let off = at.x - (CGFloat(here) + 0.5) * look.step, half = picked == word ? look.step / 2 - 6 : max(22, look.wide(words(picked)) / 2)
        if abs(off) < half + 6 { return own() }
        let there = min(all.count - 1, max(0, Int(at.x / look.step)))
        guard there != here else { return }
        picked = all[there]
        rests(all[there])
    }

    private func figure(_ one: ID, _ look: PickWheelLook) -> some View {
        Text.figures(words(one), close: look.close)
            .font(.system(size: look.size, weight: .light))
            .foregroundStyle(.ink)
            .fixedSize()
    }

    /// The nearer the middle, the larger and the stronger.
    private struct Grows: ViewModifier {
        let look: PickWheelLook
        var grows = true

        func body(content: Content) -> some View {
            content.visualEffect { [look, grows] one, now in
                // (The scroll view counts from where its margin ends: the middle is half a step in.)
                let off = (now.frame(in: .scrollView(axis: .horizontal)).midX - look.step / 2) / look.step
                let far = abs(off), near = max(0, 1 - far), grown = near * near * (3 - 2 * near)
                let size = grows ? PickWheelLook.small + (1 - PickWheelLook.small) * grown : 1
                let side = (off < 0 ? -look.apart : look.apart) * (1 - grown)
                let shows = far < 1 ? 0.4 + 0.6 * grown : max(0, 0.4 - 0.2 * (far - 1))
                return one.scaleEffect(size).offset(x: side).opacity(shows)
            }
        }
    }

    private struct Fade: View {
        let part: CGFloat

        var body: some View {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: part), .init(color: .black, location: 1 - part), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
    }
}

extension PickWheel where Aside == EmptyView {
    /// All of them alike.
    init(_ picked: Binding<ID>, of all: [ID], look: PickWheelLook, narrow: PickWheelLook? = nil, words: @escaping (ID) -> String) {
        self.init(picked: picked, all: all, words: words, look: look, narrow: narrow ?? look, aside: { _ in EmptyView() })
    }
}
