import SwiftUI
import UIKit

// The pieces Settings and Usage are made of (sheet.tsx): rows that belong together under a small name, plain rows of one
// height split by hairlines, a setting's name on the left and its control or value at the end. Nothing is framed. One
// margin all round (16 pt on iPhone, 24 on iPad): every control ends on the line the text keeps to.

/// The page's side margin: 16 pt on iPhone, 24 in the iPad window.
struct SettingsMargin: EnvironmentKey {
    static let defaultValue: CGFloat = 16
}

/// How tall a row is: 52 pt on iPhone, 48 in the iPad window (the web's phones and computers).
struct SettingsRowHeight: EnvironmentKey {
    static let defaultValue: CGFloat = 52
}

extension EnvironmentValues {
    var settingsMargin: CGFloat {
        get { self[SettingsMargin.self] }
        set { self[SettingsMargin.self] = newValue }
    }

    var settingsRowHeight: CGFloat {
        get { self[SettingsRowHeight.self] }
        set { self[SettingsRowHeight.self] = newValue }
    }
}

extension View {
    /// Settings' and Usage's margin and row height for this device.
    func settingsLayout() -> some View {
        modifier(SettingsLayout())
    }
}

private struct SettingsLayout: ViewModifier {
    func body(content: Content) -> some View {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        content
            .environment(\.settingsMargin, pad ? 24 : 16)
            .environment(\.settingsRowHeight, pad ? 48 : 52)
    }
}

/// Rows that belong together, under a small name (`Group` in sheet.tsx): sentence case and quiet. The first group sits
/// closer to the top. `hidden`: a name for VoiceOver only.
struct SettingsGroup<Content: View>: View {
    let label: String
    var hidden = false
    var first = false
    @ViewBuilder let content: Content

    var body: some View {
        let stack = VStack(alignment: .leading, spacing: 0) {
            if !hidden {
                Text(label)
                    .font(.token(Tokens.Typography.caption, weight: .semibold))
                    .foregroundStyle(.ink3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding(.top, first ? 4 : 28)
        if hidden {
            stack.accessibilityElement(children: .contain).accessibilityLabel(label)
        } else {
            stack
        }
    }
}

/// One line of a group (`Row` in sheet.tsx): its name, and what goes with it at the end (a control, a value). Every row
/// is one height; `sep` draws the hairline that splits it from the row above. At the largest text sizes what goes with
/// the name moves under it.
struct SettingsRow<Trailing: View>: View {
    let title: String
    var sep = false
    /// The control says the name to VoiceOver itself (a switch, a field): the words only show.
    var titleHidden = false
    @ViewBuilder let trailing: Trailing
    @Environment(\.settingsRowHeight) private var height
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    name
                    trailing
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
            } else {
                HStack(spacing: 0) {
                    name.layoutPriority(1)
                    Spacer(minLength: 16)
                    trailing
                }
                .padding(.vertical, 6)
            }
        }
        .frame(minHeight: height)
        .overlay(alignment: .top) {
            if sep { Rectangle().fill(.line).frame(height: 1) }
        }
        .accessibilityElement(children: .contain)
    }

    private var name: some View {
        Text(title)
            .font(.token(Tokens.Typography.body, weight: .medium))
            .foregroundStyle(.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(titleHidden)
    }
}

/// A setting that is on or off: its name, and the switch at the end of the row.
struct SettingsSwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    var sep = false
    let id: String

    var body: some View {
        SettingsRow(title: title, sep: sep, titleHidden: true) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(InkSwitchStyle())
                .accessibilityIdentifier(id)
        }
    }
}

/// A value at the end of a row: quiet, on one line, cut in the middle (an address keeps both ends).
struct SettingsValue: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.token(Tokens.Typography.body))
            .foregroundStyle(.ink3)
            .lineLimit(1)
            .truncationMode(.middle)
    }
}

/// A line that goes somewhere (`goRow` in sheet.tsx: a page one level down, a link, an action). It lights up whole while
/// pressed, 12 points wider than the text on both sides, and the hairline over it (`sep`) steps aside meanwhile.
struct SettingsGoStyle: ButtonStyle {
    var sep = false

    func makeBody(configuration: Configuration) -> some View {
        SettingsGoBody(configuration: configuration, sep: sep)
    }
}

private struct SettingsGoBody: View {
    let configuration: ButtonStyleConfiguration
    let sep: Bool
    @Environment(\.settingsRowHeight) private var height

    var body: some View {
        let pressed = configuration.isPressed
        configuration.label
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            .padding(.horizontal, 12)
            .background(pressed ? Color.surface3 : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .top) {
                if sep {
                    Rectangle().fill(.line).frame(height: 1).padding(.horizontal, 12).opacity(pressed ? 0 : 1)
                }
            }
            .padding(.horizontal, -12)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: Tokens.Motion.fast), value: pressed)
    }
}

/// The arrow at the end of a line that opens a page one level down.
struct SettingsChevron: View {
    var body: some View {
        Image(systemName: Icon.next)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.ink3)
            .accessibilityHidden(true)
    }
}

/// What didn't work, under the row it belongs to: in red, said at once to VoiceOver.
struct SettingsError: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(.redInk)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)
            .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
    }
}

/// A few quiet words under a group (what a setting costs, where to paste an address).
struct SettingsNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A choice among several (`Pick` in SettingsSheet.tsx): the current one in plain words with ⌃⌄ after it, which opens
/// the list over it (a native menu, the current one ticked).
struct SettingsPick<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    /// What the button says (by default the picked option's label).
    var value: String?
    /// A divider after the first option (the languages: Automatic, then each language).
    var dividerAfterFirst = false

    var body: some View {
        let shown = value ?? options.first { $0.value == selection }?.label ?? ""
        Menu {
            Picker(label, selection: $selection) {
                ForEach(Array(options.prefix(dividerAfterFirst ? 1 : options.count).enumerated()), id: \.offset) { _, o in
                    Text(o.label).tag(o.value)
                }
            }
            if dividerAfterFirst {
                Divider()
                Picker(label, selection: $selection) {
                    ForEach(Array(options.dropFirst().enumerated()), id: \.offset) { _, o in
                        Text(o.label).tag(o.value)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(shown)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.ink3)
            }
            .font(.token(Tokens.Typography.body))
            .foregroundStyle(.ink2)
            .padding(.leading, 12)
            .frame(minHeight: 32)
            .contentShape(TallerShape(by: 6))
        }
        .menuOrder(.fixed)
        .accessibilityLabel(label)
        .accessibilityValue(shown)
    }
}

/// The accent, as four swatches (iOS keeps a choice of accent; the web is graphite only): the picked one ringed.
struct AccentSwatches: View {
    @Binding var selection: AccentChoice

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AccentChoice.allCases) { choice in
                let on = choice == selection
                Button {
                    selection = choice
                } label: {
                    Circle()
                        .fill(choice.palette.accent.color)
                        .frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(.line2, lineWidth: 1).opacity(choice == .graphite ? 1 : 0))
                        .padding(3)
                        .overlay(Circle().strokeBorder(.ink, lineWidth: 1.5).opacity(on ? 1 : 0))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(choice.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Accent")
    }
}

/// The languages speech can be heard in, and the guess when none is named (dictation.ts): the device's own languages
/// first, then other widely spoken ones; the guess reads the script of the person's latest tasks.
enum SpokenLanguages {
    struct Language: Hashable {
        let tag: String
        let name: String
    }

    private static let more = ["en-US", "es-ES", "pt-BR", "fr-FR", "de-DE", "it-IT", "ru-RU", "uk-UA", "pl-PL", "tr-TR", "nl-NL",
                               "ar-SA", "hi-IN", "zh-CN", "ja-JP", "ko-KR"]

    /// The device's languages first, then the widely spoken ones; one entry per language.
    static func all(preferred: [String] = Locale.preferredLanguages) -> [Language] {
        var seen = Set<String>()
        var list: [Language] = []
        for tag in (preferred.isEmpty ? ["en-US"] : preferred) + more {
            let b = base(tag)
            guard !seen.contains(b) else { continue }
            seen.insert(b)
            list.append(Language(tag: tag, name: name(tag)))
        }
        return list
    }

    /// "Russian", "English".
    static func name(_ tag: String) -> String {
        Locale(identifier: "en_US").localizedString(forLanguageCode: base(tag)) ?? tag
    }

    /// The language someone most likely speaks: the script of their latest tasks picks among the device's languages;
    /// with too little to go by, the device's first language.
    static func guess(_ sample: [String], preferred: [String] = Locale.preferredLanguages) -> String {
        let prefs = preferred.isEmpty ? ["en-US"] : preferred
        let text = sample.joined(separator: " ")
        guard let script = script(of: text) else { return withRegion(prefs[0]) }
        if let listed = prefs.first(where: { (scriptOf[base($0)] ?? .latin) == script }) { return withRegion(listed) }
        if script == .cyrillic, text.range(of: "[іїєґІЇЄҐ]", options: .regularExpression) != nil,
           text.range(of: "[ыэъёЫЭЪЁ]", options: .regularExpression) == nil { return "uk-UA" }
        return defaultFor[script] ?? "en-US"
    }

    private enum Script: CaseIterable { case latin, cyrillic, greek, hebrew, arabic, devanagari, thai, kana, hangul, han }

    private static func ranges(_ s: Script) -> [ClosedRange<UInt32>] {
        switch s {
        case .latin: [0x41...0x5A, 0x61...0x7A, 0xC0...0x24F]
        case .cyrillic: [0x400...0x4FF]
        case .greek: [0x370...0x3FF]
        case .hebrew: [0x590...0x5FF]
        case .arabic: [0x600...0x6FF]
        case .devanagari: [0x900...0x97F]
        case .thai: [0xE00...0xE7F]
        case .kana: [0x3040...0x30FF]
        case .hangul: [0xAC00...0xD7AF]
        case .han: [0x4E00...0x9FFF]
        }
    }

    private static let scriptOf: [String: Script] = [
        "ru": .cyrillic, "uk": .cyrillic, "be": .cyrillic, "bg": .cyrillic, "sr": .cyrillic, "mk": .cyrillic, "kk": .cyrillic,
        "ky": .cyrillic, "mn": .cyrillic, "el": .greek, "he": .hebrew, "ar": .arabic, "fa": .arabic, "ur": .arabic,
        "hi": .devanagari, "mr": .devanagari, "ne": .devanagari, "th": .thai, "ja": .kana, "ko": .hangul, "zh": .han,
    ]

    private static let defaultFor: [Script: String] = [
        .latin: "en-US", .cyrillic: "ru-RU", .greek: "el-GR", .hebrew: "he-IL", .arabic: "ar-SA", .devanagari: "hi-IN",
        .thai: "th-TH", .kana: "ja-JP", .hangul: "ko-KR", .han: "zh-CN",
    ]

    private static let region: [String: String] = [
        "en": "en-US", "es": "es-ES", "pt": "pt-BR", "fr": "fr-FR", "de": "de-DE", "it": "it-IT", "ru": "ru-RU", "uk": "uk-UA",
        "pl": "pl-PL", "tr": "tr-TR", "nl": "nl-NL", "ar": "ar-SA", "hi": "hi-IN", "zh": "zh-CN", "ja": "ja-JP", "ko": "ko-KR",
        "he": "he-IL", "el": "el-GR", "th": "th-TH", "sv": "sv-SE", "cs": "cs-CZ", "da": "da-DK", "fi": "fi-FI", "nb": "nb-NO",
        "ro": "ro-RO", "hu": "hu-HU", "bg": "bg-BG", "sr": "sr-RS", "id": "id-ID", "vi": "vi-VN",
    ]

    private static func base(_ tag: String) -> String {
        String(tag.split(separator: "-").first ?? Substring(tag)).lowercased()
    }

    private static func withRegion(_ tag: String) -> String {
        tag.contains("-") ? tag : region[tag.lowercased()] ?? tag
    }

    /// The script most of `text` is written in; nil when there's too little to tell.
    private static func script(of text: String) -> Script? {
        var counts: [Script: Int] = [:]
        for scalar in text.unicodeScalars {
            for s in Script.allCases where ranges(s).contains(where: { $0.contains(scalar.value) }) {
                counts[s, default: 0] += 1
                break
            }
        }
        let total = counts.values.reduce(0, +)
        var best: Script?
        var most = 0
        for s in Script.allCases where counts[s, default: 0] > most {
            best = s
            most = counts[s, default: 0]
        }
        guard let best, total >= 12, Double(most) / Double(total) >= 0.6 else { return nil }
        // Japanese is written in kana and Han characters together: any real share of kana means Japanese.
        if best == .han, Double(counts[.kana] ?? 0) / Double(total) > 0.1 { return .kana }
        return best
    }
}
