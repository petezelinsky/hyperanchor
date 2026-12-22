import SwiftUI

/// The effort of the period: its done tasks by size, XS to XXL, a bar each with its number on top (Effort.tsx).
struct EffortCard: View {
    let total: Stats.Tally

    var body: some View {
        let most = CGFloat(max(1, total.levels.max() ?? 0))
        ChartCard {
            Text("Effort").analyticsTitle()
            Text(AnalyticsWords.effortNote(total)).analyticsNote()
        } plot: {
            VStack(spacing: 10) {
                Bars(bars: total.levels.map { Bars.Bar(done: CGFloat($0) / most, number: $0 > 0 ? Stats.num($0) : "") })
                    .overlay {
                        Pointed(label: AnalyticsWords.effortSummary(total), marks: TaskSize.allCases.map { size in
                            let n = total.levels[size.rawValue]
                            return Mark(told: AnalyticsWords.told(size, count: n), done: n, top: CGFloat(n) / most)
                        }, reach: .init(over: 24, under: 32, room: 24, slim: 0.1), picture: true)
                    }
                HStack(spacing: 0) {
                    ForEach(TaskSize.allCases) { SizeTag(size: $0).frame(maxWidth: .infinity) }
                }
            }
            .padding(.top, 32)
        }
    }
}
