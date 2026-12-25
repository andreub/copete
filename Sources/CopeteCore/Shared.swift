import AppKit

/// What the app and the command line tool have in common.
public enum Shared {
    public static let bundleID = "es.0xf1.copete"
    public static let folder = URL.applicationSupportDirectory.appending(path: "Copete")

    /// Sent by the tool. They carry no data: the app reads the history and the settings again.
    public static let changed = Notification.Name("es.0xf1.copete.changed")
    public static let showPanel = Notification.Name("es.0xf1.copete.show-panel")
    /// Launch argument with the same meaning as `showPanel`.
    public static let showPanelArgument = "--show-panel"

    /// Where the open app gives the history key to the tool.
    public static let keySocket = folder.appending(path: "key.sock").path

    public static let unlockReason = tr("unlock the clipboard history", "desbloquear el historial del portapapeles")

    public static let defaultLimit = 500

    /// Remembers which clip is on the pasteboard, so that it can be told later without reading its
    /// content: macOS may ask the user for permission for that.
    public static func setCurrentClip(_ id: Int64?, on pasteboard: NSPasteboard, defaults: UserDefaults) {
        defaults.set(id.map { ["clip": Int($0), "changeCount": pasteboard.changeCount] }, forKey: "currentClip")
    }

    /// nil if something else has been copied since, for example a password.
    public static func currentClip(on pasteboard: NSPasteboard, defaults: UserDefaults) -> Int64? {
        guard let saved = defaults.dictionary(forKey: "currentClip") as? [String: Int],
              saved["changeCount"] == pasteboard.changeCount else { return nil }
        return saved["clip"].map(Int64.init)
    }

    public static func openStore() throws -> ClipStore {
        // Only this user can read the history.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return try ClipStore(path: folder.appending(path: "clips.sqlite").path)
    }
}
