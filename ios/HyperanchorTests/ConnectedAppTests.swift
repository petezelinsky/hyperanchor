import XCTest
@testable import Hyperanchor

/// The apps connected through the connector, as Settings → Hyperanchor in Claude lists them (SettingsSheet.tsx).
@MainActor
final class ConnectedAppTests: XCTestCase {
    private func app(_ name: String, claude: Bool? = nil, connected: String = "2026-12-10T08:15:00.000Z", used: String? = nil) -> ConnectedApp {
        ConnectedApp(id: name, name: name, connectedAt: connected, usedAt: used, claude: claude)
    }

    func testOnlyClaudeItselfIsClaude() throws {
        let answer = """
        [{"id":"1","name":"Claude","connectedAt":"2026-12-10T08:15:00.000Z","usedAt":null,"claude":true},
         {"id":"2","name":"Claude Code","connectedAt":"2026-12-10T08:15:00.000Z","usedAt":null,"claude":false},
         {"id":"3","name":"Claude","connectedAt":"2026-12-10T08:15:00.000Z","usedAt":null},
         {"id":"4","name":"Cursor","connectedAt":"2026-12-10T08:15:00.000Z","usedAt":null}]
        """
        // The last two come from a server older than the app: the name says it.
        let apps = try JSONDecoder().decode([ConnectedApp].self, from: Data(answer.utf8))
        XCTAssertEqual(apps.map(\.isClaude), [true, false, true, false])
    }

    func testWhenAnAppWasUsedLast() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        // A device that writes 24 hours.
        let locale = Locale(identifier: "de_DE")
        let now = Date(timeIntervalSince1970: 1_797_951_600) // 22 December 2026, 15:00 UTC
        let said = { (app: ConnectedApp) in app.status(now: now, calendar: calendar, locale: locale) }
        XCTAssertEqual(said(app("Claude", used: "2026-12-22T14:41:00.000Z")), "Last used today at 14:41")
        XCTAssertEqual(said(app("Claude", used: "2026-12-10T09:41:00.000Z")), "Last used Dec 10")
        // Not used yet: when it was connected.
        XCTAssertEqual(said(app("Claude")), "Connected Dec 10")
        XCTAssertEqual(said(app("Claude", connected: "2026-12-22T12:15:00.000Z")), "Connected today at 12:15")
        // The first two minutes, whether or not it has been used.
        XCTAssertEqual(said(app("Claude", connected: "2026-12-22T14:59:10.000Z")), "Connected just now")
        XCTAssertEqual(said(app("Claude", connected: "2026-12-22T14:59:10Z", used: "2026-12-22T14:59:40.000Z")), "Connected just now")
        // A phone whose clock is a little behind the server's.
        XCTAssertEqual(said(app("Claude", connected: "2026-12-22T15:00:20.000Z")), "Connected just now")
        XCTAssertEqual(said(app("Claude", connected: "?")), "")
    }

    func testTheDemoConnectsAndDisconnects() async throws {
        let backend = DemoBackend(today: DayKey("2026-12-22")!, latency: .zero)
        let connections = Connections()
        // An account nothing is known of (the last answer is kept for each).
        let account = UUID().uuidString
        XCTAssertNil(connections.list)
        await connections.load(backend, account: account)
        XCTAssertEqual(connections.list, [])
        XCTAssertFalse(connections.inClaude)

        await backend.setConnected(["claude", "code", "cursor"])
        await connections.load(backend, account: account)
        XCTAssertEqual(connections.list?.map(\.name), ["Claude", "Claude Code", "Cursor"])
        XCTAssertTrue(connections.inClaude)

        // Without Claude itself the row on Settings' first page says nothing, whatever else is connected.
        try await backend.disconnect(id: "claude")
        connections.remove("claude")
        XCTAssertFalse(connections.inClaude)
        await connections.load(backend, account: account)
        XCTAssertEqual(connections.list?.map(\.name), ["Claude Code", "Cursor"])
    }

    /// Settings opened again shows what was said last time, until the server has answered; another account never does.
    func testTheLastAnswerIsThereAtOnce() async {
        let backend = DemoBackend(today: DayKey("2026-12-22")!, latency: .zero)
        let account = UUID().uuidString
        await backend.setConnected(["claude"])
        await Connections().load(backend, account: account)

        await backend.setOffline(true)
        let again = Connections()
        await again.load(backend, account: account)
        XCTAssertTrue(again.inClaude)
        XCTAssertTrue(again.failed)

        let other = Connections()
        await other.load(backend, account: UUID().uuidString)
        XCTAssertNil(other.list)
    }
}
