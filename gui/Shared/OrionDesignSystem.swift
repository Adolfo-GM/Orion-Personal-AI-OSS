// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

#if canImport(UIKit)
import SwiftUI
import UIKit

public enum OrionBrand {
    /// Signature Orion violet accent.
    public static let accent = OrionColor.adaptive(light: 0x6E32A1, dark: 0xBF78FF)
}

public enum OrionColor {
    public static let onAccent = adaptive(light: 0xFFFFFF, dark: 0x000000)
    public static let secondaryText = adaptive(light: 0x53535D, dark: 0xBDBDC7)
    public static let success = adaptive(light: 0x166534, dark: 0x66DB8A)
    public static let warning = adaptive(light: 0x8C4200, dark: 0xFFB454)
    public static let error = adaptive(light: 0xAC2441, dark: 0xFF7788)

    public static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            rgb(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    public nonisolated static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

public struct OrionBackground: View {
    public let accent: Color
    @Environment(\.colorScheme) private var colorScheme

    public init(accent: Color = OrionBrand.accent) {
        self.accent = accent
    }

    public var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
            RadialGradient(
                colors: [accent.opacity(colorScheme == .dark ? 0.075 : 0.05), .clear],
                center: UnitPoint(x: 0.04, y: 0.96),
                startRadius: 4,
                endRadius: 310
            )
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: accent)
    }
}

public struct OrionChatBackground: View {
    public init() {}

    public var body: some View {
        Color(uiColor: .systemBackground).ignoresSafeArea()
    }
}

/// Renders the bundled `OrionLogoMark` image if present in the host app's
/// asset catalog, falling back to a clean vector crescent symbol otherwise.
public struct OrionLogoGlyph: View {
    public let size: CGFloat

    public init(size: CGFloat = 31) {
        self.size = size
    }

    public var body: some View {
        if UIImage(named: "OrionLogoMark") != nil {
            Image("OrionLogoMark")
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "moon.fill")
                .font(.system(size: size * 0.78, weight: .semibold))
                .foregroundStyle(OrionBrand.accent)
                .frame(width: size, height: size)
        }
    }
}
#endif
