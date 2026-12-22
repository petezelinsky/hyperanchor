import SwiftUI
import UIKit

/// What is said, word by word, under the sky (SpokenWords.tsx): a calm caption. Each word comes into focus as it arrives;
/// the words the listener isn't sure of yet are gray. A line stays centered as it grows and glides over as it does, in one
/// unbroken movement however quickly the words come; once there are more than `lines` lines, they all glide up and the
/// oldest goes out at the top. Nothing said is taken away again.
struct SpokenWords: View {
    let words: [SpeakScreen.Word]
    /// How many lines show, and how high one is.
    let lines: Int
    let line: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0
    @State private var known = Known()

    /// A word sets its line moving, and it is still about a second later: no swinging, and the next word takes the line on
    /// from where it is.
    private static let glide = Animation.smooth(duration: 0.9)
    /// The oldest line in sight goes out softly over this much.
    private static let fade: CGFloat = 36

    var body: some View {
        let font = font
        let set = WordSetting.lines(of: words.map(\.text), width: width, font: font)
        let over = max(0, set.count - lines)
        let glide = reduceMotion ? nil : Self.glide
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(set, id: \.index) { row in
                ZStack(alignment: .topLeading) {
                    ForEach(row.places.map { Shown(word: words[$0.at], place: $0) }) { shown in
                        // (it stands beside the word before it, wherever that one is on its way)
                        SpokenWord(text: shown.place.text, sure: shown.word.sure, order: shown.word.order, line: line, seen: known.ids.contains(shown.id))
                            .offset(x: shown.place.x)
                            .transition(.identity)
                            .onAppear { known.ids.insert(shown.id) }
                    }
                }
                .frame(width: row.width, height: line, alignment: .topLeading)
                .geometryGroup()
                .offset(x: (width - row.width) / 2, y: CGFloat(row.index - over) * line)
                .transition(.identity)
            }
        }
        .animation(glide, value: words)
        .animation(glide, value: lines)
        .font(Font(font as CTFont))
        .frame(height: CGFloat(lines) * line)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // (room at the sides: a word comes in a little further out, and glides in with its line)
        .padding(.horizontal, 24)
        .clipped()
        .overlay(alignment: .top) {
            LinearGradient(colors: [.surface, .surface.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.fade)
                .opacity(over > 0 && lines > 1 ? 1 : 0)
                .animation(.easeInOut(duration: 0.6), value: over > 0)
        }
        .padding(.horizontal, -24)
        .onChange(of: words.isEmpty) { _, empty in
            if empty { known.ids = [] }
        }
        // Read as one sentence, not word by word.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.map(\.text).joined(separator: " "))
        .accessibilityHidden(words.isEmpty)
        .accessibilityIdentifier("speak.words")
    }

    private var font: UIFont {
        UIFont.preferredFont(forTextStyle: .title2, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize)))
    }

    /// A word, or a line's piece of one that is wider than the line.
    private struct Shown: Identifiable {
        let word: SpeakScreen.Word
        let place: WordSetting.Place
        var id: Int { word.id * 1000 + place.part }
    }

    /// The words that have come already. (Kept, not watched: it changes nothing by itself.)
    private final class Known {
        var ids: Set<Int> = []
    }
}

/// One word: it comes out of a soft blur into focus.
private struct SpokenWord: View {
    let text: String
    let sure: Bool
    let order: Int
    let line: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// It was on the screen already, on another line, and only fades in here.
    @State private var again: Bool
    @State private var shown = false

    init(text: String, sure: Bool, order: Int, line: CGFloat, seen: Bool) {
        self.text = text
        self.sure = sure
        self.order = order
        self.line = line
        _again = State(initialValue: seen)
    }

    private static let arrives = Animation.timingCurve(0.3, 0.5, 0.2, 1, duration: 0.62)
    /// Words that arrive together come one after another, up to so many.
    private static let apart = 0.055
    private static let most = 16

    var body: some View {
        let far = !shown && !again && !reduceMotion
        Text(text)
            .kerning(WordSetting.kerning)
            .fixedSize()
            .frame(height: line)
            .foregroundStyle(sure ? .ink : .ink3)
            .animation(.easeInOut(duration: 0.4), value: sure)
            .opacity(shown ? 1 : 0)
            .blur(radius: far ? 5 : 0)
            .offset(y: far ? 3 : 0)
            .onAppear {
                withAnimation(again ? .easeOut(duration: 0.42) : Self.arrives.delay(Self.apart * Double(min(order, Self.most)))) { shown = true }
            }
    }
}

/// Words set as a centered paragraph: they fill a line, then start the next. Worked out from how wide each of them is, so
/// that a line can glide as one while its words stay beside each other.
enum WordSetting {
    static let kerning: CGFloat = -0.2

    /// A word (its number), or, when it is wider than a whole line, one part of it; and where in its line it begins.
    struct Place: Equatable {
        let at: Int
        var part = 0
        let text: String
        var x: CGFloat
        let width: CGFloat
    }

    struct Line: Equatable {
        let index: Int
        var places: [Place] = []
        var width: CGFloat = 0
    }

    /// The lines `words` take, each `width` across at most.
    static func lines(of words: [String], width: CGFloat, font: UIFont) -> [Line] {
        lines(of: words, width: width) { ($0 as NSString).size(withAttributes: [.font: font, .kern: kerning]).width }
    }

    static func lines(of words: [String], width: CGFloat, measure: (String) -> CGFloat) -> [Line] {
        guard width > 0, !words.isEmpty else { return [] }
        let space = measure(" ")
        var lines: [Line] = []
        for (at, word) in words.enumerated() {
            for (part, piece) in pieces(of: word, width: width, measure: measure).enumerated() {
                let place = Place(at: at, part: part, text: piece.text, x: 0, width: piece.width)
                if part == 0, var line = lines.last, line.width + space + piece.width <= width {
                    line.places.append(place)
                    line.places[line.places.count - 1].x = line.width + space
                    line.width += space + piece.width
                    lines[lines.count - 1] = line
                } else {
                    lines.append(Line(index: lines.count, places: [place], width: piece.width))
                }
            }
        }
        guard rightToLeft(words[0]) else { return lines }
        return lines.map { line in
            var line = line
            for i in line.places.indices { line.places[i].x = line.width - line.places[i].x - line.places[i].width }
            return line
        }
    }

    /// Languages written without spaces come as one long word: it goes on over as many lines as it needs.
    private static func pieces(of word: String, width: CGFloat, measure: (String) -> CGFloat) -> [(text: String, width: CGFloat)] {
        let whole = measure(word)
        guard whole > width else { return [(word, whole)] }
        var pieces: [(text: String, width: CGFloat)] = []
        for letter in word {
            let longer = (pieces.last?.text ?? "") + String(letter)
            let wide = measure(longer)
            if pieces.isEmpty || wide > width {
                pieces.append((String(letter), measure(String(letter))))
            } else {
                pieces[pieces.count - 1] = (longer, wide)
            }
        }
        return pieces
    }

    /// Whether `word` reads from right to left (its first letter is a Hebrew or an Arabic one).
    private static func rightToLeft(_ word: String) -> Bool {
        word.unicodeScalars.first(where: \.properties.isAlphabetic).map { (0x0590...0x08FF).contains($0.value) || (0xFB1D...0xFEFC).contains($0.value) } ?? false
    }
}
