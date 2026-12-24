import CopeteCore
import SwiftUI

/// Changes the name of any clip, and the text of text clips.
struct EditorView: View {
    let model: AppModel
    let clip: Clip
    let close: () -> Void
    @State private var name: String
    @State private var text: String
    @FocusState private var focus: Field?

    private enum Field { case name, text }

    init(model: AppModel, clip: Clip, close: @escaping () -> Void) {
        self.model = model
        self.clip = clip
        self.close = close
        _name = State(initialValue: clip.name ?? "")
        _text = State(initialValue: clip.text)
    }

    private var isText: Bool { clip.imageSize == nil && clip.files.isEmpty }
    private var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(tr("Name (optional)", "Nombre (opcional)"), text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focus, equals: .name)
            if isText {
                TextEditor(text: $text)
                    .focused($focus, equals: .text)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(minHeight: 220)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator))
                if text != clip.text {
                    Text(tr("Changing the text removes its fonts, colors and styles.", "Al cambiar el texto se pierden sus fuentes, colores y estilos."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button(tr("Cancel", "Cancelar"), role: .cancel, action: close).keyboardShortcut(.cancelAction)
                Button(tr("Save", "Guardar")) {
                    model.update(clip, name: name, text: isText ? text : nil)
                    close()
                }
                .keyboardShortcut(isText ? KeyboardShortcut("s") : .defaultAction)
                .disabled(isText && isBlank)
            }
        }
        .padding(16)
        .frame(width: 460)
        .onAppear { focus = isText ? .text : .name } // Ready to type.
    }
}
