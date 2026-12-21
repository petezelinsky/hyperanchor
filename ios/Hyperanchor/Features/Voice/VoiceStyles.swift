import SwiftUI

/// The web's buttons on the voice screen (`Button` in src/components/ui.tsx), pills: secondary, white with a hairline
/// ring; primary, black (white in dark mode); plain, gray words; danger-quiet, red words on white. Sizes: sm 28 pt and
/// md 32 pt (footnote), lg 44 pt on phones and 40 on iPad (callout). Pressed, they take the web's hover and active
/// looks.
struct VoiceButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary, plain, dangerQuiet }
    enum Size { case sm, md, lg }

    var variant: Variant = .secondary
    var size: Size = .md
    /// Shares the row with the buttons beside it (phones).
    var fill = false
    /// iPad's proportions for lg: 40 pt high, and the primary at least 140 wide.
    var wide = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = Capsule()
        configuration.label
            .font(size == .lg ? .token(Tokens.Typography.callout, weight: .medium) : .token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(foreground(pressed))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            // Stretched buttons share the row, so their padding is only a minimum (two fit side by side on an SE).
            .padding(.horizontal, size == .lg ? (fill ? 14 : 20) : size == .md ? 14 : 12)
            .padding(.vertical, 4)
            .frame(minWidth: size == .lg && wide && variant == .primary ? 140 : nil)
            .frame(maxWidth: fill ? .infinity : nil, minHeight: height)
            .background(background(pressed), in: shape)
            .overlay {
                if variant == .secondary || variant == .dangerQuiet { shape.strokeBorder(Color.line2, lineWidth: 1) }
            }
            .contentShape(shape)
            .scaleEffect(pressed && variant != .plain ? 0.98 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.easeOut(duration: Tokens.Motion.fast), value: pressed)
    }

    private var height: CGFloat {
        switch size {
        case .sm: 28
        case .md: 32
        case .lg: wide ? 40 : 44
        }
    }

    private func foreground(_ pressed: Bool) -> Color {
        switch variant {
        case .primary: .onPrimary
        case .secondary: .ink
        case .plain: pressed ? .ink : .ink2
        case .dangerQuiet: .redInk
        }
    }

    private func background(_ pressed: Bool) -> Color {
        switch variant {
        case .primary: pressed ? Tokens.primaryHover.color : .primaryFill
        case .secondary: pressed ? .surface3 : .surface
        case .plain: pressed ? .line : .clear
        case .dangerQuiet: pressed ? .redSoft : .surface
        }
    }
}

/// A button of the voice screen's controls: Liquid Glass on iOS 26 and later (prominent, in the primary black or white,
/// for the next step; clear glass for the others), and the web's solid look before that or with Reduce Transparency.
/// Only the controls are glass: the screen itself stays plain.
struct VoiceButton<Label: View>: View {
    let variant: VoiceButtonStyle.Variant
    var size: VoiceButtonStyle.Size = .lg
    /// Shares the row with the buttons beside it (phones).
    var fill = false
    /// iPad's proportions.
    var wide = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            glass
        } else {
            Button(action: action, label: label)
                .buttonStyle(VoiceButtonStyle(variant: variant, size: size, fill: fill, wide: wide))
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private var glass: some View {
        let button = Button(action: action) {
            label()
                .foregroundStyle(foreground)
                // One line: three buttons share an iPhone's width, so a long one shrinks a little rather than wrap.
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: fill ? .infinity : nil)
                .frame(minWidth: wide && variant == .primary ? 116 : nil)
        }
        .font(size == .lg ? .token(Tokens.Typography.callout, weight: .medium) : .token(Tokens.Typography.footnote, weight: .medium))
        .controlSize(size == .lg ? .large : .regular)
        .buttonBorderShape(.capsule)
        if variant == .primary {
            button.buttonStyle(.glassProminent).tint(Color.primaryFill)
        } else {
            button.buttonStyle(.glass)
        }
    }

    private var foreground: Color {
        switch variant {
        case .primary: .onPrimary
        case .secondary: .ink
        case .plain: .ink2
        case .dangerQuiet: .redInk
        }
    }
}

extension VoiceButton where Label == Text {
    init(_ title: String, variant: VoiceButtonStyle.Variant, size: VoiceButtonStyle.Size = .lg, fill: Bool = false, wide: Bool = false,
         action: @escaping () -> Void) {
        self.init(variant: variant, size: size, fill: fill, wide: wide, action: action) { Text(title) }
    }
}
