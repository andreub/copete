import AppKit
import CopeteCore
import SwiftUI

enum Theme: String, CaseIterable, Identifiable {
    case system, light, dark, cardinal, forest, night, paper, bladeRunner

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: tr("System", "Sistema")
        case .light: tr("Light", "Claro")
        case .dark: tr("Dark", "Oscuro")
        case .cardinal: tr("Cardinal", "Cardenal")
        case .forest: tr("Forest", "Bosque")
        case .night: tr("Night", "Noche")
        case .paper: tr("Paper", "Papel")
        case .bladeRunner: "Blade Runner"
        }
    }

    /// nil follows the system.
    var appearance: NSAppearance? {
        switch self {
        case .system, .bladeRunner: nil
        case .light, .paper: NSAppearance(named: .aqua)
        case .dark, .cardinal, .forest, .night: NSAppearance(named: .darkAqua)
        }
    }

    var background: AnyShapeStyle {
        switch self {
        case .system, .light, .dark: AnyShapeStyle(.regularMaterial)
        case .cardinal: AnyShapeStyle(Color(red: 0.24, green: 0.07, blue: 0.09))
        case .forest: AnyShapeStyle(Color(red: 0.07, green: 0.18, blue: 0.13))
        case .night: AnyShapeStyle(Color(red: 0.07, green: 0.09, blue: 0.19))
        case .paper: AnyShapeStyle(Color(red: 0.97, green: 0.94, blue: 0.87))
        case .bladeRunner: AnyShapeStyle(Color(light: 0xF3F1EC, dark: 0x141A28))
        }
    }

    var accent: Color {
        switch self {
        case .system, .light, .dark: .accentColor
        case .cardinal: Color(red: 1.00, green: 0.42, blue: 0.36)
        case .forest: Color(red: 0.42, green: 0.80, blue: 0.52)
        case .night: Color(red: 0.52, green: 0.62, blue: 1.00)
        case .paper: Color(red: 0.66, green: 0.36, blue: 0.14)
        case .bladeRunner: Color(light: 0xCC1256, dark: 0xFF2870)
        }
    }

    // Blade Runner follows the system with the light and dark palettes of https://github.com/andreub/blade-runner.nvim
    // The others keep the system colors for the rest of the elements.

    var text: Color {
        switch self {
        case .bladeRunner: Color(light: 0x1A2233, dark: 0xE8EEF5)
        default: Color(nsColor: .labelColor)
        }
    }

    var mutedText: Color {
        switch self {
        case .bladeRunner: Color(light: 0x5A6575, dark: 0x8090A0)
        default: Color(nsColor: .secondaryLabelColor)
        }
    }

    var heading: Color {
        switch self {
        case .bladeRunner: Color(light: 0x0A735F, dark: 0x72E7CC)
        default: text
        }
    }

    var selection: Color {
        switch self {
        case .bladeRunner: Color(light: 0xBDCCDF, dark: 0x16335B)
        default: accent.opacity(0.25)
        }
    }

    var border: Color {
        switch self {
        case .bladeRunner: Color(light: 0xC9C5BD, dark: 0x303840)
        default: Color(nsColor: .separatorColor)
        }
    }
}

private extension Color {
    /// Changes with the light or dark appearance.
    init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                           blue: Double(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// A Divider with the color of the theme.
struct ThemeDivider: View {
    let theme: Theme
    var body: some View { Rectangle().fill(theme.border).frame(height: 1) }
}
