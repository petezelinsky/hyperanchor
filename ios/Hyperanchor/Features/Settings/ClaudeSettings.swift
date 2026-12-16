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

/// Claude, as the row before its page shows it: the spark that marks anything the AI does, in a small tile.
struct ClaudeTile: View {
    var body: some View {
        Image(systemName: Icon.agent)
            .font(.system(size: 16, weight: .light))
            .foregroundStyle(.ink)
            .frame(width: 36, height: 36)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.line2, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// Claude, one level down from Settings (`ClaudePage` in SettingsSheet.tsx): what connecting it gives (Hyperanchor and
/// Claude side by side, a dashed line between them until they're connected), Add to Claude (Claude's own dialog, with
/// Hyperanchor filled in), the three steps, things to ask, the apps connected now (each with Disconnect, which stops it
/// at once), the address to paste by hand, and the same connector in other apps (Claude Code's command; any app that
/// takes a remote MCP server).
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
    private static let newChat = URL(string: "https://claude.ai/new")!
    /// Claude's dialog for adding a connector, with Hyperanchor and its address filled in: one press of Add there.
    private static var addToClaude: URL {
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let encoded = address.addingPercentEncoding(withAllowedCharacters: unreserved) ?? address
        return URL(string: "https://claude.ai/customize/connectors?modal=add-custom-connector&connectorName=Hyperanchor&connectorUrl=\(encoded)")!
    }
    private static let examples = ["What’s on my plate today?", "Move everything unfinished to tomorrow.", "Plan next week around my goals."]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                if connections.list?.isEmpty == true { steps }

                SettingsBand(title: "Try asking")
                examples

                if connections.connected { connectedApps }

                SettingsBand(title: "Add it by hand")
                VStack(alignment: .leading, spacing: 0) {
                    note("In Claude, open Customize → Connectors, choose Add → Add custom connector, and paste this address.")
                    CopyLine(text: Self.address, label: "Connector address", id: "settings.copyConnector")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, margin)
                .padding(.top, 2)
                .padding(.bottom, 12)

                SettingsBand(title: "Other apps")
                VStack(alignment: .leading, spacing: 0) {
                    heading("Claude Code")
                    note("Run this in a terminal, then sign in when the browser opens.")
                    CopyLine(text: Self.command, label: "Command for Claude Code", mono: true, id: "settings.copyCommand")
                    heading("Cursor, VS Code and others")
                        .padding(.top, 18)
                    note("Add a remote MCP server with the address above. Sign-in opens in the browser.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, margin)
                .padding(.top, 2)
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

    private var hero: some View {
        let on = connections.connected
        return VStack(alignment: .leading, spacing: 0) {
            Bridge(connected: on)
            Text(on ? "Hyperanchor is connected to Claude" : "Use Hyperanchor in Claude")
                .font(.token(Tokens.Typography.title2, weight: .semibold))
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .padding(.top, 20)
            Text("Ask Claude to plan your day, add tasks or say what’s left. It works with your real tasks and goals.")
                .font(.token(Tokens.Typography.body))
                .foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            Group {
                if on {
                    Button { openURL(Self.newChat) } label: { outward("Open Claude") }
                        .buttonStyle(SecondaryButtonStyle())
                } else {
                    Button { openURL(Self.addToClaude) } label: { outward("Add to Claude") }
                        .buttonStyle(PrimaryButtonStyle(fill: false))
                }
            }
            .padding(.top, 20)
            .accessibilityHint("Opens Claude")
            .accessibilityIdentifier("settings.addToClaude")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, margin)
        .padding(.top, 24)
        .padding(.bottom, 24)
    }

    /// A button's words and the arrow that says it leaves the app.
    private func outward(_ title: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
            Image(systemName: "arrow.up.right")
                .font(.system(size: 13, weight: .medium))
                .accessibilityHidden(true)
        }
    }

    private var steps: some View {
        VStack(spacing: 0) {
            SettingsBand(title: "How to connect")
            StepRow(n: 1, title: "Press Add to Claude", hint: "Claude opens with Hyperanchor filled in. Press Add there.")
            StepRow(n: 2, title: "Allow access", hint: "Sign in to Hyperanchor if asked, then press Allow.")
            StepRow(n: 3, title: "Ask Claude", hint: "In any chat, in your own words.", last: true)
        }
        .transition(.opacity)
    }

    /// Things to ask, as a chat shows them; a long press copies one.
    private var examples: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Self.examples, id: \.self) { words in
                let bubble = UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 6, bottomTrailingRadius: 16, topTrailingRadius: 16, style: .continuous)
                Text(verbatim: "“\(words)”")
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.surface2, in: bubble)
                    .overlay(bubble.stroke(Color.line, lineWidth: 1))
                    .contentShape(.contextMenuPreview, bubble)
                    .contextMenu {
                        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = words }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, margin)
        .padding(.top, 2)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var connectedApps: some View {
        let apps = connections.list ?? []
        SettingsBand(title: "Connected apps")
        ForEach(apps) { app in
            SettingsRow(title: app.name, hint: Self.hint(app), last: app.id == apps.last?.id && !failed) {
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
                .padding(.vertical, 10)
        }
        note("Disconnect any time: the app loses access at once.")
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, margin)
            .padding(.top, 4)
            .padding(.bottom, 8)
    }

    private func heading(_ words: String) -> some View {
        Text(words)
            .font(.token(Tokens.Typography.body, weight: .medium))
            .foregroundStyle(.ink)
    }

    private func note(_ words: String) -> some View {
        Text(words)
            .font(.token(Tokens.Typography.caption))
            .foregroundStyle(.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 2)
    }

    private func disconnect(_ app: ConnectedApp) {
        busy = app.id
        failed = false
        Task {
            defer { busy = nil }
            do {
                try await model.session.backend.disconnect(id: app.id)
                withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { connections.remove(app.id) }
            } catch {
                failed = true
            }
        }
    }

    /// "Last used 9:41 AM" today, "Last used Dec 10" before; "Connected …" until it has been used.
    private static func hint(_ app: ConnectedApp) -> String {
        let used = app.usedAt.flatMap(date)
        guard let when = used ?? date(app.connectedAt) else { return "" }
        let stamp = Calendar.current.isDateInToday(when) ? when.formatted(date: .omitted, time: .shortened) : when.formatted(.dateTime.month(.abbreviated).day())
        return used == nil ? "Connected \(stamp)" : "Last used \(stamp)"
    }

    private static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }
}

/// Hyperanchor and Claude side by side (`Bridge` in SettingsSheet.tsx): the app's icon, Claude's spark, and between them
/// a dashed line while they aren't connected, a solid one with a tick once they are; the line draws itself across, then
/// the tick lands. Under Reduce Motion both simply fade in.
private struct Bridge: View {
    let connected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    @State private var ticked = false

    var body: some View {
        HStack(spacing: 8) {
            // The app's own icon, as on a home screen: white in dark mode too.
            Image("LaunchMark")
                .resizable()
                .scaledToFit()
                .frame(height: 22)
                .environment(\.colorScheme, .light)
                .frame(width: 48, height: 48)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.line2, lineWidth: 1))
            ZStack {
                if connected {
                    Rectangle()
                        .fill(.ink)
                        .frame(height: 1)
                        .scaleEffect(x: drawn ? 1 : 0.001, anchor: .leading)
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.onPrimary)
                        .frame(width: 20, height: 20)
                        .background(.primaryFill, in: Circle())
                        .scaleEffect(ticked ? 1 : 0.6)
                        .opacity(ticked ? 1 : 0)
                } else {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: 0.5))
                        p.addLine(to: CGPoint(x: 72, y: 0.5))
                    }
                    .stroke(Color.ink4, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .frame(width: 72, height: 1)
                }
            }
            .frame(width: 72, height: 20)
            Image(systemName: Icon.agent)
                .font(.system(size: 21, weight: .light))
                .foregroundStyle(.ink)
                .frame(width: 48, height: 48)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.line2, lineWidth: 1))
        }
        .accessibilityHidden(true)
        .onAppear(perform: draw)
        .onChange(of: connected) { draw() }
    }

    private func draw() {
        guard connected else {
            drawn = false
            ticked = false
            return
        }
        guard !drawn else { return }
        if reduceMotion {
            withAnimation(Motion.reduced) {
                drawn = true
                ticked = true
            }
            return
        }
        withAnimation(Motion.out(Tokens.Motion.data)) { drawn = true } completion: {
            withAnimation(.spring(duration: Tokens.Motion.base, bounce: 0.2)) { ticked = true }
        }
    }
}

/// One step of connecting: its number in a ring, what to do, and a line on it.
private struct StepRow: View {
    let n: Int
    let title: String
    let hint: String
    var last = false
    @Environment(\.settingsMargin) private var margin

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(verbatim: "\(n)")
                .font(.token(Tokens.Typography.caption, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.ink)
                .frame(width: 24, height: 24)
                .overlay(Circle().strokeBorder(.line2, lineWidth: 1))
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.token(Tokens.Typography.body, weight: .medium))
                    .foregroundStyle(.ink)
                Text(hint)
                    .font(.token(Tokens.Typography.caption))
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, margin)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(.line).frame(height: 1) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(n): \(title). \(hint)")
    }
}

/// A line of text to copy (an address, a command): on one line, selectable, with Copy beside it.
private struct CopyLine: View {
    let text: String
    let label: String
    var mono = false
    let id: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: text)
                .font(mono ? .system(size: 12, design: .monospaced) : .token(Tokens.Typography.footnote))
                .foregroundStyle(.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .background(Color.surface2, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous).strokeBorder(.line, lineWidth: 1))
                .accessibilityLabel("\(label): \(text)")
            Button(action: copy) {
                Text(copied ? "Copied" : "Copy").frame(minWidth: 56)
            }
            .buttonStyle(OutlineButtonStyle())
            .sensoryFeedback(.success, trigger: copied) { _, now in now }
            .accessibilityLabel(copied ? "Copied" : "Copy \(label.lowercased())")
            .accessibilityIdentifier(id)
        }
        .padding(.top, 10)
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
