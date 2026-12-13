import SwiftUI

/// The look: Mediterranean evening. Deep sea blue, a sunset sky, and the red of a queue-number display.
enum Theme {
    static let sea = Color(red: 0.043, green: 0.271, blue: 0.376)        // #0B4560
    static let seaDeep = Color(red: 0.039, green: 0.165, blue: 0.227)    // #0A2A3A
    static let seaLight = Color(red: 0.165, green: 0.447, blue: 0.565)   // #2A7290
    static let dusk = Color(red: 0.204, green: 0.314, blue: 0.486)       // #34507C
    static let sunset = Color(red: 0.710, green: 0.420, blue: 0.384)     // #B56B62
    static let sun = Color(red: 0.941, green: 0.663, blue: 0.427)        // #F0A96D
    static let led = Color(red: 1.0, green: 0.353, blue: 0.235)          // #FF5A3C, queue-display red
    static let right = Color(red: 0.247, green: 0.702, blue: 0.847)      // #3FB3D8
    static let rightSoft = Color(red: 0.769, green: 0.925, blue: 0.969)  // #C4ECF7
    static let wrongSoft = Color(red: 1.0, green: 0.839, blue: 0.808)    // #FFD6CE

    // Charts: a sequential sea ramp for word stages (more known = stronger), stepped separately for dark mode.
    static let stageLearning = Color.dynamic(light: 0x6AAAC6, dark: 0x2C6680)
    static let stageYoung = Color.dynamic(light: 0x2F7EA0, dark: 0x4D9DC2)
    static let stageKnown = Color.dynamic(light: 0x0B4560, dark: 0x9CD3EA)
    /// Heatmap ramp: empty → busiest day.
    static let heatEmpty = Color.dynamic(light: 0xE9EEF1, dark: 0x22292E)
    static let heatScale: [Color] = [
        .dynamic(light: 0xB9DCEA, dark: 0x1E4A5E),
        .dynamic(light: 0x6AAAC6, dark: 0x2C6F8E),
        .dynamic(light: 0x2F7EA0, dark: 0x4D9DC2),
        .dynamic(light: 0x0B4560, dark: 0x9CD3EA)
    ]

    static let skyGradient = LinearGradient(
        colors: [Color(red: 0.063, green: 0.188, blue: 0.310), dusk, sunset, sun],
        startPoint: .top, endPoint: .bottom
    )

    static let seaGradient = LinearGradient(
        colors: [sea, seaDeep], startPoint: .topLeading, endPoint: .bottomTrailing
    )

    /// Hebrew display text. The system Hebrew face renders niqqud cleanly at every size.
    static func hebrew(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight)
    }

    static func number(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .rounded).monospacedDigit()
    }
}

extension View {
    /// Right-to-left layout for a Hebrew string.
    func hebrewText() -> some View {
        environment(\.layoutDirection, .rightToLeft)
    }
}

extension Color {
    /// A colour with separate light- and dark-mode values (hex RGB).
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        func ui(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    }
}
