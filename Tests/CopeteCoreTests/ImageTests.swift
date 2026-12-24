import AppKit
import SQLite3
import Testing
@testable import CopeteCore

func sampleImage(_ type: NSBitmapImageRep.FileType, width: Int = 400, shade: CGFloat = 0.5) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    for x in 0..<50 { bitmap.setColor(NSColor(deviceRed: shade, green: 0, blue: 0, alpha: 1), atX: x, y: 10) }
    return bitmap.representation(using: type, properties: [:])!
}

@Suite struct ImageStoreTests {
    func clip(_ shade: CGFloat) throws -> CapturedClip {
        CapturedClip(text: "", image: try #require(CapturedImage(data: sampleImage(.png, shade: shade))))
    }

    @Test func convertsToPNGAndKeepsSize() throws {
        let image = try #require(CapturedImage(data: sampleImage(.tiff)))
        #expect(image.png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect((image.width, image.height) == (400, 100))
        #expect(try #require(NSBitmapImageRep(data: image.thumbnail)).pixelsWide == 256)
        #expect(CapturedImage(data: Data("not an image".utf8)) == nil)
    }

    @Test func storesImagesAndRemovesDuplicates() throws {
        let store = try ClipStore(path: ":memory:")
        let first = try clip(0.2)
        try store.add(first, limit: 10)
        try store.add(clip(0.8), limit: 10)
        try store.add(CapturedClip(text: "hola"), limit: 10)
        try store.add(first, limit: 10)
        let clips = try store.all()
        #expect(clips.count == 3)
        #expect(clips[0].title == tr("Image 400 × 100", "Imagen 400 × 100"))
        #expect(try store.image(id: clips[0].id) == first.image?.png)
        #expect(try store.thumbnail(id: clips[0].id) == first.image?.thumbnail)
        #expect(ClipSearch.filter(clips, query: tr("image", "imagen")).count == 2)
    }

    @Test func imageSpaceLimitDropsOldestButKeepsPinnedAndText() throws {
        let store = try ClipStore(path: ":memory:")
        try store.add(CapturedClip(text: "hola"), limit: 10)
        for shade in [0.1, 0.4, 0.7] { try store.add(clip(shade), limit: 10) }
        let ids = try store.all().map(\.id) // Newest first; the last one is the text.
        try store.setPinned(true, id: ids[2])
        try store.prune(limit: 10, imageBytes: try #require(try store.image(id: ids[0])).count)
        #expect(try store.all().map(\.id) == [ids[2], ids[0], ids[3]])
    }

    @Test func clearingWorksOnDisk() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = try ClipStore(path: path)
        try store.add(clip(0.3), limit: 10)
        try store.clearUnpinned()
        #expect(try store.all().isEmpty)
    }

    @Test func upgradesTheFirstFormatWithoutLosingClips() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: path) }
        var db: OpaquePointer?
        #expect(sqlite3_open(path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, """
            CREATE TABLE clips (id INTEGER PRIMARY KEY AUTOINCREMENT, text TEXT NOT NULL UNIQUE, rtf BLOB, html BLOB,
                source_id TEXT, source_name TEXT, date REAL NOT NULL, seq INTEGER NOT NULL,
                pinned INTEGER NOT NULL DEFAULT 0);
            CREATE INDEX clips_order ON clips (pinned DESC, seq DESC);
            INSERT INTO clips VALUES (3, 'fijado', x'0102', NULL, 'com.example', 'Example', 10, 1, 1);
            INSERT INTO clips VALUES (7, 'reciente', NULL, NULL, NULL, NULL, 20, 2, 0);
            """, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)

        for _ in 0..<2 { // Opening it again must not migrate twice.
            let store = try ClipStore(path: path)
            let clips = try store.all()
            #expect(clips.map(\.text) == ["fijado", "reciente"])
            #expect(clips.map(\.id) == [3, 7])
            #expect(clips[0].pinned && clips[0].sourceName == "Example")
            #expect(try store.richData(id: 3).rtf == Data([1, 2]))
        }
        let store = try ClipStore(path: path)
        try store.add(clip(0.5), limit: 10)
        #expect(try store.all().count == 3)
    }
}

@MainActor @Suite struct ImageCaptureTests {
    final class Captured { var clips: [CapturedClip] = [] }
    let pasteboard = NSPasteboard.withUniqueName()
    let captured = Captured()
    let monitor: ClipboardMonitor

    init() {
        monitor = ClipboardMonitor(pasteboard: pasteboard) { ("com.example.front", "Front") }
        monitor.onCapture = { [captured] in captured.clips.append($0) }
    }

    func copy(_ type: NSPasteboard.PasteboardType, _ data: Data, text: String? = nil, file: Bool = false) {
        pasteboard.clearContents()
        pasteboard.setData(data, forType: type)
        if let text { pasteboard.setString(text, forType: .string) }
        if file { pasteboard.setString("file:///tmp/a.png", forType: .fileURL) }
    }

    @Test func capturesPNGTIFFAndJPEG() {
        for (type, format) in [("public.png", NSBitmapImageRep.FileType.png), ("public.tiff", .tiff), ("public.jpeg", .jpeg)] {
            copy(.init(type), sampleImage(format))
            monitor.poll()
        }
        #expect(captured.clips.compactMap(\.image).map(\.width) == [400, 400, 400])
    }

    @Test func choosesBetweenTextAndImage() {
        copy(.png, sampleImage(.png), text: "celda A1")
        monitor.poll()
        copy(.png, sampleImage(.png), text: "https://example.com/a.png")
        monitor.poll()
        copy(.tiff, sampleImage(.tiff), text: "a.png", file: true)
        monitor.poll()
        #expect(captured.clips.map { $0.image != nil } == [false, true, false])
        #expect(captured.clips.last?.files == ["/tmp/a.png"])
        #expect(captured.clips.map(\.text) == ["celda A1", "", ""])
    }

    @Test func imagesFollowPrivateModeAndSensitiveMarkers() {
        monitor.update(policy: RecordingPolicy(privateMode: true))
        copy(.png, sampleImage(.png))
        monitor.update(policy: RecordingPolicy())
        monitor.poll()
        copy(.png, sampleImage(.png))
        pasteboard.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        monitor.poll()
        #expect(captured.clips.isEmpty)
    }

    @Test func writingAnImageDoesNotRecordIt() {
        let png = sampleImage(.png)
        monitor.write(png: png)
        monitor.poll()
        #expect(captured.clips.isEmpty)
        #expect(pasteboard.data(forType: .png) == png)
    }
}
