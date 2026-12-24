import Foundation

/// What the app and the command line tool have in common.
public enum Shared {
    public static let bundleID = "es.0xf1.copete"
    public static let folder = URL.applicationSupportDirectory.appending(path: "Copete")

    /// Sent by the tool. They carry no data: the app reads the history and the settings again.
    public static let changed = Notification.Name("es.0xf1.copete.changed")
    public static let showPanel = Notification.Name("es.0xf1.copete.show-panel")
    /// Launch argument with the same meaning as `showPanel`.
    public static let showPanelArgument = "--show-panel"

    public static let defaultLimit = 500

    public static func openStore() throws -> ClipStore {
        // Only this user can read the history.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return try ClipStore(path: folder.appending(path: "clips.sqlite").path)
    }
}
