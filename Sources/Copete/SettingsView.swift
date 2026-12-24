import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var pasteAllowed = Paster.isAllowed

    var body: some View {
        Form {
            Section("General") {
                Toggle("Abrir al iniciar sesión", isOn: Binding(
                    get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                Picker("Clips en el historial", selection: $model.limit) {
                    ForEach(AppModel.limits, id: \.self) { Text("\($0)").tag($0) }
                }
                Picker("Atajo para abrir junto al cursor", selection: $model.shortcut) {
                    ForEach(Shortcut.allCases) { Text($0.label).tag($0) }
                }
                if model.shortcutFailed {
                    Text("Otra app ya usa ese atajo. Elige otro.").foregroundStyle(.red)
                }
            }
            Section("Aspecto") {
                Picker("Tema", selection: $model.theme) {
                    ForEach(Theme.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Mostrar siempre la vista previa al abrir", isOn: $model.previewOnOpen)
            }
            Section("Al elegir un clip") {
                Toggle("Pegar directamente en la app activa", isOn: $model.directPaste)
                    .onChange(of: model.directPaste) { _, on in
                        if on, !Paster.isAllowed { Paster.requestPermission() }
                    }
                if model.directPaste, !pasteAllowed {
                    Text("Falta el permiso: Ajustes del Sistema › Privacidad y seguridad › Accesibilidad.")
                        .foregroundStyle(.secondary)
                }
                Toggle("Quitar el formato", isOn: $model.plainText)
            }
            Section("Privacidad") {
                Toggle("Modo privado (no guardar nada)", isOn: $model.privateMode)
                ForEach(model.excluded, id: \.self) { id in
                    HStack {
                        Text(name(of: id))
                        Spacer()
                        Button("Quitar") { model.excluded.removeAll { $0 == id } }
                    }
                }
                Button("Excluir una app…", action: addApp)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 560)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            pasteAllowed = Paster.isAllowed
        }
    }

    private func name(of id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            .map { FileManager.default.displayName(atPath: $0.path) } ?? id
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = "Excluir"
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier, !model.excluded.contains(id) else { return }
        model.excluded.append(id)
    }
}
