import SwiftUI

/// The web's Switch (`Switch` in ui.tsx), at iOS's own size: the track is ink when on and ink-4 when off; the knob
/// slides across with a little spring, raised by the `knob` shadow, white (`elevated`) when on and `knob` when off
/// (design/tokens.json). The label isn't drawn: the row beside it says what it is. VoiceOver and the UI tests meet a
/// system switch with that label.
struct InkSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        InkSwitch(configuration: configuration)
    }
}

private struct InkSwitch: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = configuration.isOn
        Button {
            withAnimation(Motion.choose(.spring(duration: Tokens.Motion.base, bounce: 0.2), reduceMotion: reduceMotion)) {
                configuration.isOn.toggle()
            }
        } label: {
            Capsule()
                .fill(on ? Color.ink : Color.ink4)
                .frame(width: 51, height: 31)
                .overlay(alignment: on ? .trailing : .leading) {
                    knob(on: on).padding(2)
                }
                .contentShape(Capsule().inset(by: -6))
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }

    private func knob(on: Bool) -> some View {
        let layer = (scheme == .dark ? Tokens.Shadow.knob.dark : Tokens.Shadow.knob.light).first
        return Circle()
            .fill(on ? Color.elevated : Tokens.knob.color)
            .frame(width: 27, height: 27)
            .shadow(color: layer.map { Color(uiColor: $0.color.uiColor) } ?? .clear, radius: (layer?.blur ?? 0) / 2, x: 0, y: layer?.y ?? 0)
    }
}
