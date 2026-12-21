import SwiftUI
import UIKit

extension Color {
    static var scanAccent: Color { Color("AccentColor") }

    static var scanOnAccent: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.08, green: 0.07, blue: 0.22, alpha: 1)
                : .white
        })
    }

    static var scanHeroSurface: Color { Color("IndigoHero") }
    static var scanHeroHighlight: Color { Color("IndigoHighlight") }
    static var scanPaper: Color { Color("Paper") }
    static var scanCard: Color { Color("Card") }
}

extension RegistryTheme {
    static var scan: RegistryTheme {
        RegistryTheme(
            accent: .scanAccent,
            onAccent: .scanOnAccent,
            surface: .scanCard,
            border: .primary.opacity(0.06),
            positive: .scanAccent,
            metrics: RegistryMetrics(
                controlRadius: 15,
                cardRadius: 24
            ),
            fontDesign: .rounded
        )
    }
}
