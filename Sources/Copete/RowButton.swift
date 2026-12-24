import SwiftUI

/// An action of a clip row. It stands out under the mouse, to show what a click will do.
struct RowButton: View {
    let symbol: String
    let label: String
    var destructive = false
    let accent: Color
    let perform: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: perform) {
            RowButtonLabel(symbol: symbol, highlight: hovering ? (destructive ? .red : accent) : nil)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct RowButtonLabel: View {
    let symbol: String
    /// Background color while the mouse is over it.
    let highlight: Color?

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(highlight == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.background))
            .frame(width: 24, height: 24)
            .background(highlight ?? .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
    }
}
