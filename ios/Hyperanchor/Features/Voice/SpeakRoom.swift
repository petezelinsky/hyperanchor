import SwiftUI

/// Where everything in Speak stands, in points of the window (src/components/voice/room.ts). It opens as the whole window:
/// the sky in the middle, the words under it. With the first phrase the sky gets smaller and goes up, and the day's list
/// comes up under the two (`reach`); in a window too short for that (an iPhone on its side) the list stays whole, and the
/// words stand at its foot beside Done.
struct SpeakRoom: Equatable {
    /// A window at least this tall has a place for the sky over the list.
    static let tallest: CGFloat = 500
    /// A line of what is said, at the default text size.
    static let line: CGFloat = 32
    /// How high above the window's bottom the buttons stand, and over the list, where they are lower.
    private static let foot: CGFloat = 66, footOver: CGFloat = 28, footShort: CGFloat = 16
    static let button: CGFloat = 50

    /// The one movement from the whole window to the list and back: no bounce, and it can be turned round on its way.
    static let glide = Animation.spring(duration: Tokens.Motion.turn, bounce: 0)

    let window: CGSize
    let insets: EdgeInsets
    /// The work area, side to side: over the list everything stands in the middle of it.
    let column: ClosedRange<CGFloat>
    let tall: Bool

    // The whole window.
    let sky: CGFloat
    let skyTop: CGFloat
    let wordsUnder: CGFloat
    let most: Int
    let foot: CGFloat

    // Over the list.
    let small: CGFloat
    let smallTop: CGFloat
    let wordsTop: CGFloat
    let lines: Int
    /// How far down the sky and the words reach.
    let reach: CGFloat
    let footOver: CGFloat

    /// `line`: a line of words at the person's text size.
    init(window: CGSize, insets: EdgeInsets, column: ClosedRange<CGFloat>, phone: Bool, line: CGFloat = SpeakRoom.line) {
        self.window = window
        self.insets = insets
        self.column = column
        let h = window.height
        tall = h >= Self.tallest
        foot = max(insets.bottom + 12, tall ? Self.foot : Self.footShort)
        skyTop = max(insets.top + 16, (tall ? 0.138 : 0.06) * h)
        // As large as leaves room under it for three lines of words above the buttons.
        let room = h - skyTop - foot - Self.button - 10
        sky = max(120, min(400, 0.445 * h, (room - 3 * line) / 1.07, window.width - 40))
        wordsUnder = skyTop + sky * 1.07
        most = max(1, min(4, Int((h - wordsUnder - foot - Self.button - 10) / line)))

        let under = h - insets.top
        small = phone ? max(104, min(150, 0.18 * under)) : max(112, min(208, 0.23 * under))
        smallTop = insets.top + (phone ? 0 : 6)
        lines = h < 640 || line > Self.line * 1.4 ? 1 : 2
        wordsTop = smallTop + small + 6
        reach = tall ? wordsTop + CGFloat(lines) * line + 10 : 0
        footOver = max(insets.bottom, tall ? Self.footOver : Self.footShort)
    }

    /// The middle of what the screen stands in: the window's, then the work area's.
    func middle(over: Bool) -> CGFloat {
        over ? (column.lowerBound + column.upperBound) / 2 : window.width / 2
    }
}
