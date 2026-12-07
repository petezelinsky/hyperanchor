import SwiftUI

/// A task's size as the panel shows it (the web's `SizeTag`): a small outlined tag, XS to XXL, a dash when nobody has
/// said; quiet once the task is done. It only says; sizes are changed in Tasks.
struct RoadmapSizeTag: View {
    let size: TaskSize?
    var done = false
    @RoadmapTextScale(relativeTo: .caption2) private var scale: CGFloat

    var body: some View {
        let quiet = done || size == nil
        Text(size?.tag ?? "–")
            .font(.system(size: 10.5 * scale, weight: .semibold))
            .tracking(0.02 * 10.5)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(quiet ? .ink4 : .ink2)
            .frame(minWidth: 32 * scale, minHeight: 18 * scale)
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(quiet ? Color.line : Color.line2, lineWidth: 1)
            }
            .accessibilityElement()
            .accessibilityLabel(size.map { "Size: \($0.tag), \($0.word) · \($0.time)" } ?? "No size")
    }
}
