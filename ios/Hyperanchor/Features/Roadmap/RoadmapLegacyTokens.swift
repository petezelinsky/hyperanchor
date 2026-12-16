import SwiftUI

/// The old Roadmap's colors and shadows, from before the web's Roadmap became one line (#34, #35), kept only so the
/// iOS Roadmap builds until it is ported to the new design. Delete this file with that port; nothing else uses them.
extension Tokens {
    static let mapPastHover = ThemeColor(light: RGBA(hex: 0xCDCDCD), dark: RGBA(hex: 0x424242))
    static let mapPastOn = ThemeColor(light: RGBA(hex: 0xB3B3B3), dark: RGBA(hex: 0x575757))
    static let mapDim = ThemeColor(light: RGBA(hex: 0xE2E2E2), dark: RGBA(hex: 0x2C2C2C))
    static let mapDimHover = ThemeColor(light: RGBA(hex: 0xC2C2C2), dark: RGBA(hex: 0x575757))
    static let mapHalo = ThemeColor(light: RGBA(hex: 0x171717, opacity: 0.055), dark: RGBA(hex: 0xEDEDED, opacity: 0.08))
    static let mapSelect = ThemeColor(light: RGBA(hex: 0x171717, opacity: 0.09), dark: RGBA(hex: 0xEDEDED, opacity: 0.14))
    static let mapCard = ThemeColor(light: RGBA(hex: 0xFFFFFF), dark: RGBA(hex: 0x1C1C1C))
    static let mapLine = ThemeColor(light: RGBA(hex: 0xEDEDED), dark: RGBA(hex: 0x303030))
    static let bannerTop = ThemeColor(light: RGBA(hex: 0x1B1B1B), dark: RGBA(hex: 0x2A2A2A))
    static let bannerBottom = ThemeColor(light: RGBA(hex: 0x0D0D0D), dark: RGBA(hex: 0x1D1D1D))
    static let bannerLight = ThemeColor(light: RGBA(hex: 0xFFFFFF, opacity: 0.32), dark: RGBA(hex: 0xFFFFFF, opacity: 0.26))
    static let bannerEdge = ThemeColor(light: RGBA(hex: 0xFFFFFF, opacity: 0), dark: RGBA(hex: 0xFFFFFF, opacity: 0.09))
    static let bannerInk = ThemeColor(light: RGBA(hex: 0xFFFFFF), dark: RGBA(hex: 0xFFFFFF))
    static let bannerInk2 = ThemeColor(light: RGBA(hex: 0xFFFFFF, opacity: 0.64), dark: RGBA(hex: 0xFFFFFF, opacity: 0.64))
    static let bannerRing = ThemeColor(light: RGBA(hex: 0xFFFFFF, opacity: 0.62), dark: RGBA(hex: 0xFFFFFF, opacity: 0.62))
}

extension Tokens.Shadow {
    static let map = ThemeShadow(
            light: [
                ShadowLayer(x: 0, y: 1, blur: 2, spread: 0, color: RGBA(hex: 0x000000, opacity: 0.05)),
                ShadowLayer(x: 0, y: 10, blur: 28, spread: 0, color: RGBA(hex: 0x000000, opacity: 0.1)),
            ],
            dark: [
                ShadowLayer(x: 0, y: 1, blur: 2, spread: 0, color: RGBA(hex: 0x000000, opacity: 0.5)),
                ShadowLayer(x: 0, y: 10, blur: 28, spread: 0, color: RGBA(hex: 0x000000, opacity: 0.55)),
            ]
        )
    static let mapSmall = ThemeShadow(
            light: [
                ShadowLayer(x: 0, y: 1, blur: 2, spread: 0, color: RGBA(hex: 0x000000, opacity: 0.04)),
                ShadowLayer(x: 0, y: 4, blur: 14, spread: 0, color: RGBA(hex: 0x000000, opacity: 0.06)),
            ],
            dark: [
                ShadowLayer(x: 0, y: 1, blur: 2, spread: 0, color: RGBA(hex: 0x000000, opacity: 0.45)),
                ShadowLayer(x: 0, y: 4, blur: 14, spread: 0, color: RGBA(hex: 0x000000, opacity: 0.4)),
            ]
        )
}
