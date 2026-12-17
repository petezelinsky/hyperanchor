import SwiftUI

// Liquid Glass, one way everywhere. On iOS 26 and later the app's controls that float over a page — the menu, the
// arrows, the switch between views, the way back, a sheet's close — are glass; before iOS 26 (and with Reduce
// Transparency, which the system's glass honors by itself) they are the page's material with a hairline. Buttons that
// act are capsules: glass, or the prominent glass in ink for the one that finishes a step.

extension View {
    /// Glass in `shape`; `interactive`: it answers a touch (lights up and gives a little), as the system's controls do.
    @ViewBuilder
    func glassSurface<S: InsettableShape>(_ shape: S, interactive: Bool = true) -> some View {
        if #available(iOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.line, lineWidth: 0.5))
        }
    }
}

/// Glass pieces drawn side by side share one sheet of glass that flows between them (the system's container).
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

/// A round glass button with a sign: the menu, the way back, a sheet's close. 44 points, as a finger needs.
struct GlassIconButton<Glyph: View>: View {
    let label: String
    var size: CGFloat = 44
    let action: () -> Void
    @ViewBuilder let glyph: () -> Glyph

    var body: some View {
        Button(action: action) {
            glyph()
                .foregroundStyle(.ink)
                .frame(width: size, height: size)
                .contentShape(Circle())
                .glassSurface(Circle())
        }
        .buttonStyle(GlassPressStyle())
        .accessibilityLabel(label)
    }
}

extension GlassIconButton where Glyph == AnyView {
    init(symbol: String, label: String, size: CGFloat = 44, weight: Font.Weight = .medium, action: @escaping () -> Void) {
        self.init(label: label, size: size, action: action) {
            AnyView(Image(systemName: symbol).font(.system(size: 16, weight: weight)))
        }
    }
}

/// A sheet's close: the round glass cross, the same on every sheet.
struct SheetCloseButton: View {
    var label = "Close"
    let action: () -> Void

    var body: some View {
        GlassIconButton(symbol: "xmark", label: label, size: 40, weight: .semibold, action: action)
    }
}

/// A sheet's way back one page: the round glass chevron.
struct SheetBackButton: View {
    let action: () -> Void

    var body: some View {
        GlassIconButton(symbol: "chevron.left", label: "Back", size: 40, weight: .semibold, action: action)
    }
}

/// Glass answers the touch itself (iOS 26); before that the control dims a little while held.
struct GlassPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26, *) {
            configuration.label
        } else {
            configuration.label
                .opacity(configuration.isPressed ? 0.6 : 1)
                .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
        }
    }
}

/// A choice among a few in a glass capsule (Day / Week / Month, Analytics' periods, the Roadmap's zoom; Appearance and
/// the week's first day in Settings): the picked one lit by a pill that slides to it. Segments share the width, as
/// wide as the widest label (or `width`). VoiceOver meets each as a button, the picked one selected.
struct GlassSegments<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    var compact = false
    var width: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Namespace private var pill

    /// 44 points, as tall as the bar's round buttons (38 where room is short).
    private var height: CGFloat { compact ? 38 : 44 }

    var body: some View {
        EqualWidthHStack(minWidth: width.map { $0 - 8 } ?? 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                segment(option.value, option.label)
            }
        }
        .padding(4)
        .glassSurface(Capsule())
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func segment(_ value: Value, _ text: String) -> some View {
        let on = value == selection
        return Button {
            guard !on else { return }
            withAnimation(Motion.choose(.spring(duration: 0.32, bounce: 0.18), reduceMotion: reduceMotion)) { selection = value }
        } label: {
            Text(text)
                .font(.token(compact ? Tokens.Typography.footnote : Tokens.Typography.callout, weight: on ? .semibold : .medium))
                .foregroundStyle(on ? .ink : .ink2)
                .lineLimit(1)
                .padding(.horizontal, compact ? 12 : 16)
                .frame(maxWidth: .infinity, minHeight: height - 8)
                .background {
                    if on {
                        Capsule()
                            .fill(scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.07))
                            .matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityShowsLargeContentViewer()
    }
}

/// The app's switch: iOS's own shape, size and motion (51 × 31, a 27-point knob that slides with a spring), in the
/// app's ink — black with a white knob in the light, white with a black knob in the dark; off, the system's gray.
/// VoiceOver meets it as iOS's own switch.
struct InkSwitchStyle: ToggleStyle {
    /// The words beside it (off in a settings row, whose words are the row's).
    var showsLabel = true

    func makeBody(configuration: Configuration) -> some View {
        InkSwitch(isOn: configuration.$isOn, label: configuration.label, showsLabel: showsLabel)
    }
}

/// The switch, drawn as iOS 26 draws its own (a wide track and a pill of a knob that turns into a lens of glass under
/// the finger; iOS's earlier round one before), in the app's ink: black when on, white in the dark with a black knob.
/// A tap flips it; the knob can be dragged across too.
private struct InkSwitch<Label: View>: View {
    @Binding var isOn: Bool
    let label: Label
    let showsLabel: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var pressed = false
    /// While the knob is dragged: where it is, from 0 (off) to 1 (on).
    @State private var dragged: CGFloat?

    private struct Metrics {
        let width: CGFloat, height: CGFloat, knobWidth: CGFloat, knobHeight: CGFloat
        var inset: CGFloat { (height - knobHeight) / 2 }
        var travel: CGFloat { width - knobWidth - inset * 2 }
    }

    private var metrics: Metrics {
        if #available(iOS 26, *) { return Metrics(width: 64, height: 28, knobWidth: 38, knobHeight: 24) }
        return Metrics(width: 51, height: 31, knobWidth: 27, knobHeight: 27)
    }

    private var lens: Bool {
        if #available(iOS 26, *) { return !reduceMotion }
        return false
    }

    var body: some View {
        HStack(spacing: 0) {
            if showsLabel {
                label
                Spacer(minLength: 12)
            }
            track
        }
        .accessibilityRepresentation {
            Toggle(isOn: $isOn) { label }
        }
    }

    private var track: some View {
        let m = metrics
        let at = dragged ?? (isOn ? 1 : 0)
        let ink: Color = scheme == .dark ? .white : .black
        let lifted = pressed && lens
        return ZStack(alignment: .leading) {
            Capsule().fill(Color(uiColor: .systemFill))
            Capsule().fill(ink).opacity(Double(at))
            knob(lifted: lifted, on: at > 0.5)
                .frame(width: m.knobWidth, height: m.knobHeight)
                .scaleEffect(lifted ? CGSize(width: 1.5, height: 1.45) : CGSize(width: 1, height: 1))
                .offset(x: m.inset + m.travel * at)
        }
        .frame(width: m.width, height: m.height)
        .opacity(isEnabled ? 1 : 0.5)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .gesture(flip(m))
        .animation(Motion.choose(.spring(duration: 0.3, bounce: 0.25), reduceMotion: reduceMotion), value: lifted)
        .sensoryFeedback(.selection, trigger: isOn)
    }

    @ViewBuilder
    private func knob(lifted: Bool, on: Bool) -> some View {
        let fill: Color = on && scheme == .dark ? .black : .white
        if #available(iOS 26, *), lifted {
            // Under the finger: a clear lens of glass, the track's color showing through.
            Capsule()
                .fill(fill.opacity(0.12))
                .glassEffect(.clear, in: Capsule())
        } else {
            Capsule()
                .fill(fill)
                .shadow(color: .black.opacity(0.14), radius: 3, y: 1.5)
        }
    }

    /// A tap flips it; a drag carries the knob and lets it settle on the nearer side.
    private func flip(_ m: Metrics) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($pressed) { _, state, _ in state = true }
            .onChanged { value in
                guard abs(value.translation.width) > 4 else { return }
                dragged = max(0, min(1, (isOn ? 1 : 0) + value.translation.width / m.travel))
            }
            .onEnded { value in
                let moved = abs(value.translation.width) > 4
                // A finger that went off up or down (a scroll that began here) changes nothing.
                if !moved, abs(value.translation.height) > 12 { return }
                let next = moved ? (dragged ?? 0) > 0.5 : !isOn
                withAnimation(Motion.choose(.spring(duration: 0.32, bounce: 0.2), reduceMotion: reduceMotion)) {
                    dragged = nil
                    isOn = next
                }
            }
    }
}

// MARK: - Sheets

extension View {
    /// A sheet as tall as what it holds (`height`, its padding included): on iOS 26 the system's floating glass, inset
    /// from the screen's edges with corners that follow the device's, what it holds as far from its foot as from its
    /// sides; before, the raised surface with the app's soft corners, the home indicator's room below.
    func fittedSheet(height: CGFloat) -> some View {
        modifier(FittedSheet(height: height))
    }

    /// A taller sheet (Settings, a goal, Usage, the summary): the page's own `color` behind what it holds, and the
    /// system's corners, the same on every sheet.
    func sheetSurface(_ color: Color = .elevated) -> some View {
        modifier(SheetSurface(glass: false, color: color))
    }
}

private struct FittedSheet: ViewModifier {
    let height: CGFloat
    /// The home indicator's room the sheet keeps at its foot (before iOS 26).
    @State private var inset: CGFloat = 0

    /// The screen's room at its foot (the home indicator's), 0 on iPhones with a Home button.
    @MainActor private static var screenFoot: CGFloat {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return (windows.first(where: \.isKeyWindow) ?? windows.first)?.safeAreaInsets.bottom ?? 0
    }

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            // The floating sheet has no room of its own at its foot, yet iOS adds the screen's (the home indicator's)
            // to the height asked for: taken back, what it holds sits as far from its foot as from its sides.
            content
                .presentationDetents([.height(max(100, height - Self.screenFoot))])
                .presentationDragIndicator(.hidden)
        } else {
            content
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset = $0 }
                .presentationDetents([.height(height + inset)])
                .presentationDragIndicator(.hidden)
                .modifier(SheetSurface(glass: true))
        }
    }
}

private struct SheetSurface: ViewModifier {
    let glass: Bool
    var color: Color = .elevated

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            if glass { content } else { content.presentationBackground(color) }
        } else {
            content
                .presentationBackground(color)
                .presentationCornerRadius(Tokens.Radius.card + 8)
        }
    }
}

/// A sheet's close in its navigation bar: on iOS 26 the system's own (the cross in glass), before it the cross.
struct CloseToolbarButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26, *) {
            Button(role: .close, action: action)
        } else {
            Button(action: action) { Image(systemName: Icon.close) }
                .accessibilityLabel("Close")
        }
    }
}
