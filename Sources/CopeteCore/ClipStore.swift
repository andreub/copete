import Foundation
import SQLite3

public struct StoreError: Error, CustomStringConvertible {
    public let description: String
    public init(description: String) { self.description = description }
}

/// Clip history in a local SQLite file. Not thread-safe: use it from one thread.
public final class ClipStore {
    private var db: OpaquePointer?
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
    }

    deinit { sqlite3_close(db) }

    /// Version 0 is either a new file or the first format, which only had text.
    /// Version 1 added images and version 2 added names.
    private func migrate() throws {
        var version: Int64 = 0
        try execute("PRAGMA user_version") { version = sqlite3_column_int64($0, 0) }
        guard version < 2 else { return }
        var hasOldTable = false
        try execute("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'clips'") { _ in hasOldTable = true }

        try transaction {
            if version < 1 { try createTable(replacingOld: hasOldTable) }
            try execute("ALTER TABLE clips ADD COLUMN name TEXT")
            try execute("PRAGMA user_version = 2")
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

    /// Adds a clip, or moves it to the top if the same text or image is already stored.
    public func add(_ clip: CapturedClip, date: Date = Date(), limit: Int) throws {
        let text = !clip.files.isEmpty ? clip.files.joined(separator: "\0") : clip.image == nil ? clip.text : ""
        try execute("""
            INSERT INTO clips (text, rtf, html, source_id, source_name, date,
                               image_hash, width, height, thumbnail, image, seq)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, (SELECT IFNULL(MAX(seq), 0) + 1 FROM clips))
            ON CONFLICT(text, image_hash) DO UPDATE SET
                rtf = excluded.rtf, html = excluded.html,
                source_id = excluded.source_id, source_name = excluded.source_name,
                date = excluded.date, seq = excluded.seq
            """,
            [.text(text), .blob(clip.rtf), .blob(clip.html),
             .text(clip.sourceBundleID), .text(clip.sourceName),
             .real(date.timeIntervalSince1970),
             .text(clip.files.isEmpty ? clip.image?.hash ?? "" : "files"),
             clip.image.map { .int(Int64($0.width)) } ?? .null,
             clip.image.map { .int(Int64($0.height)) } ?? .null,
             .blob(clip.image?.thumbnail), .blob(clip.image?.png)])
        try prune(limit: limit)
    }

    /// The most recently copied or used first, by default after the pinned ones.
    public func all(pinnedFirst: Bool = true) throws -> [Clip] {
        var clips: [Clip] = []
        try execute("""
            SELECT id, text, source_id, source_name, date, pinned, width, height, name, image_hash = 'files'
            FROM clips ORDER BY \(pinnedFirst ? "pinned DESC, " : "")seq DESC
            """) { row in
            let text = Self.string(row, 1) ?? ""
            let files = sqlite3_column_int(row, 9) == 0 ? [] : text.components(separatedBy: "\0")
            clips.append(Clip(
                id: sqlite3_column_int64(row, 0),
                text: files.isEmpty ? text : files.joined(separator: "\n"),
                sourceBundleID: Self.string(row, 2),
                sourceName: Self.string(row, 3),
                date: Date(timeIntervalSince1970: sqlite3_column_double(row, 4)),
                pinned: sqlite3_column_int(row, 5) != 0,
                name: Self.string(row, 8),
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
        var result: (rtf: Data?, html: Data?) = (nil, nil)
        try execute("SELECT rtf, html FROM clips WHERE id = ?", [.int(id)]) { row in
            result = (Self.data(row, 0), Self.data(row, 1))
        }
        return result
    }

    /// The full image, as PNG.
    public func image(id: Int64) throws -> Data? { try blob("image", id: id) }
    public func thumbnail(id: Int64) throws -> Data? { try blob("thumbnail", id: id) }

    private func blob(_ column: String, id: Int64) throws -> Data? {
        var result: Data?
        try execute("SELECT \(column) FROM clips WHERE id = ?", [.int(id)]) { result = Self.data($0, 0) }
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
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try transaction {
            var changed = false
            if let text {
                try execute("SELECT 1 FROM clips WHERE id = ? AND image_hash = '' AND text <> ?",
                            [.int(id), .text(text)]) { _ in changed = true }
            }
            if changed {
                let same = "text = ? AND image_hash = '' AND id <> ?"
                try execute("UPDATE clips SET pinned = 1 WHERE id = ? AND EXISTS (SELECT 1 FROM clips WHERE \(same) AND pinned = 1)",
                            [.int(id), .text(text), .int(id)])
                try execute("DELETE FROM clips WHERE \(same)", [.text(text), .int(id)])
                try execute("UPDATE clips SET text = ?, rtf = NULL, html = NULL WHERE id = ?", [.text(text), .int(id)])
            }
            try execute("UPDATE clips SET name = ? WHERE id = ?", [.text(name.isEmpty ? nil : name), .int(id)])
        }
    }

    /// Keeps the name and the pin. Replaces any clip that already had the same image.
    public func replaceImage(id: Int64, with image: CapturedImage) throws {
        let hash = image.hash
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
                      .blob(image.thumbnail), .blob(image.png), .int(id)])
        }
    }

    public func delete(id: Int64) throws {
        try execute("DELETE FROM clips WHERE id = ?", [.int(id)])
    }

    public func clearUnpinned() throws {
        try execute("DELETE FROM clips WHERE pinned = 0")
        try execute("VACUUM") // Give the space used by images back to the disk.
    }

    /// Pinned clips never expire and do not count towards the limit.
    /// The oldest images also go once all of them take more than `imageBytes`.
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
    }

    // MARK: - SQLite

    private var lastError: String {
        db.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "SQLite error"
    }

    private func execute(_ sql: String, _ values: [Value] = [],
                         row: (OpaquePointer) -> Void = { _ in }) throws {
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
            case SQLITE_ROW: row(statement)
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
