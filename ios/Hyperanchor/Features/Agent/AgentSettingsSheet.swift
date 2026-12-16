import SwiftUI

/// The agent's settings, from the bar of its page (the web's AgentSheet.tsx): whether it goes through the day every
/// morning, what it should know about the person (it reads that with every task), and today's tokens. The notes are kept
/// as the field is left and as the sheet closes; every morning switched on here starts with today, once the sheet closes.
/// Switching it on asks the AI question first where the AI isn't allowed yet.
struct AgentSettingsSheet: View {
    @Environment(AgentModel.self) private var agent
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var notes = ""
    @State private var kept = ""
    @State private var wasAuto = false
    @State private var askingAI = false
    @FocusState private var writing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                if let page = agent.page {
                    content(page)
                        .padding(.bottom, 24)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(.elevated)
            .navigationTitle("Agent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        router.showAgentSettings = false
                    } label: {
                        Image(systemName: Icon.close)
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("agent.settings.close")
                }
            }
        }
        .environment(\.settingsMargin, sizeClass == .regular ? 24 : 16)
        .presentationBackground(.elevated)
        .tint(.ink)
        .onAppear {
            notes = agent.page?.notes ?? ""
            kept = notes
            wasAuto = agent.page?.auto ?? false
        }
        .onChange(of: writing) { _, now in if !now { keepNotes() } }
        .onDisappear { closed() }
        // Allowed: every morning, from today.
        .aiQuestion(isPresented: $askingAI) {
            Task { await agent.settings(auto: true) }
        }
    }

    private func content(_ page: AgentDay) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow(title: "Go through my day every morning", hint: "When you first open Hyperanchor. It never sends, buys or books anything.", last: true) {
                Toggle("Go through my day every morning", isOn: Binding(get: { page.auto }, set: { on in
                    if on, !AIConsent.shared.granted { askingAI = true } else { Task { await agent.settings(auto: on) } }
                }))
                .labelsHidden()
                .accessibilityIdentifier("agent.settings.auto")
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("What the agent should know")
                        .font(.token(Tokens.Typography.caption, weight: .semibold))
                        .foregroundStyle(.ink3)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 16)
                    Text("\(AgentWords.num(notes.count)) of \(AgentWords.num(AgentRules.notesMax))")
                        .font(.token(Tokens.Typography.caption))
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                        .accessibilityHidden(true)
                }
                TextField("What you do, who you write to and how", text: $notes, axis: .vertical)
                    .font(.system(size: 16))
                    .foregroundStyle(.ink)
                    .lineLimit(3...)
                    .focused($writing)
                    .onChange(of: notes) { _, now in
                        if now.count > AgentRules.notesMax { notes = String(now.prefix(AgentRules.notesMax)) }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .frame(minHeight: 92, alignment: .topLeading)
                    .background(writing ? Color.elevated : .surface2, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous).strokeBorder(writing ? Color.ink : .line2, lineWidth: writing ? 1.5 : 1))
                    .contentShape(Rectangle())
                    .onTapGesture { writing = true }
                    .padding(.top, 6)
                    .accessibilityLabel("What the agent should know")
                    .accessibilityHint("It reads this with every task. The more it knows, the less it asks.")
                    .accessibilityIdentifier("agent.settings.notes")
                Text("It reads this with every task. The more it knows, the less it asks.")
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            .padding(.horizontal, sizeClass == .regular ? 24 : 16)
            .padding(.top, 28)

            SettingsBand(title: "Tokens")
                .padding(.top, 12)
            SettingsRow(title: "Left today", last: true) {
                Text("\(AgentWords.num(page.left)) of \(AgentWords.num(page.limit))")
                    .font(.token(Tokens.Typography.body))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
            }
            Text("A morning takes about \(AgentWords.num(AgentRules.morningAbout)) tokens; an answer, a change or a new task, about \(AgentWords.num(AgentRules.requestAbout)). The agent draws on the same \(AgentWords.num(page.limit)) tokens a day as Speak and the rest of the AI. They start over at \(AgentModel.backAt().time).")
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, sizeClass == .regular ? 24 : 16)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func keepNotes() {
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard n != kept else { return }
        kept = n
        Task { await agent.settings(notes: n) }
    }

    /// Closing keeps the notes; every morning, just switched on, starts with today.
    private func closed() {
        keepNotes()
        guard let page = agent.page else { return }
        if !wasAuto, page.auto, page.run == nil, !agent.working, page.left >= page.need.morning, AIConsent.shared.granted {
            Task { await agent.run() }
        }
    }
}

/// In the bar, on the right of the Agent page: today's tokens (what the last request took shows by them for a moment) and
/// Settings (just its sign on iPhone and in a narrow bar).
struct AgentBarActions: View {
    let wide: Bool
    @Environment(AgentModel.self) private var agent
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: AgentModel.Spend?

    var body: some View {
        if let page = agent.page {
            HStack(spacing: 10) {
                Text(AgentWords.tokensLeft(page.left))
                    .font(.token(Tokens.Typography.footnote))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .overlay(alignment: .leading) {
                        if let shown {
                            Text(verbatim: "−\(AgentWords.num(shown.n))")
                                .font(.token(Tokens.Typography.footnote, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.ink2)
                                .fixedSize()
                                .alignmentGuide(.leading) { $0.width + 6 }
                                .transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : -6)))
                                .accessibilityHidden(true)
                        }
                    }
                    .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: page.left)
                    .accessibilityLabel("Your AI tokens for today: \(AgentWords.tokensLeft(page.left))")
                    .accessibilityIdentifier("agent.tokens")
                Button {
                    router.showAgentSettings = true
                } label: {
                    if wide {
                        Label("Settings", systemImage: "slider.horizontal.3")
                    } else {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14, weight: .regular))
                            .frame(width: 32, height: 32)
                    }
                }
                .buttonStyle(OutlineButtonStyle())
                .accessibilityLabel("Settings")
                .accessibilityHint("Agent settings")
                .accessibilityIdentifier("agent.settings")
            }
            // What the last request took stands by the count for a moment, then goes.
            .task(id: agent.spend?.key) {
                guard let spend = agent.spend else { return }
                withAnimation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) { shown = spend }
                try? await Task.sleep(for: .milliseconds(1600))
                withAnimation(Motion.choose(Motion.in(Tokens.Motion.base), reduceMotion: reduceMotion)) { shown = nil }
            }
        }
    }
}

/// At the end of the Agent row in the sidebar and the side panel: three dots while the agent goes through the day, then
/// how many of its questions wait for the person (a count in a black circle), said in words to VoiceOver.
struct AgentNavBadge: View {
    @Environment(AgentModel.self) private var agent
    @Environment(TaskStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if agent.working {
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    Dot(delay: Double(i) * 0.16)
                }
            }
            .padding(.trailing, 4)
            .accessibilityElement()
            .accessibilityLabel("The agent is going through your day")
        } else {
            let asks = agent.asks(store)
            if asks > 0 {
                Text(verbatim: AgentWords.num(asks))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.surface)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(.ink, in: Capsule())
                    .accessibilityLabel(asks == 1 ? "1 question for you" : "\(asks) questions for you")
                    .accessibilityIdentifier("agent.badge")
            }
        }
    }

    private struct Dot: View {
        let delay: Double
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var lit = false

        var body: some View {
            Circle()
                .fill(.ink3)
                .frame(width: 4, height: 4)
                .opacity(reduceMotion ? 0.6 : lit ? 1 : 0.25)
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true).delay(delay)) { lit = true }
                }
        }
    }
}
