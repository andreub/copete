import AppKit
import CryptoKit
import Foundation
import LocalAuthentication
import Testing
@testable import CopeteCore

@Suite struct EncryptionTests {
    let path = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite").path
    let key = HistoryKey()

    /// Without the Secure Enclave, so that it also runs on machines that do not have it.
    func vault(_ key: HistoryKey) throws -> Vault {
        Vault(enclaveKey: Data([1]), wrappedKey: Data([2]), inboxPublicKey: try key.inboxKey.publicKey.rawRepresentation)
    }
    func picture(_ width: Int) throws -> CapturedImage {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        return try #require(CapturedImage(data: png))
    }
    func fill(_ store: ClipStore) throws {
        try store.add(CapturedClip(text: "needle-text ñ\0end", rtf: Data("needle-rtf".utf8), html: Data("needle-html".utf8),
                                   sourceBundleID: "needle.bundle", sourceName: "needle-app"), limit: 100)
        try store.update(id: 1, name: "needle-name", text: nil)
        try store.setPinned(true, id: 1)
        try store.add(CapturedClip(text: "", image: picture(30)), limit: 100)
        try store.add(CapturedClip(text: "", files: ["/needle/a", "/needle/b"]), limit: 100)
        try store.add(CapturedClip(text: ""), limit: 100)
    }
    func fileContains(_ text: String) throws -> Bool {
        try ["", "-journal", "-wal"].contains {
            guard FileManager.default.fileExists(atPath: path + $0) else { return false }
            return try Data(contentsOf: URL(filePath: path + $0)).range(of: Data(text.utf8)) != nil
        }
    }
    func remove() { try? FileManager.default.removeItem(atPath: path) }

    @Test func nothingReadableStaysOnDiskAndNothingIsLost() throws {
        defer { remove() }
        let png = try picture(30).png
        let hash = try picture(30).hash
        let before: [Clip]
        do {
            let store = try ClipStore(path: path)
            try fill(store)
            before = try store.all()
            #expect(try fileContains("needle"))
            try store.encrypt(with: key, vault: vault(key))
            #expect(try store.all() == before)
        }
        #expect(try !fileContains("needle"))
        #expect(try !fileContains(hash))
        #expect(try !fileContains("IHDR")) // Neither the image nor its thumbnail.
        #expect(try !fileContains(String(decoding: key.data, as: UTF8.self)))

        let store = try ClipStore(path: path)
        #expect(store.isLocked)
        #expect(throws: UnlockError.self) { try store.all() }
        #expect(throws: UnlockError.self) { try store.image(id: 2) }
        #expect(throws: UnlockError.self) { try store.update(id: 1, name: "x", text: nil) }
        #expect(throws: UnlockError.self) { try store.decrypt() }
        #expect(throws: UnlockError.self) { try store.unlock(with: HistoryKey(), limit: 100) }
        #expect(store.isLocked)
        try store.unlock(with: key, limit: 100)
        #expect(try store.all() == before)
        #expect(try store.richData(id: 1).rtf == Data("needle-rtf".utf8))
        #expect(try store.image(id: 2) == png)

        try store.decrypt()
        #expect(!store.isEncrypted)
        let open = try ClipStore(path: path)
        #expect(try open.all() == before)
        #expect(try open.richData(id: 1).html == Data("needle-html".utf8))
        #expect(try open.image(id: 2) == png)
        try open.add(CapturedClip(text: "", image: picture(30)), limit: 100) // Its hash is back too.
        #expect(try open.all().count == before.count)
    }

    @Test func worksTheSameWhenEncrypted() throws {
        defer { remove() }
        let store = try ClipStore(path: path)
        try store.encrypt(with: key, vault: vault(key))
        try fill(store)
        #expect(try !fileContains("needle"))
        let count = try store.all().count
        try fill(store) // Repeated clips move to the top.
        #expect(try store.all().count == count)
        let clip = try #require(try store.all().first)
        #expect(clip.name == "needle-name" && clip.pinned && clip.sourceName == "needle-app")

        try store.add(CapturedClip(text: "other", rtf: Data([1])), limit: 100)
        let other = try #require(try store.newestID())
        try store.update(id: other, name: "", text: clip.text) // Replaces the clip that had that text.
        #expect(try store.all().count == count)
        #expect(try store.all().first { $0.id == other }?.pinned == true)
        #expect(try store.richData(id: other).rtf == nil)

        try store.replaceImage(id: 2, with: picture(50))
        #expect(try store.all().first { $0.id == 2 }?.imageSize?.width == 50)
        #expect(try store.image(id: 2) == picture(50).png)
        #expect(try !fileContains("needle"))
    }

    @Test func clipsCopiedWhileLockedWaitEncrypted() throws {
        defer { remove() }
        do {
            let store = try ClipStore(path: path)
            try store.add(CapturedClip(text: "old"), limit: 100)
            try store.encrypt(with: key, vault: vault(key))
        }
        let date = Date(timeIntervalSince1970: 1_000)
        let store = try ClipStore(path: path)
        try store.add(CapturedClip(text: "needle\0one", sourceName: "needle-app"), date: date, limit: 100)
        try store.add(CapturedClip(text: "", image: picture(30)), limit: 100)
        try store.add(CapturedClip(text: "old"), limit: 100)
        #expect(store.isLocked)
        #expect(try !fileContains("needle"))
        try store.unlock(with: key, limit: 100)
        let clips = try store.all()
        #expect(clips.map(\.text) == ["old", "", "needle\0one"])
        #expect(clips.last?.date == date)
        #expect(try store.image(id: clips[1].id) == picture(30).png)

        // Only the newest wait, and clearing the history clears them too.
        let locked = try ClipStore(path: path)
        for number in 1...5 { try locked.add(CapturedClip(text: "\(number)"), limit: 2) }
        try locked.unlock(with: key, limit: 100)
        #expect(try locked.all().prefix(2).map(\.text) == ["5", "4"])
        #expect(try !locked.all().contains { $0.text == "3" })
        let cleared = try ClipStore(path: path)
        try cleared.add(CapturedClip(text: "gone"), limit: 100)
        try cleared.clearUnpinned()
        try cleared.unlock(with: key, limit: 100)
        #expect(try cleared.all().isEmpty)
    }

    @Test func lockingHidesTheHistoryAndKeepsRecording() throws {
        defer { remove() }
        let store = try ClipStore(path: path)
        store.lock()
        #expect(!store.isLocked) // Without encryption there is nothing to lock.
        try store.add(CapturedClip(text: "before"), limit: 100)
        try store.encrypt(with: key, vault: vault(key))
        store.lock()
        #expect(store.isLocked && store.key == nil)
        #expect(throws: UnlockError.self) { try store.all() }
        try store.add(CapturedClip(text: "needle"), limit: 100)
        #expect(try !fileContains("needle"))
        try store.unlock(with: key, limit: 100)
        #expect(try store.all().map(\.text) == ["needle", "before"])
    }

    /// For example the tool, or an older Copete, that opened the file before it was encrypted.
    @Test func aStaleConnectionCannotStoreClearText() throws {
        defer { remove() }
        let stale = try ClipStore(path: path), store = try ClipStore(path: path)
        try store.add(CapturedClip(text: "a"), limit: 100)
        try store.encrypt(with: key, vault: vault(key))
        #expect(throws: StoreError.self) { try stale.add(CapturedClip(text: "needle"), limit: 100) }
        #expect(throws: StoreError.self) { try stale.update(id: 1, name: "needle", text: nil) }
        #expect(try !fileContains("needle"))
        #expect(try store.all().map(\.text) == ["a"])
    }

    @Test func resetStartsOver() throws {
        defer { remove() }
        do { try ClipStore(path: path).encrypt(with: key, vault: vault(key)) }
        let store = try ClipStore(path: path)
        try store.add(CapturedClip(text: "a"), limit: 100)
        try store.reset()
        #expect(!store.isEncrypted)
        try store.add(CapturedClip(text: "b"), limit: 100)
        #expect(try ClipStore(path: path).all().map(\.text) == ["b"])
    }

    @Test func dataCannotMoveToAnotherColumn() throws {
        let sealed = try key.seal(Data([1]), column: "name")
        #expect(try key.open(sealed, column: "name") == Data([1]))
        #expect(throws: (any Error).self) { try key.open(sealed, column: "secret") }
    }

    @Test(.enabled(if: SecureEnclave.isAvailable)) func theSecureEnclaveGivesTheKeyBack() throws {
        let silent = LAContext()
        silent.interactionNotAllowed = true
        #expect(try Vault(protecting: key, requiresUser: false).open(with: silent) == key)
        // The real one does nothing without the user.
        #expect(throws: UnlockError.self) { try Vault(protecting: key).open(with: silent) }
    }
}

@MainActor private final class Counter { var count = 0; nonisolated init() {} }

@Suite struct KeyChannelTests {
    // Not in the temporary folder: its path can be too long for a socket.
    let path = "/tmp/copete-\(UUID().uuidString.prefix(8)).sock"

    func ask(_ mayAsk: Bool) async -> KeyChannel.Reply {
        await Task.detached { [path] in KeyChannel.request(at: path, mayAsk: mayAsk) }.value
    }

    @Test func givesTheKeyOnlyWhenUnlockedAndTrusted() async throws {
        #expect(await ask(true) == .unavailable)
        let key = HistoryKey()
        let server = try #require(KeyServer(path: path, trusts: { _ in true }) { $0 ? key : nil })
        #expect(await ask(true) == .key(key))
        #expect(await ask(false) == .locked)
        server.stop()
        #expect(await ask(true) == .unavailable)

        // Locking has finished when the answer arrives. It does not need to be the copete command.
        let locks = Counter()
        let locking = try #require(KeyServer(path: path, trusts: { _ in false }, lock: { locks.count += 1 }) { _ in key })
        let locked = await Task.detached { [path] in KeyChannel.lock(at: path) }.value
        #expect(locked)
        #expect(await locks.count == 1)
        locking.stop()
        #expect(KeyChannel.lock(at: path)) // Closed: nothing to forget.

        // The test program is not the copete command.
        let strict = try #require(KeyServer(path: path) { _ in key })
        #expect(await ask(true) == .unavailable)
        strict.stop()
    }
}
