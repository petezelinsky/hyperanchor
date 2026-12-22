import SwiftUI

// The pieces Settings and Usage are made of (sheet.tsx): plain rows of one height under small names, one margin all
// round — the chevrons and every control end on the line the text keeps to — and hairlines between the rows of a group.

/// The page's side margin: 16 pt on iPhone, 24 in the iPad window.
struct SettingsMargin: EnvironmentKey {
    static let defaultValue: CGFloat = 16
}

extension EnvironmentValues {
    var settingsMargin: CGFloat {
        get { self[SettingsMargin.self] }
        set { self[SettingsMargin.self] = newValue }
    }
}

extension EnvironmentValues {
    /// The iPad's window, where the pages keep the web's measures; on iPhone they have the finger's.
    var settingsWide: Bool { settingsMargin > 16 }
    /// A row's height: 52 points under a finger (iPhone), the web's 48 in the iPad window.
    var settingsRowHeight: CGFloat { settingsWide ? 48 : 52 }
}

/// A group's small name (the web's `Group` label): quiet, never painted. The first group of a page sits closer to the
/// title. `trail` goes with the name at the end of its line (Usage: the average, or the day being read), or under it at
/// the largest text sizes.
struct SettingsBand: View {
    let title: String
    var first = false
    var trail: Text?
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsWide) private var wide
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let step = wide ? Tokens.Typography.caption : Tokens.Typography.footnote
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(title)
                .font(.token(step, weight: .semibold))
                .fixedSize(horizontal: !stacked, vertical: false)
                .accessibilityAddTraits(.isHeader)
            if let trail {
                trail
                    .font(.token(step))
                    .monospacedDigit()
                    .lineLimit(stacked ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: stacked ? .leading : .trailing)
            }
        }
        .foregroundStyle(.ink3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, margin)
        .padding(.top, first ? (wide ? 4 : 6) : 28)
        .padding(.bottom, wide ? 4 : 2)
    }
}

/// A line or two under a group's rows (the web's note): what to do with them, or how they are counted.
struct SettingsNote: View {
    let text: String
    @Environment(\.settingsMargin) private var margin

    var body: some View {
        Text(text)
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, margin)
            .padding(.top, 6)
    }
}

/// The hairline between two rows of a group, on the margins.
struct SettingsLine: View {
    @Environment(\.settingsMargin) private var margin

    var body: some View {
        Rectangle().fill(.line).frame(height: 1).padding(.horizontal, margin)
    }
}

/// One setting (the web's `Row`): its name on the left (and a line under it, where a row has one), its control or value
/// on the right; at the largest text sizes the control goes under the name (a switch stays at the end, as in iOS's own
/// Settings). A hairline under it unless it's the last of its group.
struct SettingsRow<Control: View>: View {
    let title: String
    var hint: String?
    var last = false
    /// Whether the control may go under the name at the largest text sizes.
    var stacks = true
    @ViewBuilder let control: Control
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsRowHeight) private var height
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize, stacks {
                VStack(alignment: .leading, spacing: 10) {
                    words
                    control
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 16) {
                    words.frame(maxWidth: .infinity, alignment: .leading)
                    control.fixedSize()
                }
            }
        }
        .padding(.horizontal, margin)
        .padding(.vertical, 6)
        .frame(minHeight: hint == nil ? height : 62)
        .overlay(alignment: .bottom) { if !last { SettingsLine() } }
        .accessibilityElement(children: .contain)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.token(Tokens.Typography.body, weight: .medium))
                .foregroundStyle(.ink)
            if let hint {
                Text(hint)
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A setting that is on or off: its name and iOS's own switch.
struct SettingsSwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    let id: String
    var last = false

    var body: some View {
        SettingsRow(title: title, last: last, stacks: false) {
            Toggle(isOn: $isOn) { Text(title) }
                .appSwitch(label: false)
                .accessibilityIdentifier(id)
        }
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// The app's switch, everywhere it has one (Settings, a goal's "Plan with AI"): iOS's own, in the app's ink
    /// (`AppSwitchStyle`).
    func appSwitch(label: Bool = true) -> some View {
        toggleStyle(AppSwitchStyle(showsLabel: label))
    }
}

/// A line that goes somewhere (the web's `goRow`): a page one level down, a link, an action. Its words, something
/// before them (an avatar), a word of state ("Connected") and the chevron at its end (the word goes under the name at the
/// largest text sizes). Pressed, it lights up whole, a little wider than the text. A hairline under it unless it's the
/// last of its group.
struct SettingsGoRow<Lead: View>: View {
    let title: String
    var hint: String?
    var trail: String?
    var tone: Color = .ink
    var weight: Font.Weight = .medium
    var chevron = true
    /// What ends the line: the chevron, or the arrow of a link that leaves the app.
    var symbol = Icon.next
    var last = false
    @ViewBuilder let lead: Lead
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsRowHeight) private var height
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            lead
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.token(Tokens.Typography.body, weight: weight))
                    .foregroundStyle(tone)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : typeSize > .large ? 2 : 1)
                if let hint {
                    Text(hint)
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if typeSize.isAccessibilitySize { state }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if chevron || trail != nil {
                HStack(spacing: 6) {
                    if !typeSize.isAccessibilitySize { state }
                    if chevron {
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.ink3)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minHeight: hint == nil ? height : 62)
        .contentShape(Rectangle())
        .animation(.easeOut(duration: Tokens.Motion.base), value: trail)
    }

    @ViewBuilder
    private var state: some View {
        if let trail {
            Text(trail)
                .font(.token(Tokens.Typography.body))
                .monospacedDigit()
                .foregroundStyle(.ink3)
                .lineLimit(1)
                .truncationMode(.middle)
                .transition(.opacity)
        }
    }
}

extension SettingsGoRow where Lead == EmptyView {
    init(title: String, hint: String? = nil, trail: String? = nil, tone: Color = .ink, weight: Font.Weight = .medium, chevron: Bool = true, symbol: String = Icon.next, last: Bool = false) {
        self.init(title: title, hint: hint, trail: trail, tone: tone, weight: weight, chevron: chevron, symbol: symbol, last: last) { EmptyView() }
    }
}

/// How a `SettingsGoRow` shows its press: a quiet rounded tile, 12 points wider than the text on each side, and its
/// hairline steps aside while it's lit.
struct SettingsGoStyle: ButtonStyle {
    var last = false
    @Environment(\.settingsMargin) private var margin

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.surface3 : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, margin - 12)
            .overlay(alignment: .bottom) { if !last, !configuration.isPressed { SettingsLine() } }
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
    }
}

/// A choice among several (the web's `Pick`): the current one in plain words and the up-down chevrons; it opens the
/// list, the current one ticked. A native menu with the web's quiet look; its taps reach 44 points.
struct SettingsPick<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    /// What the button says (by default the picked option's label).
    var value: String?
    /// A divider after the first option (the language list: Automatic, then the languages).
    var dividerAfterFirst = false

    var body: some View {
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
                Text(value ?? options.first { $0.value == selection }?.label ?? "")
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(.ink2)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.ink3)
            }
            .frame(maxWidth: 220, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? options.first { $0.value == selection }?.label ?? "")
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
