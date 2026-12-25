import Foundation
import SQLite3

public struct StoreError: Error, CustomStringConvertible {
    public let description: String
    public init(description: String) { self.description = description }
}

/// Clip history in a local SQLite file. Not thread-safe: use it from one thread.
public final class ClipStore {
    private var db: OpaquePointer?
    /// Set if the history is encrypted.
    public private(set) var vault: Vault?
    /// Only while the history is encrypted and unlocked.
    public private(set) var key: HistoryKey?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private enum Value {
        case int(Int64), real(Double), text(String?), blob(Data?), null
    }

    /// `path` can be ":memory:".
    public init(path: String) throws {
        guard sqlite3_open(path, &db) == SQLITE_OK else {
            let message = lastError
            sqlite3_close(db)
            db = nil
            throw StoreError(description: message)
        }
        sqlite3_busy_timeout(db, 3_000) // The app and the command line tool share the file.
        // secure_delete overwrites deleted clips instead of leaving them in the file.
        try execute("PRAGMA secure_delete = ON")
        try migrate()
        try execute("CREATE INDEX IF NOT EXISTS clips_order ON clips (pinned DESC, seq DESC)")
        try execute("SELECT enclave_key, wrapped_key, inbox_key FROM vault") { [self] in
            vault = Vault(enclaveKey: Self.data($0, 0) ?? Data(), wrappedKey: Self.data($0, 1) ?? Data(),
                          inboxPublicKey: Self.data($0, 2) ?? Data())
        }
    }

    deinit { sqlite3_close(db) }

    /// Version 0 is either a new file or the first format, which only had text.
    /// Version 1 added images, version 2 added names and version 3 added encryption.
    private func migrate() throws {
        var version: Int64 = 0
        try execute("PRAGMA user_version") { version = sqlite3_column_int64($0, 0) }
        guard version < 3 else { return }
        var hasOldTable = false
        try execute("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'clips'") { _ in hasOldTable = true }

        try transaction {
            if version < 1 { try createTable(replacingOld: hasOldTable) }
            if version < 2 { try execute("ALTER TABLE clips ADD COLUMN name TEXT") }
            // In an encrypted history, secret has the text, and text and image_hash only have digests
            // that tell whether a clip is repeated. The other columns are encrypted in place.
            // Dates, sizes in pixels, the order and the pins are not encrypted.
            try execute("ALTER TABLE clips ADD COLUMN secret BLOB")
            try execute("CREATE TABLE vault (id INTEGER PRIMARY KEY CHECK (id = 1), enclave_key BLOB, wrapped_key BLOB, inbox_key BLOB)")
            // Clips copied while the history is locked.
            try execute("CREATE TABLE inbox (id INTEGER PRIMARY KEY AUTOINCREMENT, message BLOB NOT NULL)")
            try execute("PRAGMA user_version = 3")
        }
    }

    private func createTable(replacingOld: Bool) throws {
        if replacingOld {
            try execute("DROP INDEX IF EXISTS clips_order")
            try execute("ALTER TABLE clips RENAME TO clips_old")
        }
        // image_hash tells apart clips with the same text: it is the hash of an image,
        // "files" for copied files and empty for text.
        try execute("""
            CREATE TABLE clips (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                text TEXT NOT NULL,
                image_hash TEXT NOT NULL DEFAULT '',
                rtf BLOB, html BLOB,
                source_id TEXT, source_name TEXT,
                date REAL NOT NULL,
                seq INTEGER NOT NULL,
                pinned INTEGER NOT NULL DEFAULT 0,
                width INTEGER, height INTEGER,
                thumbnail BLOB, image BLOB,
                UNIQUE (text, image_hash)
            )
            """)
        if replacingOld {
            try execute("""
                INSERT INTO clips (id, text, rtf, html, source_id, source_name, date, seq, pinned)
                SELECT id, text, rtf, html, source_id, source_name, date, seq, pinned FROM clips_old
                """)
            try execute("DROP TABLE clips_old")
        }
    }

    private func transaction(_ changes: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try changes()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    // MARK: - Encryption

    public var isEncrypted: Bool { vault != nil }
    public var isLocked: Bool { vault != nil && key == nil }

    /// Encrypts everything already stored. `key` must be the one that `vault` protects.
    public func encrypt(with key: HistoryKey, vault: Vault) throws {
        guard !isEncrypted else { return }
        try transaction {
            try rewrite(from: nil, to: key)
            try execute("INSERT INTO vault (id, enclave_key, wrapped_key, inbox_key) VALUES (1, ?, ?, ?)",
                        [.blob(vault.enclaveKey), .blob(vault.wrappedKey), .blob(vault.inboxPublicKey)])
            // Nothing can be stored in the clear from now on, not even by a program that opened the file before.
            try execute("""
                CREATE TRIGGER clips_encrypted_insert BEFORE INSERT ON clips WHEN NEW.secret IS NULL
                BEGIN SELECT RAISE(ABORT, 'the history is encrypted'); END
                """)
            try execute("""
                CREATE TRIGGER clips_encrypted_update BEFORE UPDATE ON clips
                WHEN NEW.secret IS NULL OR typeof(NEW.name) = 'text'
                BEGIN SELECT RAISE(ABORT, 'the history is encrypted'); END
                """)
        }
        (self.vault, self.key) = (vault, key)
        try execute("VACUUM") // Leaves no trace of the clear text in the file.
    }

    /// Stores everything in the clear again.
    public func decrypt() throws {
        guard isEncrypted else { return }
        let key = try unlockedKey()
        try transaction {
            try dropEncryption()
            try rewrite(from: key, to: nil)
        }
        (vault, self.key) = (nil, nil)
        try execute("VACUUM")
    }

    /// Also takes in the clips that were copied while the history was locked.
    public func unlock(with key: HistoryKey, limit: Int) throws {
        guard let vault else { return }
        // Before trusting the key: with a wrong one, new clips could never be read.
        guard try key.inboxKey.publicKey.rawRepresentation == vault.inboxPublicKey else {
            throw UnlockError.unusable("wrong key")
        }
        self.key = key
        try transaction {
            var messages: [Data] = []
            try execute("SELECT message FROM inbox ORDER BY id") { Self.data($0, 0).map { messages.append($0) } }
            for message in messages {
                // One that cannot be read is lost anyway: it must not keep the rest locked.
                guard let data = try? Vault.openFromInbox(message, with: key),
                      let item = try? PropertyListDecoder().decode(InboxItem.self, from: data) else { continue }
                try insert(item.clip, date: item.date)
            }
            try execute("DELETE FROM inbox")
        }
        try prune(limit: limit)
    }

    /// Forgets the key. New clips wait in the inbox until the next unlock.
    public func lock() { key = nil }

    /// For a history that can no longer be decrypted: deletes everything, pinned clips too.
    public func reset() throws {
        try transaction {
            try execute("DELETE FROM clips")
            try execute("DELETE FROM inbox")
            try dropEncryption()
        }
        (vault, key) = (nil, nil)
        try execute("VACUUM")
    }

    private func dropEncryption() throws {
        try execute("DROP TRIGGER IF EXISTS clips_encrypted_insert")
        try execute("DROP TRIGGER IF EXISTS clips_encrypted_update")
        try execute("DELETE FROM vault")
    }

    private struct InboxItem: Codable {
        let clip: CapturedClip
        let date: Date
    }

    private func unlockedKey() throws -> HistoryKey? {
        if isLocked { throw UnlockError.cancelled }
        return key
    }

    private static let sealedTexts = ["name", "source_id", "source_name"]
    private static let sealedBlobs = ["rtf", "html", "thumbnail", "image"]

    /// One clip at a time, because images can take hundreds of megabytes.
    private func rewrite(from old: HistoryKey?, to new: HistoryKey?) throws {
        var ids: [Int64] = []
        try execute("SELECT id FROM clips") { ids.append(sqlite3_column_int64($0, 0)) }
        let columns = Self.sealedTexts + Self.sealedBlobs
        for id in ids {
            var text = "", hash = ""
            var values: [String: Data] = [:]
            try execute("SELECT text, secret, image_hash, \(columns.joined(separator: ", ")) FROM clips WHERE id = ?", [.int(id)]) { row in
                text = try Self.string(row, old == nil ? 0 : 1, "secret", old) ?? ""
                hash = Self.string(row, 2) ?? ""
                for (index, column) in columns.enumerated() { values[column] = try Self.data(row, Int32(index + 3), column, old) }
            }
            if let image = values["image"] { hash = Self.digest(CapturedImage.hash(of: image), new) }
            try execute("""
                UPDATE clips SET text = ?, secret = ?, image_hash = ?, \(columns.map { "\($0) = ?" }.joined(separator: ", "))
                WHERE id = ?
                """,
                [.text(Self.digest(text, new)), try Self.secret(text, new), .text(hash)]
                    + Self.sealedTexts.map { try Self.sealed(values[$0].map { String(decoding: $0, as: UTF8.self) }, $0, new) }
                    + Self.sealedBlobs.map { try Self.sealed(values[$0], $0, new) }
                    + [.int(id)])
        }
    }

    private static func sealed(_ data: Data?, _ column: String, _ key: HistoryKey?) throws -> Value {
        .blob(try data.map { try key?.seal($0, column: column) ?? $0 })
    }

    private static func sealed(_ text: String?, _ column: String, _ key: HistoryKey?) throws -> Value {
        guard let key else { return .text(text) }
        return try sealed(text.map { Data($0.utf8) }, column, key)
    }

    private static func secret(_ text: String, _ key: HistoryKey?) throws -> Value {
        key == nil ? .null : try sealed(text, "secret", key)
    }

    /// What stands for a text or an image hash when looking for the same clip. Images have no text.
    private static func digest(_ text: String, _ key: HistoryKey?) -> String {
        text.isEmpty ? "" : key?.digest(text) ?? text
    }

    private static func data(_ row: OpaquePointer, _ index: Int32, _ column: String, _ key: HistoryKey?) throws -> Data? {
        try data(row, index).map { try key?.open($0, column: column) ?? $0 }
    }

    private static func string(_ row: OpaquePointer, _ index: Int32, _ column: String, _ key: HistoryKey?) throws -> String? {
        try data(row, index, column, key).map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: - Clips

    /// Adds a clip, or moves it to the top if the same text or image is already stored.
    /// While the history is locked the clip waits, encrypted, until it is unlocked.
    public func add(_ clip: CapturedClip, date: Date = Date(), limit: Int) throws {
        if isLocked, let vault {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let message = try vault.sealForInbox(encoder.encode(InboxItem(clip: clip, date: date)))
            try execute("INSERT INTO inbox (message) VALUES (?)", [.blob(message)])
        } else {
            try insert(clip, date: date)
        }
        try prune(limit: limit)
    }

    private func insert(_ clip: CapturedClip, date: Date) throws {
        let key = try unlockedKey()
        let text = !clip.files.isEmpty ? clip.files.joined(separator: "\0") : clip.image == nil ? clip.text : ""
        try execute("""
            INSERT INTO clips (text, rtf, html, source_id, source_name, date,
                               image_hash, width, height, thumbnail, image, secret, seq)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, (SELECT IFNULL(MAX(seq), 0) + 1 FROM clips))
            ON CONFLICT(text, image_hash) DO UPDATE SET
                secret = excluded.secret, rtf = excluded.rtf, html = excluded.html,
                source_id = excluded.source_id, source_name = excluded.source_name,
                date = excluded.date, seq = excluded.seq
            """,
            [.text(Self.digest(text, key)),
             try Self.sealed(clip.rtf, "rtf", key), try Self.sealed(clip.html, "html", key),
             try Self.sealed(clip.sourceBundleID, "source_id", key), try Self.sealed(clip.sourceName, "source_name", key),
             .real(date.timeIntervalSince1970),
             .text(clip.files.isEmpty ? Self.digest(clip.image?.hash ?? "", key) : "files"),
             clip.image.map { .int(Int64($0.width)) } ?? .null,
             clip.image.map { .int(Int64($0.height)) } ?? .null,
             try Self.sealed(clip.image?.thumbnail, "thumbnail", key), try Self.sealed(clip.image?.png, "image", key),
             try Self.secret(text, key)])
    }

    /// The most recently copied or used first, by default after the pinned ones.
    public func all(pinnedFirst: Bool = true) throws -> [Clip] {
        let key = try unlockedKey()
        var clips: [Clip] = []
        try execute("""
            SELECT id, \(key == nil ? "text" : "secret"), source_id, source_name, date, pinned, width, height, name, image_hash = 'files'
            FROM clips ORDER BY \(pinnedFirst ? "pinned DESC, " : "")seq DESC
            """) { row in
            let text = try Self.string(row, 1, "secret", key) ?? ""
            let files = sqlite3_column_int(row, 9) == 0 ? [] : text.components(separatedBy: "\0")
            clips.append(Clip(
                id: sqlite3_column_int64(row, 0),
                text: files.isEmpty ? text : files.joined(separator: "\n"),
                sourceBundleID: try Self.string(row, 2, "source_id", key),
                sourceName: try Self.string(row, 3, "source_name", key),
                date: Date(timeIntervalSince1970: sqlite3_column_double(row, 4)),
                pinned: sqlite3_column_int(row, 5) != 0,
                name: try Self.string(row, 8, "name", key),
                files: files,
                imageSize: sqlite3_column_type(row, 6) == SQLITE_NULL ? nil : .init(
                    width: Int(sqlite3_column_int64(row, 6)), height: Int(sqlite3_column_int64(row, 7)))))
        }
        return clips
    }

    /// The last clip added or used, pinned or not.
    public func newestID() throws -> Int64? {
        var id: Int64?
        try execute("SELECT id FROM clips ORDER BY seq DESC LIMIT 1") { id = sqlite3_column_int64($0, 0) }
        return id
    }

    public func richData(id: Int64) throws -> (rtf: Data?, html: Data?) {
        let key = try unlockedKey()
        var result: (rtf: Data?, html: Data?) = (nil, nil)
        try execute("SELECT rtf, html FROM clips WHERE id = ?", [.int(id)]) { row in
            result = (try Self.data(row, 0, "rtf", key), try Self.data(row, 1, "html", key))
        }
        return result
    }

    /// The full image, as PNG.
    public func image(id: Int64) throws -> Data? { try blob("image", id: id) }
    public func thumbnail(id: Int64) throws -> Data? { try blob("thumbnail", id: id) }

    private func blob(_ column: String, id: Int64) throws -> Data? {
        let key = try unlockedKey()
        var result: Data?
        try execute("SELECT \(column) FROM clips WHERE id = ?", [.int(id)]) { result = try Self.data($0, 0, column, key) }
        return result
    }

    public func moveToTop(id: Int64) throws {
        try execute("UPDATE clips SET seq = (SELECT MAX(seq) + 1 FROM clips) WHERE id = ?", [.int(id)])
    }

    public func setPinned(_ pinned: Bool, id: Int64) throws {
        try execute("UPDATE clips SET pinned = ? WHERE id = ?", [.int(pinned ? 1 : 0), .int(id)])
    }

    /// An empty name removes it. New text loses its formatting, and replaces any clip that already had it.
    /// `text` is ignored for images and files.
    public func update(id: Int64, name: String, text: String?) throws {
        let key = try unlockedKey()
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try transaction {
            var changed = false
            let digest = text.map { Self.digest($0, key) }
            if let digest {
                try execute("SELECT 1 FROM clips WHERE id = ? AND image_hash = '' AND text <> ?",
                            [.int(id), .text(digest)]) { _ in changed = true }
            }
            if changed, let text, let digest {
                let same = "text = ? AND image_hash = '' AND id <> ?"
                try execute("UPDATE clips SET pinned = 1 WHERE id = ? AND EXISTS (SELECT 1 FROM clips WHERE \(same) AND pinned = 1)",
                            [.int(id), .text(digest), .int(id)])
                try execute("DELETE FROM clips WHERE \(same)", [.text(digest), .int(id)])
                try execute("UPDATE clips SET text = ?, secret = ?, rtf = NULL, html = NULL WHERE id = ?",
                            [.text(digest), try Self.secret(text, key), .int(id)])
            }
            try execute("UPDATE clips SET name = ? WHERE id = ?", [try Self.sealed(name.isEmpty ? nil : name, "name", key), .int(id)])
        }
    }

    /// Keeps the name and the pin. Replaces any clip that already had the same image.
    public func replaceImage(id: Int64, with image: CapturedImage) throws {
        let key = try unlockedKey()
        let hash = Self.digest(image.hash, key)
        try transaction {
            let same = "text = '' AND image_hash = ? AND id <> ?"
            try execute("""
                UPDATE clips SET pinned = 1 WHERE id = ? AND image IS NOT NULL
                    AND EXISTS (SELECT 1 FROM clips WHERE \(same) AND pinned = 1)
                """, [.int(id), .text(hash), .int(id)])
            try execute("DELETE FROM clips WHERE \(same)", [.text(hash), .int(id)])
            try execute("""
                UPDATE clips SET image_hash = ?, width = ?, height = ?, thumbnail = ?, image = ?
                WHERE id = ? AND image IS NOT NULL
                """, [.text(hash), .int(Int64(image.width)), .int(Int64(image.height)),
                      try Self.sealed(image.thumbnail, "thumbnail", key), try Self.sealed(image.png, "image", key), .int(id)])
        }
    }

    public func delete(id: Int64) throws {
        try execute("DELETE FROM clips WHERE id = ?", [.int(id)])
    }

    public func clearUnpinned() throws {
        try execute("DELETE FROM clips WHERE pinned = 0")
        try execute("DELETE FROM inbox")
        try execute("VACUUM") // Give the space used by images back to the disk.
    }

    /// Pinned clips never expire and do not count towards the limit.
    /// The oldest images also go once all of them take more than `imageBytes`.
    /// The clips that wait for the history to be unlocked have the same limits, apart.
    public func prune(limit: Int, imageBytes: Int = 500_000_000) throws {
        try execute("""
            DELETE FROM clips WHERE pinned = 0 AND id NOT IN
                (SELECT id FROM clips WHERE pinned = 0 ORDER BY seq DESC LIMIT ?)
            """, [.int(Int64(max(1, limit)))])
        try execute("""
            DELETE FROM clips WHERE id IN (
                SELECT id FROM (
                    SELECT id, SUM(LENGTH(image)) OVER (ORDER BY seq DESC) AS total
                    FROM clips WHERE pinned = 0 AND image IS NOT NULL)
                WHERE total > ?)
            """, [.int(Int64(imageBytes))])
        try execute("""
            DELETE FROM inbox WHERE id IN (
                SELECT id FROM (
                    SELECT id, ROW_NUMBER() OVER newest AS position, SUM(LENGTH(message)) OVER newest AS total
                    FROM inbox WINDOW newest AS (ORDER BY id DESC))
                WHERE position > ? OR total > ?)
            """, [.int(Int64(max(1, limit))), .int(Int64(imageBytes))])
    }

    // MARK: - SQLite

    private var lastError: String {
        db.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "SQLite error"
    }

    private func execute(_ sql: String, _ values: [Value] = [],
                         row: (OpaquePointer) throws -> Void = { _ in }) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw StoreError(description: lastError)
        }
        defer { sqlite3_finalize(statement) }
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let status: Int32
            switch value {
            case .int(let number): status = sqlite3_bind_int64(statement, index, number)
            case .real(let number): status = sqlite3_bind_double(statement, index, number)
            case .text(let string?):
                // Explicit length, so that text containing NUL is not cut short.
                let bytes = Array(string.utf8)
                status = bytes.withUnsafeBytes {
                    sqlite3_bind_text(statement, index,
                                      $0.bindMemory(to: CChar.self).baseAddress ?? UnsafePointer(bitPattern: 1),
                                      Int32(bytes.count), Self.transient)
                }
            case .blob(let data?):
                status = data.withUnsafeBytes {
                    sqlite3_bind_blob(statement, index, $0.baseAddress, Int32(data.count), Self.transient)
                }
            case .text(nil), .blob(nil), .null: status = sqlite3_bind_null(statement, index)
            }
            guard status == SQLITE_OK else { throw StoreError(description: lastError) }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: try row(statement)
            case SQLITE_DONE: return
            default: throw StoreError(description: lastError)
            }
        }
    }

    private static func data(_ row: OpaquePointer, _ column: Int32) -> Data? {
        guard sqlite3_column_type(row, column) != SQLITE_NULL else { return nil }
        guard let bytes = sqlite3_column_blob(row, column) else { return Data() }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(row, column)))
    }

    private static func string(_ row: OpaquePointer, _ column: Int32) -> String? {
        data(row, column).map { String(decoding: $0, as: UTF8.self) }
    }
}
