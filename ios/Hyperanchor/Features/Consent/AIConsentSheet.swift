import SwiftUI

/// The question before anything goes to an AI (the web's `AiConsentDialog`, in the same words): what each of the six
/// features sends, to whom and why, then Allow or Not now. The welcome's look — a title, a line, the features under each
/// other between hairlines — in a sheet as tall as it is on iPhone (it scrolls where the text is large), a form sheet on
/// iPad. Allow is the black button at the foot, under the thumb; swiping the sheet away is Not now.
struct AIConsentSheet: View {
    let allow: () -> Void
    let notNow: () -> Void

    @State private var height: CGFloat = 640
    @State private var bottomInset: CGFloat = 0
    @State private var policy: URL?

    /// The features: what each sends, to whom, and why (the Agent only where it is on, `Features.agent`).
    static var features: [(title: String, what: String)] { all.filter { $0.title != "Agent" || Features.agent } }
    private static let all: [(title: String, what: String)] = [
        ("Size guesses", "Task titles go to Claude, which guesses how big each task is."),
        ("Speak", "Your voice and a few recent task titles go to OpenAI to be written down; the text goes to Claude to become tasks."),
        ("Plan with AI", "A goal’s name, note, deadline and steps go to Claude, which suggests next steps each week."),
        ("AI summary", "When you ask, a period’s numbers and task titles go to Claude, which writes a few lines about it."),
        ("Obstacles on the Roadmap", "Your goals, with their notes, deadlines and steps, go to Claude, which marks where the way may get hard."),
        ("Agent", "To plan your day, its task titles and notes go to Claude, which starts what it can and asks what it needs to know."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Allow AI features?")
                    .type(Tokens.Typography.title2, weight: .semibold)
                    .foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(Features.agent
                     ? "These six send your words to Claude, by Anthropic, or to OpenAI. Nothing is sent until you allow it."
                     : "These five send your words to Claude, by Anthropic, or to OpenAI. Nothing is sent until you allow it.")
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Self.features, id: \.title) { feature in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LocalizedStringKey(feature.title))
                                .type(Tokens.Typography.body, weight: .medium)
                                .foregroundStyle(.ink)
                            Text(LocalizedStringKey(feature.what))
                                .type(Tokens.Typography.footnote)
                                .foregroundStyle(.ink2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .hairline(.bottom)
                        .accessibilityElement(children: .combine)
                    }
                }
                .hairline(.top)
                .padding(.top, 16)
                Text(foot)
                    .type(Tokens.Typography.caption)
                    .foregroundStyle(.ink3)
                    .tint(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                VStack(spacing: 2) {
                    Button("Allow", action: allow)
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("ai.allow")
                    Button("Not now", action: notNow)
                        .buttonStyle(NotNowStyle())
                        .accessibilityIdentifier("ai.notNow")
                }
                .padding(.top, 20)
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        // iPhone: as tall as it is, the home indicator's room below it (iPad's form sheet keeps its own size).
        .presentationDetents([.height(height + bottomInset)])
        .presentationBackground(.elevated)
        .presentationCornerRadius(Tokens.Radius.card + 8)
        // The policy opens here, in Safari's sheet, not in another app.
        .environment(\.openURL, OpenURLAction { url in
            policy = url
            return .handled
        })
        .sheet(item: $policy) { SafariView(url: $0).ignoresSafeArea() }
        .accessibilityIdentifier("ai.consent")
    }

    /// "They use it only to do this for you. Change your mind anytime in Settings. Privacy Policy" (a link).
    private var foot: AttributedString {
        var link = AttributedString(localized: "Privacy Policy")
        link.link = AppConfig.privacyURL
        link.underlineStyle = .single
        return AttributedString(localized: "They use it only to do this for you. Change your mind anytime in Settings.") + AttributedString(" ") + link
    }

    /// Not now: the words alone, quieter than Allow, as tall as a finger needs.
    private struct NotNowStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.body.weight(.medium))
                .foregroundStyle(configuration.isPressed ? Color.ink : .ink2)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
    }
}

extension View {
    /// The AI question as a sheet while `item` is set. Once the person allows it and the sheet has gone, `allowed` runs
    /// with what asked (opening the voice screen, say), so nothing new comes up while the sheet is still leaving. Not now,
    /// or swiping it away, keeps the AI off.
    func aiQuestion<Item: Identifiable>(_ item: Binding<Item?>, allowed: @escaping (Item) -> Void) -> some View {
        modifier(AIQuestionSheet(item: item, allowed: allowed))
    }

    /// The same, for a question with nothing to tell apart.
    func aiQuestion(isPresented: Binding<Bool>, allowed: @escaping () -> Void = {}) -> some View {
        aiQuestion(Binding<AskedOnce?>(get: { isPresented.wrappedValue ? AskedOnce() : nil }, set: { isPresented.wrappedValue = $0 != nil })) { _ in
            allowed()
        }
    }
}

private struct AskedOnce: Identifiable {
    var id: Int { 0 }
}

private struct AIQuestionSheet<Item: Identifiable>: ViewModifier {
    @Binding var item: Item?
    let allowed: (Item) -> Void
    /// Allowed: what asked carries on once the sheet has gone.
    @State private var granted: Item?

    func body(content: Content) -> some View {
        content.sheet(item: answered, onDismiss: dismissed) { asked in
            AIConsentSheet(
                allow: {
                    AIConsent.shared.allow()
                    granted = asked
                    item = nil
                },
                notNow: {
                    declineUnlessAllowed()
                    item = nil
                }
            )
        }
    }

    /// The sheet's item. Swiped away, the answer is no at once: not once the sheet has gone, by when the page would
    /// already have asked again (the first question is due for as long as nothing is answered).
    private var answered: Binding<Item?> {
        Binding(get: { item }, set: { new in
            if new == nil { declineUnlessAllowed() }
            item = new
        })
    }

    /// Not now, or swiped away: the answer is no until the person allows it.
    private func declineUnlessAllowed() {
        if granted == nil, !AIConsent.shared.granted { AIConsent.shared.decline() }
    }

    private func dismissed() {
        if let granted {
            self.granted = nil
            allowed(granted)
        } else {
            declineUnlessAllowed()
        }
    }
}
