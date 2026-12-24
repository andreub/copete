import Foundation
import Testing
@testable import CopeteCore

@Suite struct ClipStoreTests {
    let store: ClipStore
    init() throws { store = try ClipStore(path: ":memory:") }

    func add(_ texts: String..., limit: Int = 100) throws {
        for text in texts { try store.add(CapturedClip(text: text), limit: limit) }
    }
    func texts() throws -> [String] { try store.all().map(\.text) }
    func id(_ text: String) throws -> Int64 {
        try #require(try store.all().first { $0.text == text }).id
    }

    @Test func newestFirst() throws {
        try add("a", "b", "c")
        #expect(try texts() == ["c", "b", "a"])
    }

    @Test func repeatedTextMovesToTopWithoutDuplicating() throws {
        try add("a", "b")
        let original = try id("a")
        try add("a")
        #expect(try texts() == ["a", "b"])
        #expect(try id("a") == original)
    }

    @Test func limitDropsOldestButKeepsPinned() throws {
        try add("old", "x")
        try store.setPinned(true, id: id("old"))
        try add("b", "c", limit: 2)
        #expect(try texts() == ["old", "c", "b"])
    }

    @Test func copyingPinnedClipAgainKeepsItPinned() throws {
        try add("a")
        try store.setPinned(true, id: id("a"))
        try add("b", "a")
        #expect(try store.all().first?.pinned == true)
    }

    @Test func clearKeepsPinned() throws {
        try add("a", "b")
        try store.setPinned(true, id: id("a"))
        try store.clearUnpinned()
        #expect(try texts() == ["a"])
    }

    @Test func moveToTopAndDelete() throws {
        try add("a", "b", "c")
        try store.moveToTop(id: id("a"))
        #expect(try texts() == ["a", "c", "b"])
        try store.delete(id: id("c"))
        #expect(try texts() == ["a", "b"])
    }

    @Test func keepsRichDataSourceAndUnusualText() throws {
        let text = "ñ 🎩 '; DROP TABLE clips; --\0after"
        try store.add(CapturedClip(text: text, rtf: Data([1, 0, 2]),
                                   sourceBundleID: "com.example.app", sourceName: "Example"), limit: 10)
        let clip = try #require(try store.all().first)
        #expect(clip.text == text)
        #expect(clip.sourceName == "Example")
        let rich = try store.richData(id: clip.id)
        #expect(rich.rtf == Data([1, 0, 2]))
        #expect(rich.html == nil)
    }

    @Test func persistsOnDisk() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: path) }
        do { try ClipStore(path: path).add(CapturedClip(text: "a"), limit: 10) }
        #expect(try ClipStore(path: path).all().map(\.text) == ["a"])
    }

    @Test func searchIgnoresCaseAccentsAndWordOrder() throws {
        try add("Canción de otoño", "otra cosa")
        let clips = try store.all()
        #expect(ClipSearch.filter(clips, query: "OTONO cancion").map(\.text) == ["Canción de otoño"])
        #expect(ClipSearch.filter(clips, query: "  ").count == 2)
        #expect(ClipSearch.filter(clips, query: "nada").isEmpty)
    }

    @Test func titleIsFirstLineWithContent() throws {
        try add("\n\n   hola  \nmundo")
        #expect(try store.all().first?.title == "hola")
    }
}
