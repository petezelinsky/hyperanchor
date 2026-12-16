import SwiftUI
import UIKit

/// The window with the tasks: up as soon as sorting starts, with lines filling in while it works, then the tasks, each
/// one editable in place (its title, and its note when it has one), movable to another day, or left out; no
/// checkboxes. Add them, speak (or type) more, or leave, which asks first while tasks are in hand (even while more are
/// sorted). A card at the foot of the screen on iPhone (with the web sheet's `rise` shadow), in the middle on iPad.
/// VoiceOver follows it: Add as the tasks come, Keep when it asks, and back to Close after Keep.
struct ReviewWindow: View {
    @Bindable var model: SpeakModel
    let wide: Bool
    let today: DayKey
    /// The screen's bottom inset: the home bar (the card sits on its line, as on the web), or the keyboard.
    let bottomInset: CGFloat
    let add: () -> Void

    @Environment(\.showsKeyHints) private var keyHints
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var listHeight: CGFloat = 0
    @State private var risen = false
    @AccessibilityFocusState private var focus: Focus?

    private enum Focus: Hashable { case add, keep, close }

    var body: some View {
        ZStack(alignment: wide ? .center : .bottom) {
            Color.scrim
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { model.discard() }
                .accessibilityHidden(true)
            card
                .frame(maxWidth: 560)
                .padding(.horizontal, wide ? 24 : 8)
                .padding(.top, wide ? 24 : 8)
                .padding(.bottom, wide ? 24 : bottomInset > 100 ? 8 : max(0, 8 - bottomInset))
                .offset(y: risen || reduceMotion ? 0 : 8)
                .opacity(risen ? 1 : 0)
        }
        .onAppear {
            withAnimation(reduceMotion ? Motion.reduced : Motion.out()) { risen = true }
            if !model.busy, model.count > 0 { follow(.add) }
        }
        .onChange(of: model.busy) { _, busy in
            if !busy, model.count > 0, !model.confirming { follow(.add) }
        }
        .onChange(of: model.confirming) { _, asking in follow(asking ? .keep : .close) }
    }

    /// The focus goes to the next step's button (only while VoiceOver is on).
    private func follow(_ next: Focus) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            focus = next
        }
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
        return VStack(spacing: 0) {
            header
            ScrollView {
                list.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .frame(maxHeight: listHeight)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            footer
        }
        .background(Color.elevated, in: shape)
        .clipShape(shape)
        .contentShape(shape)
        // on iPhone the card rises from the foot as the web's sheet does: a hairline, and a shadow cast upward
        .overlay { if !wide { shape.strokeBorder(Color.line, lineWidth: 1) } }
        .elevation(wide ? Tokens.Shadow.float : Tokens.Shadow.rise, in: shape)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("speak.window")
    }

    // MARK: Header

    private var header: some View {
        let n = model.count
        return HStack(spacing: 12) {
            if model.busy { RingSpinner() }
            // (what it's doing in the same words as VoiceOver hears)
            Text(model.busy ? model.doing : n > 0 ? "\(VoiceCopy.tasks(n)) to add" : "Nothing to add yet")
                .font(.token(Tokens.Typography.headline, weight: .semibold))
                .foregroundStyle(Color.ink)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            VoiceIconButton(symbol: Icon.close, label: "Close", ringed: true) { model.discard() }
                .keyboardShortcut(model.confirming ? nil : .cancelAction)
                .accessibilityFocused($focus, equals: .close)
                .accessibilityIdentifier("speak.close")
        }
        .padding(.leading, 20)
        .padding(.trailing, 6)
        .frame(minHeight: 56)
        .hairline()
    }

    // MARK: The tasks

    private var list: some View {
        let items = model.drafts.items
        return VStack(spacing: 0) {
            ForEach(items) { draft in
                DraftRow(model: model, draft: draft, today: today, last: draft.id == items.last?.id && !model.busy && model.problem == nil)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
            }
            // While it sorts: lines where the tasks will be.
            if model.busy { SkeletonRows() }
            if let problem = model.problem, !model.busy {
                Text(problem.message)
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(Color.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
            } else if model.out, !model.busy, !items.isEmpty {
                // Why there's no speaking more: said once, quietly, under the tasks.
                Text(VoiceCopy.limit)
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(Color.ink3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            }
        }
        .animation(reduceMotion ? Motion.reduced : Motion.out(), value: items.map(\.id))
    }

    // MARK: Footer

    private var footer: some View {
        let n = model.count
        // Side by side, as on the web; one above the other at the largest text sizes.
        let stacked = typeSize.isAccessibilitySize
        return Group {
            if model.confirming {
                if stacked {
                    VStack(alignment: .leading, spacing: 10) { confirmation(n) }
                } else {
                    HStack(spacing: 8) { confirmation(n) }
                }
            } else if stacked {
                VStack(spacing: 8) { actions(n) }
            } else {
                HStack(spacing: 8) { actions(n) }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(minHeight: 64)
        .hairline(.top)
    }

    @ViewBuilder
    private func confirmation(_ n: Int) -> some View {
        Text(n == 1 ? "Leave without adding this task?" : "Leave without adding these \(n) tasks?")
            .font(.token(Tokens.Typography.body))
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        let stacked = typeSize.isAccessibilitySize
        HStack(spacing: 8) {
            VoiceButton("Keep", variant: .secondary, fill: stacked, wide: wide) { model.confirming = false }
                .keyboardShortcut(.cancelAction)
                .accessibilityFocused($focus, equals: .keep)
                .accessibilityIdentifier("speak.keep")
            VoiceButton("Leave", variant: .dangerQuiet, fill: stacked, wide: wide, action: model.close)
                .accessibilityIdentifier("speak.leave")
        }
        .fixedSize(horizontal: !stacked, vertical: false)
    }

    @ViewBuilder
    private func actions(_ n: Int) -> some View {
        if model.problem?.again != nil, !model.busy {
            VoiceButton("Try again", variant: .secondary, fill: !wide, wide: wide, action: model.retry)
                .accessibilityIdentifier("speak.retry")
        } else {
            VoiceButton(variant: .secondary, fill: !wide, wide: wide, action: model.more) {
                SkyLabel(model.typing ? "Type more" : n > 0 ? "Speak more" : "Speak again", mark: !model.typing)
            }
            .disabled(model.busy || model.out)
            .accessibilityIdentifier("speak.more")
        }
        if wide { Spacer(minLength: 0) }
        VoiceButton(variant: .primary, fill: !wide, wide: wide, action: add) {
            HStack(spacing: 8) {
                Text(n > 0 ? "Add \(VoiceCopy.tasks(n))" : "Add tasks")
                if n > 0, !model.busy, keyHints { KeyHint(key: "↵", tone: .onPrimary) }
            }
        }
        .disabled(n == 0 || model.busy)
        .keyboardShortcut(.return, modifiers: [])
        .accessibilityFocused($focus, equals: .add)
        .accessibilityIdentifier("speak.add")
    }
}
