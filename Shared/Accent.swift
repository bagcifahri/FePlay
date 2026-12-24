import SwiftUI

/// Düğmelerin ve simgelerin rengi. Her rengin açık ve koyu görünümü ayrıdır; ikisi de yazı olarak okunacak kadar güçlüdür.
enum Accent: String, Codable, CaseIterable {
    case purple, blue, teal, green, orange, red, pink

    var title: String {
        switch self {
        case .purple: "Mor"
        case .blue: "Mavi"
        case .teal: "Turkuaz"
        case .green: "Yeşil"
        case .orange: "Turuncu"
        case .red: "Kırmızı"
        case .pink: "Pembe"
        }
    }

    /// Kırmızı, yeşil, mavi; 0 ile 255 arası.
    var shades: (light: [Double], dark: [Double]) {
        switch self {
        case .purple: ([75, 59, 199], [181, 173, 255])
        case .blue: ([0, 84, 190], [130, 184, 255])
        case .teal: ([0, 98, 110], [96, 210, 220])
        case .green: ([20, 104, 48], [122, 214, 142])
        case .orange: ([156, 66, 0], [255, 178, 102])
        case .red: ([184, 28, 36], [255, 156, 150])
        case .pink: ([172, 24, 104], [255, 156, 204])
        }
    }

    var color: Color { Self.colors[self] ?? .accentColor }

    /// Her soruşta yeni bir renk üretilseydi bütün ekranlar boşuna yeniden çizilirdi.
    private static let colors = Dictionary(uniqueKeysWithValues: allCases.map { accent in
        let shades = accent.shades
        let color = UIColor { traits in
            let shade = traits.userInterfaceStyle == .dark ? shades.dark : shades.light
            return UIColor(red: shade[0] / 255, green: shade[1] / 255, blue: shade[2] / 255, alpha: 1)
        }
        return (accent, Color(uiColor: color))
    })
}

extension EnvironmentValues {
    @Entry var accent: Color = .accentColor
}
