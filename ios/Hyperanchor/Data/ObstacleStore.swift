import Foundation

/// The obstacles Claude sees on the way to the goals, for the Roadmap (`useObstacles` in
/// src/components/roadmap/useObstacles.ts). They are read once there are goals to read them for (`read`: the server has
/// Claude, the person allowed it and didn't turn obstacles off, the goals are loaded). While the Roadmap is open and the
/// goals are saved (`look`), the server is also asked to look again at goals that are new or changed; it decides which
/// need it and pays for it from its own small budget. An obstacle that isn't the person's can be taken off (`remove`)
/// and put back (`restore`); the next look is told. What the plan itself says is in the way is waved away on this device
/// only (`waved`). Problems stay quiet: the Roadmap simply shows what there is.
@MainActor
@Observable
final class ObstacleStore {
    private(set) var list: [Obstacle] = []
    /// Taken off here. A list that was on its way from the server before the removal got there doesn't bring them back.
    private(set) var off: Set<String> = []

    /// What the plan itself said was in the way (`RoadmapHurdle`) and the person waved away, by its id, the latest last. The
    /// server doesn't know of these.
    private(set) var waved: [String]

    /// What the Roadmap shows.
    var obstacles: [Obstacle] { off.isEmpty ? list : list.filter { !off.contains($0.id) } }

    /// After a try that found the service away or today's budget for looks used up, the next waits this long.
    private static let pause: TimeInterval = 5 * 60
    /// Goals just changed are looked at once they have settled: a date moved and put back with Undo is no change at all, and
    /// what is in the way doesn't change under one's hands.
    private static let settle: TimeInterval = 9
    /// The most of what was waved away that is remembered.
    private static let kept = 80
    /// A look covers one goal (the server says when more wait): at most this many in a row.
    private static let rounds = 12

    @ObservationIgnored private let backend: Backend
    /// Where what was waved away is kept, for each account; nil: only in memory (the demo, whose goals are too).
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let key: String
    @ObservationIgnored private var want = (read: false, look: false, key: "", today: DayKey.today())
    /// When the goals' words or dates last changed.
    @ObservationIgnored private var changed = Date.distantPast
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var pausedUntil = Date.distantPast
    @ObservationIgnored private var wasRead = false
    @ObservationIgnored private var asked = ""
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// What is said about one obstacle reaches the server in the order it was said.
    @ObservationIgnored private var told: [String: Task<Void, Never>] = [:]

    init(backend: Backend, account: String, defaults: UserDefaults?) {
        self.backend = backend
        self.defaults = defaults
        key = "notObstacles:\(account)"
        waved = defaults?.stringArray(forKey: key) ?? []
    }

    /// What a look is about: the open goals' words and dates. When it changes, Claude may need to look again.
    private static func print(_ goals: [Goal]) -> String {
        goals.filter { !$0.reached }
            .map { [$0.id, $0.title, $0.notes, $0.due?.description ?? "", $0.dueKind?.rawValue ?? ""].joined(separator: "\u{1f}") }
            .sorted()
            .joined(separator: "\u{1e}")
    }

    /// What the Roadmap wants now: whether to read, whether to look, about which goals and on which day.
    func update(read: Bool, look: Bool, goals: [Goal], today: DayKey) {
        let key = "\(Self.print(goals))|\(today)"
        guard read != want.read || look != want.look || key != want.key else { return }
        // (Goals that have only just been loaded aren't a change.)
        if key != want.key, wasRead { changed = .now }
        want = (read, look, key, today)
        timer?.cancel()
        guard read else { return }
        let wait = wasRead ? max(0.9, changed.addingTimeInterval(Self.settle).timeIntervalSinceNow) : 0
        timer = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            await self?.run()
        }
    }

    /// Everything was erased: there is nothing to be in the way of. (A look on its way has no say any more.)
    func reset() {
        epoch += 1
        timer?.cancel()
        list = []
        off = []
        asked = ""
        wave([])
    }

    private func wave(_ ids: [String]) {
        waved = Array(ids.suffix(Self.kept))
        if waved.isEmpty { defaults?.removeObject(forKey: key) } else { defaults?.set(waved, forKey: key) }
    }

    private func run() async {
        let started = epoch
        if busy {
            again = true
            return
        }
        let w = want
        guard w.read, !wasRead || (w.look && asked != w.key) else { return }
        busy = true
        defer {
            busy = false
            if again {
                again = false
                Task { await self.run() }
            }
        }
        // What there is, at once (cheap), before asking for a new look.
        if !wasRead {
            guard let found = try? await backend.fetchObstacles(), started == epoch else { return }
            list = found
            wasRead = true
        }
        guard want.look, Date() >= pausedUntil else { return }
        do {
            for _ in 0..<Self.rounds {
                let answer: (obstacles: [Obstacle], more: Bool)
                do {
                    answer = try await backend.lookForObstacles(today: w.today)
                } catch AIFailure.refused {
                    // Claude wouldn't look at this goal (it waits until its words change): the others still get their look.
                    continue
                }
                guard started == epoch else { return }
                list = answer.obstacles
                if !answer.more { break }
                // The Roadmap was left with goals still waiting: they are looked at when it opens again.
                if !want.look { return }
            }
            asked = w.key
        } catch AIFailure.limit, AIFailure.busy, AIFailure.offline {
            // No network, the service away, or today's budget for looks used up: a while later.
            pausedUntil = Date().addingTimeInterval(Self.pause)
        } catch {
            // Anything else (refused, failed, not allowed) waits until the goals change.
            asked = w.key
        }
    }

    private func tell(_ id: String, removed: Bool) async throws {
        let before = told[id]
        let sent = Task<Result<Void, Error>, Never> { [backend] in
            await before?.value
            do {
                try await backend.setObstacleRemoved(id: id, removed: removed)
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        let last = Task<Void, Never> { _ = await sent.value }
        told[id] = last
        let result = await sent.value
        if told[id] == last { told[id] = nil }
        try result.get()
    }

    /// Takes an obstacle off the Roadmap: gone at once here, then on the server. False when the server couldn't be told
    /// (it is back on the line then).
    func remove(_ h: RoadmapHurdle) async -> Bool {
        guard let o = h.seen else {
            wave(waved.filter { $0 != h.id } + [h.id])
            return true
        }
        off.insert(o.id)
        do {
            try await tell(o.id, removed: true)
            return true
        } catch APIError.server(404, _) {
            // Gone on the server already (a new look replaced it, or its goal went): nothing to put back.
            return true
        } catch {
            off.remove(o.id)
            return false
        }
    }

    /// Puts back an obstacle that was taken off (Undo).
    func restore(_ h: RoadmapHurdle) async {
        guard let o = h.seen else { return wave(waved.filter { $0 != h.id }) }
        // The server doesn't have it any more, or can't be reached: it stays off.
        guard (try? await tell(o.id, removed: false)) != nil else { return }
        // (A list read in between came without it.)
        if !list.contains(where: { $0.id == o.id }) {
            list = (list + [o]).sorted { $0.day != $1.day ? $0.day < $1.day : $0.id < $1.id }
        }
        off.remove(o.id)
    }
}
