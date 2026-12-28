import SwiftUI

extension Text {
    /// A sentence (`tr`, `trn`) with pieces of the page in it, the web's `rich`: wherever the language has the place for one, it
    /// stands. `Text(trn(weeks, "{count} done in {n} week", "{count} done in {n} weeks"), placing: ["count": Text("18").bold()])`
    init(_ sentence: String, placing pieces: KeyValuePairs<String, Text>) {
        var text = Text(verbatim: ""), rest = sentence[...]
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            let name = rest[rest.index(after: open)..<close], before = Text(verbatim: String(rest[..<open]))
            let piece = pieces.first { $0.key == name }?.value ?? Text(verbatim: String(rest[open...close]))
            text = Text("\(text)\(before)\(piece)")
            rest = rest[rest.index(after: close)...]
        }
        self = Text("\(text)\(Text(verbatim: String(rest)))")
    }
}
