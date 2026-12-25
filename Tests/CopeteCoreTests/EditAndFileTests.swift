import AppKit
import SQLite3
import Testing
@testable import CopeteCore

@Suite struct EditAndFileTests {
    let store: ClipStore
    init() throws { store = try ClipStore(path: ":memory:") }

    func add(_ clip: CapturedClip) throws -> Int64 {
        try store.add(clip, limit: 100)
        return try #require(try store.all().first { !$0.pinned }).id
    }
    func clip(_ id: Int64) throws -> Clip { try #require(try store.all().first { $0.id == id }) }

    @Test func namesAreShownSearchedAndKeptWhenCopiedAgain() throws {
        let id = try add(CapturedClip(text: "ES00"))
        try store.update(id: id, name: "  Cuenta ", text: nil)
        _ = try add(CapturedClip(text: "ES00"))
        #expect(try clip(id).title == "Cuenta")
        #expect(ClipSearch.filter(try store.all(), query: "cuenta").count == 1)
        #expect(ClipSearch.filter(try store.all(), query: "es00").count == 1)
        try store.update(id: id, name: " ", text: nil)
        #expect(try clip(id).title == "ES00")
    }

    @Test func onlyChangedTextLosesFormatting() throws {
        let id = try add(CapturedClip(text: "a", rtf: Data([1])))
        try store.update(id: id, name: "n", text: "a")
        #expect(try store.richData(id: id).rtf == Data([1]))
        try store.update(id: id, name: "n", text: "b")
        #expect(try store.richData(id: id).rtf == nil)
        #expect(try clip(id).text == "b")
    }

    @Test func editingIntoAnExistingTextMergesAndKeepsThePin() throws {
        let old = try add(CapturedClip(text: "a"))
        let new = try add(CapturedClip(text: "b"))
        try store.setPinned(true, id: old)
        try store.update(id: new, name: "", text: "a")
        let clips = try store.all()
        #expect(clips.map(\.id) == [new])
        #expect(clips[0].pinned)
    }

    @Test func filesAreSeparateFromTheirPathAsText() throws {
        let paths = ["/tmp/uno.txt", "/tmp/dos\nlíneas.txt"]
        let id = try add(CapturedClip(text: "", files: paths))
        _ = try add(CapturedClip(text: "/tmp/uno.txt"))
        _ = try add(CapturedClip(text: "", files: ["/tmp/uno.txt"]))
        #expect(try store.all().count == 3)
        #expect(try clip(id).files == paths)
        #expect(try clip(id).title.hasPrefix(tr("2 files: uno.txt", "2 archivos: uno.txt")) == true)
        try store.update(id: id, name: "", text: "x")
        #expect(try clip(id).files == paths)
    }

    /// Version 1 had no names, and version 2 no encryption.
    @Test(arguments: [("ALTER TABLE clips DROP COLUMN name;", 1), ("", 2)])
    func upgradesEarlierFormats(undo: String, version: Int) throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: path) }
        do { try ClipStore(path: path).add(CapturedClip(text: "a"), limit: 5) }
        var db: OpaquePointer?
        #expect(sqlite3_open(path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "\(undo) ALTER TABLE clips DROP COLUMN secret; DROP TABLE vault; DROP TABLE inbox; PRAGMA user_version = \(version)", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        #expect(try ClipStore(path: path).all().map(\.text) == ["a"])
    }

    @MainActor @Test func filesRoundTripThroughThePasteboard() {
        let source = NSPasteboard.withUniqueName(), target = NSPasteboard.withUniqueName()
        let paths = ["/tmp/con espacio.txt", "/tmp/ñ.png"]
        let writer = ClipboardMonitor(pasteboard: source) { (nil, nil) }
        var own = 0
        writer.onCapture = { _ in own += 1 }
        writer.write(files: paths)
        writer.poll()
        #expect(own == 0)

        let reader = ClipboardMonitor(pasteboard: target) { (nil, nil) }
        var captured: [CapturedClip] = []
        reader.onCapture = { captured.append($0) }
        target.clearContents()
        target.writeObjects(paths.map { URL(filePath: $0) as NSURL })
        reader.poll()
        #expect(captured.map(\.files) == [paths])
    }
}
