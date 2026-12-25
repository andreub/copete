import AppKit
import CopeteCore
import os
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var clips: [Clip] = []
    /// The text field also writes the same value when it gets the focus: that must not move the selection.
    @Published var query = "" { didSet { if query != oldValue { selection = 0 } } }
    @Published var selection = 0
    /// Changes when the selected row must come into view. Only the keyboard asks for it, so that the
    /// list never moves under the mouse.
    @Published private(set) var scrollRequests = 0
    /// Where the selected row is in the panel, from the top left corner.
    var selectedRowFrame = CGRect.null
    @Published var previewing = false { didSet { if previewing != oldValue { previewChanged() } } }
    @Published var theme: Theme { didSet { save(theme.rawValue, "theme") } }
    @Published private(set) var clipboardBlocked = false
    @Published var shortcutFailed = false
    @Published private(set) var encrypted = false
    /// While macOS asks for Touch ID or the history is being encrypted.
    @Published private(set) var changingEncryption = false

    @Published var privateMode: Bool { didSet { save(privateMode, "privateMode") } }
    @Published var plainText: Bool { didSet { save(plainText, "plainText") } }
    @Published var previewOnOpen: Bool { didSet { save(previewOnOpen, "previewOnOpen") } }
    @Published var directPaste: Bool { didSet { save(directPaste, "directPaste") } }
    @Published var excluded: [String] { didSet { save(excluded, "excluded") } }
    @Published var shortcut: Shortcut { didSet { save(shortcut.rawValue, "shortcut") } }
    @Published var limit: Int {
        didSet {
            save(limit, "limit")
            perform { try store.prune(limit: limit) }
        }
    }

    var openSettings: () -> Void = {}
    var settingsChanged: () -> Void = {}
    var closePanel: () -> Void = {}
    var previewChanged: () -> Void = {}
    var openEditor: (Clip) -> Void = { _ in }
    var closeEditor: () -> Void = {}
    var unlockPanel: () -> Void = {}

    static let limits = [50, 100, 250, 500, 1000]
    private static let passwordApps = [
        "com.apple.Passwords", "com.apple.keychainaccess",
        "com.1password.1password", "com.bitwarden.desktop", "org.keepassxc.keepassxc",
    ]

    private let store: ClipStore
    private let monitor: ClipboardMonitor
    private let imageEditor: ImageEditor
    private let pasteboard: NSPasteboard
    private let defaults: UserDefaults
    private let thumbnails = NSCache<NSNumber, NSImage>()
    /// Off only in the self test, which cannot use Touch ID.
    var vaultRequiresUser = true
    private var unlocking: Task<Bool, Never>?
    private var keyServer: KeyServer?
    private let log = Logger(subsystem: "es.0xf1.copete", category: "app")

    init(store: ClipStore, pasteboard: NSPasteboard, defaults: UserDefaults, editFolder: URL) {
        self.store = store
        self.pasteboard = pasteboard
        self.defaults = defaults
        monitor = ClipboardMonitor(pasteboard: pasteboard)
        imageEditor = ImageEditor(
            folder: editFolder,
            isAppRunning: { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.previewApp).isEmpty },
            open: Self.openInPreviewApp)
        defaults.register(defaults: ["limit": Shared.defaultLimit, "excluded": Self.passwordApps])
        privateMode = defaults.bool(forKey: "privateMode")
        plainText = defaults.bool(forKey: "plainText")
        previewOnOpen = defaults.bool(forKey: "previewOnOpen")
        directPaste = defaults.bool(forKey: "directPaste")
        excluded = defaults.stringArray(forKey: "excluded") ?? []
        shortcut = Shortcut(rawValue: defaults.string(forKey: "shortcut") ?? "") ?? .none
        limit = defaults.integer(forKey: "limit")
        theme = Theme(rawValue: defaults.string(forKey: "theme") ?? "") ?? .system
        applyPolicy()
        reload()
    }

    static func live() throws -> AppModel {
        AppModel(store: try Shared.openStore(), pasteboard: .general, defaults: .standard,
                 editFolder: Shared.folder.appending(path: "Edits"))
    }

    /// Sample data in memory and a private pasteboard: real clips are never touched.
    static func demo() throws -> AppModel {
        let suite = "es.0xf1.copete.demo"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = try ClipStore(path: ":memory:")
        let samples = [
            (tr("Best regards,\nThe team", "Un saludo,\nEl equipo"), "com.apple.mail", "Mail"),
            ("git log --oneline --graph --all", "com.apple.Terminal", "Terminal"),
            (tr("The meeting moves to 10:30", "La reunión pasa a las 10:30"), "com.apple.Notes", tr("Notes", "Notas")),
            (tr("func greet(name: String) -> String {\n    \"Hello, \\(name)\"\n}", "func greet(name: String) -> String {\n    \"Hola, \\(name)\"\n}"), "com.apple.dt.Xcode", "Xcode"),
            (tr("A long paragraph that does not fit on one line of the panel, so its end is cut off", "Un párrafo largo que no cabe en una sola línea del panel y que por eso se recorta al final"), "com.apple.TextEdit", "TextEdit"),
            ("https://www.swift.org/documentation/", "com.apple.Safari", "Safari"),
        ]
        for (text, id, name) in samples {
            try store.add(CapturedClip(text: text, sourceBundleID: id, sourceName: name), limit: 500)
        }
        let picture = NSImage(size: NSSize(width: 640, height: 400), flipped: false) { bounds in
            NSGradient(starting: .systemTeal, ending: .systemIndigo)?.draw(in: bounds, angle: 60)
            BirdShape.draw(in: NSRect(x: 180, y: 60, width: 280, height: 280), color: .white)
            return true
        }
        if let image = picture.tiffRepresentation.flatMap(CapturedImage.init) {
            try store.add(CapturedClip(text: "", image: image, sourceBundleID: "com.apple.Preview",
                                       sourceName: tr("Preview", "Vista Previa")), limit: 500)
        }
        try store.add(CapturedClip(text: "", files: ["/System/Library/CoreServices/SystemVersion.plist"],
                                   sourceBundleID: "com.apple.finder", sourceName: "Finder"), limit: 500)
        if let last = try store.all().last {
            try store.update(id: last.id, name: tr("Email signature", "Firma del correo"), text: nil)
            try store.setPinned(true, id: last.id) }
        return AppModel(store: store, pasteboard: .withUniqueName(), defaults: defaults,
                        editFolder: URL.temporaryDirectory.appending(path: "copete-demo-edits"))
    }

    func start() {
        monitor.onCapture = { [weak self] clip in
            guard let self else { return }
            perform {
                try self.store.add(clip, limit: self.limit)
                // While locked, the clip has no number yet.
                Shared.setCurrentClip(self.store.isLocked ? nil : try self.store.newestID(), on: self.pasteboard, defaults: self.defaults)
            }
        }
        monitor.start()
        imageEditor.onSave = { [weak self] id, image in
            guard let self else { return }
            thumbnails.removeObject(forKey: id as NSNumber)
            perform { try self.store.replaceImage(id: id, with: image) }
        }
    }

    /// The command line tool gets the key from here, so that one Touch ID is enough for both.
    func startKeyServer() {
        keyServer = KeyServer(path: Shared.keySocket, lock: { [weak self] in self?.lock() }) { [weak self] mayAsk in
            guard let self, store.isEncrypted else { return nil }
            if store.isLocked { guard mayAsk, await unlock() else { return nil } }
            return store.key
        }
        if keyServer == nil { log.error("The key socket could not be created") }
    }

    // MARK: - Encryption

    var isLocked: Bool { store.isLocked }

    /// Hides the history until the next unlock, and forgets the key and everything already decrypted.
    func lock(closingPanel: Bool = true) {
        guard store.isEncrypted, !store.isLocked, !changingEncryption else { return }
        previewing = false
        if closingPanel { closePanel() }
        closeEditor()
        imageEditor.stop() // First, because it takes in the last changes. It also deletes the temporary images.
        store.lock()
        thumbnails.removeAllObjects()
        query = ""
        reload()
    }

    /// From the panel, which stays open to offer the opposite.
    func toggleLock() {
        if isLocked { unlockPanel() } else { lock(closingPanel: false) }
    }

    /// Asks for Touch ID if the history is locked. Whoever calls while it is being asked waits for the same answer.
    func unlock() async -> Bool {
        guard store.isLocked, let vault = store.vault else { return true }
        if let unlocking { return await unlocking.value }
        let task = Task { () -> Bool in
            do {
                // It waits for the user: not on the main thread.
                let key = try await Task.detached { [vaultRequiresUser] in
                    try vault.unlock(reason: Shared.unlockReason, asking: vaultRequiresUser)
                }.value
                try store.unlock(with: key, limit: limit)
                reload()
                return true
            } catch UnlockError.cancelled {
                return false
            } catch {
                log.error("Unlock: \(String(describing: error), privacy: .public)")
                showUnlockFailure(error)
                return false
            }
        }
        unlocking = task
        defer { unlocking = nil }
        return await task.value
    }

    private func showUnlockFailure(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = tr("Copete cannot unlock its history", "Copete no puede desbloquear su historial")
        alert.informativeText = String(describing: error)
        alert.addButton(withTitle: tr("OK", "Aceptar"))
        var startOver: NSButton?
        if case UnlockError.unusable = error {
            alert.informativeText += tr(".\n\nIt may have been encrypted on another Mac. You can delete it, pinned clips too, and start a new one.",
                                        ".\n\nPuede que se cifrara en otro Mac. Puedes borrarlo, también los clips fijados, y empezar uno nuevo.")
            startOver = alert.addButton(withTitle: tr("Delete the History", "Borrar el historial"))
            startOver?.hasDestructiveAction = true
        }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn, startOver != nil {
            perform { try store.reset() }
        }
    }

    /// Turning it on also asks for Touch ID: this proves that the history can be opened later.
    func setEncrypted(_ on: Bool) {
        guard on != store.isEncrypted, !changingEncryption else { return }
        changingEncryption = true
        Task {
            defer { changingEncryption = false }
            do {
                if on {
                    let (key, vault) = try await Task.detached { [vaultRequiresUser] in
                        let key = HistoryKey()
                        let vault = try Vault(protecting: key, requiresUser: vaultRequiresUser)
                        guard try vault.unlock(reason: tr("encrypt the clipboard history", "cifrar el historial del portapapeles"),
                                               asking: vaultRequiresUser) == key
                        else { throw UnlockError.unusable("wrong key") }
                        return (key, vault)
                    }.value
                    try store.encrypt(with: key, vault: vault)
                } else {
                    guard await unlock() else { return }
                    try store.decrypt()
                }
            } catch UnlockError.cancelled {
                // The switch goes back by itself.
            } catch {
                log.error("Encryption: \(String(describing: error), privacy: .public)")
                let alert = NSAlert()
                alert.messageText = on ? tr("The history could not be encrypted", "No se ha podido cifrar el historial")
                    : tr("The history could not be decrypted", "No se ha podido descifrar el historial")
                alert.informativeText = String(describing: error)
                alert.runModal()
            }
            reload()
        }
    }

    /// The command line tool has changed the history or the private mode.
    func readExternalChanges() {
        let value = defaults.bool(forKey: "privateMode")
        if value != privateMode { privateMode = value }
        reload()
    }

    /// Takes in the last changes and deletes the temporary files.
    func stop() {
        imageEditor.stop()
        keyServer?.stop()
    }

    private static let previewApp = "com.apple.Preview"

    private static func openInPreviewApp(_ file: URL, done: @escaping @MainActor () -> Void) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: previewApp) else { return }
        NSWorkspace.shared.open([file], withApplicationAt: app, configuration: .init()) { _, error in
            Task { @MainActor in
                if let error { NSAlert(error: error).runModal() }
                done()
            }
        }
    }

    var results: [Clip] { ClipSearch.filter(clips, query: query) }

    // MARK: - Actions

    func panelWillOpen() {
        query = ""
        selection = 0
        if #available(macOS 15.4, *) {
            clipboardBlocked = [.ask, .alwaysDeny].contains(pasteboard.accessBehavior)
        }
    }

    var selectedClip: Clip? {
        let results = results
        return results.indices.contains(selection) ? results[selection] : nil
    }

    func scrollToSelection() { scrollRequests += 1 }

    func moveSelection(by offset: Int) {
        selection = max(0, min(results.count - 1, selection + offset))
        scrollToSelection()
    }

    /// What choosing a clip does with the current settings.
    var clickVerb: String { directPaste && Paster.isAllowed ? tr("Paste", "Pegar") : tr("Copy", "Copiar") }

    func use(at index: Int, togglePlainText: Bool = false) {
        let results = results
        guard results.indices.contains(index) else { return }
        use(results[index], togglePlainText: togglePlainText)
    }

    func use(_ clip: Clip, togglePlainText: Bool = false) {
        if !clip.files.isEmpty {
            monitor.write(files: clip.files)
        } else if clip.imageSize != nil {
            guard let png = read({ try store.image(id: clip.id) }) else { return }
            monitor.write(png: png)
        } else {
            let rich = plainText == togglePlainText ? read { try store.richData(id: clip.id) } : nil
            monitor.write(text: clip.text, rtf: rich?.rtf, html: rich?.html)
        }
        Shared.setCurrentClip(clip.id, on: pasteboard, defaults: defaults)
        closePanel()
        perform { try store.moveToTop(id: clip.id) }
        if directPaste { Paster.paste() }
    }

    func togglePin(_ clip: Clip) { perform { try store.setPinned(!clip.pinned, id: clip.id) } }
    /// Images open in Preview; the rest, in Copete's own editor.
    func edit(_ clip: Clip) {
        guard clip.imageSize != nil else { return openEditor(clip) }
        closePanel()
        perform {
            guard let png = try store.image(id: clip.id) else { return }
            try imageEditor.edit(clipID: clip.id, png: png, name: clip.title)
        }
    }

    func update(_ clip: Clip, name: String, text: String?) {
        perform { try store.update(id: clip.id, name: name, text: text) }
    }

    func delete(_ clip: Clip) { perform { try store.delete(id: clip.id) } }

    func confirmClear() {
        closePanel()
        let alert = NSAlert()
        alert.messageText = tr("Clear the history?", "¿Borrar el historial?")
        alert.informativeText = tr("Pinned clips are kept. This cannot be undone.", "Los clips fijados se conservan. No se puede deshacer.")
        alert.addButton(withTitle: tr("Clear", "Borrar")).hasDestructiveAction = true
        alert.addButton(withTitle: tr("Cancel", "Cancelar")).keyEquivalent = "\u{1B}" // Only automatic for "Cancel".
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { perform { try store.clearUnpinned() } }
    }

    func openClipboardPrivacy() {
        closePanel()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!)
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                log.error("Launch at login: \(error.localizedDescription, privacy: .public)")
                NSAlert(error: error).runModal()
            }
        }
    }

    func fullImage(of clip: Clip) -> NSImage? {
        read { try store.image(id: clip.id) }.flatMap(NSImage.init(data:))
    }

    func thumbnail(of clip: Clip) -> NSImage? {
        if let cached = thumbnails.object(forKey: clip.id as NSNumber) { return cached }
        guard let data = read({ try store.thumbnail(id: clip.id) }), let image = NSImage(data: data) else { return nil }
        thumbnails.setObject(image, forKey: clip.id as NSNumber)
        return image
    }

    // MARK: - Helpers

    private func read<T>(_ query: () throws -> T?) -> T? {
        do { return try query() } catch {
            log.error("Store: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        applyPolicy()
        settingsChanged()
    }

    private func applyPolicy() {
        monitor.update(policy: RecordingPolicy(privateMode: privateMode, excludedBundleIDs: Set(excluded)))
    }

    private func perform(_ change: () throws -> Void) {
        do { try change() } catch { log.error("Store: \(String(describing: error), privacy: .public)") }
        reload()
    }

    private func reload() {
        do {
            encrypted = store.isEncrypted
            clips = store.isLocked ? [] : try store.all()
            imageEditor.keepOnly(Set(clips.map(\.id)))
            selection = max(0, min(selection, results.count - 1))
        } catch {
            log.error("Store: \(String(describing: error), privacy: .public)")
        }
    }
}
