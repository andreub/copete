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

let tool = Tool(
    store: Shared.openStore,
    pasteboard: .general,
    defaults: Bundle.main.bundleIdentifier == Shared.bundleID
        ? .standard : UserDefaults(suiteName: Shared.bundleID) ?? .standard,
    input: { isatty(STDIN_FILENO) == 1 ? nil : FileHandle.standardInput.readDataToEndOfFile() },
    output: { try? FileHandle.standardOutput.write(contentsOf: $0) },
    errorOutput: { try? FileHandle.standardError.write(contentsOf: Data($0.utf8)) },
    outputIsTerminal: isatty(STDOUT_FILENO) == 1,
    notifyApp: { notify(Shared.changed) },
    openPanel: openPanel,
    home: .homeDirectory,
    environment: ProcessInfo.processInfo.environment)
exit(tool.run(Array(CommandLine.arguments.dropFirst())))
