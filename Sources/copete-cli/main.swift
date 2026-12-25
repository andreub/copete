import AppKit
import CopeteCLI
import CopeteCore

func notify(_ name: Notification.Name) {
    DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: nil, deliverImmediately: true)
}

func openPanel() throws {
    if !NSRunningApplication.runningApplications(withBundleIdentifier: Shared.bundleID).isEmpty {
        return notify(Shared.showPanel)
    }
    // The tool lives in Copete.app/Contents/Helpers.
    let own = Bundle.main.executableURL?.resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let app = own?.pathExtension == "app" ? own?.path : nil
    let open = Process()
    open.executableURL = URL(filePath: "/usr/bin/open")
    open.arguments = (app.map { [$0] } ?? ["-b", Shared.bundleID]) + ["--args", Shared.showPanelArgument]
    try open.run()
    open.waitUntilExit()
    if open.terminationStatus != 0 { throw StoreError(description: tr("could not open Copete", "no se ha podido abrir Copete")) }
}

nonisolated(unsafe) let defaults = Bundle.main.bundleIdentifier == Shared.bundleID
    ? UserDefaults.standard : UserDefaults(suiteName: Shared.bundleID) ?? .standard

/// Uses the key of the app if it is open. Otherwise it asks the user.
func openStore(mayAsk: Bool) throws -> ClipStore {
    let store = try Shared.openStore()
    guard store.isLocked, let vault = store.vault else { return store }
    let limit = defaults.integer(forKey: "limit")
    let key: HistoryKey
    switch KeyChannel.request(at: Shared.keySocket, mayAsk: mayAsk) {
    case .key(let shared): key = shared
    case .unavailable where mayAsk: key = try vault.unlock(reason: Shared.unlockReason)
    case .locked, .unavailable: throw UnlockError.cancelled
    }
    try store.unlock(with: key, limit: limit > 0 ? limit : Shared.defaultLimit)
    return store
}

func requireEncryption() throws {
    guard try Shared.openStore().isEncrypted else {
        throw StoreError(description: tr("the history is not encrypted: turn it on in the settings first", "el historial no está cifrado: actívalo antes en los ajustes"))
    }
}

func lock() throws {
    try requireEncryption()
    guard KeyChannel.lock(at: Shared.keySocket) else {
        throw StoreError(description: tr("Copete does not answer: the history may still be unlocked", "Copete no responde: puede que el historial siga desbloqueado"))
    }
}

/// The app is what stays unlocked: this program ends and forgets the key.
func unlock() throws {
    try requireEncryption()
    switch KeyChannel.request(at: Shared.keySocket, mayAsk: true) {
    case .key: break
    case .locked: throw UnlockError.cancelled
    case .unavailable:
        throw StoreError(description: tr("Copete is closed, or signed with another certificate: open its panel to unlock the history", "Copete está cerrado o firmado con otro certificado: abre su panel para desbloquear el historial"))
    }
}

let tool = Tool(
    store: openStore,
    pasteboard: .general,
    defaults: defaults,
    input: { isatty(STDIN_FILENO) == 1 ? nil : FileHandle.standardInput.readDataToEndOfFile() },
    output: { try? FileHandle.standardOutput.write(contentsOf: $0) },
    errorOutput: { try? FileHandle.standardError.write(contentsOf: Data($0.utf8)) },
    outputIsTerminal: isatty(STDOUT_FILENO) == 1,
    notifyApp: { notify(Shared.changed) },
    openPanel: openPanel,
    lock: lock,
    unlock: unlock,
    home: .homeDirectory,
    environment: ProcessInfo.processInfo.environment)
exit(tool.run(Array(CommandLine.arguments.dropFirst())))
