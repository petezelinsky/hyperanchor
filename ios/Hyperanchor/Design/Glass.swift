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

    private var height: CGFloat { compact ? 36 : 40 }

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

private struct InkSwitch<Label: View>: View {
    @Binding var isOn: Bool
    let label: Label
    let showsLabel: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack {
            if showsLabel {
                label
                Spacer(minLength: 0)
            }
            Button {
                withAnimation(Motion.choose(.spring(duration: 0.3, bounce: 0.2), reduceMotion: reduceMotion)) { isOn.toggle() }
            } label: {
                Capsule()
                    .fill(isOn ? (scheme == .dark ? Color.white : Color.black) : Color(uiColor: .systemFill))
                    .frame(width: 51, height: 31)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle()
                            .fill(isOn && scheme == .dark ? Color.black : Color.white)
                            .shadow(color: .black.opacity(0.16), radius: 3, y: 2)
                            .frame(width: 27, height: 27)
                            .padding(2)
                    }
                    .opacity(isEnabled ? 1 : 0.5)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: isOn)
        }
        .accessibilityRepresentation {
            Toggle(isOn: $isOn) { label }
        }
    }
}

// MARK: - Sheets

extension View {
    /// A sheet as tall as what it holds (a calendar, a question): on iOS 26 the system's floating glass, inset from the
    /// screen's edges with corners that follow the device's; before, the raised surface with the app's soft corners.
    func fittedSheet(height: CGFloat) -> some View {
        presentationDetents([.height(height)])
            .presentationDragIndicator(.hidden)
            .modifier(SheetSurface(glass: true))
    }

    /// A taller sheet (Settings, a goal, Usage, the summary): the page's own `color` behind what it holds, and the
    /// system's corners, the same on every sheet.
    func sheetSurface(_ color: Color = .elevated) -> some View {
        modifier(SheetSurface(glass: false, color: color))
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
