//
//  WalletTheme.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

enum WalletTheme {
    static let accent = Color(dynamicLight: UIColor(red: 0.83, green: 0.39, blue: 0.18, alpha: 1), dynamicDark: UIColor(red: 0.95, green: 0.52, blue: 0.22, alpha: 1))
    static let backgroundTop = Color(dynamicLight: UIColor(red: 0.97, green: 0.94, blue: 0.91, alpha: 1), dynamicDark: UIColor(red: 0.14, green: 0.09, blue: 0.08, alpha: 1))
    static let backgroundBottom = Color(dynamicLight: UIColor(red: 0.93, green: 0.89, blue: 0.84, alpha: 1), dynamicDark: UIColor(red: 0.09, green: 0.05, blue: 0.04, alpha: 1))
    static let panelTop = Color(dynamicLight: UIColor(red: 0.98, green: 0.96, blue: 0.93, alpha: 0.96), dynamicDark: UIColor(red: 0.21, green: 0.13, blue: 0.11, alpha: 0.96))
    static let panelBottom = Color(dynamicLight: UIColor(red: 0.94, green: 0.91, blue: 0.87, alpha: 0.94), dynamicDark: UIColor(red: 0.12, green: 0.08, blue: 0.07, alpha: 0.94))

    static let cardFill = Color(dynamicLight: UIColor(red: 1.00, green: 0.99, blue: 0.97, alpha: 0.78), dynamicDark: UIColor(red: 0.28, green: 0.18, blue: 0.15, alpha: 0.56))
    static let cardFillStrong = Color(dynamicLight: UIColor(red: 1.00, green: 0.99, blue: 0.97, alpha: 0.92), dynamicDark: UIColor(red: 0.34, green: 0.22, blue: 0.18, alpha: 0.74))
    static let cardFillSelected = Color(dynamicLight: UIColor(red: 0.91, green: 0.62, blue: 0.44, alpha: 0.22), dynamicDark: UIColor(red: 0.95, green: 0.52, blue: 0.22, alpha: 0.28))

    static let glassFill = Color(dynamicLight: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 0.44), dynamicDark: UIColor(red: 0.31, green: 0.21, blue: 0.18, alpha: 0.32))
    static let glassStroke = Color(dynamicLight: UIColor(red: 0.68, green: 0.53, blue: 0.45, alpha: 0.20), dynamicDark: UIColor(red: 1.00, green: 0.85, blue: 0.74, alpha: 0.10))

    static let primaryText = Color(dynamicLight: UIColor(red: 0.16, green: 0.10, blue: 0.08, alpha: 1), dynamicDark: UIColor(red: 0.98, green: 0.96, blue: 0.94, alpha: 1))
    static let secondaryText = Color(dynamicLight: UIColor(red: 0.42, green: 0.31, blue: 0.26, alpha: 0.92), dynamicDark: UIColor(red: 0.86, green: 0.79, blue: 0.75, alpha: 0.74))
    static let divider = Color(dynamicLight: UIColor(red: 0.57, green: 0.42, blue: 0.34, alpha: 0.14), dynamicDark: UIColor(red: 1.00, green: 0.80, blue: 0.66, alpha: 0.10))
    static let chartPrimaryLine = accent
    static let chartAreaTop = accent.opacity(0.28)
    static let chartAreaBottom = accent.opacity(0.04)
    static let warning = Color(dynamicLight: UIColor(red: 0.73, green: 0.44, blue: 0.10, alpha: 1), dynamicDark: UIColor(red: 1.00, green: 0.79, blue: 0.29, alpha: 1))
    static let positive = Color(dynamicLight: UIColor(red: 0.25, green: 0.53, blue: 0.32, alpha: 1), dynamicDark: UIColor(red: 0.49, green: 0.81, blue: 0.56, alpha: 1))
    static let negative = Color(dynamicLight: UIColor(red: 0.72, green: 0.26, blue: 0.20, alpha: 1), dynamicDark: UIColor(red: 1.00, green: 0.47, blue: 0.39, alpha: 1))

    static var shellGradient: LinearGradient {
        LinearGradient(
            colors: [backgroundTop, backgroundBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var panelGradient: LinearGradient {
        LinearGradient(
            colors: [panelTop, panelBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static let chartPalette: [Color] = [
        accent,
        Color(dynamicLight: UIColor(red: 0.69, green: 0.43, blue: 0.19, alpha: 1), dynamicDark: UIColor(red: 0.93, green: 0.63, blue: 0.31, alpha: 1)),
        Color(dynamicLight: UIColor(red: 0.57, green: 0.31, blue: 0.23, alpha: 1), dynamicDark: UIColor(red: 0.85, green: 0.46, blue: 0.38, alpha: 1)),
        Color(dynamicLight: UIColor(red: 0.47, green: 0.35, blue: 0.21, alpha: 1), dynamicDark: UIColor(red: 0.76, green: 0.60, blue: 0.31, alpha: 1)),
        Color(dynamicLight: UIColor(red: 0.56, green: 0.24, blue: 0.18, alpha: 1), dynamicDark: UIColor(red: 0.91, green: 0.40, blue: 0.29, alpha: 1)),
        Color(dynamicLight: UIColor(red: 0.39, green: 0.29, blue: 0.20, alpha: 1), dynamicDark: UIColor(red: 0.67, green: 0.53, blue: 0.34, alpha: 1))
    ]
}

private extension Color {
    init(dynamicLight: UIColor, dynamicDark: UIColor) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dynamicDark : dynamicLight
        })
    }
}
