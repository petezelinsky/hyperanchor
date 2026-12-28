import SwiftUI

/// Over a goal's route (iPhone), where the app's bar is otherwise: what to do next on the way, as a navigator says the next
/// turn, and the step that comes after it. The ring ticks the step off right here, and the one after it moves up; a tap on
/// the words brings up the list of them all. With no step ahead it asks for one.
///
/// Dark in both themes, as the app's own black is (a primary button, a toast): the one thing over the map that speaks.
struct RoadmapBanner: View {
    let map: RoadmapMap
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// The app's ink on a light page; on a dark one, a card's gray over the page's own.
    private static let ink = Color(uiColor: Tokens.primary.light.uiColor)
    private static let card = Color(uiColor: Tokens.sheetCard.dark.uiColor)
    /// As round as the sheet's own corners over a phone's foot allow for something this high.
    private static let corner: CGFloat = 26
    /// The room of its sign, as wide as a finger needs and a little air.
    fileprivate static let sign: CGFloat = 52
    /// Its quieter words.
    fileprivate static let quiet = Color.ink.opacity(0.64)
    /// Words that come in the place of others wait until those have gone: the two never read as one.
    fileprivate static let coming = Animation.easeOut(duration: Tokens.Motion.base).delay(leaving)
    fileprivate static let going = Animation.easeIn(duration: leaving)
    private static let leaving = 0.12
    fileprivate static let words = AnyTransition.asymmetric(insertion: .opacity.animation(coming), removal: .opacity.animation(going))

    var body: some View {
        if let world = map.world, let g = world.line(map.openGoal)?.ahead {
            let fill = scheme == .dark ? Self.card : Self.ink
            let print = Print(next: g.ahead.first?.key, then: g.ahead.dropFirst().first?.key)
            VStack(spacing: 0) {
                RoadmapBannerNext(g: g, now: world.now, map: map)
                if let then = g.ahead.dropFirst().first {
                    RoadmapBannerThen(goal: g.goal, step: then, now: world.now, map: map)
                        .transition(.opacity)
                }
            }
            .padding(.leading, 6)
            .padding(.trailing, 18)
            .environment(\.panelSurface, fill)
            .background { ground(fill) }
            .clipShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
            // (Its words are the app's own on dark, whatever the page's theme.)
            .environment(\.colorScheme, .dark)
            .animation(Motion.choose(Motion.out(Tokens.Motion.move), reduceMotion: reduceMotion), value: print)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("roadmap.banner")
        }
    }

    private struct Print: Equatable {
        var next, then: String?
    }

    @ViewBuilder
    private func ground(_ fill: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        if #available(iOS 26, *), !reduceTransparency {
            // Solid in its color, as the app's prominent buttons are, under the system's glass.
            shape.fill(fill).glassEffect(.regular.tint(fill).interactive(), in: shape)
        } else {
            shape.fill(fill).overlay(shape.strokeBorder(Color.white.opacity(scheme == .dark ? 0.08 : 0), lineWidth: 1))
        }
    }
}

/// The step to do next: when, and what; its ring.
private struct RoadmapBannerNext: View {
    let g: RoadmapWorld.Ahead
    let now: Int
    let map: RoadmapMap
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let next = g.ahead.first
        let title = next.map { RoadmapWords.called($0, on: g.goal, whole: true) } ?? RoadmapWords.addWords(g)
        let when = next.map { When($0, now: now) } ?? When(nothing: g)
        HStack(alignment: .center, spacing: 0) {
            Button {
                if let task = next?.task { map.tick(task) } else { map.write() }
            } label: {
                RoadmapRingLabel(kind: next?.task == nil ? .plus : .tick, ticked: next.map { map.ticked.contains($0.key) } ?? false, r: 14, edge: 2.6)
                    .frame(width: RoadmapBanner.sign)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RoadmapRingStyle())
            .accessibilityLabel(next == nil ? title : tr("Mark “{title}” as done", ["title": title]))
            .accessibilityIdentifier("roadmap.banner.ring")
            Button {
                Haptics.select()
                if let next { map.open(goal: g.id, at: next.key) } else { map.write() }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    // (How far it is comes first and loudest, as a navigator says it.)
                    ViewThatFits(in: .horizontal) {
                        ForEach(when.more, id: \.self) { Text("\(far(when))\(Text($0))").fixedSize() }
                        far(when)
                    }
                    .type(Tokens.Typography.footnote)
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(RoadmapBanner.quiet)
                    Text(title)
                        .type(Tokens.Typography.title2, weight: .semibold)
                        .foregroundStyle(.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 13)
                .padding(.bottom, 13)
                .contentShape(Rectangle())
                // (The next one comes up from where it stood, under this one.)
                .id(next?.key ?? "none")
                .transition(reduceMotion ? RoadmapBanner.words : .asymmetric(
                    insertion: .opacity.animation(RoadmapBanner.coming).combined(with: .offset(y: 16).animation(Motion.out(Tokens.Motion.move).delay(0.1))),
                    removal: .opacity.combined(with: .offset(y: -10)).animation(RoadmapBanner.going)))
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(next == nil ? title : tr("Next step: {title}", ["title": title]))
            .accessibilityValue(when.far + (when.more.first ?? ""))
            .accessibilityHint(next == nil ? tr("Writes a step") : tr("Shows the steps"))
            .accessibilityIdentifier("roadmap.banner.next")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func far(_ when: When) -> Text {
        Text(when.far).fontWeight(.semibold).foregroundStyle(when.loud ? Color.ink : RoadmapBanner.quiet)
    }

    /// How far off it is, as a navigator says how far the turn is, then its day and about how long it takes: "Today, under
    /// 30 min", "In 3 days  Sat, Dec 27, half a day". `more`: the rest of it, said shorter and shorter for where there is
    /// no room.
    private struct When {
        var far: String
        var more: [String] = []
        var loud = true

        init(_ s: RoadmapWorld.Step, now: Int) {
            let off = s.n - now, day = off <= 1 ? "" : "\u{2002}" + Dates.midSentence(RoadmapWords.fullDay(s.n, now: now))
            far = off <= 1 ? RoadmapWords.lineDay(s.n, now: now) : trn(off, "In {n} day", "In {n} days")
            if let time = s.task?.size?.time { more.append("\(day), \(time)") }
            if !day.isEmpty { more.append(day) }
        }

        /// No step ahead.
        init(nothing g: RoadmapWorld.Ahead) {
            far = g.missed.isEmpty ? tr("Nothing planned yet") : trn(g.missed.count, "{n} step left behind", "{n} steps left behind")
            loud = false
        }
    }
}

/// The step after it, in one quiet line; a tap shows it in the list.
private struct RoadmapBannerThen: View {
    let goal: Goal
    let step: RoadmapWorld.Step
    let now: Int
    let map: RoadmapMap

    var body: some View {
        let title = RoadmapWords.called(step, on: goal), day = RoadmapWords.lineDay(step.n, now: now)
        Button {
            Haptics.select()
            map.open(goal: goal.id, at: step.key)
        } label: {
            HStack(spacing: 0) {
                RoadmapThen()
                    .stroke(RoadmapBanner.quiet, style: StrokeStyle(lineWidth: Icon.stroke, lineCap: .round, lineJoin: .round))
                    .frame(width: 14, height: 14)
                    .frame(width: RoadmapBanner.sign)
                HStack(spacing: 6) {
                    Text(tr("Then")).foregroundStyle(RoadmapBanner.quiet)
                    Text(title)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.ink.opacity(0.92))
                        .truncationMode(.tail)
                        .id(step.key)
                        .transition(RoadmapBanner.words)
                    Spacer(minLength: 8)
                    Text(day)
                        .monospacedDigit()
                        .foregroundStyle(RoadmapBanner.quiet)
                        .fixedSize()
                        .id(step.n)
                        .transition(RoadmapBanner.words)
                }
                .lineLimit(1)
            }
            .type(Tokens.Typography.footnote)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .overlay(alignment: .top) {
            Rectangle().fill(Color.ink.opacity(0.12)).frame(height: 1).padding(.leading, RoadmapBanner.sign)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(tr("Then: {title}", ["title": title]))
        .accessibilityValue(day)
        .accessibilityHint(tr("Shows the steps"))
        .accessibilityIdentifier("roadmap.banner.then")
    }
}
