import SwiftUI
import UIKit

/// The apps connected through Hyperanchor's connector (`/mcp`), Claude for one (`useConnections` in SettingsSheet.tsx):
/// asked when Settings opens and again when the app comes back to the front (from adding it in Claude, say), shared by
/// the row on Settings' first page ("Connected") and the Claude page under it. nil until the server has answered; an ask
/// that fails keeps what was there.
@MainActor
@Observable
final class Connections {
    private(set) var list: [ConnectedApp]?
    /// Whether Claude itself has Hyperanchor. Claude Code, Cursor and others are only in the list of connected apps.
    var inClaude: Bool { (list ?? []).contains(where: \.isClaude) }

    func load(_ backend: Backend) async {
        if let fresh = try? await backend.connections() { list = fresh } else if list == nil { list = [] }
    }

    func remove(_ id: String) {
        list?.removeAll { $0.id == id }
    }
}

/// Claude, one level down from Settings (`ClaudePage` in SettingsSheet.tsx), in words only: whether Hyperanchor is in
/// Claude, with Open Claude (or Add to Claude, Claude's own dialog with Hyperanchor filled in, and the three steps while
/// nothing is connected), things to ask (each opens a new chat with it once Claude is connected), the apps connected now
/// (each with Disconnect, which stops it at once), and the address to connect by hand. Claude Code's command is on the web
/// only: there's no terminal here to paste it into.
struct ClaudeSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Connections.self) private var connections
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsWide) private var wide
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var busy: String?
    @State private var failed = false

    private static let address = AppConfig.apiBaseURL.appending(path: "mcp").absoluteString
    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    private static func encoded(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? s }
    private static let newChat = URL(string: "https://claude.ai/new")!
    /// Claude's dialog for adding a connector, with Hyperanchor and its address filled in: one press of Add there.
    private static var addToClaude: URL {
        URL(string: "https://claude.ai/customize/connectors?modal=add-custom-connector&connectorName=Hyperanchor&connectorUrl=\(encoded(address))")!
    }
    private static let examples = ["What’s on my plate today?", "Move everything unfinished to tomorrow.", "Plan next week around my goals."]

    var body: some View {
        let inClaude = connections.inClaude
        ScrollView {
            VStack(spacing: 0) {
                hero(inClaude)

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
                    AskRow(words: words, last: words == Self.examples.last,
                           chat: inClaude ? URL(string: "https://claude.ai/new?q=\(Self.encoded(words))") : nil)
                }

                if let apps = connections.list, !apps.isEmpty { connected(apps).transition(.opacity) }

                SettingsBand(title: "Connect by hand")
                AddressRow(address: Self.address)
                // (an arrow stays with the word before it)
                SettingsNote(text: "Paste it in Claude: Customize\u{00A0}→ Connectors\u{00A0}→ Add\u{00A0}→ Add custom connector.")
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
        .onChange(of: connections.list) { before, now in announce(from: before, to: now) }
    }

    /// Whether Hyperanchor is in Claude, in two lines, and the one thing to do next: under them, across the page, on
    /// iPhone; at the end of the line in the iPad's window. The page's one black button is what is left to do (Add to
    /// Claude); once that's done, Open Claude is as quiet as the rest.
    private func hero(_ inClaude: Bool) -> some View {
        let words = VStack(alignment: .leading, spacing: wide ? 2 : 4) {
            Text(inClaude ? "Hyperanchor is connected to Claude" : "Use Hyperanchor in Claude")
                .type(wide ? Tokens.Typography.callout : Tokens.Typography.title2, weight: .semibold)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            Text(inClaude ? "Ask Claude to plan your day, add tasks or say what’s left." : "Plan your day and add tasks from a chat.")
                .font(.token(wide ? Tokens.Typography.footnote : Tokens.Typography.body))
                .foregroundStyle(.ink3)
        }
        .fixedSize(horizontal: false, vertical: true)
        let press = Button { openURL(inClaude ? Self.newChat : Self.addToClaude) } label: {
            HStack(spacing: 6) {
                Text(inClaude ? "Open Claude" : "Add to Claude")
                Image(systemName: "arrow.up.right")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHint("Opens Claude")
        .accessibilityIdentifier("settings.addToClaude")
        let button = Group {
            if inClaude {
                press.buttonStyle(SecondaryButtonStyle(fill: !wide))
            } else {
                press.buttonStyle(PrimaryButtonStyle(fill: !wide))
            }
        }
        let beside = wide && !typeSize.isAccessibilitySize
        let layout = beside ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
        return layout {
            words.frame(maxWidth: .infinity, alignment: .leading)
            button.fixedSize(horizontal: wide, vertical: false)
        }
        .frame(minHeight: beside ? 64 : nil)
        .padding(.horizontal, margin)
        .padding(.top, wide ? 4 : 6)
        .padding(.bottom, wide ? 6 : 0)
    }

    private func connected(_ apps: [ConnectedApp]) -> some View {
        VStack(spacing: 0) {
            SettingsBand(title: "Connected apps")
            ForEach(apps) { app in
                SettingsRow(title: app.name, hint: app.status(), last: app.id == apps.last?.id) {
                    Button("Disconnect") { disconnect(app) }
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
        guard busy == nil else { return }
        busy = app.id
        failed = false
        Task {
            defer { busy = nil }
            do {
                try await model.session.backend.disconnect(id: app.id)
                connections.remove(app.id)
            } catch APIError.unauthorized {
                model.sessionEnded()
            } catch {
                failed = true
            }
        }
    }

    /// An app that goes, and Claude that comes (added in Claude, meanwhile), are said to VoiceOver, not only shown.
    private func announce(from before: [ConnectedApp]?, to now: [ConnectedApp]?) {
        guard let before, let now else { return }
        if now.contains(where: \.isClaude), !before.contains(where: \.isClaude) {
            AccessibilityNotification.Announcement("Claude connected").post()
        } else if let gone = before.first(where: { app in !now.contains { $0.id == app.id } }) {
            AccessibilityNotification.Announcement("\(gone.name) disconnected").post()
        }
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
                .frame(minWidth: 14, alignment: .leading)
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
        .overlay(alignment: .bottom) { if !last { SettingsLine() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(n): \(title). \(hint)")
    }
}

/// Something to ask Claude: once it has Hyperanchor (`chat`), a tap opens a new chat with these words; until then they are
/// just words.
private struct AskRow: View {
    let words: String
    let last: Bool
    let chat: URL?
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsRowHeight) private var height
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let chat {
            Button { openURL(chat) } label: {
                HStack(spacing: 12) {
                    text
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.ink3)
                }
                .padding(.horizontal, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(SettingsGoStyle(last: last))
            .accessibilityLabel("Ask Claude: \(words)")
            .accessibilityHint("Opens Claude")
        } else {
            text
                .padding(.horizontal, margin)
                .overlay(alignment: .bottom) { if !last { SettingsLine() } }
        }
    }

    private var text: some View {
        Text("“\(words)”")
            .font(.token(Tokens.Typography.body))
            .foregroundStyle(.ink2)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
            .frame(minHeight: height)
    }
}

/// The connector's address to paste elsewhere, whole on one line, with Copy at its end (under it at the largest text
/// sizes).
private struct AddressRow: View {
    let address: String
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsRowHeight) private var height
    @Environment(\.dynamicTypeSize) private var typeSize
    /// When it was copied, while the button still says so.
    @State private var copied: Date?

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(verbatim: address)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Address: \(address)")
            Button(action: copy) {
                Swap(on: copied != nil) { Text("Copy") } now: { Text("Copied") }
            }
            .buttonStyle(OutlineButtonStyle())
            .sensoryFeedback(.success, trigger: copied) { _, now in now != nil }
            .accessibilityLabel(copied == nil ? "Copy the address" : "Copied")
            .accessibilityIdentifier("settings.copyConnector")
        }
        .padding(.vertical, 6)
        .frame(minHeight: height)
        .padding(.horizontal, margin)
        .accessibilityElement(children: .contain)
        .task(id: copied) {
            // "Copied" for a moment, then the button is itself again.
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { copied = nil }
        }
    }

    private func copy() {
        UIPasteboard.general.string = address
        copied = .now
        AccessibilityNotification.Announcement("Copied").post()
    }
}
