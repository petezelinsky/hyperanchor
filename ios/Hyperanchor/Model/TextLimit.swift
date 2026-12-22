import Foundation

extension StringProtocol {
    /// At most `max` characters as the server counts them (UTF-16 units, as the web's fields do): an emoji is two of them,
    /// or eleven. Whole characters are cut, never a part of one.
    func cut(to max: Int) -> String {
        var units = 0
        var end = startIndex
        while end < endIndex {
            units += self[end].utf16.count
            if units > max { return String(self[..<end]) }
            end = index(after: end)
        }
        return String(self)
    }

    /// Longer than the server takes (see `cut`).
    func isLonger(than max: Int) -> Bool { utf16.count > max }
}
