import SwiftUI

/// A sentence with the AI in it, its sign before its name wherever the language puts it: "Plan with ✦ AI". `text` has {ai} there.
struct AISentence: View {
    let text: String
    var tone: Color = .ink2
    var size: CGFloat = 12

    var body: some View {
        let parts = text.components(separatedBy: "{ai}").map { $0.trimmingCharacters(in: .whitespaces) }
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let before = parts.first, !before.isEmpty { Text(before).foregroundStyle(tone) }
            Spark(size: size).foregroundStyle(.ink)
            Text(verbatim: "AI").fontWeight(.semibold).foregroundStyle(.ink)
            if parts.count > 1, !parts[1].isEmpty { Text(parts[1]).foregroundStyle(tone) }
        }
    }
}
