import CoreGraphics

/// Where the Goals page puts things (`src/components/goals/grid.ts`). Wide (iPad): the goals in progress on one grid,
/// every card upright, whole and the same size, between the two edges of the page; the goals reached on a shelf under
/// it, a tile a goal, in the same columns. Narrow (iPhone): the cards a row to swipe, the tiles one above another.
enum GoalGrid {
    /// A card at full size: it keeps this shape and is scaled as a whole.
    static let cardWidth: CGFloat = 300
    static let cardHeight: CGFloat = 424
    /// On the grid no card is narrower than this: as many stand in a row as fit at this width or more.
    static let cardMin: CGFloat = 255
    /// From the edge of the page to the first card, from one card to the next, and above the first row.
    static let side: CGFloat = 16
    static let gap: CGFloat = 20
    static let top: CGFloat = 20
    /// Narrow: from one card to the next in the row, and at least this much of the next card in view.
    static let railGap: CGFloat = 12
    static let edge: CGFloat = 40
    /// Narrow: how many goals reached the shelf shows before Show all.
    static let phoneTiles = 3
    /// Narrower than this, the cards are a row to swipe (`WIDE` in GoalsView.tsx).
    static let wide: CGFloat = 560

    /// How many columns, how wide and tall a card is, and its size (1: full size).
    struct Grid: Equatable {
        let cols: Int
        let w: CGFloat
        let h: CGFloat
        let k: CGFloat
    }

    /// The grid across `span` (the page from edge to edge): the cards fill each row, up to their full size.
    static func grid(_ span: CGFloat) -> Grid {
        let room = max(0, span - 2 * side)
        let cols = max(1, Int(((room + gap) / (cardMin + gap)).rounded(.down)))
        let w = max(0, min(cardWidth, (room - CGFloat(cols - 1) * gap) / CGFloat(cols)))
        let k = w / cardWidth
        return Grid(cols: cols, w: w, h: cardHeight * k, k: k)
    }

    /// Narrow: a card's size in the row, full size unless the screen is too narrow to show the next card's edge beside it.
    static func railScale(_ width: CGFloat) -> CGFloat {
        max(0, min(1, (width - side - railGap - edge) / cardWidth))
    }

    enum Arrow: String, CaseIterable, Sendable {
        case left = "ArrowLeft", right = "ArrowRight", up = "ArrowUp", down = "ArrowDown"
    }

    /// Where an arrow key goes from `i`, counting the cards on the grid first and then the tiles on the shelf, both in
    /// rows of `cols`: ← and → to the one before or after, ↑ and ↓ to the one above or below, from the grid's last row
    /// down to the shelf and back up. Where there is nothing that way, it stays.
    static func step(_ i: Int, _ key: Arrow, cards: Int, tiles: Int, cols: Int) -> Int {
        let all = cards + tiles
        switch key {
        case .left: return max(0, i - 1)
        case .right: return min(all - 1, i + 1)
        case .down:
            if i < cards {
                // A row of cards below: the card under it, or the last one of that row if it is shorter.
                if i / cols < lastRow(cards, cols) { return min(i + cols, cards - 1) }
                return tiles > 0 ? cards + min(i % cols, min(cols, tiles) - 1) : i
            }
            let j = i - cards
            return j / cols < lastRow(tiles, cols) ? cards + min(j + cols, tiles - 1) : i
        case .up:
            if i >= cards {
                let j = i - cards
                if j >= cols { return i - cols }
                // Up from the shelf: the card above in the grid's last row, or that row's last card.
                let start = lastRow(cards, cols) * cols
                return cards > 0 ? start + min(j, cards - 1 - start) : i
            }
            return i >= cols ? i - cols : i
        }
    }

    /// The last row of `n` in rows of `cols` (JavaScript's `Math.floor((n - 1) / cols)`, -1 for none).
    private static func lastRow(_ n: Int, _ cols: Int) -> Int {
        Int((Double(n - 1) / Double(cols)).rounded(.down))
    }
}
