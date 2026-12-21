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

    /// The last answer of this run, and whose it was.
    @ObservationIgnored private static var known: (account: String, list: [ConnectedApp])?
    @ObservationIgnored private var account: String?

    /// `byHand`: from "Try again", where an answer that comes at once (no network) still lets "Checking…" be read.
    func load(_ session: Session, byHand: Bool = false) async {
        guard let account = session.accountID else { return }
        self.account = account
        if list == nil, let known = Self.known, known.account == account { list = known.list }
        checking = true
        defer { checking = false }
        async let read: Void? = byHand ? Task.sleep(for: .milliseconds(500)) : nil
        let fresh = try? await session.backend.connections()
        _ = try? await read
        guard !Task.isCancelled else { return }
        if let fresh {
            // The first answer is simply there; a change made meanwhile (added in Claude) is seen to happen.
            withAnimation(list == nil ? nil : Self.change) { keep(fresh) }
        }
        withAnimation(Self.change) { failed = fresh == nil }
    }

    func remove(_ id: String) {
        withAnimation(Self.change) { keep((list ?? []).filter { $0.id != id }) }
    }

    private func keep(_ apps: [ConnectedApp]) {
        list = apps
        if let account { Self.known = (account, apps) }
    }

    static var change: Animation { Motion.choose(Motion.settle, reduceMotion: UIAccessibility.isReduceMotionEnabled) }
}

/// Claude, one level down from Settings (`ClaudePage` in SettingsSheet.tsx), in words only: whether Hyperanchor is
/// connected, with Open Claude (or Add to Claude, Claude's own dialog with Hyperanchor filled in, and the three steps),
/// things to ask (each opens a new chat with it), the apps connected now (each with Disconnect, which stops it at once),
/// and the address and Claude Code's command to connect by hand.
struct ClaudeSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Connections.self) private var connections
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var busy: String?
    /// The app that couldn't be disconnected.
    @State private var failed: String?

    private static let address = AppConfig.apiBaseURL.appending(path: "mcp").absoluteString
    private static let command = "claude mcp add --transport http hyperanchor \(address)"
    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    private static func encoded(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? s }
    private static let newChat = URL(string: "https://claude.ai/new")!
    /// Claude's dialog for adding a connector, with Hyperanchor and its address filled in: one press of Add there.
    private static var addToClaude: URL {
        URL(string: "https://claude.ai/customize/connectors?modal=add-custom-connector&connectorName=Hyperanchor&connectorUrl=\(encoded(address))")!
    }
    private static let examples = ["What’s on my plate today?", "Move everything unfinished to tomorrow.", "Plan next week around my goals."]

    var body: some View {
        let connected = connections.connected
        ScrollView {
            VStack(spacing: 0) {
                SettingsGroup(first: true) { hero(connected) }

                SettingsFold(shown: !connected) {
                    SettingsGroup(title: "How to connect") {
                        StepRow(n: 1, title: "Press Add to Claude", hint: "Claude opens with Hyperanchor filled in. Press Add there.")
                        StepRow(n: 2, title: "Allow access", hint: "Sign in to Hyperanchor if asked, then press Allow.")
                        StepRow(n: 3, title: "Ask Claude", hint: "In any chat, in your own words.", last: true)
                    }
                }

                SettingsGroup(title: "Try asking") {
                    ForEach(Self.examples, id: \.self) { words in
                        Button {
                            openURL(URL(string: "https://claude.ai/new?q=\(Self.encoded(words))")!)
                        } label: {
                            SettingsGoRow(title: "“\(words)”", symbol: "arrow.up.right")
                        }
                        .buttonStyle(SettingsGoStyle(last: words == Self.examples.last))
                        .accessibilityLabel("Ask Claude: \(words)")
                        .accessibilityHint("Opens Claude")
                    }
                }

                SettingsFold(shown: connected || connections.failed) { connectedApps }

                SettingsGroup(title: "Connect by hand") {
                    CopyRow(title: "Address", text: Self.address, label: "Copy the address", id: "settings.copyConnector")
                    CopyRow(title: "Claude Code", text: Self.command, label: "Copy the command for Claude Code", id: "settings.copyCommand", last: true)
                }
                SettingsNote(text: "In Claude: Customize → Connectors → Add custom connector. In Cursor, VS Code and others, add it as a remote MCP server.")
            }
            .padding(.bottom, 24)
        }
        .settingsChrome("Claude")
        .task { await connections.load(model.session) }
        // Back from Claude (adding the connector there, say): asked again, so the page says so at once.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await connections.load(model.session) } }
        }
    }

    /// Whether it's connected, in two lines, and the one thing to do next beside them (under them where they don't fit).
    private func hero(_ connected: Bool) -> some View {
        let words = VStack(alignment: .leading, spacing: 2) {
            Text(connected ? "Hyperanchor is connected" : "Use Hyperanchor in Claude")
                .font(.token(Tokens.Typography.callout, weight: .semibold))
                .foregroundStyle(.ink)
            Text(connected ? "Ask Claude to plan your day, add tasks or say what’s left." : "Plan your day and add tasks from any chat.")
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink3)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) {
                words.frame(maxWidth: .infinity, alignment: .leading)
                heroButton(connected, fill: false).fixedSize()
            }
            VStack(alignment: .leading, spacing: 16) {
                words
                heroButton(connected, fill: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SettingsMetrics.inset)
    }

    private func heroButton(_ connected: Bool, fill: Bool) -> some View {
        Button { openURL(connected ? Self.newChat : Self.addToClaude) } label: {
            HStack(spacing: 6) {
                Text(connected ? "Open Claude" : "Add to Claude")
                Image(systemName: "arrow.up.right")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(PrimaryButtonStyle(fill: fill))
        // (one line, whole, at the largest text sizes too)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityHint("Opens Claude")
        .accessibilityIdentifier("settings.addToClaude")
    }

    private var connectedApps: some View {
        let apps = connections.list ?? []
        return SettingsGroup(title: "Connected apps") {
            ForEach(apps) { app in
                SettingsRow(title: app.name, hint: Self.hint(app), last: app.id == apps.last?.id && !connections.failed,
                            error: failed == app.id ? "Couldn’t disconnect. Check your connection and try again." : nil) {
                    Button(busy == app.id ? "Disconnecting…" : "Disconnect") { disconnect(app) }
                        .buttonStyle(OutlineButtonStyle())
                        .disabled(busy == app.id)
                        .accessibilityLabel("Disconnect \(app.name)")
                        .accessibilityIdentifier("settings.disconnect")
                }
                .transition(.opacity)
            }
            if connections.failed {
                SettingsRow(title: "Couldn’t check your connected apps.", last: true) {
                    Button(connections.checking ? "Checking…" : "Try again") { Task { await connections.load(model.session, byHand: true) } }
                        .buttonStyle(OutlineButtonStyle())
                        .disabled(connections.checking)
                        .accessibilityIdentifier("settings.connections.retry")
                }
            }
        }
    }

    private func disconnect(_ app: ConnectedApp) {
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
            } catch {
                withAnimation(Connections.change) { failed = app.id }
            }
        }
    }

    /// "Last used today at 9:41 AM", "Last used Dec 10" before; "Connected …" until it has been used.
    private static func hint(_ app: ConnectedApp) -> String {
        let used = app.usedAt.flatMap(date)
        guard let when = used ?? date(app.connectedAt) else { return "" }
        let style = Date.FormatStyle(locale: Locale(identifier: "en_US"))
        let stamp = Calendar.current.isDateInToday(when)
            ? "today at \(when.formatted(style.hour().minute()))"
            : when.formatted(style.month(.abbreviated).day())
        return used == nil ? "Connected \(stamp)" : "Last used \(stamp)"
    }

    private static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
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
        .accessibilityLabel("Step \(n): \(title). \(hint)")
    }
}

/// Something to paste elsewhere (an address, a command), on one line under its name, with Copy at the row's end (the
/// web's `CopyRow`).
private struct CopyRow: View {
    let title: String
    let text: String
    let label: String
    let id: String
    var last = false
    @State private var copied = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.token(SettingsMetrics.words))
                    .foregroundStyle(.ink)
                Text(verbatim: text)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title): \(text)")
            Button(action: copy) {
                // As wide in both words, so nothing beside it moves.
                Text("Copied").hidden().overlay { Text(copied ? "Copied" : "Copy") }
            }
            .buttonStyle(OutlineButtonStyle())
            .fixedSize()
            .sensoryFeedback(.success, trigger: copied) { _, now in now }
            .accessibilityLabel(copied ? "Copied" : label)
            .accessibilityIdentifier(id)
        }
        .settingsRowPlace(last: last)
        .accessibilityElement(children: .contain)
    }

    private func copy() {
        UIPasteboard.general.string = text
        copied = true
        UIAccessibility.post(notification: .announcement, argument: "Copied")
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
    }
}
