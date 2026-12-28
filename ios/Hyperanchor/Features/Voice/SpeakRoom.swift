import SwiftUI

/// Where everything on Speak's screen stands, in points of the window (src/components/voice/room.ts): the sky in the
/// middle, the words under it, and at the foot what has been added so far and the buttons. It stands like this for the
/// whole talk: nothing moves to make room for anything.
struct SpeakRoom: Equatable {
    /// A window at least this tall has room for all of it; in a shorter one (an iPhone on its side) it stands closer.
    private static let tallest: CGFloat = 500
    /// A line of what is said, and the line over the buttons, at the default text size.
    static let line: CGFloat = 32
    static let countLine: CGFloat = 20
    /// The buttons' height, and how far their lower edge is from the foot of the window (tall, short).
    static let button: CGFloat = 50
    private static let buttonsUp: [CGFloat] = [66, 22]
    /// Between the buttons and the line over them, and between that and the words.
    private static let countUp: [CGFloat] = [16, 8]
    private static let apart: [CGFloat] = [12, 6]

    let window: CGSize
    /// What the system keeps for itself at the foot of the window.
    let insets: CGFloat
    /// How large the sky is, and where it begins.
    let sky: CGFloat
    let skyTop: CGFloat
    /// Where the words begin, how much room they have, and how high a line of them is.
    let wordsTop: CGFloat
    let words: CGFloat
    let line: CGFloat
    private let countLine: CGFloat
    /// From the foot of the window: where the count stands, and the buttons.
    let count: CGFloat
    let buttons: CGFloat
    /// Where the box for typing begins.
    let typingTop: CGFloat

    /// `line`, `countLine`: a line of words, and the count's, at the person's text size. `buttons`: how high the buttons are
    /// (large words may put one under another).
    init(window: CGSize, insets: EdgeInsets, line: CGFloat = SpeakRoom.line, countLine: CGFloat = SpeakRoom.countLine, buttons height: CGFloat = SpeakRoom.button) {
        self.window = window
        self.insets = insets.bottom
        self.line = line
        self.countLine = countLine
        let h = window.height
        let short = h >= Self.tallest ? 0 : 1
        buttons = max(Self.buttonsUp[short], insets.bottom + 12)
        count = buttons + height + Self.countUp[short]
        let foot = count + countLine + Self.apart[short]
        skyTop = max(h * (short == 0 ? 0.13 : 0.05), insets.top + (short == 0 ? 16 : 0))
        // As large as leaves room under it for three lines of words.
        sky = max(110, min(400, 0.445 * h, (h - skyTop - foot - 3 * line) / 1.07, window.width - 40))
        wordsTop = skyTop + sky * 1.07
        words = max(line, h - wordsTop - foot)
        typingTop = max(64, skyTop)
    }

    /// The sky's middle.
    var middle: CGPoint { CGPoint(x: window.width / 2, y: skyTop + sky / 2) }

    /// How many lines of words there are, over a line above the buttons that is so high: what stands in the way can take
    /// two, and where there is no room to spare the oldest words make way for it.
    func lines(over note: CGFloat = 0) -> Int {
        max(1, min(4, Int((words - max(0, note - countLine)) / line)))
    }
}

/// The app's window, as the system leaves it: its size, and what it keeps for itself at the edges (the keyboard doesn't
/// count).
struct SpeakWindow: Equatable {
    var size = CGSize.zero
    var insets = EdgeInsets()
}
