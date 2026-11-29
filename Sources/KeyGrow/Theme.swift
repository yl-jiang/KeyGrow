import AppKit
import SwiftUI

/// Monkeytype 的专注排版配合 macOS 语义层级，颜色随系统外观调整。
enum Theme {
    static let nsBackground = adaptiveColor(
        light: NSColor(srgbRed: 0.961, green: 0.961, blue: 0.957, alpha: 1),
        dark: NSColor(calibratedWhite: 0.11, alpha: 1)
    )
    static let nsSidebar = adaptiveColor(
        light: NSColor(srgbRed: 0.929, green: 0.929, blue: 0.922, alpha: 1),
        dark: NSColor(calibratedWhite: 0.095, alpha: 1)
    )
    static let nsSurface = adaptiveColor(
        light: NSColor(srgbRed: 1, green: 1, blue: 0.996, alpha: 1),
        dark: NSColor(calibratedWhite: 0.155, alpha: 1)
    )
    static let nsTextPrimary = adaptiveColor(
        light: NSColor(srgbRed: 0.176, green: 0.176, blue: 0.188, alpha: 1),
        dark: NSColor(calibratedWhite: 0.82, alpha: 1)
    )
    static let nsTextSecondary = NSColor.secondaryLabelColor
    static let nsTextPending = adaptiveColor(
        light: NSColor(srgbRed: 0.592, green: 0.588, blue: 0.565, alpha: 1),
        dark: NSColor(calibratedWhite: 0.36, alpha: 1)
    )
    static let nsAccent = adaptiveColor(
        light: NSColor(srgbRed: 0.561, green: 0.396, blue: 0, alpha: 1),
        dark: NSColor(red: 0.886, green: 0.718, blue: 0.078, alpha: 1)
    )
    static let nsError = adaptiveColor(
        light: NSColor(srgbRed: 0.722, green: 0.235, blue: 0.286, alpha: 1),
        dark: NSColor(red: 0.792, green: 0.278, blue: 0.329, alpha: 1)
    )
    static let nsAccentForeground = adaptiveColor(
        light: NSColor(srgbRed: 1, green: 1, blue: 0.980, alpha: 1),
        dark: NSColor(calibratedWhite: 0.11, alpha: 1)
    )

    static let background = Color(nsColor: nsBackground)
    static let sidebar = Color(nsColor: nsSidebar)
    static let surface = Color(nsColor: nsSurface)
    static let textPrimary = Color(nsColor: nsTextPrimary)
    static let textSecondary = Color(nsColor: nsTextSecondary)
    static let textPending = Color(nsColor: nsTextPending)
    static let accent = Color(nsColor: nsAccent)
    static let error = Color(nsColor: nsError)
    static let accentForeground = Color(nsColor: nsAccentForeground)

    private static func adaptiveColor(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    /// SF Mono
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}
