import SwiftUI

// Liquid Glass, one way everywhere. On iOS 26 and later the app's controls that float over a page — the field and
// Speak, the arrows and the date, the way back, a sheet's close — are glass; before iOS 26 (and with Reduce
// Transparency, which the system's glass honors by itself) they are the page's material with a hairline. Buttons that
// act are capsules: the prominent glass in ink for the one that finishes a step, flat gray for the others.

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

/// A round glass button with a sign: the way back, a goal's pencil, a sheet's close. 44 points, as a finger needs.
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
    init(symbol: String, label: String, size: CGFloat = 44, action: @escaping () -> Void) {
        self.init(label: label, size: size, action: action) {
            AnyView(Image(systemName: symbol).font(.icon(Icon.barSize)))
        }
    }
}

/// A sheet's close: the round glass cross, the same on every sheet.
struct SheetCloseButton: View {
    var label = tr("Close")
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        GlassIconButton(symbol: Icon.close, label: label, size: size, action: action)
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

/// A choice among a few in a glass capsule (Day / Week / Month, Analytics' periods; Appearance and the week's first day
/// in Settings): the picked one lit by a pill that slides to it. Segments share the width, as
/// wide as the widest label in its heavier, picked weight (or `width`), so the capsule keeps its size whichever is
/// picked. The pill is one capsule behind the row that travels to the picked segment, whoever changed the choice (a
/// tap here, a swipe, a key). VoiceOver meets each as a button, the picked one selected.
struct GlassSegments<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    var compact = false
    var width: CGFloat?
    /// In the bar over a page, it floats.
    var floats = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    /// Where the pill last stood: with nothing picked it fades where it is, and comes back from there.
    @State private var rest = 0

    /// 44 points, as tall as the bar's round buttons (38 where room is short, and in a row of Settings, which then keeps
    /// the height of every other row).
    private var height: CGFloat { compact ? 38 : 44 }

    private var slide: Animation { Motion.choose(.spring(duration: 0.32, bounce: 0.18), reduceMotion: reduceMotion) }

    var body: some View {
        let picked = options.firstIndex { $0.value == selection }
        EqualWidthHStack(minWidth: width.map { $0 - 8 } ?? 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                segment(option.value, option.label)
            }
        }
        .background {
            GeometryReader { geo in
                let column = geo.size.width / CGFloat(max(1, options.count))
                HStack(spacing: 0) {
                    Color.clear.frame(width: column * CGFloat(picked ?? rest))
                    Capsule()
                        .fill(scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.07))
                        .frame(width: column)
                        .opacity(picked == nil ? 0 : 1)
                    Spacer(minLength: 0)
                }
                .animation(slide, value: picked)
            }
            .accessibilityHidden(true)
        }
        .onChange(of: picked, initial: true) { _, new in
            if let new { rest = new }
        }
        .padding(4)
        // (Still glass: lit under a finger, the whole capsule would swell and wash the pill out just as it sets off.
        // What answers the touch here is the pill.)
        .modifier(Ground(flat: !floats))
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    /// Glass in a bar; on a card the flat gray of everything there is to press on one.
    private struct Ground: ViewModifier {
        let flat: Bool

        func body(content: Content) -> some View {
            if flat { content.background(.press, in: Capsule()) } else { content.glassSurface(Capsule(), interactive: false) }
        }
    }

    private func segment(_ value: Value, _ text: String) -> some View {
        let on = value == selection
        let step = compact ? Tokens.Typography.footnote : Tokens.Typography.callout
        return Button {
            guard !on else { return }
            Haptics.select()
            withAnimation(slide) { selection = value }
        } label: {
            // (every label keeps the room of its heavier, picked self: the capsule never changes width as the choice moves)
            Text(text)
                .font(.token(step, weight: .semibold))
                .hidden()
                .overlay {
                    Text(text)
                        .font(.token(step, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? .ink : .ink2)
                        .fixedSize()
                }
                .lineLimit(1)
                .padding(.horizontal, compact ? 12 : 16)
                .frame(maxWidth: .infinity, minHeight: height - 8)
                // (a compact segment is drawn 30 points tall: its touch reaches 44)
                .contentShape(compact ? AnyShape(TallerShape(by: 7)) : AnyShape(Capsule()))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityShowsLargeContentViewer()
    }
}

/// The app's switch: iOS's own `UISwitch` (on iOS 26 its knob turns to Liquid Glass under the finger, as the guidelines
/// draw it), in the app's ink instead of iOS's green — as on the web: on, a black track with a white knob, in the dark a
/// white track with a dark knob; off, iOS's own gray track and white knob. With its words, 12 points of room between them
/// and a tap on the words flips it too.
struct AppSwitchStyle: ToggleStyle {
    /// The words beside it (off in a settings row, whose words are the row's).
    var showsLabel = true

    func makeBody(configuration: Configuration) -> some View {
        if showsLabel {
            HStack(spacing: 0) {
                configuration.label
                    .contentShape(Rectangle())
                    .onTapGesture { configuration.isOn.toggle() }
                Spacer(minLength: 12)
                native(configuration)
            }
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
            }
        } else {
            native(configuration)
        }
    }

    private func native(_ configuration: Configuration) -> some View {
        InkSwitch(isOn: configuration.$isOn)
            .fixedSize()
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
            }
    }
}

/// iOS's switch with the app's colors: the track `primary` when on, the knob `elevated` when on (white in the light, near
/// black in the dark) and iOS's own white when off.
private struct InkSwitch: UIViewRepresentable {
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator { Coordinator(isOn: $isOn) }

    func makeUIView(context: Context) -> UISwitch {
        let control = UISwitch()
        control.isOn = isOn
        control.onTintColor = Tokens.primary.uiColor
        Self.paint(control)
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        return control
    }

    func updateUIView(_ control: UISwitch, context: Context) {
        context.coordinator.isOn = $isOn
        control.isEnabled = isEnabled
        if control.isOn != isOn {
            control.setOn(isOn, animated: !context.transaction.disablesAnimations)
        }
        Self.paint(control)
    }

    /// The knob: the app's `elevated` while on, iOS's own while off.
    static func paint(_ control: UISwitch) {
        control.thumbTintColor = control.isOn ? Tokens.elevated.uiColor : nil
    }

    @MainActor final class Coordinator: NSObject {
        var isOn: Binding<Bool>
        init(isOn: Binding<Bool>) { self.isOn = isOn }

        @objc func changed(_ control: UISwitch) {
            let asked = control.isOn
            UIView.transition(with: control, duration: 0.2, options: .transitionCrossDissolve) { InkSwitch.paint(control) }
            isOn.wrappedValue = asked
            // Not taken (a question comes first, as before the AI): it goes back, whether or not the page is drawn again.
            guard isOn.wrappedValue != asked else { return }
            control.setOn(!asked, animated: true)
            InkSwitch.paint(control)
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
    /// The sheet stands at the screen's foot; in a wide iPad window it floats in the middle, with no foot under it.
    @Environment(\.narrowWindow) private var narrow
    /// The home indicator's room the sheet keeps at its foot (before iOS 26).
    @State private var inset: CGFloat = 0

    /// The screen's room at its foot (the home indicator's), 0 on iPhones with a Home button.
    @MainActor private static var screenFoot: CGFloat {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return (windows.first(where: \.isKeyWindow) ?? windows.first)?.safeAreaInsets.bottom ?? 0
    }

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            // The floating sheet comes out taller than the height asked for, by the screen's foot (the home indicator's
            // room), and iOS 27 keeps that room inside the glass as a safe area. Asked for that much less, the glass is
            // as tall as what it holds; and what it holds reaches into that room, so it starts at the glass's very top
            // and sits as far from its foot as from its sides. (Kept out of it, it was centered in the room above,
            // its top under the glass's edge: iOS 27.2 keeps it out whatever it asks, so it hangs from the top.)
            content
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(.container, edges: .bottom)
                .presentationDetents([.height(max(100, height - (narrow ? Self.screenFoot : 0)))])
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

/// A sign in a sheet's navigation bar, drawn with the family's line: iOS 26 gives a bar's button its round glass, before that
/// it stands on the app's own.
struct ToolbarSign: View {
    let symbol: String
    var size = Icon.barSize

    var body: some View {
        let sign = Image(systemName: symbol).font(.icon(size))
        if #available(iOS 26, *) {
            sign
        } else {
            sign
                .foregroundStyle(.ink)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .glassSurface(Circle())
        }
    }
}

/// A sheet's close in its navigation bar. (The system's own has a heavier cross, 2 points.)
struct CloseToolbarButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { ToolbarSign(symbol: Icon.close, size: Icon.barSize - 2) }
            .tint(.ink)
            .accessibilityLabel(tr("Close"))
    }
}
