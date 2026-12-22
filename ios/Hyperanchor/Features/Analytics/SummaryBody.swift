import SwiftUI

/// The summary itself, as plain text (SummaryBody.tsx): the gist, large; what Claude saw, a line each; and the one thing to
/// try next, after an arrow. Freshly written, its lines come into focus one after another.
struct SummaryBody: View {
    let of: SavedSummary
    var fresh = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    var body: some View {
        let (headline, points, next) = (of.summary.headline, of.summary.points, of.summary.next)
        VStack(alignment: .leading, spacing: 10) {
            arriving(0, Text(headline)
                .type(Tokens.Typography.title2, weight: .semibold)
                .foregroundStyle(.ink)
                .padding(.bottom, 6))
            ForEach(Array(points.enumerated()), id: \.offset) { i, point in
                arriving(i + 1, line(Text(point)) {
                    Circle().fill(.ink3).frame(width: 4, height: 4).padding(.leading, 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                })
            }
            if !next.isEmpty {
                arriving(points.count + 1, line(Text(AnalyticsWords.next(of)).fontWeight(.semibold) + Text(" \(next)")) {
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.ink)
                .padding(.top, 4))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .onAppear { arrived = true }
    }

    private func line(_ words: Text, @ViewBuilder mark: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            mark()
                .frame(width: 22, alignment: .leading)
                .accessibilityHidden(true)
            words
                .type(Tokens.Typography.callout)
        }
        .foregroundStyle(.ink2)
    }

    private func arriving(_ i: Int, _ words: some View) -> some View {
        let away = fresh && !arrived
        return words
            .fixedSize(horizontal: false, vertical: true)
            .opacity(away ? 0 : 1)
            .blur(radius: away && !reduceMotion ? 8 : 0)
            .offset(y: away && !reduceMotion ? 8 : 0)
            .animation(Motion.choose(Motion.out(Tokens.Motion.data).delay(Double(i) * 0.08), reduceMotion: reduceMotion), value: arrived)
    }
}
