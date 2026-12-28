import SwiftUI
import UIKit

/// How many days, or minutes: the usual numbers to push along, and before all of them, at the left end, Custom: there any other number is
/// written, right where the large one stands. Written, it has its place among the others, and the word is there again for the next one.
struct NumberWheel: View {
    @Binding var count: Int
    let usual: [Int]
    let least: Int, most: Int
    /// What it is about, and what a number of it comes to, for VoiceOver.
    let name: String
    let says: (Int) -> String
    /// Before all the numbers there is no end (`Run.always`).
    var always = false
    /// What Custom begins with where there was no number.
    var begins = Rhythm.usual
    var ids = (wheel: "run.count", own: "run.own")
    /// The number is being written, for whoever has a button to be done with it.
    @Binding var asked: Bool

    /// What stands in the middle: a number, no end, or Custom.
    @State private var stands: Int
    /// Those of its own ("28 days" in the title, or written here): once they are there they stay among the others.
    @State private var own: Set<Int> = []
    @State private var written = ""
    /// The one it last stood at: what Custom begins with, and goes back to when nothing is written after all.
    @State private var before: Int
    /// What was written stays in the middle until the wheel has that number there itself.
    @State private var holds = false
    @FocusState private var writes: Bool

    private static let custom = -1

    init(count: Binding<Int>, usual: [Int], least: Int, most: Int, name: String, says: @escaping (Int) -> String, always: Bool = false,
         ids: (wheel: String, own: String) = ("run.count", "run.own"), asked: Binding<Bool>) {
        (_count, self.usual, self.least, self.most) = (count, usual, least, most)
        (self.name, self.says, self.always, self.ids, _asked) = (name, says, always, ids, asked)
        _stands = State(initialValue: count.wrappedValue)
        _before = State(initialValue: count.wrappedValue)
    }

    var body: some View {
        ZStack {
            PickWheel(picked: $stands, all: [Self.custom] + offered, words: { $0 == Run.always ? "∞" : num($0) },
                      look: .init(size: 76, step: 116, apart: 20), narrow: .init(size: 76, step: 112, apart: 18),
                      word: Self.custom, aside: custom, alone: holds || writes && !written.isEmpty, jumps: holds, rests: rests, own: write)
                .accessibilityElement()
                .accessibilityLabel(name)
                .accessibilityValue(says(count))
                .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
                .accessibilityAction(named: tr("Your own number")) { write() }
                .accessibilityHidden(writes)
                .accessibilityIdentifier(ids.wheel)
            // (Its own cursor, as high as the figures: the system's is as high as the line.)
            TextField(tr("Your own number"), text: $written, prompt: Text(verbatim: ""))
                .font(.system(size: 76, weight: .light))
                .foregroundStyle(.clear)
                .tint(.clear)
                .multilineTextAlignment(.center)
                // (iPad's number pad hangs over the page, and takes the next touch wherever it lands.)
                .keyboardType(UIDevice.current.userInterfaceIdiom == .pad ? .numbersAndPunctuation : .numberPad)
                .submitLabel(.done)
                .focused($writes)
                .frame(height: PickWheelLook.height)
                .opacity(writes ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(!writes)
                .accessibilityIdentifier(ids.own)
        }
        .frame(maxWidth: .infinity)
        .frame(height: PickWheelLook.height)
        .onChange(of: stands) { _, now in
            // (Pushed on from Custom: that is done with, whatever was written there.)
            if now != Self.custom, writes { (written, writes) = ("", false) }
            count = now == Self.custom ? before : now
        }
        .onChange(of: count, initial: true) { _, n in if !writes, stands != Self.custom { (_, stands) = (keep(n), n) } }
        .onChange(of: written) { _, now in read(now) }
        // (Fewer days of the week, and there is room for fewer of them.)
        .onChange(of: most) { _, most in if writes, let n = Int(written), n > most { written = String(most) } }
        .onChange(of: writes) { _, on in
            asked = on
            if !on { end() }
        }
        .onChange(of: asked) { _, on in if on != writes { if on { write() } else { writes = false } } }
        .sensoryFeedback(.selection, trigger: stands)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// The word at the left end; in the middle, the number as it is written.
    private func custom(_ there: Bool) -> some View {
        let shows = there && (writes || holds), empty = written.isEmpty
        return ZStack {
            Text(tr("Custom"))
                .font(.system(size: 24, weight: .light))
                .tracking(-0.4)
                .foregroundStyle(.ink)
                .opacity(shows ? 0 : 1)
            Text.figures(empty ? num(before == Run.always ? begins : before) : written, close: -0.055 * 76)
                .font(.system(size: 76, weight: .light))
                .foregroundStyle(empty ? .ink4 : .ink)
                .fixedSize()
                // (A new one with every figure: at once behind it, and it blinks only when nothing is being written.)
                .overlay(alignment: empty ? .leading : .trailing) { if writes { WritingMark(height: 58).offset(x: empty ? -7 : 7).id(written) } }
                .opacity(shows ? 1 : 0)
        }
        .fixedSize()
        .animation(.easeOut(duration: Tokens.Motion.fast), value: shows)
    }

    /// The usual ones that make sense, and those it has.
    private var offered: [Int] {
        (always ? [Run.always] : []) + own.union(usual).union([writes || stands == Self.custom ? before : count])
            .filter { $0 >= least && $0 <= max(most, count) }.sorted()
    }

    private func keep(_ n: Int) { if n != Run.always, !usual.contains(n) { own.insert(n) } }

    private func step(_ way: Int) {
        let all = offered
        guard let i = all.firstIndex(of: count), all.indices.contains(i + way) else { return }
        count = all[i + way]
    }

    /// The wheel stands at one: a number is what it is from then on, and at Custom one is written at once.
    private func rests(_ one: Int) {
        guard one != Self.custom else { return write() }
        (before, holds) = (one, false)
    }

    private func write() {
        guard !writes, !holds else { return }
        (written, stands, count) = ("", Self.custom, before)
        writes = true
    }

    /// As it is written the day it ends on goes along. (Never more than there is room for.)
    private func read(_ now: String) {
        guard writes else { return }
        let digits = String(now.filter(\.isNumber).prefix(3))
        if let n = Int(digits), n > most {
            Haptics.warning()
            return written = String(most)
        }
        if digits != now { return written = digits }
        count = Int(digits).flatMap { $0 > 0 ? $0 : nil } ?? before
    }

    /// Written, it takes its place among the others, and nothing moves for that; with nothing written it goes back to the one it was.
    private func end() {
        guard stands == Self.custom else { return written = "" }
        guard let n = Int(written), n > 0 else {
            written = ""
            return stands = before
        }
        let one = min(max(least, most), max(least, n))
        keep(one)
        written = String(one)
        (holds, stands) = (true, one)
    }
}

/// Where the next figure comes: a line as high as they are, there and gone.
private struct WritingMark: View {
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: 1.25)
            .fill(.ink)
            .frame(width: 2.5, height: height)
            .phaseAnimator(reduceMotion ? [1.0] : [1.0, 0.0]) { mark, there in mark.opacity(there) } animation: { _ in .easeInOut(duration: 0.16).delay(0.42) }
    }
}
