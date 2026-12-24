import Foundation

/// Lets another app edit stored images: writes a temporary file and reports every time it is saved.
@MainActor
public final class ImageEditor {
    public var onSave: ((_ clipID: Int64, CapturedImage) -> Void)?

    private struct Session {
        let file: URL
        var stamp: Stamp?
        var opened = false
    }
    private struct Stamp: Equatable {
        let date: Date?
        let size: Int?
    }

    private let folder: URL
    private let isAppRunning: () -> Bool
    private let open: (URL, _ done: @escaping @MainActor () -> Void) -> Void
    private var sessions: [Int64: Session] = [:]
    private var timer: Timer?

    /// `folder` must be used only for this: anything left there from a previous run is deleted.
    /// `open` must call `done` once the app has been launched.
    public init(folder: URL, isAppRunning: @escaping () -> Bool,
                open: @escaping (URL, _ done: @escaping @MainActor () -> Void) -> Void) {
        self.folder = folder
        self.isAppRunning = isAppRunning
        self.open = open
        try? FileManager.default.removeItem(at: folder)
    }

    public func edit(clipID: Int64, png: Data, name: String) throws {
        if sessions[clipID] == nil {
            let own = folder.appending(path: "\(clipID)")
            // Only this user can read the images.
            try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let safeName = String(name.map { "/:\0\n".contains($0) ? "-" : $0 }.prefix(60))
            let file = own.appending(path: "\(safeName).png")
            try png.write(to: file)
            sessions[clipID] = Session(file: file, stamp: Self.stamp(file))
        }
        guard let file = sessions[clipID]?.file else { return }
        open(file) { [weak self] in self?.sessions[clipID]?.opened = true }
        startTimer()
    }

    /// Reports the files saved since the last call. Once the app is closed, deletes them.
    public func poll() {
        // Asked first, so that a save made just before closing is still found below.
        let running = isAppRunning()
        for (id, session) in sessions {
            let stamp = Self.stamp(session.file)
            if stamp != session.stamp {
                sessions[id]?.stamp = stamp
                if let data = try? Data(contentsOf: session.file), let image = CapturedImage(data: data) {
                    onSave?(id, image)
                }
            }
            if session.opened, !running { finish(id) }
        }
    }

    /// Forgets the clips that no longer exist.
    public func keepOnly(_ ids: Set<Int64>) {
        for id in sessions.keys where !ids.contains(id) { finish(id) }
    }

    public func stop() {
        poll()
        sessions.keys.forEach(finish)
    }

    private func finish(_ id: Int64) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        try? FileManager.default.removeItem(at: session.file.deletingLastPathComponent())
        if sessions.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private static func stamp(_ file: URL) -> Stamp? {
        guard let values = try? FileManager.default.attributesOfItem(atPath: file.path) else { return nil }
        return Stamp(date: values[.modificationDate] as? Date, size: values[.size] as? Int)
    }
}
