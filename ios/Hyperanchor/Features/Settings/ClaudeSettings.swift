import SwiftUI
import UIKit

/// The apps connected through Hyperanchor's connector (`/mcp`), Claude for one (`useConnections` in SettingsSheet.tsx):
/// asked when Settings opens and again when the app comes back to the front (from adding it in Claude, say), shared by
/// the row on Settings' first page ("Connected") and the Claude page under it. Until the server has answered it is what
/// it said last time (nil at first, drawn as nothing connected: what most people have).
@MainActor
@Observable
final class Connections {
    private(set) var list: [ConnectedApp]?
    /// The last question got no answer: the list may be out of date.
    private(set) var failed = false
    /// The question is on its way.
    private(set) var checking = false
    var connected: Bool { !(list ?? []).isEmpty }
    /// Whether Claude itself has Hyperanchor. Claude Code, Cursor and others are only in the list of connected apps.
    var inClaude: Bool { (list ?? []).contains(where: \.isClaude) }

    /// The last answer of this run, and whose it was.
    @ObservationIgnored private static var known: (account: String, list: [ConnectedApp])?
    @ObservationIgnored private var account: String?

    func load(_ session: Session, byHand: Bool = false) async {
        guard let account = session.accountID else { return }
        await load(session.backend, account: account, byHand: byHand)
    }

    /// `byHand`: from "Try again", where an answer that comes at once (no network) still lets "Checking…" be read.
    func load(_ backend: any Backend, account: String, byHand: Bool = false) async {
        self.account = account
        if list == nil, let known = Self.known, known.account == account { list = known.list }
        checking = true
        defer { checking = false }
        async let read: Void? = byHand ? Task.sleep(for: .milliseconds(500)) : nil
        let fresh = try? await backend.connections()
        _ = try? await read
        guard !Task.isCancelled else { return }
        if let fresh {
            // The first answer is simply there; a change made meanwhile (added in Claude) is seen to happen.
            animated(list == nil ? nil : Self.change) { keep(fresh) }
        }
        animated(Self.change) { failed = fresh == nil }
    }

    func remove(_ id: String) {
        animated(Self.change) { keep((list ?? []).filter { $0.id != id }) }
    }

    private func keep(_ apps: [ConnectedApp]) {
        list = apps
        if let account { Self.known = (account, apps) }
    }

    static var change: Animation { Motion.choose(Motion.settle, reduceMotion: UIAccessibility.isReduceMotionEnabled) }
}

/// Hyperanchor in the person's AI chat, one level down from Settings (`ClaudePage` in SettingsSheet.tsx), in words only. No maker
/// or product is named here: it works the same in any chat that takes a connector. While nothing is connected: the address to
/// copy and the three steps. Then: things to ask (each opens a new chat with it, where the app knows how), the apps connected now
/// (each under the name it gave itself, with Disconnect, which stops it at once), and the address for another one.
struct ClaudeSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Connections.self) private var connections
    @Environment(\.settingsWide) private var wide
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var busy: String?
    /// The app that couldn't be disconnected.
    @State private var failed: String?

    private static let address = AppConfig.apiBaseURL.appending(path: "mcp").absoluteString
    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    private static func encoded(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? s }
    private static let newChat = URL(string: "https://claude.ai/new")!
    private static let examples = [mark("What’s on my plate today?"), mark("Move everything unfinished to tomorrow."), mark("Plan next week around my goals.")]

    var body: some View {
        let connected = connections.connected
        let inClaude = connections.inClaude
        ScrollView {
            VStack(spacing: 0) {
                SettingsGroup(first: true) { hero(connected, opens: inClaude) }

                SettingsFold(shown: !connected) {
                    SettingsGroup(title: tr("How to connect")) {
                        StepRow(n: 1, title: tr("Copy the address"), hint: Self.address.replacingOccurrences(of: "https://", with: ""))
                        StepRow(n: 2, title: tr("Paste it in your AI app"), hint: tr("In its settings, under Connectors, as a custom one."))
                        StepRow(n: 3, title: tr("Allow access"), hint: tr("Sign in to Hyperanchor if asked, then press Allow."), last: true)
                    }
                }

                SettingsGroup(title: tr("Try asking")) {
                    ForEach(Self.examples, id: \.self) { ask(tr($0), inClaude: inClaude, last: $0 == Self.examples.last) }
                }

                SettingsFold(shown: connected || connections.failed) { connectedApps }

                SettingsFold(shown: connected) {
                    SettingsGroup(title: tr("Connect another app")) { AddressRow(address: Self.address) }
                }
            }
            .padding(.bottom, 24)
        }
        .settingsChrome(tr("AI chats"))
        .task { await connections.load(model.session) }
        // Back from the chat (adding the connector there, say): asked again, so the page says so at once.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await connections.load(model.session) } }
        }
        .onChange(of: connections.list) { before, now in announce(from: before, to: now) }
    }

    /// Whether Hyperanchor is in their chat, in two lines, and the one thing to do next: under them, across the card, on
    /// iPhone; at the end of the line in the iPad's window. The page's one black button is what is left to do (copy the
    /// address); once that's done, Open the chat is as quiet as the rest.
    private func hero(_ connected: Bool, opens: Bool) -> some View {
        let beside = wide && !typeSize.isAccessibilitySize
        let layout = beside ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(connected ? tr("Hyperanchor is connected to your AI chat") : tr("Use Hyperanchor in your AI chat"))
                    .font(.token(Tokens.Typography.callout, weight: .semibold))
                    .foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(connected ? tr("Ask it to plan your day, add tasks or say what’s left.") : tr("Plan your day and add tasks from a chat."))
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity)
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if opens {
                    heroButton(tr("Open the chat"), Self.newChat).buttonStyle(SecondaryButtonStyle(fill: !beside))
                } else if !connected {
                    CopyButton(words: Self.address, title: tr("Copy the address"))
                        .buttonStyle(PrimaryButtonStyle(fill: !beside))
                        .accessibilityIdentifier("settings.copyConnector")
                }
            }
            .fixedSize(horizontal: beside, vertical: false)
            // (one line, whole, at the largest text sizes too)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SettingsMetrics.inset)
    }

    private func heroButton(_ title: String, _ url: URL) -> some View {
        Button { openURL(url) } label: {
            HStack(spacing: 6) {
                Text(title)
                Image(systemName: "arrow.up.right")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHint(tr("Opens the chat"))
        .accessibilityIdentifier("settings.openChat")
    }

    /// Something to ask: once the chat has Hyperanchor, a tap opens a new one with these words; until then they are just
    /// words.
    @ViewBuilder
    private func ask(_ words: String, inClaude: Bool, last: Bool) -> some View {
        if inClaude {
            Button { openURL(URL(string: "https://claude.ai/new?q=\(Self.encoded(words))")!) } label: {
                SettingsGoRow(title: tr("“{words}”", ["words": words]), symbol: "arrow.up.right")
            }
            .buttonStyle(SettingsGoStyle(last: last))
            .accessibilityLabel(tr("Ask: {words}", ["words": words]))
            .accessibilityHint(tr("Opens the chat"))
        } else {
            Text(tr("“{words}”", ["words": words]))
                .font(.token(SettingsMetrics.words))
                .foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsRowPlace(last: last)
        }
    }

    private var connectedApps: some View {
        let apps = connections.list ?? []
        return SettingsGroup(title: tr("Connected apps")) {
            ForEach(apps) { app in
                SettingsRow(title: app.name, hint: app.status(), last: app.id == apps.last?.id && !connections.failed,
                            error: failed == app.id ? tr("Couldn’t disconnect. Check your connection and try again.") : nil) {
                    Button(tr("Disconnect")) { disconnect(app) }
                        .buttonStyle(OutlineButtonStyle())
                        .disabled(busy == app.id)
                        .accessibilityLabel(tr("Disconnect {app}", ["app": app.name]))
                        .accessibilityIdentifier("settings.disconnect")
                }
                .transition(.opacity)
            }
            if connections.failed {
                SettingsRow(title: tr("Couldn’t check your connected apps."), last: true) {
                    Button { Task { await connections.load(model.session, byHand: true) } } label: {
                        Swap(on: connections.checking) { Text(tr("Try again")) } now: { Text(tr("Checking…")) }
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(connections.checking)
                    .accessibilityIdentifier("settings.connections.retry")
                }
            }
        }
    }

    private func disconnect(_ app: ConnectedApp) {
        guard busy == nil else { return }
        busy = app.id
        withAnimation(Connections.change) { failed = nil }
        Task {
            defer { busy = nil }
            do {
                try await model.session.backend.disconnect(id: app.id)
                connections.remove(app.id)
            } catch APIError.server(status: 404, _) {
                // Already gone (disconnected elsewhere) counts as done.
                connections.remove(app.id)
            } catch APIError.unauthorized {
                model.sessionEnded()
            } catch {
                withAnimation(Connections.change) { failed = app.id }
            }
        }
    }

    /// An app that goes, and one that comes (added in the chat, meanwhile), are said to VoiceOver, not only shown.
    private func announce(from before: [ConnectedApp]?, to now: [ConnectedApp]?) {
        guard let before, let now else { return }
        if now.contains(where: { app in !before.contains { $0.id == app.id } }) {
            AccessibilityNotification.Announcement(tr("AI chat connected")).post()
        } else if let gone = before.first(where: { app in !now.contains { $0.id == app.id } }) {
            AccessibilityNotification.Announcement(tr("{app} disconnected", ["app": gone.name])).post()
        }
    }
}

/// One step of connecting (the web's numbered list): its number, quiet, what to do, and a line on it.
private struct StepRow: View {
    let n: Int
    let title: String
    let hint: String
    var last = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: "\(n)")
                .font(.token(SettingsMetrics.words))
                .monospacedDigit()
                .foregroundStyle(.ink3)
                .frame(minWidth: 12, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.token(SettingsMetrics.words))
                    .foregroundStyle(.ink)
                Text(hint)
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 5)
        .settingsRowPlace(last: last)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Step {n}: {title}. {hint}", ["n": n, "title": title, "hint": hint]))
    }
}

/// The connector's address to paste elsewhere, whole on one line, with Copy at its end (under it at the largest text
/// sizes).
private struct AddressRow: View {
    let address: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(verbatim: address)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(tr("Address: {address}", ["address": address]))
            CopyButton(words: address, title: tr("Copy"))
                .buttonStyle(OutlineButtonStyle())
                .fixedSize()
                .accessibilityIdentifier("settings.copyConnector")
        }
        .settingsRowPlace(last: true)
        .accessibilityElement(children: .contain)
    }
}

/// Copies the address, and says so for a moment.
private struct CopyButton: View {
    let words: String
    let title: String
    /// When it was copied, while the button still says so.
    @State private var copied: Date?

    var body: some View {
        Button(action: copy) {
            Swap(on: copied != nil) { Text(title) } now: { Text(tr("Copied")) }
        }
        .sensoryFeedback(.success, trigger: copied) { _, now in now != nil }
        .accessibilityLabel(copied == nil ? tr("Copy the address") : tr("Copied"))
        .task(id: copied) {
            // "Copied" for a moment, then the button is itself again.
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { copied = nil }
        }
    }

    private func copy() {
        UIPasteboard.general.string = words
        copied = .now
        AccessibilityNotification.Announcement(tr("Copied")).post()
    }
}
