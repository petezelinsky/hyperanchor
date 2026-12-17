import SwiftUI
import UIKit

/// The apps connected through Hyperanchor's connector (`/mcp`), Claude for one (`useConnections` in SettingsSheet.tsx):
/// asked when Settings opens and again when the app comes back to the front (from adding it in Claude, say), shared by
/// the row on Settings' first page ("Connected") and the Claude page under it. nil until the server has answered.
@MainActor
@Observable
final class Connections {
    private(set) var list: [ConnectedApp]?
    var connected: Bool { !(list ?? []).isEmpty }

    func load(_ backend: Backend) async {
        if let fresh = try? await backend.connections() { list = fresh } else if list == nil { list = [] }
    }

    func remove(_ id: String) {
        list?.removeAll { $0.id == id }
    }
}

/// Claude, one level down from Settings (`ClaudePage` in SettingsSheet.tsx), in words only: whether Hyperanchor is
/// connected, with Open Claude (or Add to Claude, Claude's own dialog with Hyperanchor filled in, and the three steps),
/// things to ask (each opens a new chat with it), the apps connected now (each with Disconnect, which stops it at once),
/// and the address and Claude Code's command to connect by hand.
struct ClaudeSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Connections.self) private var connections
    @Environment(\.settingsMargin) private var margin
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var busy: String?
    @State private var failed = false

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
                hero(connected)

                if connections.list?.isEmpty == true {
                    VStack(spacing: 0) {
                        SettingsBand(title: "How to connect")
                        StepRow(n: 1, title: "Press Add to Claude", hint: "Claude opens with Hyperanchor filled in. Press Add there.")
                        StepRow(n: 2, title: "Allow access", hint: "Sign in to Hyperanchor if asked, then press Allow.")
                        StepRow(n: 3, title: "Ask Claude", hint: "In any chat, in your own words.", last: true)
                    }
                    .transition(.opacity)
                }

                SettingsBand(title: "Try asking")
                ForEach(Self.examples, id: \.self) { words in
                    let last = words == Self.examples.last
                    Button {
                        openURL(URL(string: "https://claude.ai/new?q=\(Self.encoded(words))")!)
                    } label: {
                        SettingsGoRow(title: "“\(words)”", tone: .ink2, weight: .regular, symbol: "arrow.up.right", last: last)
                    }
                    .buttonStyle(SettingsGoStyle(last: last))
                    .accessibilityLabel("Ask Claude: \(words)")
                    .accessibilityHint("Opens Claude")
                }

                if connected { connectedApps.transition(.opacity) }

                SettingsBand(title: "Connect by hand")
                CopyRow(title: "Address", text: Self.address, label: "Copy the address", id: "settings.copyConnector")
                CopyRow(title: "Claude Code", text: Self.command, label: "Copy the command for Claude Code", id: "settings.copyCommand", last: true)
                Text("In Claude: Customize → Connectors → Add custom connector. In Cursor, VS Code and others, add it as a remote MCP server.")
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, margin)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
            }
            .animation(Motion.choose(Motion.settle, reduceMotion: reduceMotion), value: connections.list)
        }
        .settingsChrome("Claude")
        .task { await connections.load(model.session.backend) }
        // Back from Claude (adding the connector there, say): asked again, so the page says so at once.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await connections.load(model.session.backend) } }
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
        let button = Button { openURL(connected ? Self.newChat : Self.addToClaude) } label: {
            HStack(spacing: 6) {
                Text(connected ? "Open Claude" : "Add to Claude")
                Image(systemName: "arrow.up.right")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(PrimaryButtonStyle(height: 44, fill: false))
        .fixedSize()
        .accessibilityHint("Opens Claude")
        .accessibilityIdentifier("settings.addToClaude")
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) {
                words.frame(maxWidth: .infinity, alignment: .leading)
                button
            }
            VStack(alignment: .leading, spacing: 14) {
                words
                button
            }
        }
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .padding(.horizontal, margin)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var connectedApps: some View {
        let apps = connections.list ?? []
        VStack(spacing: 0) {
            SettingsBand(title: "Connected apps")
            ForEach(apps) { app in
                SettingsRow(title: app.name, hint: Self.hint(app), last: app.id == apps.last?.id) {
                    Button(busy == app.id ? "Disconnecting…" : "Disconnect") { disconnect(app) }
                        .buttonStyle(OutlineButtonStyle())
                        .disabled(busy == app.id)
                        .accessibilityLabel("Disconnect \(app.name)")
                        .accessibilityIdentifier("settings.disconnect")
                }
            }
            if failed {
                Text("Couldn’t disconnect. Check your connection and try again.")
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.redInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, margin)
                    .padding(.vertical, 6)
            }
        }
    }

    private func disconnect(_ app: ConnectedApp) {
        busy = app.id
        failed = false
        Task {
            defer { busy = nil }
            do {
                try await model.session.backend.disconnect(id: app.id)
                withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { connections.remove(app.id) }
            } catch APIError.server(status: 404, _) {
                // Already gone (disconnected elsewhere) counts as done.
                withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { connections.remove(app.id) }
            } catch {
                failed = true
            }
        }
    }

    /// "Last used today at 9:41 AM", "Last used Dec 10" before; "Connected …" until it has been used.
    private static func hint(_ app: ConnectedApp) -> String {
        let used = app.usedAt.flatMap(date)
        guard let when = used ?? date(app.connectedAt) else { return "" }
        let stamp = Calendar.current.isDateInToday(when) ? "today at \(when.formatted(date: .omitted, time: .shortened))" : when.formatted(.dateTime.month(.abbreviated).day())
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
    @Environment(\.settingsMargin) private var margin

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: "\(n)")
                .font(.token(Tokens.Typography.body, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.ink3)
                .frame(width: 16, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.token(Tokens.Typography.body, weight: .medium))
                    .foregroundStyle(.ink)
                Text(hint)
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
        .frame(minHeight: 62)
        .padding(.horizontal, margin)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(.line).frame(height: 1).padding(.horizontal, margin) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(n): \(title). \(hint)")
    }
}

/// Something to paste elsewhere (an address, a command), on one line with Copy at its end (the web's `CopyRow`).
private struct CopyRow: View {
    let title: String
    let text: String
    let label: String
    let id: String
    var last = false
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsRowHeight) private var height
    @State private var copied = false

    var body: some View {
        HStack(spacing: 16) {
            Text(title)
                .font(.token(Tokens.Typography.body, weight: .medium))
                .foregroundStyle(.ink)
                .fixedSize()
                .frame(minWidth: margin > 16 ? 104 : nil, alignment: .leading)
            Text(verbatim: text)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(.ink2)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("\(title): \(text)")
            Button(action: copy) {
                Text(copied ? "Copied" : "Copy").frame(minWidth: 44)
            }
            .buttonStyle(OutlineButtonStyle())
            .sensoryFeedback(.success, trigger: copied) { _, now in now }
            .accessibilityLabel(copied ? "Copied" : label)
            .accessibilityIdentifier(id)
        }
        .padding(.vertical, 6)
        .frame(minHeight: height)
        .padding(.horizontal, margin)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(.line).frame(height: 1).padding(.horizontal, margin) }
        }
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
