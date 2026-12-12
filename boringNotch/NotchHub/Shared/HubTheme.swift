//
//  HubTheme.swift
//  boringNotch
//
//  NotchHub: design tokens. Source of truth: docs/DESIGN.md
//

import SwiftUI

enum HubTheme {
    static let surface1 = Color(hubHex: 0x111111)
    static let surface2 = Color(hubHex: 0x1C1C1E)
    static let surface3 = Color(hubHex: 0x2C2C2E)
    static let textPrimary = Color.white
    static let textSecondary = Color(hubHex: 0xC7C7CC)
    static let textTertiary = Color(hubHex: 0x8E8E93)
    static let divider = Color(hubHex: 0x262626)
    static let meeting = Color(hubHex: 0x0A84FF)
    static let music = Color(hubHex: 0x1DB954)
    static let destructive = Color(hubHex: 0xFF453A)
    static let pinned = Color(hubHex: 0xFFD60A)

    static let paneSpacing: CGFloat = 14
    static let rowHeight: CGFloat = 26
}

extension Color {
    /// NotchHub: build a colour from a 0xRRGGBB literal.
    init(hubHex hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
