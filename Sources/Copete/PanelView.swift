import AppKit
import CopeteCore
import SwiftUI

struct PanelView: View {
    @ObservedObject var model: AppModel
    @FocusState private var searching: Bool

    var body: some View {
        let results = model.results
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(tr("Search", "Buscar"), text: $model.query)
                    .textFieldStyle(.plain)
                    .focused($searching)
                if model.encrypted { lockButton.buttonStyle(.borderless).font(.body) }
            }
            .font(.title3)
            .padding(12)
            ThemeDivider(theme: model.theme)
            if model.privateMode {
                Label(tr("Private mode: nothing is saved", "Modo privado: no se guarda nada"), systemImage: "eye.slash.fill")
                    .font(.callout.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Color.orange.opacity(0.25))
            }
            if model.clipboardBlocked {
                notice(tr("macOS limits access to the clipboard", "macOS limita el acceso al portapapeles"), "exclamationmark.triangle", tr("Allow…", "Permitir…")) {
                    model.openClipboardPrivacy()
                }
            }
            if model.isLocked {
                ContentUnavailableView(tr("History locked", "Historial bloqueado"), systemImage: "lock.fill",
                                       description: Text(tr("Unlock it with the padlock or ⇧⌘L", "Desbloquéalo con el candado o ⇧⌘L")))
                    .frame(maxHeight: .infinity)
            } else if results.isEmpty {
                ContentUnavailableView(model.query.isEmpty ? tr("Copy something and it will appear here", "Copia algo y aparecerá aquí") : tr("No results", "Sin resultados"),
                                       systemImage: "list.clipboard")
                    .frame(maxHeight: .infinity)
            } else {
                list(results)
            }
            ThemeDivider(theme: model.theme)
            footer
        }
        .frame(width: PanelController.size.width, height: PanelController.size.height)
        .background(model.theme.background)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(model.theme.border))
        .foregroundStyle(model.theme.text, model.theme.mutedText)
        .tint(model.theme.accent)
        // The preview hides while there is nothing to show, and comes back with the results.
        .onChange(of: results.isEmpty) { model.previewChanged() }
        .onAppear { searching = true }
    }

    private func list(_ results: [Clip]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, clip in
                        ClipRow(model: model, clip: clip, index: index, selected: index == model.selection)
                    }
                }
                .padding(6)
            }
            .onChange(of: model.scrollRequests) {
                if let id = model.selectedClip?.id { proxy.scrollTo(id) }
            }
        }
    }

    private var footer: some View {
        HStack {
            Toggle(isOn: $model.plainText) {
                HStack(spacing: 4) {
                    Text(tr("Plain text", "Sin formato"))
                    hint("⇧⌘F")
                }
            }
                .toggleStyle(.checkbox)
                .help(tr("Removes fonts, colors and styles (⇧⌘F). ⌥ when choosing a clip does the opposite.", "Quita fuentes, colores y estilos (⇧⌘F). ⌥ al elegir un clip hace lo contrario."))
            Spacer()
            Toggle(isOn: $model.privateMode) {
                HStack(spacing: 4) {
                    Text(tr("Private", "Privado"))
                    hint("⇧⌘P")
                }
            }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .help(tr("Private mode: while it is on, nothing you copy is saved (⇧⌘P)", "Modo privado: mientras está activo no se guarda nada de lo que copies (⇧⌘P)"))
            if model.encrypted { lockButton }
            Button { model.confirmClear() } label: { HStack(spacing: 4) {
                Image(systemName: "trash").foregroundStyle(model.theme.accent)
                hint("⇧⌘⌫")
            } }
                .help(tr("Clear history (⇧⌘⌫)", "Borrar historial (⇧⌘⌫)"))
                .accessibilityLabel(tr("Clear history", "Borrar historial"))
            Button { model.openSettings() } label: { HStack(spacing: 4) {
                Image(systemName: "gearshape").foregroundStyle(model.theme.accent)
                hint("⌘,")
            } }
                .help(tr("Settings (⌘,)", "Ajustes (⌘,)"))
                .accessibilityLabel(tr("Settings", "Ajustes"))
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var lockButton: some View {
        let label = model.isLocked ? tr("Unlock the history", "Desbloquear el historial")
            : tr("Lock the history", "Bloquear el historial")
        return Button { model.toggleLock() } label: { HStack(spacing: 4) {
            Image(systemName: model.isLocked ? "lock.open" : "lock").foregroundStyle(model.theme.accent)
            hint("⇧⌘L")
        } }
            .help("\(label) (⇧⌘L)")
            .accessibilityLabel(label)
    }

    private func hint(_ keys: String) -> some View {
        Text(keys).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
    }

    private func notice(_ text: String, _ symbol: String, _ action: String, perform: @escaping () -> Void) -> some View {
        HStack {
            Label(text, systemImage: symbol)
            Spacer()
            Button(action, action: perform)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.quaternary)
    }
}

private struct ClipRow: View {
    let model: AppModel
    let clip: Clip
    let index: Int
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            icon.resizable().frame(width: 18, height: 18)
                .help(clip.sourceName ?? tr("Unknown source", "Origen desconocido"))
            if let file = clip.files.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: file)).resizable().frame(width: 18, height: 18)
            }
            if let thumbnail {
                Image(nsImage: thumbnail).resizable().scaledToFit()
                    .frame(maxWidth: 120, maxHeight: 52, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .fixedSize(horizontal: true, vertical: false)
            }
            Text(clip.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                .help(clip.imageSize == nil ? String(clip.text.prefix(1_000)) : clip.title)
            if hovering {
                HStack(spacing: 2) {
                    action("eye", tr("Preview (space)", "Vista previa (espacio)")) { model.previewing.toggle() }
                    action("pencil", clip.imageSize == nil ? tr("Edit (⌘E)", "Editar (⌘E)") : tr("Edit in the Preview app (⌘E)", "Editar en Vista Previa (⌘E)")) { model.edit(clip) }
                    action(clip.pinned ? "pin.slash" : "pin", clip.pinned ? tr("Unpin", "Soltar") : tr("Pin", "Fijar")) { model.togglePin(clip) }
                    action("xmark", tr("Delete", "Borrar"), destructive: true) { model.delete(clip) }
                }
            } else {
                if clip.pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary) }
                if index < 10 {
                    Text("⌘\((index + 1) % 10)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: clip.imageSize == nil ? 32 : 60)
        .background(selected ? AnyShapeStyle(model.theme.selection) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { [selected] in selected ? $0.frame(in: .global) : .null } action: {
            if !$0.isNull { model.selectedRowFrame = $0 }
        }
        .onTapGesture { model.use(clip, togglePlainText: NSEvent.modifierFlags.contains(.option)) }
        .onHover { inside in
            hovering = inside
            if inside { model.selection = index }
        }
        .contextMenu {
            if clip.imageSize != nil || !clip.files.isEmpty {
                clickAction(model.clickVerb, tr("click", "clic"), "cursorarrow.click") { model.use(clip) }
            } else {
                // The first one is always what a plain click does.
                clickAction(copyTitle(plain: model.plainText), tr("click", "clic"), "cursorarrow.click") {
                    model.use(clip)
                }
                clickAction(copyTitle(plain: !model.plainText), tr("⌥ click", "⌥ clic"), "option") {
                    model.use(clip, togglePlainText: true)
                }
            }
            Divider()
            Button(tr("Preview", "Vista previa")) {
                model.selection = index
                model.previewing = true
            }
            if clip.imageSize != nil {
                Button(tr("Edit in the Preview app", "Editar en Vista Previa")) { model.edit(clip) }
                Button(tr("Rename…", "Cambiar nombre…")) { model.openEditor(clip) }
            } else {
                Button(tr("Edit…", "Editar…")) { model.openEditor(clip) }
            }
            Button(clip.pinned ? tr("Unpin", "Soltar") : tr("Pin", "Fijar")) { model.togglePin(clip) }
            Button(tr("Delete", "Borrar"), role: .destructive) { model.delete(clip) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.use(clip) }
    }

    private func copyTitle(plain: Bool) -> String {
        plain ? tr("\(model.clickVerb) as Plain Text", "\(model.clickVerb) sin formato")
            : tr("\(model.clickVerb) with Formatting", "\(model.clickVerb) con formato")
    }

    /// A menu item that also says which click does the same.
    private func clickAction(_ title: String, _ click: String, _ symbol: String,
                             perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Label("\(title)  (\(click))", systemImage: symbol) }
            .labelStyle(.titleAndIcon)
    }

    private func action(_ symbol: String, _ label: String, destructive: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        RowButton(symbol: symbol, label: label, destructive: destructive, accent: model.theme.accent, perform: perform)
    }

    private var thumbnail: NSImage? { clip.imageSize == nil ? nil : model.thumbnail(of: clip) }

    private var icon: Image {
        if let id = clip.sourceBundleID,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
        }
        return Image(systemName: "doc.text")
    }
}
