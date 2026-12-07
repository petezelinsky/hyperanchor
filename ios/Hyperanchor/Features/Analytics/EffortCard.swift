import SwiftUI

/// "Effort": the tasks done in the period by their size, XS to XXL, as Claude rated them (a task nobody sized counts as
/// M): a column for each size with its count over it, as tall as its share of the most; a size with none shows a short
/// gray stub. Under each, its tag and its word.
struct EffortCard: View {
    let levels: [Stats.Page.Level]
    /// "What the 19 tasks done took, as Claude rated them", "Nothing done yet".
    let note: String

    @Environment(\.narrowWindow) private var narrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var countLine: CGFloat = 16
    /// The size tag's box, growing with the text in it.
    @ScaledMetric(relativeTo: .caption2) private var tagWidth: CGFloat = 32
    @ScaledMetric(relativeTo: .caption2) private var tagHeight: CGFloat = 18
    @State private var grown = false

    /// The tallest column (the board's `MIX_H`).
    private static let most: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Effort").analyticsTitle()
            Text(note)
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            HStack(alignment: .top, spacing: 0) {
                ForEach(levels) { level in
                    column(level)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, -6)
            .padding(.top, 12)
        }
        .padding(.horizontal, narrow ? 20 : 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .analyticsCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Effort")
        .onAppear { grown = true }
    }

    private func column(_ level: Stats.Page.Level) -> some View {
        let zero = level.count == 0
        return VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text(Stats.num(level.count))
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
                        .frame(width: 30, height: CGFloat(level.height))
                        .scaleEffect(x: 1, y: grown || reduceMotion ? 1 : 0, anchor: .bottom)
                        .opacity(grown || !reduceMotion ? 1 : 0)
                        .animation(reduceMotion ? Motion.reduced : Motion.out(0.62).delay(0.12), value: grown)
                        .animation(Motion.choose(Motion.out(0.45), reduceMotion: reduceMotion), value: level.height)
                }
            }
            .frame(height: Self.most + 6 + countLine, alignment: .bottom)
            VStack(spacing: 4) {
                Text(level.size.tag)
                    .type(Tokens.Typography.caption2, weight: .semibold)
                    .tracking(0.2)
                    .foregroundStyle(.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: tagWidth, height: tagHeight)
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.line2, lineWidth: 1))
                Text(level.size.word)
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
        .accessibilityLabel(level.spoken)
    }
}
