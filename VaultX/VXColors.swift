//
//  VXColors.swift
//  VaultX
//
//  Global SwiftUI Color extensions for the VaultX design system.
//

import SwiftUI

extension Color {

    // MARK: - Backgrounds

    /// Primary dark background  (#0D0D12)
    static let vxBackground = Color(red: 0.051, green: 0.051, blue: 0.071)

    /// Elevated card surface  (#16161E)
    static let vxCard = Color(red: 0.086, green: 0.086, blue: 0.118)

    // MARK: - Brand / Accent

    /// Teal / cyan accent — primary interactive colour  (#00E5CC)
    static let vxAccent = Color(red: 0.0, green: 0.898, blue: 0.800)

    /// Purple — secondary brand colour  (#8B5CF6)
    static let vxPurple = Color(red: 0.545, green: 0.361, blue: 0.965)

    // MARK: - Semantic

    /// Orange — warnings / OTP / highlights  (#F97316)
    static let vxOrange = Color(red: 0.976, green: 0.451, blue: 0.086)

    /// Red — errors / destructive actions  (#EF4444)
    static let vxRed = Color(red: 0.937, green: 0.267, blue: 0.267)

    // MARK: - Hex initializer

    /// Create a Color from a hex string, e.g. `Color(hex: "FF5733")` or `Color(hex: "#FF5733")`.
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: .alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r, g, b, a: Double
        switch hex.count {
        case 6: // RRGGBB
            (r, g, b, a) = (Double((int >> 16) & 0xFF) / 255,
                            Double((int >> 8)  & 0xFF) / 255,
                            Double( int        & 0xFF) / 255,
                            1.0)
        case 8: // RRGGBBAA
            (r, g, b, a) = (Double((int >> 24) & 0xFF) / 255,
                            Double((int >> 16) & 0xFF) / 255,
                            Double((int >> 8)  & 0xFF) / 255,
                            Double( int        & 0xFF) / 255)
        default:
            (r, g, b, a) = (0, 0, 0, 1)
        }
        self.init(red: r, green: g, blue: b, opacity: a)
    }
}
