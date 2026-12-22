import SwiftUI

/// Where everything in Speak stands, in points of the window (src/components/voice/room.ts). It opens as the whole window:
/// the sky in the middle, the words under it. With the first phrase the sky gets smaller and goes up, and the page comes
/// up under the two, as far as they reach; in a window too short for that (an iPhone on its side) the page stays whole,
/// and the words stand at its foot beside Done.
struct SpeakRoom: Equatable {
    /// A window at least this tall has a place for the sky over the list.
    private static let tallest: CGFloat = 500
    /// A line of what is said, at the default text size.
    static let line: CGFloat = 32
    /// The buttons' height.
    static let button: CGFloat = 50
    /// Over the list, how softly what scrolls goes under the words, and up from under Done.
    static let soft: CGFloat = 20
    static let fade: CGFloat = 136

    /// The one movement from the whole window to the list, and the way back, a little quicker: no bounce, and either can be
    /// turned round on its way.
    static let glide = Animation.spring(duration: Tokens.Motion.turn, bounce: 0)
    static let back = Animation.spring(duration: Tokens.Motion.fold, bounce: 0)

    let window: CGSize
    /// The work area, side to side: over the list everything stands in the middle of it.
    let column: ClosedRange<CGFloat>
    let tall: Bool

    // The whole window: how large the sky is and where it begins, where the words begin and how many lines of them fit,
    // and how high above the window's bottom the buttons stand.
    let sky: CGFloat
    let skyTop: CGFloat
    let wordsUnder: CGFloat
    let most: Int
    let foot: CGFloat
    /// Where the box for typing begins.
    let typingTop: CGFloat

    // The same over the list, and how far down the sky and the words reach.
    let small: CGFloat
    let smallTop: CGFloat
    let wordsTop: CGFloat
    let lines: Int
    let reach: CGFloat
    let footOver: CGFloat

    /// How far down the page goes to start right under what was said (on a phone the first row of its bar gives way), and
    /// to wait under the window's foot before it comes up.
    let gap: CGFloat
    let parked: CGFloat

    /// `bar`: how much of the page's top gives way to the sky. `line`: a line of words at the person's text size.
    init(window: CGSize, insets: EdgeInsets, column: ClosedRange<CGFloat>, phone: Bool, bar: CGFloat, line: CGFloat = SpeakRoom.line) {
        self.window = window
        self.column = column
        let h = window.height
        tall = h >= Self.tallest
        foot = max(insets.bottom + 12, tall ? 66 : 16)
        skyTop = max(insets.top + 16, (tall ? 0.138 : 0.06) * h)
        typingTop = max(64, skyTop - insets.top)
        // As large as leaves room under it for three lines of words above the buttons.
        let room = h - foot - Self.button - 10
        sky = max(120, min(400, 0.445 * h, (room - skyTop - 3 * line) / 1.07, window.width - 40))
        wordsUnder = skyTop + sky * 1.07
        most = max(1, min(4, Int((room - wordsUnder) / line)))

        let under = h - insets.top
        small = phone ? max(104, min(150, 0.18 * under)) : max(112, min(208, 0.23 * under))
        smallTop = insets.top + (phone ? 0 : 6)
        wordsTop = smallTop + small + 6
        // (very large words: one line of them leaves the list its room)
        lines = !tall || h < 640 || line > Self.line * 1.4 ? 1 : 2
        reach = tall ? wordsTop + CGFloat(lines) * line + 10 : 0
        footOver = max(insets.bottom - 6, tall ? 28 : 16)

        let top = insets.top + bar
        gap = tall ? max(0, reach - top) : 0
        parked = tall ? h + Self.soft - top : 0
    }

    /// The sky over the list: where the tasks fall from.
    var stars: SkyCircle {
        SkyCircle(center: CGPoint(x: middle(over: true), y: smallTop + small / 2), radius: small / 2)
    }

    /// The middle of what the screen stands in: the window, then the work area.
    func middle(over: Bool) -> CGFloat {
        over ? (column.lowerBound + column.upperBound) / 2 : window.width / 2
    }

    /// How wide the words can be.
    func width(over: Bool) -> CGFloat {
        min(688, over ? column.upperBound - column.lowerBound : window.width)
    }
}

/// Where the window and the work area in it are, as they are now (`speaksOver` measures them). Read only while Speak is on
/// the screen.
@MainActor
@Observable
final class SpeakPlace {
    var window = CGSize.zero
    /// What the system keeps nothing of its own in (the keyboard doesn't count).
    var safe = CGRect.zero
    var column = CGRect.zero
    var phone = true
    /// A line of what is said, at the person's text size.
    var line = SpeakRoom.line

    var room: SpeakRoom {
        SpeakRoom(window: window, insets: EdgeInsets(top: safe.minY, leading: safe.minX, bottom: window.height - safe.maxY, trailing: window.width - safe.maxX),
                  column: phone || column.width <= 0 ? 0...window.width : column.minX...column.maxX,
                  phone: phone, bar: phone ? PhoneTopBar.height : 0, line: line)
    }
}
