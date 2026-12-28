import SwiftUI

// The pieces Settings is made of (sheet.tsx): groups of rows on the app's own cards. Every
// row has the same height, its words 16 points from the card's edge, and ends as far from the other edge with one thing:
// a value, a chevron or a control.

/// How far the cards stand from the page's sides: 16 pt on iPhone, 24 in the iPad window.
struct SettingsMargin: EnvironmentKey {
    static let defaultValue: CGFloat = 16
}

extension EnvironmentValues {
    var settingsMargin: CGFloat {
        get { self[SettingsMargin.self] }
        set { self[SettingsMargin.self] = newValue }
    }
    /// The iPad's window, where a page has room beside its words.
    var settingsWide: Bool { settingsMargin > SettingsMargin.defaultValue }
}

/// The measures every row and card shares.
enum SettingsMetrics {
    /// From a card's edge to its words.
    static let inset: CGFloat = 16
    static let row: CGFloat = TaskCard.line
    static let corner: CGFloat = Card.radius
    /// Between two groups.
    static let gap: CGFloat = 24
    /// A row's words and what stands at its end; what weighs more (a name) is the exception.
    static let words = Tokens.Typography.callout
    static let card = RoundedRectangle(cornerRadius: corner, style: .continuous)
    /// What the pages are, and the cards on them: white both, a hairline round the cards, as everywhere.
    static let page = Color.surface
}

extension View {
    /// What stands on one of Settings' cards. A row that comes or goes is uncovered by the card's own edge.
    func settingsCard() -> some View {
        background(SettingsMetrics.page).clipShape(SettingsMetrics.card)
            .overlay(SettingsMetrics.card.strokeBorder(.line, lineWidth: 1).allowsHitTesting(false))
    }
}

/// A group's small name. The first group of a page sits closer to the title.
struct SettingsBand: View {
    let title: String
    var first = false
    /// Further in than the page's margin: over a card, on the line its words keep to.
    var inset: CGFloat = 0
    /// What goes with the name at the end of its line (Usage: the average, or the day being read), or under it at the
    /// largest text sizes.
    var trail: Text?
    @Environment(\.settingsMargin) private var margin
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(title)
                .font(.token(Tokens.Typography.footnote, weight: .semibold))
                .fixedSize(horizontal: !stacked, vertical: false)
                .accessibilityAddTraits(.isHeader)
                .foregroundStyle(.ink)
            if let trail {
                trail
                    .font(.token(Tokens.Typography.footnote))
                    .monospacedDigit()
                    .lineLimit(stacked ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: stacked ? .leading : .trailing)
            }
        }
        .foregroundStyle(.ink3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, margin + inset)
        .padding(.top, first ? 4 : SettingsMetrics.gap)
        .padding(.bottom, 8)
    }
}

/// A group of rows on its card, under its name where it has one.
struct SettingsGroup<Rows: View>: View {
    var title: String?
    var trail: Text?
    var first = false
    @ViewBuilder let rows: Rows
    @Environment(\.settingsMargin) private var margin

    var body: some View {
        VStack(spacing: 0) {
            if let title {
                SettingsBand(title: title, first: first, inset: SettingsMetrics.inset, trail: trail)
            }
            VStack(spacing: 0) { rows }
                .frame(maxWidth: .infinity)
                .settingsCard()
                // The card and its rows move as one piece.
                .geometryGroup()
                .padding(.horizontal, margin)
                .padding(.top, title == nil ? (first ? 4 : SettingsMetrics.gap) : 0)
        }
    }
}

/// A gray line of explanation under a card.
struct SettingsNote: View {
    let text: String
    @Environment(\.settingsMargin) private var margin

    var body: some View {
        Text(text)
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, margin + SettingsMetrics.inset)
            .padding(.top, 8)
    }
}

/// The hairline between two rows of a card, from the words to the card's edge: the ink itself, thinned, so it shows on
/// the card in light and dark alike.
struct RowLine: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Rectangle()
            .fill(Color.ink.opacity(contrast == .increased ? 0.24 : 0.08))
            .frame(height: 1)
            .padding(.leading, SettingsMetrics.inset)
    }
}

extension View {
    /// A row's place on its card: its height, the room around its words, what went wrong with it in red right under them,
    /// the hairline unless it's the last. The words stay where they are when the red line comes or goes.
    func settingsRowPlace(last: Bool, error: String? = nil) -> some View {
        modifier(SettingsRowPlace(last: last, error: error))
    }
}

private struct SettingsRowPlace: ViewModifier {
    let last: Bool
    let error: String?

    func body(content: Content) -> some View {
        SettingsRowLayout {
            content
            if let error {
                Text(error)
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.redInk)
                    .multilineTextAlignment(.leading)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, SettingsMetrics.inset)
        // The red line is uncovered by the row's own edge, never over the row below.
        .clipped()
        .overlay(alignment: .bottom) { if !last { RowLine() } }
        // Its words and what stands at its end move as one piece.
        .geometryGroup()
    }
}

/// A row's words in the middle of its height, and the red line, where there is one, right under them however tall they
/// are.
private struct SettingsRowLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = sizes(subviews, width: proposal.width)
        let width = proposal.width ?? sizes.map(\.width).max() ?? 0
        let words = sizes[0].height
        let row = max(SettingsMetrics.row, words + 14)
        guard sizes.count > 1 else { return CGSize(width: width, height: row) }
        return CGSize(width: width, height: top(words) + words + Self.gap + sizes[1].height + 12)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = sizes(subviews, width: bounds.width)
        var y = bounds.minY + top(sizes[0].height)
        for (view, size) in zip(subviews, sizes) {
            view.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(size))
            y += size.height + Self.gap
        }
    }

    private static let gap: CGFloat = 4

    private func top(_ words: CGFloat) -> CGFloat { max(7, (SettingsMetrics.row - words) / 2) }

    private func sizes(_ subviews: Subviews, width: CGFloat?) -> [CGSize] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
    }
}

/// One setting (the web's `Row`): its name on the left (and a line under it, where a row has one), its control or value
/// on the right; at the largest text sizes the control goes under the name (a switch stays at the end, as in iOS's own
/// Settings).
struct SettingsRow<Control: View>: View {
    let title: String
    var hint: String?
    var last = false
    /// What went wrong with it, in red under the words.
    var error: String?
    /// The text size from which the control goes under the name; nil when it never does.
    var stacksFrom: DynamicTypeSize? = .accessibility1
    @ViewBuilder let control: Control
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if let stacksFrom, typeSize >= stacksFrom {
                VStack(alignment: .leading, spacing: 10) {
                    words
                    control
                }
            } else {
                HStack(spacing: 12) {
                    words.frame(maxWidth: .infinity, alignment: .leading)
                    control.fixedSize()
                }
            }
        }
        .settingsRowPlace(last: last, error: error)
        .accessibilityElement(children: .contain)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.token(SettingsMetrics.words))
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
        SettingsRow(title: title, last: last, stacksFrom: nil) {
            Toggle(isOn: $isOn) { Text(title) }
                .appSwitch(label: false)
                // iOS draws the switch 2 points past its own frame: it ends on the line every other control does.
                .padding(.trailing, 2)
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

/// A row that is a button whole (the web's `goRow`): a page one level down, a link, an action. Its words, something
/// before them (a photo), a word of state ("Connected") and the sign at its end, a spinner in its place while it works.
/// With `SettingsGoStyle`.
struct SettingsGoRow<Lead: View>: View {
    let title: String
    var hint: String?
    var trail: String?
    var tone: Color = .ink
    var weight: Font.Weight = .regular
    /// What ends the row: the chevron, the arrow of a link that leaves the app, an action's own sign, or nothing.
    var symbol: String? = Icon.next
    var busy = false
    /// What went wrong with it, in red under the words.
    var error: String?
    @ViewBuilder let lead: Lead
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At the largest text sizes the state goes under the words.
        let large = typeSize.isAccessibilitySize
        HStack(spacing: 12) {
            lead
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.token(SettingsMetrics.words, weight: weight))
                    .foregroundStyle(tone)
                    .lineLimit(large ? 3 : 2)
                if let hint {
                    Text(hint)
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                        .lineLimit(large ? 3 : 1)
                        .truncationMode(.middle)
                }
                if large, let trail { state(trail) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if !large, let trail { state(trail).fixedSize() }
                if busy {
                    ProgressView()
                        .controlSize(.small)
                        .transition(.opacity)
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.icon(13))
                        .foregroundStyle(.ink3)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
        }
        .settingsRowPlace(last: true, error: error)
        .contentShape(Rectangle())
        .animation(.easeOut(duration: Tokens.Motion.fast), value: trail)
        .animation(.easeOut(duration: Tokens.Motion.fast), value: busy)
    }

    private func state(_ trail: String) -> some View {
        Text(trail)
            .font(.token(SettingsMetrics.words))
            .foregroundStyle(.ink3)
            .lineLimit(1)
            .contentTransition(.opacity)
            .transition(.opacity)
    }
}

extension SettingsGoRow where Lead == EmptyView {
    init(title: String, trail: String? = nil, tone: Color = .ink, symbol: String? = Icon.next, busy: Bool = false, error: String? = nil) {
        self.init(title: title, trail: trail, tone: tone, symbol: symbol, busy: busy, error: error) { EmptyView() }
    }
}

/// How a `SettingsGoRow` shows its press: the whole row darkens at once, from edge to edge of its card, and clears as
/// the finger leaves.
struct SettingsGoStyle: ButtonStyle {
    var last = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.ink.opacity(configuration.isPressed ? 0.07 : 0))
            .overlay(alignment: .bottom) { if !last { RowLine() } }
            .animation(configuration.isPressed ? nil : .easeOut(duration: Tokens.Motion.base), value: configuration.isPressed)
            .geometryGroup()
    }
}

/// A part of a page that opens and closes by its height, what is below moving with it.
struct SettingsFold<Content: View>: View {
    let shown: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(height: shown ? nil : 0, alignment: .top)
            .clipped()
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }
}

extension String {
    /// An email that goes on in the next line at its @ or a dot: broken anywhere else it would get a hyphen, which reads as
    /// part of it.
    var breakable: String {
        replacingOccurrences(of: "@", with: "\u{200B}@").replacingOccurrences(of: ".", with: "\u{200B}.")
    }
}

/// What a pop-up button says: the one picked, and the up-down chevrons.
struct PickedValue: View {
    let words: String

    var body: some View {
        HStack(spacing: 6) {
            Text(words)
                .font(.token(SettingsMetrics.words))
                .foregroundStyle(.ink3)
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.icon(11))
                .foregroundStyle(.ink3)
        }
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
            PickedValue(words: value ?? options.first { $0.value == selection }?.label ?? "")
                .frame(maxWidth: 220, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
                // (A finger has its 44 points, and the row is as high as every other.)
                .padding(.vertical, -4)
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

    /// "Russian", «Русский», "Rosyjski": a language's name, in the language the app is in (`languageName` on the web).
    static func name(_ tag: String) -> String {
        let shown = Hyperanchor.Language.shared.current
        // (Belarusian writes its numbers as Russian does, but it names the languages itself.)
        let words = shown == .be ? Locale(identifier: "be_BY") : shown.locale
        guard let name = words.localizedString(forLanguageCode: base(tag)) else { return tag }
        // Only English writes them with a capital; in a list each of them starts a line.
        return name.prefix(1).uppercased() + name.dropFirst()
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
