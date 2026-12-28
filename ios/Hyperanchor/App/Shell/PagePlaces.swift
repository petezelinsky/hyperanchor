import Foundation
import Observation

/// iPhone: a page opened from the row at the screen's foot is as it was left: as far down, with the same unfolded. Opened any
/// other way (a goal's name, a day of the month, what was said, the widget) it begins where it always does, and so does one
/// with something else on it by then: another day, the next week's numbers.
@MainActor
@Observable
final class PagePlaces {
    /// What is scrolled on a page.
    enum List: Hashable {
        /// The page itself (the Roadmap: its road).
        case page(Router.Tab)
        /// Goals' row of cards.
        case cards

        var page: Router.Page {
            switch self {
            case .page(let tab): tab.page
            case .cards: .goals
            }
        }
    }

    /// Where one was left.
    struct Place {
        /// What was on it.
        var of: AnyHashable = 0
        /// How far it was scrolled from its start.
        var at = CGPoint.zero
        /// A list of rows: the first one in sight, and how much of it had gone over the window's edge. (How high the rows over
        /// it are isn't known before they have been seen.)
        var row: (path: IndexPath, gone: CGFloat)?
    }

    /// Which of the groups under the day's tasks is open (`DayEntry.Fold.identifier`); one at a time. And how many of the
    /// earlier days' tasks show in theirs.
    var group: String?
    var earlierShown = DayEntry.firstEarlier
    /// Goals: every goal reached is in view, not only the latest row of them.
    var allReached = false

    @ObservationIgnored private var left: [List: Place] = [:]
    /// What is still to be brought back to its place on the page the row has opened.
    @ObservationIgnored private var due: Set<List> = []
    /// The page the row is opening.
    @ObservationIgnored private var asked: Router.Page?

    /// The row is about to open `page`.
    func back(to page: Router.Page) { asked = page }

    /// Another page has come on (`Router.tab`).
    func opened(_ tab: Router.Tab) {
        let back = asked == tab.page
        asked = nil
        due = back ? Set(left.keys.filter { $0.page == tab.page }) : []
        guard !back else { return }
        switch tab {
        case .day: group = nil
        case .goals: allReached = false
        default: break
        }
    }

    /// Where `list` is to be brought back to, once, with `of` on it (nil: it begins as it always does).
    func take(_ list: List, of: AnyHashable) -> Place? {
        guard due.remove(list) != nil, let place = left[list], place.of == of else { return nil }
        return place
    }

    /// The page goes, and leaves `list` there.
    func keep(_ list: List, _ place: Place?) { left[list] = place }

    /// Someone else's pages.
    func clear() {
        left = [:]
        due = []
        asked = nil
        group = nil
        allReached = false
    }
}
