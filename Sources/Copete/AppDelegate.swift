import AppKit
import CopeteCore
import SwiftUI

/// Closes with Escape.
private final class SettingsWindow: NSWindow {
    // Not cancelOperation: the SwiftUI form does not pass the key on. Open menus get it before the window.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 { return close() }
        super.sendEvent(event)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let demo: Bool
    private(set) var model: AppModel!
    private(set) var statusItem: NSStatusItem!
    private(set) var panel: PanelController!
    private var hotKey: HotKey?
    private var contextClicks: ContextClicks?
    private var settingsWindow: NSWindow?
    private var editorWindow: NSWindow?

    init(demo: Bool) { self.demo = demo }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            model = try demo ? AppModel.demo() : AppModel.live()
        } catch {
            let alert = NSAlert()
            alert.messageText = tr("Copete cannot open its history", "Copete no puede abrir su historial")
            alert.informativeText = String(describing: error)
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        installEditMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: .leftMouseDown)
            contextClicks = ContextClicks(on: button) { [weak self] in
                self?.panel.close()
                self?.showContextMenu()
            }
        }
        panel = PanelController(model: model)
        model.openSettings = { [weak self] in self?.showSettings() }
        model.openEditor = { [weak self] in self?.showEditor($0) }
        model.closeEditor = { [weak self] in
            self?.editorWindow?.close()
            self?.editorWindow = nil // It holds the text of the clip.
        }
        model.settingsChanged = { [weak self] in self?.applySettings() }
        applySettings()
        model.start()

        if !demo {
            model.startKeyServer()
            let center = DistributedNotificationCenter.default()
            center.addObserver(self, selector: #selector(readExternalChanges), name: Shared.changed,
                               object: nil, suspensionBehavior: .deliverImmediately)
            center.addObserver(self, selector: #selector(showPanel), name: Shared.showPanel,
                               object: nil, suspensionBehavior: .deliverImmediately)
            if CommandLine.arguments.contains(Shared.showPanelArgument) {
                // The icon needs a moment to get its place in the menu bar.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showPanel() }
            }
        }

        #if DEBUG
        if demo, CommandLine.arguments.contains("--self-test") { return SelfTest.start(self) }
        #endif

        if demo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                // For screenshots: --theme=night, --system=dark, --show=preview|editor|settings|private|menu|click|keys|settings-escape, --queries=a,b, --no-focus
                func option(_ name: String) -> String? {
                    CommandLine.arguments.first { $0.hasPrefix("--\(name)=") }.map { String($0.dropFirst(name.count + 3)) }
                }
                if let theme = option("theme").flatMap(Theme.init) { model.theme = theme }
                if option("system") == "dark" { NSApp.appearance = NSAppearance(named: .darkAqua) }
                panel.takesKeyboard = !CommandLine.arguments.contains("--no-focus")
                if option("show") == "preview" { model.previewOnOpen = true }
                panel.show(below: statusItem.button)
                model.selection = option("select").flatMap { Int($0) } ?? 0
                // Searches separated by commas, one per second.
                for (index, query) in (option("queries")?.components(separatedBy: ",") ?? []).enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(index + 1)) { self.model.query = query }
                }
                switch option("show") {
                case "editor": model.selectedClip.map(model.edit)
                case "settings": showSettings()
                case "private": model.privateMode = true
                case "settings-escape":
                    showSettings()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        guard let window = self.settingsWindow else { return }
                        NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                            context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}",
                            isARepeat: false, keyCode: 53
                        ).map(window.sendEvent)
                    }
                case "keys":
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        for key in ["F", "P"] { self.panel.press(key, [.command, .shift]) }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { self.panel.press(",", .command) }
                case "click":
                    model.previewing = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.panel.clickPreview() }
                case "menu": DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.panel.showContextMenu() }
                default: break
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { model?.stop() }

    private func applySettings() {
        let icon = StatusIcon.image(privateMode: model.privateMode)
        statusItem.button?.image = icon
        statusItem.button?.toolTip = icon.accessibilityDescription
        hotKey = nil // Unregister the old one first.
        hotKey = HotKey(model.shortcut) { [weak self] in self?.panel.toggleAtCursor() }
        model.shortcutFailed = model.shortcut != .none && hotKey == nil
    }

    @objc private func statusItemClicked() {
        panel.toggle(below: statusItem.button)
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.delegate = self
        let privateItem = menu.addItem(withTitle: tr("Private Mode", "Modo privado"), action: #selector(togglePrivate), keyEquivalent: "p")
        privateItem.keyEquivalentModifierMask = [.command, .shift]
        privateItem.state = model.privateMode ? .on : .off
        if model.encrypted {
            let lockItem = menu.addItem(
                withTitle: model.isLocked ? tr("History Locked", "Historial bloqueado") : tr("Lock History", "Bloquear historial"),
                action: model.isLocked ? nil : #selector(lockHistory), keyEquivalent: "l")
            lockItem.keyEquivalentModifierMask = [.command, .shift]
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: tr("Clear History…", "Borrar historial…"), action: #selector(clearHistory), keyEquivalent: "\u{8}")
            .keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(withTitle: tr("Settings…", "Ajustes…"), action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: tr("Quit Copete", "Salir de Copete"), action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) { statusItem.menu = nil }

    @objc private func readExternalChanges() { model.readExternalChanges() }
    @objc private func showPanel() {
        panel.close()
        panel.show(below: statusItem.button)
    }

    @objc private func togglePrivate() { model.privateMode.toggle() }
    @objc private func lockHistory() { model.lock() }
    @objc private func clearHistory() { model.confirmClear() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func showEditor(_ clip: Clip) {
        panel.close()
        editorWindow?.close()
        let window = NSWindow(contentViewController: NSHostingController(rootView: EditorView(
            model: model, clip: clip, close: { [weak self] in self?.editorWindow?.close() })))
        window.title = tr("Edit Clip", "Editar clip")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        editorWindow = window
        guard panel.takesKeyboard else { window.orderFrontRegardless(); return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func showSettings() {
        panel.close()
        if settingsWindow == nil {
            let window = SettingsWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = tr("Copete Settings", "Ajustes de Copete")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        guard panel.takesKeyboard else { settingsWindow?.orderFrontRegardless(); return }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Menu bar apps show no menu, but text fields need it for ⌘C, ⌘V and ⌘A.
    private func installEditMenu() {
        let edit = NSMenu(title: tr("Edit", "Edición"))
        edit.addItem(withTitle: tr("Undo", "Deshacer"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: tr("Cut", "Cortar"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("Copy", "Copiar"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("Paste", "Pegar"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("Select All", "Seleccionar todo"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: tr("Close", "Cerrar"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu()
        let item = main.addItem(withTitle: tr("Edit", "Edición"), action: nil, keyEquivalent: "")
        item.submenu = edit
        NSApp.mainMenu = main
    }
}
