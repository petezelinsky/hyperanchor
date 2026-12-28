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
// in the dark) for the action that finishes a step, a plain capsule in ink before that (or with Reduce Transparency); the
// others are flat gray, as what can be chosen is. Three heights only: 50 for a sheet's full-width actions, 44 for a
// button on its own (as tall as the bars' round buttons), 34 for a small one in a row (its tap still 44).

/// The action that finishes a step (Save, Allow, Connect): the prominent capsule in ink. As wide as its words (44 high),
/// or the sheet's whole width with `fill` (50 high).
struct PrimaryButtonStyle: ButtonStyle {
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

/// Another action beside it: the gray capsule, ink words.
struct SecondaryButtonStyle: ButtonStyle {
    var compact = false
    var height: CGFloat = 44
    /// Full width, as large as the primary one above or beside it.
    var fill = false

    func makeBody(configuration: Configuration) -> some View {
        AppButton(configuration: configuration, prominent: false, fill: fill, size: compact ? .small : fill ? .large : .regular)
    }
}

/// A small action in a row (Download CSV, Disconnect, Delete account…): the gray capsule; `.danger` with red words,
/// `.destructive` the prominent one in red ("Delete for good"). The tap area reaches 44 points.
struct OutlineButtonStyle: ButtonStyle {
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

/// One capsule of the family: glass on iOS 26 (it answers the finger itself), a plain fill before, and half strength while
/// the button can't be used.
private struct AppButton: View {
    enum Size {
        case small, regular, large
        var height: CGFloat { switch self { case .small: 34; case .regular: 44; case .large: 50 } }
        var inset: CGFloat { switch self { case .small: 14; case .regular: 20; case .large: 24 } }
        /// Room above and below a small capsule that still answers a tap.
        var room: CGFloat { self == .small ? 5 : 0 }
    }

    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    let fill: Bool
    let size: Size
    /// The prominent capsule's color (ink unless given).
    var tint: Color?
    /// The words' color (ink, or the page's on the prominent one, unless given).
    var words: Color?

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.withoutGlass) private var withoutGlass

    var body: some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(flat && size == .small ? .token(Tokens.Typography.body, weight: .medium) : size == .small ? .token(Tokens.Typography.footnote, weight: .semibold) : .body.weight(.semibold))
            .labelStyle(OutlineLabelStyle())
            // (On red, the page's own color: white in light; in dark the red is a light one, and white fades on it.)
            .foregroundStyle(waits ? .ink3 : words ?? (prominent ? (tint == nil ? Color.onPrimary : .surface) : .ink))
            .lineLimit(1)
            .padding(.horizontal, size.inset)
            .frame(maxWidth: fill ? .infinity : nil)
            // Grows with the words at the largest text sizes rather than cutting them.
            .frame(minHeight: size.height)
            .padding(.vertical, size.room)
            .contentShape(Capsule())
            .background { surface(pressed: pressed).padding(.vertical, size.room) }
            .opacity(isEnabled || waits ? 1 : 0.4)
            .scaleEffect(pressed && !glass ? 0.97 : 1)
            .animation(.easeOut(duration: Tokens.Motion.fast), value: pressed)
            .animation(.easeOut(duration: Tokens.Motion.base), value: isEnabled)
    }

    /// The page's own button before there is anything to do with it (a goal without a name): the gray capsule, until then.
    private var waits: Bool { prominent && !isEnabled }

    /// Glass is what floats over the page. A quieter button on a card or a sheet lies flat on it, as the words to choose among
    /// do (`WordCapsule`).
    private var flat: Bool { !prominent }

    private var glass: Bool {
        if #available(iOS 26, *) { return !reduceTransparency && !withoutGlass && !flat }
        return false
    }

    @ViewBuilder
    private func surface(pressed: Bool) -> some View {
        let tint = tint ?? .primaryFill
        if waits {
            Capsule().fill(Color.ink.opacity(0.1))
        } else if #available(iOS 26, *), glass {
            // Solid in its color, as iOS's own prominent glass.
            Capsule().fill(tint).glassEffect(.regular.tint(tint).interactive(), in: Capsule())
        } else if prominent {
            Capsule().fill(tint).opacity(pressed ? 0.8 : 1)
        } else if withoutGlass {
            Capsule().fill(Color.ink.opacity(pressed ? 0.18 : 0.13))
        } else {
            Capsule().fill(pressed ? .chosen : .press)
        }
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

/// A menu's line with its sign. One that is out of work (`off`) is pale as a whole: iOS dims its words, and under the app's ink tint
/// its sign would stay as black as the others.
struct MenuLabel: View {
    let title: String
    let systemImage: String
    let off: Bool

    init(_ title: String, systemImage: String, off: Bool) {
        self.title = title
        self.systemImage = systemImage
        self.off = off
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            if off, let pale = UIImage(systemName: systemImage)?.withTintColor(.tertiaryLabel, renderingMode: .alwaysOriginal) {
                Image(uiImage: pale)
            } else {
                Image(systemName: systemImage)
            }
        }
    }
}

/// A menu's destructive line (Delete): iOS draws its words red, and under the app's ink tint its icon would stay black;
/// this icon is the same system red.
struct DestructiveMenuLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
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
    /// VoiceOver finds them elsewhere (`toastHost`).
    var covered = false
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
                    .outOfReach(covered)
                    // VoiceOver looks under a finger from the last element to the first: over the rows lies the toast.
                    // (Said of the layer around it, there would be an element with nothing to say while there is no toast.)
                    .accessibilitySortPriority(-1)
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

/// One capsule: the words, and after a thin line what can be done about it, as a word too. That word takes the capsule's whole end, so a
/// finger finds it; pressed, it goes pale. The web's ink, or Liquid Glass on iOS 26 (unless Reduce Transparency is on).
private struct ToastCard: View {
    let toast: Toaster.Toast
    let act: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if #available(iOS 26, *), !reduceTransparency {
                line(.ink, rule: .ink4).glassEffect(.regular, in: .capsule)
            } else {
                let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
                line(.surface, rule: .surface.opacity(0.28)).background(.ink, in: shape).elevation(Tokens.Shadow.float, in: shape)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("toast")
    }

    private func line(_ ink: Color, rule: Color) -> some View {
        HStack(spacing: 0) {
            ToastWords {
                Text(toast.message)
                    .font(.token(Tokens.Typography.footnote))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // (One line stands in the 44 points; more of them keep clear of the edge.)
            .padding(.vertical, 12)
            .padding(.leading, 18)
            .padding(.trailing, toast.actionLabel == nil ? 18 : 14)
            if let label = toast.actionLabel {
                Rectangle().fill(rule).frame(width: 1, height: 18)
                Button(action: act) {
                    Text(label)
                        .font(.token(Tokens.Typography.footnote, weight: .semibold))
                        .fixedSize()
                        .padding(.leading, 14)
                        .padding(.trailing, 18)
                        .frame(minHeight: 44, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ToastWordStyle())
                .layoutPriority(1)
                .accessibilityIdentifier("toast.action")
            }
        }
        .foregroundStyle(ink)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 44)
    }
}

private struct ToastWordStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.4 : 1)
            .animation(.easeOut(duration: configuration.isPressed ? 0.06 : 0.2), value: configuration.isPressed)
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
