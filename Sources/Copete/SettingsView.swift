import AppKit
import CopeteCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var pasteAllowed = Paster.isAllowed

    var body: some View {
        Form {
            Section("General") {
                Toggle(tr("Open at login", "Abrir al iniciar sesión"), isOn: Binding(
                    get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                Picker(tr("Clips in the history", "Clips en el historial"), selection: $model.limit) {
                    ForEach(AppModel.limits, id: \.self) { Text("\($0)").tag($0) }
                }
                Picker(tr("Shortcut to open next to the pointer", "Atajo para abrir junto al cursor"), selection: $model.shortcut) {
                    ForEach(Shortcut.allCases) { Text($0.label).tag($0) }
                }
                if model.shortcutFailed {
                    Text(tr("Another app already uses that shortcut. Choose another one.", "Otra app ya usa ese atajo. Elige otro.")).foregroundStyle(.red)
                }
            }
            Section(tr("Appearance", "Aspecto")) {
                Picker(tr("Theme", "Tema"), selection: $model.theme) {
                    ForEach(Theme.allCases) { Text($0.label).tag($0) }
                }
                Toggle(tr("Always show the preview when opening", "Mostrar siempre la vista previa al abrir"), isOn: $model.previewOnOpen)
            }
            Section(tr("When choosing a clip", "Al elegir un clip")) {
                Toggle(tr("Paste directly into the active app", "Pegar directamente en la app activa"), isOn: $model.directPaste)
                    .onChange(of: model.directPaste) { _, on in
                        if on, !Paster.isAllowed { Paster.requestPermission() }
                    }
                if model.directPaste, !pasteAllowed {
                    Text(tr("Permission needed: System Settings › Privacy & Security › Accessibility.", "Falta el permiso: Ajustes del Sistema › Privacidad y seguridad › Accesibilidad."))
                        .foregroundStyle(.secondary)
                }
                Toggle(tr("Remove the formatting", "Quitar el formato"), isOn: $model.plainText)
            }
            Section(tr("Privacy", "Privacidad")) {
                Toggle(tr("Private mode (save nothing)", "Modo privado (no guardar nada)"), isOn: $model.privateMode)
                Toggle(isOn: Binding(get: { model.encrypted }, set: { model.setEncrypted($0) })) {
                    Text(tr("Encrypt the history", "Cifrar el historial"))
                    Text(encryptionNote)
                }
                .disabled(model.changingEncryption || (!model.encrypted && !Vault.isAvailable))
                ForEach(model.excluded, id: \.self) { id in
                    HStack {
                        Text(name(of: id))
                        Spacer()
                        Button(tr("Remove", "Quitar")) { model.excluded.removeAll { $0 == id } }
                    }
                }
                Button(tr("Exclude an app…", "Excluir una app…"), action: addApp)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 620)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            pasteAllowed = Paster.isAllowed
        }
    }

    private var encryptionNote: String {
        Vault.isAvailable || model.encrypted
            ? tr("Touch ID or your password unlocks it once, the first time you open Copete. Only this Mac can decrypt it: if you change Macs, turn this off first.",
                 "Se desbloquea con Touch ID o tu contraseña una vez, la primera que abres Copete. Solo este Mac puede descifrarlo: si cambias de Mac, desactívalo antes.")
            : tr("It needs a Mac with Apple silicon or the T2 chip.", "Necesita un Mac con chip de Apple o T2.")
    }

    private func name(of id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            .map { FileManager.default.displayName(atPath: $0.path) } ?? id
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = tr("Exclude", "Excluir")
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier, !model.excluded.contains(id) else { return }
        model.excluded.append(id)
    }
}
