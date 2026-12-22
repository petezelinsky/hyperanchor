import SwiftUI

/// The bars of a chart, side by side on its line (Bar.tsx): what got done, filled in ink, inside the outline of all there
/// was (the way a done task's box is filled and an open one's is empty), each with its number on top. They grow out of the
/// line the first time they are there, and later move to their new heights, in a small wave.
struct Bars: View {
    struct Bar: Hashable {
        /// Shares of the chart's height: what got done, and what didn't.
        let done: CGFloat
        var open: CGFloat = 0
        /// The number on top, and the quieter part of it: "5", "/8".
        var number = ""
        var rest = ""
    }

    let bars: [Bar]
    /// The bars' upper corners, and their outline.
    var round: CGFloat = 7
    var line: CGFloat = 1.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        GeometryReader { geo in
            let slot = geo.size.width / CGFloat(max(1, bars.count))
            let height = grown || reduceMotion ? geo.size.height : 0
            HStack(spacing: 0) {
                ForEach(Array(bars.enumerated()), id: \.offset) { i, bar in
                    let wave = reduceMotion ? nil : Motion.out(Tokens.Motion.move).delay(Double(i) / Double(bars.count) * 0.09)
                    column(bar, height: height)
                        .frame(width: min(44, slot * 0.56))
                        .frame(width: slot, height: geo.size.height, alignment: .bottom)
                        .animation(wave, value: bar)
                        .animation(wave, value: grown)
                }
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(.line2).frame(height: 1).offset(y: 1) }
        .onAppear { grown = true }
        .accessibilityHidden(true)
    }

    private func column(_ bar: Bar, height: CGFloat) -> some View {
        let all = (bar.done + bar.open) * height
        // (One task among hundreds still shows.)
        let ink = bar.done > 0 && height > 0 ? max(3, bar.done * height) : 0
        return ZStack(alignment: .bottom) {
            top(round)
                .fill(.surface)
                .overlay { top(round).strokeBorder(.checkRing, lineWidth: line) }
                .frame(height: all)
                .opacity(bar.open > 0 ? 1 : 0)
            top(bar.open > 0 ? 0 : round)
                .fill(.ink)
                .frame(height: ink)
        }
        // (Over the bar, not beside it: a number wider than its bar doesn't make the bar wider.)
        .overlay(alignment: .bottom) {
            if bar.number + bar.rest != "" {
                HStack(spacing: 0) {
                    Text(bar.number).fontWeight(.semibold).foregroundStyle(.ink)
                    Text(bar.rest).fontWeight(.medium).foregroundStyle(.ink3)
                }
                .type(Tokens.Typography.footnote)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                // (Another number is there at once, on top of its bar as it moves.)
                .contentTransition(.identity)
                // (The average's line stops at a number.)
                .padding(.horizontal, 3)
                .background(.surface)
                .offset(y: -all - 5)
                // (The first one rises with its bar.)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: all)), removal: .identity))
            }
        }
    }

    private func top(_ radius: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius, style: .continuous)
    }
}
