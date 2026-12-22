/// What a chart is pointing at, and what points at it (the state of Pointed.tsx).
struct Pointing: Equatable {
    enum By { case finger, pointer }

    /// The mark pointed at. The last one stays, unseen, so its card leaves from its own place.
    private(set) var mark = 0
    private(set) var by: By?
    /// It came here from another mark, not from nowhere.
    private(set) var glides = false

    mutating func point(at mark: Int, by: By) {
        glides = self.by != nil
        self.mark = mark
        self.by = by
    }

    mutating func leave() { by = nil }

    /// A tap on a mark: true when it opens the mark. A click always does; a finger's first tap only shows what the mark
    /// holds. Where marks don't open (`opens`), a second tap puts the card away.
    mutating func tap(_ mark: Int, opens: Bool) -> Bool {
        if by == .pointer { return opens }
        guard by == .finger, self.mark == mark else {
            point(at: mark, by: .finger)
            return false
        }
        if !opens { leave() }
        return opens
    }
}
