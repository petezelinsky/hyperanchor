import SwiftUI

/// The question before anything goes to an AI (the web's `AiConsentDialog`, in the same words): what each of the six
/// features sends, to whom and why, then Allow or Not now. The welcome's look — a title, a line, the features under each
/// other between hairlines — in a glass sheet as tall as it is on iPhone, a form sheet on iPad. Allow and Not now are the
/// app's two capsules, one under the other at the foot, under the thumb, where they stay: on a small iPhone, or with large
/// text, the list scrolls above them. Swiping the sheet away is Not now.
///
/// The same sheet, smaller, asks about the obstacles on the Roadmap alone, or about the Agent, whoever allowed the AI before
/// this one spoke of them (`AIConsent.obstaclesUnasked`, `agentUnasked`).
struct AIConsentSheet: View {
    enum About { case all, obstacles, agent }

    var about = About.all
    /// What it is asked for stands first (its `id` in `features`).
    var feature: String?
    let allow: () -> Void
    let notNow: () -> Void

    @State private var height: CGFloat = 480
    /// How high the two answers are.
    @State private var answers: CGFloat = 134
    @State private var policy: URL?

    /// Between the words and the answers. Where there is more to read than the sheet shows, the words go out here.
    private static let gap: CGFloat = 22

    private var title: String {
        switch about {
        case .all: tr("Allow AI features?")
        case .obstacles: tr("Mark obstacles on the Roadmap?")
        case .agent: tr("Let the Agent plan?")
        }
    }

    private var says: String {
        switch about {
        case .all: Self.lead
        case .obstacles: tr("Your goals, with their notes, deadlines and steps, and how many tasks your weeks hold go to AI by Anthropic, which marks where the way may get hard. Nothing is sent until you allow it.")
        case .agent: tr("When you ask it to plan, your tasks, your goals and what it remembers go to AI by Anthropic, which writes the tasks. Nothing is sent until you allow it.")
        }
    }

    /// iOS 26: the sheet floats in glass above the screen's foot.
    private static var floats: Bool {
        if #available(iOS 26, *) { return true }
        return false
    }

    /// The features: what each sends, to whom, and why. `id`: what a page asks for one by, the same in every language (the
    /// words are translated as they are drawn).
    static let features: [(id: String, title: String, what: String)] = [
        ("Size guesses", mark("Size guesses"), mark("Task titles go to AI, which guesses how big each task is.")),
        ("Speak", mark("Speak"), mark("Your voice and a few recent task titles go to AI, which writes down what you say and turns it into tasks.")),
        ("Plan with AI", mark("Plan with {ai}"), mark("A goal’s name, note, deadline and steps go to AI, which suggests next steps each week.")),
        ("AI summary", mark("AI summary"), mark("When you ask, a period’s numbers and task titles go to AI, which writes a few lines about it.")),
        ("Obstacles on the Roadmap", mark("Obstacles on the Roadmap"), mark("Your goals, with their notes, deadlines and steps, and how many tasks your weeks hold go to AI, which marks where the way may get hard.")),
        ("Agent", mark("Agent"), mark("When you ask it to plan, your tasks, your goals and what it remembers go to AI, which writes the tasks.")),
    ]

    private static var lead: String { tr("These six send your words to AI by Anthropic, and your voice to AI by OpenAI. Nothing is sent until you allow it.") }

    var body: some View {
        VStack(spacing: 0) {
            words
            VStack(spacing: 10) {
                Button(tr("Allow"), action: allow)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("ai.allow")
                Button(tr("Not now"), action: notNow)
                    .buttonStyle(SecondaryButtonStyle(fill: true))
                    .accessibilityIdentifier("ai.notNow")
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 24)
            .padding(.bottom, Self.floats ? 24 : 16)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { answers = $0 }
        }
        // iPhone: as tall as it is (iPad's form sheet keeps its own size).
        .fittedSheet(height: height + answers)
        // The policy opens here, in Safari's sheet, not in another app.
        .environment(\.openURL, OpenURLAction { url in
            policy = url
            return .handled
        })
        .sheet(item: $policy) { SafariView(url: $0).ignoresSafeArea() }
        .accessibilityIdentifier("ai.consent")
    }

    private var words: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .type(Tokens.Typography.title2, weight: .semibold)
                    .foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(says)
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                if about == .all { list }
                Text(foot)
                    .type(Tokens.Typography.caption)
                    .foregroundStyle(.ink3)
                    .tint(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, Self.gap)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.gap)
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.features.filter { $0.id == feature } + Self.features.filter { $0.id != feature }, id: \.id) { feature in
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr(feature.title, ["ai": "AI"]))
                        .type(Tokens.Typography.body, weight: .medium)
                        .foregroundStyle(.ink)
                    Text(tr(feature.what))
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
    }

    /// "They use it only to do this for you. Change your mind anytime in Settings. Privacy Policy" (a link).
    private var foot: AttributedString {
        var link = AttributedString(tr("Privacy Policy"))
        link.link = AppConfig.privacyURL
        link.underlineStyle = .single
        var use = AttributedString(about == .all
            ? tr("They use it only to do this for you. Change your mind anytime in Settings. {policy}")
            : tr("It’s used only to do this for you. Change your mind anytime in Settings. {policy}"))
        if let place = use.range(of: "{policy}") { use.replaceSubrange(place, with: link) }
        return use
    }
}

extension View {
    /// The AI question as a sheet while `item` is set. Once the person allows it and the sheet has gone, `allowed` runs
    /// with what asked (opening the voice screen, say), so nothing new comes up while the sheet is still leaving. Not now,
    /// or swiping it away, keeps the AI off.
    /// `agent`: what asked is the Agent, which whoever allowed the AI already is asked about alone. `feature`: what asked, by
    /// its `id` there (`AIConsentSheet.features`).
    func aiQuestion<Item: Identifiable>(_ item: Binding<Item?>, agent: @escaping (Item) -> Bool = { _ in false }, feature: @escaping (Item) -> String? = { _ in nil },
                                        allowed: @escaping (Item) -> Void) -> some View {
        modifier(AIQuestionSheet(item: item, agent: agent, feature: feature, allowed: allowed))
    }

    /// The same, for a question with nothing to tell apart.
    func aiQuestion(isPresented: Binding<Bool>, feature: String? = nil, allowed: @escaping () -> Void = {}) -> some View {
        aiQuestion(Binding<AskedOnce?>(get: { isPresented.wrappedValue ? AskedOnce() : nil }, set: { isPresented.wrappedValue = $0 != nil }), feature: { _ in feature }) { _ in
            allowed()
        }
    }

    /// The question about the obstacles on the Roadmap alone. Allow has them looked for; Not now, or swiping it away, turns
    /// them off and leaves the rest of the AI as it is (Settings has the switch).
    func obstaclesQuestion(isPresented: Binding<Bool>) -> some View {
        modifier(ObstaclesQuestionSheet(isPresented: isPresented))
    }
}

private struct ObstaclesQuestionSheet: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(Preferences.self) private var prefs

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { isPresented }, set: { if !$0 { answer(false) } })) {
            AIConsentSheet(about: .obstacles, allow: { answer(true) }, notNow: { answer(false) })
        }
    }

    private func answer(_ yes: Bool) {
        // (Answered with a button, the sheet still says that it has gone.)
        guard isPresented else { return }
        prefs.obstacles = yes
        AIConsent.shared.answeredObstacles()
        isPresented = false
    }
}

private struct AskedOnce: Identifiable {
    var id: Int { 0 }
}

private struct AIQuestionSheet<Item: Identifiable>: ViewModifier {
    @Binding var item: Item?
    let agent: (Item) -> Bool
    let feature: (Item) -> String?
    let allowed: (Item) -> Void
    /// Allowed: what asked carries on once the sheet has gone.
    @State private var granted: Item?

    func body(content: Content) -> some View {
        content.sheet(item: answered, onDismiss: dismissed) { asked in
            let alone = agent(asked) && AIConsent.shared.granted
            AIConsentSheet(
                about: alone ? .agent : .all,
                feature: feature(asked),
                allow: {
                    if alone { AIConsent.shared.allowedAgent() } else { AIConsent.shared.allow() }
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
