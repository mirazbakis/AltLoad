import SwiftUI

/// The color of buttons and icons, chosen in Settings › Appearance.
struct AccentColor {
    let accent: Color
    let deep: Color
    let light: Color

    static let key = "appearance.accent"
    static let blue = "4A8BF5"
    static let presets = [blue, "34C3A6", "40C280", "F2A33A", "F26B4E", "EE5D92", "A070F0", "8E99AB"]

    /// Read by every view that draws, so it's made once and kept.
    nonisolated(unsafe) private(set) static var current = make(UserDefaults.standard.string(forKey: key) ?? blue)

    static func choose(_ hex: String) {
        UserDefaults.standard.set(hex, forKey: key)
        current = make(hex)
    }

    /// The tint for a saved choice, as it's drawn.
    static func shown(_ hex: String) -> Color { make(hex).accent }

    private static func make(_ hex: String) -> AccentColor {
        if hex == blue {
            return AccentColor(accent: Color(red: 0.290, green: 0.545, blue: 0.960), deep: Color(red: 0.122, green: 0.282, blue: 0.620),
                               light: Color(red: 0.490, green: 0.690, blue: 0.980))
        }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        UIColor(color(hex)).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        // On black, a darker one couldn't be read.
        brightness = max(brightness, 0.6)
        return AccentColor(accent: Color(hue: hue, saturation: saturation, brightness: brightness),
                           deep: Color(hue: hue, saturation: min(1, saturation * 1.1), brightness: brightness * 0.62),
                           light: Color(hue: hue, saturation: saturation * 0.6, brightness: min(1, brightness * 1.08)))
    }

    static func color(_ hex: String) -> Color {
        let value = UInt32(hex, radix: 16) ?? 0x4A8BF5
        return Color(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    static func hex(_ color: Color) -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
        let byte = { (v: CGFloat) in Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(red), byte(green), byte(blue))
    }
}

/// Midnight look with the chosen color. Reading the setting redraws the screen when it changes.
struct AuroraTheme: ViewModifier {
    @AppStorage(AccentColor.key) private var accent = AccentColor.blue

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(.dark)
            .tint(AccentColor.shown(accent))
    }
}
