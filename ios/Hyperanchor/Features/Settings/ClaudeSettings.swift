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
/// connected, with Open Claude (or Add to Claude, Claude's own dialog with Hyperanchor filled in, and the three steps);
/// things to ask, each opening a new chat with it; the apps connected now, each with Disconnect, which stops it at once;
/// and the address to connect by hand (on iPad also Claude Code's command, for the computer beside it).
struct ClaudeSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Connections.self) private var connections
    @Environment(\.settingsMargin) private var margin
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var busy: String?
    @State private var failed = false
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    private static let address = AppConfig.apiBaseURL.appending(path: "mcp").absoluteString
    private static let command = "claude mcp add --transport http hyperanchor \(address)"
    private static let newChat = URL(string: "https://claude.ai/new")!
    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    /// Claude's dialog for adding a connector, with Hyperanchor and its address filled in: one press of Add there.
    private static var addToClaude: URL {
        let encoded = address.addingPercentEncoding(withAllowedCharacters: unreserved) ?? address
        return URL(string: "https://claude.ai/customize/connectors?modal=add-custom-connector&connectorName=Hyperanchor&connectorUrl=\(encoded)")!
    }
    private static let questions = ["What’s on my plate today?", "Move everything unfinished to tomorrow.", "Plan next week around my goals."]
    private static let howTo = [
        ("Press Add to Claude", "Claude opens with Hyperanchor filled in. Press Add there."),
        ("Allow access", "Sign in to Hyperanchor if asked, then press Allow."),
        ("Ask Claude", "In any chat, in your own words."),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                head
                if connections.list?.isEmpty == true { steps }

                SettingsGroup(label: "Try asking") {
                    ForEach(Array(Self.questions.enumerated()), id: \.offset) { i, words in
                        Button {
                            openURL(Self.ask(words))
                        } label: {
                            HStack(spacing: 16) {
                                Text(verbatim: "“\(words)”")
                                    .font(.token(Tokens.Typography.body))
                                    .foregroundStyle(.ink2)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.ink3)
                                    .accessibilityHidden(true)
                            }
                        }
                        .buttonStyle(SettingsGoStyle(sep: i > 0))
                        .contextMenu {
                            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = words }
                        }
                        .accessibilityLabel("Ask Claude: \(words)")
                    }
                }

                if connections.connected { connectedApps }

                SettingsGroup(label: "Connect by hand") {
                    if isPad {
                        CopyRow(title: "Address", text: Self.address, label: "Copy the address", id: "settings.copyConnector")
                        CopyRow(title: "Claude Code", text: Self.command, label: "Copy the command for Claude Code", id: "settings.copyCommand", sep: true)
                        SettingsNote(text: "In Claude: Customize → Connectors → Add custom connector. In Cursor, VS Code and others, add it as a remote MCP server.")
                            .padding(.top, 6)
                    } else {
                        CopyRow(title: nil, text: Self.address, label: "Copy the address", id: "settings.copyConnector")
                        SettingsNote(text: "In Claude: Customize → Connectors → Add custom connector, then paste this address.")
                            .padding(.top, 6)
                    }
                }
            }
            .padding(.horizontal, margin)
            .padding(.bottom, 24)
            .animation(Motion.choose(Motion.settle, reduceMotion: reduceMotion), value: connections.list)
        }
        .settingsChrome("Claude")
        .task { await connections.load(model.session.backend) }
        // Back from Claude (adding the connector there, say): asked again, so the page says so at once.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await connections.load(model.session.backend) } }
        }
    }

    /// Whether Hyperanchor is connected, and the way into Claude: beside the words on iPad, under them on iPhone.
    @ViewBuilder
    private var head: some View {
        if isPad {
            HStack(spacing: 24) {
                headWords.frame(maxWidth: .infinity, alignment: .leading)
                openButton.buttonStyle(CompactPrimaryStyle())
            }
            .frame(minHeight: 64)
            .padding(.top, 4)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                headWords
                openButton.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.top, 12)
        }
    }

    private var headWords: some View {
        let on = connections.connected
        return VStack(alignment: .leading, spacing: 2) {
            Text(on ? "Hyperanchor is connected" : "Use Hyperanchor in Claude")
                .font(.token(Tokens.Typography.callout, weight: .semibold))
                .foregroundStyle(.ink)
            Text(on ? "Ask Claude to plan your day, add tasks or say what’s left." : "Plan your day and add tasks from any chat.")
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink3)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    /// Open Claude once connected; Add to Claude before. Either leaves the app, as the arrow says.
    private var openButton: some View {
        let on = connections.connected
        return Button {
            openURL(on ? Self.newChat : Self.addToClaude)
        } label: {
            HStack(spacing: 6) {
                Text(on ? "Open Claude" : "Add to Claude")
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHint("Opens Claude")
        .accessibilityIdentifier("settings.addToClaude")
    }

    private var steps: some View {
        SettingsGroup(label: "How to connect") {
            ForEach(Array(Self.howTo.enumerated()), id: \.offset) { i, step in
                HStack(alignment: .top, spacing: 12) {
                    Text(verbatim: "\(i + 1)")
                        .font(.token(Tokens.Typography.body, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                        .frame(width: 16, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.0)
                            .font(.token(Tokens.Typography.body, weight: .medium))
                            .foregroundStyle(.ink)
                        Text(step.1)
                            .font(.token(Tokens.Typography.footnote))
                            .foregroundStyle(.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 10)
                .frame(minHeight: 62, alignment: .top)
                .overlay(alignment: .top) {
                    if i > 0 { Rectangle().fill(.line).frame(height: 1) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(i + 1): \(step.0). \(step.1)")
            }
        }
        .transition(.opacity)
    }

    @ViewBuilder
    private var connectedApps: some View {
        let apps = connections.list ?? []
        SettingsGroup(label: "Connected apps") {
            ForEach(Array(apps.enumerated()), id: \.element.id) { i, app in
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name)
                            .font(.token(Tokens.Typography.body, weight: .medium))
                            .foregroundStyle(.ink)
                        Text(Self.hint(app))
                            .font(.token(Tokens.Typography.footnote))
                            .foregroundStyle(.ink3)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(busy == app.id ? "Disconnecting…" : "Disconnect") { disconnect(app) }
                        .buttonStyle(OutlineButtonStyle())
                        .disabled(busy == app.id)
                        .accessibilityLabel("Disconnect \(app.name)")
                        .accessibilityIdentifier("settings.disconnect")
                }
                .padding(.vertical, 10)
                .frame(minHeight: 62)
                .overlay(alignment: .top) {
                    if i > 0 { Rectangle().fill(.line).frame(height: 1) }
                }
            }
            if failed {
                SettingsError(text: "Couldn’t disconnect. Check your connection and try again.")
                    .padding(.top, 4)
            }
        }
        .transition(.opacity)
    }

    private func disconnect(_ app: ConnectedApp) {
        busy = app.id
        failed = false
        Task {
            defer { busy = nil }
            do {
                try await model.session.backend.disconnect(id: app.id)
                gone(app)
            } catch let error as APIError where error.status == 404 {
                // Already gone (disconnected elsewhere): that counts as done.
                gone(app)
            } catch {
                failed = true
            }
        }
    }

    private func gone(_ app: ConnectedApp) {
        withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { connections.remove(app.id) }
    }

    /// A new chat in Claude with the question filled in.
    private static func ask(_ words: String) -> URL {
        let encoded = words.addingPercentEncoding(withAllowedCharacters: unreserved) ?? words
        return URL(string: "https://claude.ai/new?q=\(encoded)") ?? newChat
    }

    /// "Last used today at 9:12 AM", "Connected Dec 2".
    private static func hint(_ app: ConnectedApp) -> String {
        if let used = app.usedAt.flatMap(date) { return "Last used \(when(used))" }
        if let connected = date(app.connectedAt) { return "Connected \(when(connected))" }
        return ""
    }

    /// "today at 9:12 AM", else the day: "Dec 2".
    private static func when(_ moment: Date) -> String {
        guard Calendar.current.isDateInToday(moment) else { return Dates.short(DayKey(moment)) }
        return "today at \(moment.formatted(.dateTime.hour().minute().locale(Locale(identifier: "en_US"))))"
    }

    private static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }
}

/// The web's small primary button (32 pt, black in light, near-white in dark): Open Claude beside the words on iPad.
private struct CompactPrimaryStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.token(Tokens.Typography.footnote, weight: .semibold))
            .foregroundStyle(.onPrimary)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(.primaryFill, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Something to paste elsewhere (an address, a command) on one line, with Copy at its end (`CopyRow` in
/// SettingsSheet.tsx). The text can be selected too.
private struct CopyRow: View {
    let title: String?
    let text: String
    /// What Copy says to VoiceOver ("Copy the address").
    let label: String
    let id: String
    var sep = false
    @Environment(\.settingsRowHeight) private var height
    @State private var copied = false

    var body: some View {
        HStack(spacing: 16) {
            if let title {
                Text(title)
                    .font(.token(Tokens.Typography.body, weight: .medium))
                    .foregroundStyle(.ink)
                    .lineLimit(1)
                    .frame(width: 104, alignment: .leading)
            }
            Text(verbatim: text)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.ink2)
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(title.map { "\($0): \(text)" } ?? text)
            Button(action: copy) {
                Text(copied ? "Copied" : "Copy")
            }
            .buttonStyle(OutlineButtonStyle())
            .sensoryFeedback(.success, trigger: copied) { _, now in now }
            .accessibilityLabel(copied ? "Copied" : label)
            .accessibilityIdentifier(id)
        }
        .padding(.vertical, 6)
        .frame(minHeight: height)
        .overlay(alignment: .top) {
            if sep { Rectangle().fill(.line).frame(height: 1) }
        }
    }

    private func copy() {
        UIPasteboard.general.string = text
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
    }
}
