import SafariServices
import SwiftUI

/// The account photo (Google) or the initials on a quiet gray disc, as on the web (Avatar.tsx).
struct Avatar: View {
    let user: AppUser
    var size: CGFloat = 30

    var body: some View {
        Group {
            if let image = user.image, let url = URL(string: image) {
                AsyncImage(url: url) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() } else { initials }
                }
                .background(.surface3)
            } else {
                initials
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var initials: some View {
        Circle()
            // (the ink thinned, not a gray of its own: it shows on every surface, a raised card in the dark too)
            .fill(Color.ink.opacity(0.12))
            .overlay {
                Text(verbatim: Self.initials(user.name))
                    .font(.system(size: (size * 0.36).rounded(), weight: .semibold))
                    .tracking(0.02 * (size * 0.36).rounded())
                    .foregroundStyle(.ink2)
            }
    }

    /// "Alex Morgan" → "AM": the first letters of the first two words.
    static func initials(_ name: String) -> String {
        let letters = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        return letters.isEmpty ? "?" : letters
    }
}

// The app's buttons, one family everywhere: capsules of Liquid Glass on iOS 26 — the prominent glass in ink (black, white
// in the dark) for the action that finishes a step, the clear glass for the others — and plain capsules before that (or
// with Reduce Transparency). Three heights only: 50 for a sheet's full-width actions, 44 for a button on its own (as
// tall as the bars' round buttons), 34 for a small one in a row (its tap still 44).

/// The action that finishes a step (Save, Allow, Connect): the prominent capsule in ink. As wide as its words (44 high),
/// or the sheet's whole width with `fill` (50 high).
struct PrimaryButtonStyle: PrimitiveButtonStyle {
    /// Kept for the call sites; the heights are the family's.
    var height: CGFloat = 44
    /// Full width (otherwise as wide as its label).
    var fill = true
    /// Smaller, in a row of small ones.
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        AppButton(configuration: configuration, prominent: true, fill: fill, size: compact ? .small : fill ? .large : .regular)
    }
}

/// Another action beside it: the clear capsule, ink words.
struct SecondaryButtonStyle: PrimitiveButtonStyle {
    var compact = false
    var height: CGFloat = 44
    /// Full width, as large as the primary one above or beside it.
    var fill = false

    func makeBody(configuration: Configuration) -> some View {
        AppButton(configuration: configuration, prominent: false, fill: fill, size: compact ? .small : fill ? .large : .regular)
    }
}

/// A small action in a row (Download CSV, Disconnect, Delete account…): the clear capsule; `.danger` with red words,
/// `.destructive` the prominent one in red ("Delete for good"). The tap area reaches 44 points.
struct OutlineButtonStyle: PrimitiveButtonStyle {
    enum Tone { case normal, danger, destructive }
    var tone: Tone = .normal
    /// As wide as the room it's given: two answers side by side, half each.
    var fill = false

    func makeBody(configuration: Configuration) -> some View {
        AppButton(configuration: configuration, prominent: tone == .destructive, fill: fill, size: .small,
                  tint: tone == .normal ? nil : .redInk, words: tone == .danger ? .redInk : nil)
    }
}

/// The plain one, for what can be done but needn't be (Keep as one, Move to today, Add all): words alone, in ink, that dim
/// while held (the web's small `plain` button). The words stand 10 points in from the edges it answers to, 44 high.
struct QuietButtonStyle: ButtonStyle {
    /// From the words to the edges.
    static let inset: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Self.inset)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
    }
}

/// One capsule of the family.
private struct AppButton: View {
    enum Size {
        case small, regular, large
        var height: CGFloat { switch self { case .small: 34; case .regular: 44; case .large: 50 } }
        var inset: CGFloat { switch self { case .small: 14; case .regular: 20; case .large: 24 } }
    }

    let configuration: PrimitiveButtonStyleConfiguration
    let prominent: Bool
    let fill: Bool
    let size: Size
    /// The prominent capsule's color (ink unless given).
    var tint: Color?
    /// The words' color (ink, or the page's on the prominent one, unless given).
    var words: Color?

    var body: some View {
        Button(role: configuration.role, action: configuration.trigger) {
            configuration.label
                .font(size == .small ? .token(Tokens.Typography.footnote, weight: .semibold) : .body.weight(.semibold))
                .labelStyle(OutlineLabelStyle())
                // (On red, the page's own color: white in light; in dark the red is a light one, and white fades on it.)
                .foregroundStyle(words ?? (prominent ? (tint == nil ? Color.onPrimary : .surface) : .ink))
                .lineLimit(1)
                .padding(.horizontal, size.inset)
                .frame(maxWidth: fill ? .infinity : nil)
                // Grows with the words at the largest text sizes rather than cutting them.
                .frame(minHeight: size.height)
                .padding(.vertical, size == .small ? 5 : 0)
                .contentShape(Capsule())
        }
        .buttonStyle(CapsuleSurfaceStyle(prominent: prominent, tint: tint ?? .primaryFill, inset: size == .small ? 5 : 0))
    }
}

/// A button's words that change for a moment (Copy, then Copied; the web's `Swap`): both are laid out, so the button is
/// as wide as the longer ones and nothing beside it moves.
struct Swap<Was: View, Now: View>: View {
    let on: Bool
    @ViewBuilder let was: Was
    @ViewBuilder let now: Now

    var body: some View {
        ZStack {
            was.opacity(on ? 0 : 1).accessibilityHidden(on)
            now.opacity(on ? 1 : 0).accessibilityHidden(!on)
        }
        .animation(.easeOut(duration: Tokens.Motion.fast), value: on)
    }
}

/// The capsule behind a button of the family: glass on iOS 26 (it answers the finger itself), a plain fill before, and
/// half strength while the button can't be used.
private struct CapsuleSurfaceStyle: ButtonStyle {
    let prominent: Bool
    let tint: Color
    /// Room above and below a small capsule that still answers a tap.
    let inset: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .background {
                surface(pressed: pressed).padding(.vertical, inset)
            }
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(pressed && !glass ? 0.97 : 1)
            .animation(.easeOut(duration: Tokens.Motion.fast), value: pressed)
    }

    private var glass: Bool {
        if #available(iOS 26, *) { return !reduceTransparency }
        return false
    }

    @ViewBuilder
    private func surface(pressed: Bool) -> some View {
        if #available(iOS 26, *), !reduceTransparency {
            // The prominent one solid in its color, as iOS's own prominent glass.
            Capsule()
                .fill(prominent ? tint : .clear)
                .glassEffect(prominent ? .regular.tint(tint).interactive() : .regular.interactive(), in: Capsule())
        } else if prominent {
            Capsule().fill(tint).opacity(pressed ? 0.8 : 1)
        } else {
            Capsule().fill(Color.ink.opacity(pressed ? 0.12 : 0.07))
        }
    }
}

/// The small round sign of a row that can be added or put away ("+", "×"): one circle for every sign, so two of them in a
/// row are the same button. It goes inside a button with `RoundSignButtonStyle`, which answers in the button's whole area.
struct RoundSign: View {
    let systemImage: String
    @Environment(\.signPressed) private var pressed

    init(_ systemImage: String) {
        self.systemImage = systemImage
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.icon(11))
            .foregroundStyle(.ink2)
            .frame(width: 26, height: 26)
            .background(pressed ? .surface3 : .surface2, in: Circle())
            .overlay(Circle().strokeBorder(.line2, lineWidth: 1))
            .scaleEffect(pressed ? 0.94 : 1)
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.highlight)
            .accessibilityHidden(true)
    }
}

/// A button whose round sign shows the press: the sign alone, or a whole line that does what its sign says.
struct RoundSignButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.signPressed, configuration.isPressed)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
    }
}

extension EnvironmentValues {
    /// The button around a `RoundSign` is held down.
    @Entry fileprivate var signPressed = false
}

/// A menu's destructive line (Delete): iOS draws its words red, and under the app's ink tint its icon would stay black;
/// this icon is the same system red.
struct DestructiveMenuLabel: View {
    let title: LocalizedStringKey
    let systemImage: String

    init(_ title: LocalizedStringKey, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            if let red = UIImage(systemName: systemImage)?.withTintColor(.systemRed, renderingMode: .alwaysOriginal) {
                Image(uiImage: red)
            }
        }
    }
}

/// An icon and its words, 6 pt apart, the icon a little smaller than the words (the web's buttons).
private struct OutlineLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// A web page in Safari, inside the app (Privacy Policy, Terms of Service).
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

/// The toast (TaskApp.tsx `ToastView`), one at a time (ink, or Liquid Glass on iOS 26). It rises in; a new one
/// takes the last one's place at once; one that times out, is acted on or swiped away leaves in 110 ms. Even padding
/// when it has no button; the words take the phone's width beside the button and wrap to a third line before they are cut
/// off, so a longer sentence is read whole. Reduce Motion: fades only.
struct ToastOverlay: View {
    /// From the bottom edge of the area it sits in (inside the safe area): the web's 20 pt on phones, 24 pt on iPad.
    var bottom: CGFloat = 20
    @Environment(Toaster.self) private var toaster
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Toaster.Toast?
    @State private var leaving = false

    var body: some View {
        ZStack(alignment: .bottom) {
            if let toast = shown {
                ToastCard(toast: toast) { toaster.runAction() }
                    .id(toast.id)
                    .opacity(leaving ? 0 : 1)
                    .offset(y: leaving && !reduceMotion ? 6 : 0)
                    .transition(.asymmetric(insertion: reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)), removal: .identity))
                    .gesture(DragGesture(minimumDistance: 10).onEnded { if $0.translation.height > 10 { toaster.dismiss() } })
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .onAppear { shown = toaster.current }
        .onChange(of: toaster.current) { _, next in
            if let next {
                // A new one takes the last one's place at once.
                leaving = false
                withAnimation(reduceMotion ? Motion.reduced : Motion.out()) { shown = next }
            } else if shown != nil {
                withAnimation(reduceMotion ? Motion.reduced : Motion.exit) {
                    leaving = true
                } completion: {
                    guard toaster.current == nil else { return }
                    shown = nil
                    leaving = false
                }
            }
        }
    }
}

/// The web's look: ink, with the page's color for its words. On iOS 26 (unless Reduce Transparency is on) a Liquid Glass
/// capsule instead, its button glass too.
private struct ToastCard: View {
    let toast: Toaster.Toast
    let act: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if #available(iOS 26, *) {
                if reduceTransparency { solid } else { glass }
            } else {
                solid
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("toast")
    }

    private var message: some View {
        ToastWords {
            Text(toast.message)
                .font(.token(Tokens.Typography.footnote))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @available(iOS 26, *)
    private var glass: some View {
        GlassEffectContainer {
            HStack(spacing: 10) {
                message
                    .foregroundStyle(.ink)
                    // (one line stands in the 44 points; more of them keep clear of the edge)
                    .padding(.vertical, 6)
                if let label = toast.actionLabel {
                    Button(action: act) {
                        Text(label)
                            .font(.token(Tokens.Typography.footnote, weight: .semibold))
                            .foregroundStyle(.ink)
                    }
                    .buttonStyle(.glass)
                    .tint(.ink)
                    .layoutPriority(1)
                    .contentShape(Rectangle().inset(by: -6))
                    .accessibilityIdentifier("toast.action")
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, toast.actionLabel == nil ? 18 : 6)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .glassEffect(.regular, in: .capsule)
        }
    }

    private var solid: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous)
        return HStack(spacing: 12) {
            message.foregroundStyle(.surface)
            if let label = toast.actionLabel {
                Button(label, action: act)
                    .font(.token(Tokens.Typography.footnote, weight: .semibold))
                    .foregroundStyle(.surface)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .background(Color.surface.opacity(0.12), in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
                    .contentShape(Rectangle().inset(by: -8))
                    .buttonStyle(PressableStyle())
                    .layoutPriority(1)
                    .accessibilityIdentifier("toast.action")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, toast.actionLabel == nil ? 16 : 6)
        .padding(.vertical, toast.actionLabel == nil ? 8 : 6)
        .frame(minHeight: 40)
        .background(.ink, in: shape)
        .elevation(Tokens.Shadow.float, in: shape)
    }
}

/// A toast's words: as wide as they are, up to the room beside the button and to 420 points (as on the web); past that
/// they wrap, and the toast is as tall as they come out.
private struct ToastWords: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[0].sizeThatFits(ProposedViewSize(width: min(proposal.width ?? 420, 420), height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

/// Keeps a scrolling list to a comfortable reading width on wide screens (iPad), centered.
private struct ReadableContent: ViewModifier {
    let maxWidth: CGFloat
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, max(0, (width - maxWidth) / 2), for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

extension View {
    func readableContent(maxWidth: CGFloat = 820) -> some View {
        modifier(ReadableContent(maxWidth: maxWidth))
    }
}
