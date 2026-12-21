import SwiftUI

/// "Effort", as the web's Effort: the period's done tasks by size, XS to XXL, a column each with its count over it, as
/// tall as its share of the most; a size with none shows a short gray stub. Under each, its tag and its word. Only done
/// tasks that have a size count; the line under the title says how many those are, and who sized them. Pointing at a
/// column (a tap, or the iPad's pointer) keeps it at full strength while the others fade back, and that line says what
/// the size means and how many tasks had it.
struct EffortCard: View {
    let total: Stats.Tally
    let current: Bool
    /// A short window (the iPad on its side): the columns a little lower, as on the web.
    var tight = false

    @Environment(\.analyticsWidth) private var room
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var countLine: CGFloat = 16
    /// The size tag's box, growing with the text in it.
    @ScaledMetric(relativeTo: .caption2) private var tagWidth: CGFloat = 32
    @ScaledMetric(relativeTo: .caption2) private var tagHeight: CGFloat = 18
    @State private var grown = false
    @State private var pointing = Pointing()

    /// The tallest column (`--mix-h`).
    private var most: CGFloat { tight ? 48 : 64 }

    var body: some View {
        let peak = max(1, total.levels.max() ?? 0)
        let picked = pointing.picked.flatMap(TaskSize.init(rawValue:))
        VStack(alignment: .leading, spacing: 0) {
            Text("Effort").analyticsTitle()
            // The line under the title; while a column is pointed at, what its size means and how many tasks had it,
            // in the same place (the line keeps its own height).
            Text(AnalyticsWords.effortNote(total, current: current))
                .foregroundStyle(.ink3)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(picked == nil ? 1 : 0)
                .accessibilityHidden(picked != nil)
                .overlay(alignment: .topLeading) {
                    if let picked {
                        Text(AnalyticsWords.level(picked, count: total.levels[picked.rawValue]).tip)
                            .foregroundStyle(.ink2)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                }
                .type(Tokens.Typography.footnote)
                .animation(Motion.choose(Pointed.swap, reduceMotion: reduceMotion), value: picked != nil)
                .padding(.top, 2)
            HStack(alignment: .top, spacing: 0) {
                ForEach(TaskSize.allCases) { size in
                    column(size, count: total.levels[size.rawValue], peak: peak)
                        .frame(maxWidth: .infinity)
                        .opacity(picked == nil || picked == size ? 1 : Pointed.rest)
                        .animation(Pointed.fade, value: picked)
                }
            }
            .overlay {
                GeometryReader { geo in
                    let slot = geo.size.width / CGFloat(TaskSize.allCases.count)
                    PointerPad { event in
                        pointing.apply(event) { p in
                            let i = Int(p.x / slot)
                            return TaskSize.allCases.indices.contains(i) ? i : nil
                        }
                    }
                }
            }
            .padding(.horizontal, -6)
            .padding(.top, tight ? 8 : 12)
        }
        .padding(.horizontal, room <= Fold.phone ? 18 : room <= Fold.snug ? 20 : 24)
        .padding(.top, room <= Fold.phone ? 16 : tight ? 14 : 18)
        .padding(.bottom, room <= Fold.phone || tight ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .analyticsCard()
        .accessibilityElement(children: .contain)
        .onAppear { grown = true }
        .sensoryFeedback(.selection, trigger: pointing.picked) { _, new in new != nil }
    }

    private func column(_ size: TaskSize, count n: Int, peak: Int) -> some View {
        let zero = n == 0
        let height = max(3, CGFloat(n) / CGFloat(peak) * most)
        return VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text(Stats.num(n))
                    .type(Tokens.Typography.caption, weight: zero ? .medium : .semibold)
                    .foregroundStyle(zero ? .ink4 : .ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if zero {
                    RoundedRectangle(cornerRadius: 1).fill(.line2).frame(width: 30, height: 2)
                } else {
                    UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6, style: .continuous)
                        .fill(.ink)
                        .frame(width: 30, height: height)
                        .scaleEffect(x: 1, y: grown || reduceMotion ? 1 : 0, anchor: .bottom)
                        .opacity(grown || !reduceMotion ? 1 : 0)
                        .animation(reduceMotion ? Motion.reduced : Motion.out(0.62).delay(0.12), value: grown)
                        .animation(Motion.choose(Motion.out(0.45), reduceMotion: reduceMotion), value: height)
                }
            }
            .frame(height: most + 6 + countLine, alignment: .bottom)
            VStack(spacing: 4) {
                Text(size.tag)
                    .type(Tokens.Typography.caption2, weight: .semibold)
                    .tracking(0.2)
                    .foregroundStyle(.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: tagWidth, height: tagHeight)
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.line2, lineWidth: 1))
                Text(size.word)
                    .type(Tokens.Typography.caption2)
                    .foregroundStyle(.ink3)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity)
            .hairline(.top, color: .line2)
            .padding(.top, 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AnalyticsWords.level(size, count: n).spoken)
    }
}
