import CoreGraphics

/// How wide the AI summary's sidebar is on iPad (SummaryDock.tsx): as wide as the person made it, if the work area has the
/// room: beside the page, which keeps its share to itself; or over it, where there is no room for both.
enum SummaryWidth {
    static let range: ClosedRange<CGFloat> = 320...600
    /// Until its edge is dragged.
    static let usual: CGFloat = 380
    private static let page: CGFloat = 660

    static func beside(_ area: CGFloat) -> Bool { area >= page + range.lowerBound }

    static func fit(_ width: CGFloat, in area: CGFloat) -> CGFloat {
        let room = beside(area) ? area - page : area * 0.6
        return min(max(width.rounded(), range.lowerBound), max(range.lowerBound, min(room.rounded(.down), range.upperBound)))
    }
}
