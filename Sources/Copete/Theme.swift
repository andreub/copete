import AppKit
import SwiftUI

enum Theme: String, CaseIterable, Identifiable {
    case system, light, dark, cardinal, forest, night, paper

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Sistema"
        case .light: "Claro"
        case .dark: "Oscuro"
        case .cardinal: "Cardenal"
        case .forest: "Bosque"
        case .night: "Noche"
        case .paper: "Papel"
        }
    }

    /// nil follows the system.
    var appearance: NSAppearance? {
        switch self {
        case .system: nil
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
        }
    }

    var accent: Color {
        switch self {
        case .system, .light, .dark: .accentColor
        case .cardinal: Color(red: 1.00, green: 0.42, blue: 0.36)
        case .forest: Color(red: 0.42, green: 0.80, blue: 0.52)
        case .night: Color(red: 0.52, green: 0.62, blue: 1.00)
        case .paper: Color(red: 0.66, green: 0.36, blue: 0.14)
        }
    }
}
