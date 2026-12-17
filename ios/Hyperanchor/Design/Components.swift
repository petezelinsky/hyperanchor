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
            .fill(.line2)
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
// in the dark) for the action that finishes a step, the clear glass for the others — and iOS's bordered prominent and
// bordered capsules before that. The system draws their press, their disabled state and the glass; these styles only
// pick which, how large, and in what tint, so every screen asks for the same few.

/// The action that finishes a step (Save, Allow, Connect): the prominent capsule in ink. As wide as its words, or the
/// sheet's whole width with `fill`.
struct PrimaryButtonStyle: PrimitiveButtonStyle {
    /// Kept for the call sites; the capsule's height is the system's.
    var height: CGFloat = 44
    /// Full width (otherwise as wide as its label).
    var fill = true
    /// Smaller, in a row of small ones.
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        AppButton(configuration: configuration, prominent: true, fill: fill, large: fill, small: compact)
    }
}

/// Another action beside it: the clear capsule, ink words.
struct SecondaryButtonStyle: PrimitiveButtonStyle {
    var compact = false
    var height: CGFloat = 44
    /// Full width, as large as the primary one above or beside it.
    var fill = false

    func makeBody(configuration: Configuration) -> some View {
        AppButton(configuration: configuration, prominent: false, fill: fill, large: fill, small: compact)
    }
}

/// A small action in a row (Download CSV, Disconnect, Delete account…): the clear capsule; `.danger` with red words,
/// `.destructive` the prominent one in red ("Delete for good"). The tap area reaches 44 points.
struct OutlineButtonStyle: PrimitiveButtonStyle {
    enum Tone { case normal, danger, destructive }
    var tone: Tone = .normal

    func makeBody(configuration: Configuration) -> some View {
        AppButton(configuration: configuration, prominent: tone == .destructive, fill: false, large: false, small: true,
                  tint: tone == .normal ? nil : .redInk, words: tone == .danger ? .redInk : nil)
            .frame(minHeight: 44)
    }
}

/// One capsule of the family.
private struct AppButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let prominent: Bool
    let fill: Bool
    let large: Bool
    var small = false
    /// The prominent capsule's color (ink unless given).
    var tint: Color?
    /// The words' color (ink, or white on the prominent one, unless given).
    var words: Color?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let button = Button(role: configuration.role, action: configuration.trigger) {
            configuration.label
                .font(small ? .token(Tokens.Typography.footnote, weight: .semibold) : .body.weight(.semibold))
                .labelStyle(OutlineLabelStyle())
                .foregroundStyle(words ?? (prominent ? (tint == nil ? Color.onPrimary : .white) : .ink))
                .lineLimit(1)
                .frame(maxWidth: fill ? .infinity : nil)
                .padding(.horizontal, small ? 2 : 6)
        }
        .buttonBorderShape(.capsule)
        .controlSize(large ? .large : small ? .small : .regular)
        if #available(iOS 26, *), !reduceTransparency {
            if prominent { button.buttonStyle(.glassProminent).tint(tint ?? .primaryFill) } else { button.buttonStyle(.glass) }
        } else {
            if prominent { button.buttonStyle(.borderedProminent).tint(tint ?? .primaryFill) } else { button.buttonStyle(.bordered).tint(.ink) }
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
    @State private var width: CGFloat = 390

    /// How wide the words may run: as wide as the screen allows beside the button (the web's `100vw - 9rem`, `- 4rem`
    /// without one), 420 at most.
    static func textWidth(in width: CGFloat, button: Bool) -> CGFloat {
        max(120, min(420, width - (button ? 144 : 64)))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let toast = shown {
                ToastCard(toast: toast, textWidth: Self.textWidth(in: width, button: toast.actionLabel != nil)) { toaster.runAction() }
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
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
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
    let textWidth: CGFloat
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
        Text(toast.message)
            .font(.token(Tokens.Typography.footnote))
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: textWidth, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
    }

    @available(iOS 26, *)
    private var glass: some View {
        GlassEffectContainer {
            HStack(spacing: 10) {
                message.foregroundStyle(.ink)
                if let label = toast.actionLabel {
                    Button(action: act) {
                        Text(label)
                            .font(.token(Tokens.Typography.footnote, weight: .semibold))
                            .foregroundStyle(.ink)
                    }
                    .buttonStyle(.glass)
                    .tint(.ink)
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
