import SwiftUI

/// How much Dynamic Type grows the words of a text style: 1 at the default size, about 1.24 for body at XXL. For sizes
/// that grow with the text (a row's height, the wordmark, the size tag). Scaled from a hundred, as `@ScaledMetric`
/// rounds to the pixel grid: from a base of 1 it stays at 1 on a 2x screen (the SE, iPads) up to XXL, then jumps by half.
@propertyWrapper
struct TextScale: DynamicProperty {
    @ScaledMetric private var scaled: CGFloat

    init() { self.init(relativeTo: .body) }

    init(relativeTo style: Font.TextStyle) {
        _scaled = ScaledMetric(wrappedValue: 100, relativeTo: style)
    }

    var wrappedValue: CGFloat { scaled / 100 }
}
