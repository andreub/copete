import AppKit
import Testing
@testable import CopeteCore

@MainActor @Suite struct ImageEditorTests {
    final class App {
        var running = true
        var files: [URL] = []
        var saved: [(Int64, CapturedImage)] = []
    }
    let app = App()
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let editor: ImageEditor

    init() throws {
        editor = ImageEditor(folder: folder, isAppRunning: { [app] in app.running }) { [app] file, done in
            app.files.append(file)
            done()
        }
        editor.onSave = { [app] in app.saved.append(($0, $1)) }
        try editor.edit(clipID: 7, png: sampleImage(.png), name: "a/b: c")
    }

    @Test func reportsEachSaveOnce() throws {
        let file = try #require(app.files.first)
        #expect(file.lastPathComponent == "a-b- c.png")
        editor.poll()
        #expect(app.saved.isEmpty)
        try sampleImage(.png, width: 300).write(to: file, options: .atomic)
        editor.poll()
        editor.poll()
        #expect(app.saved.map(\.0) == [7])
        #expect(app.saved.first?.1.width == 300)
        editor.stop()
    }

    @Test func savesBeforeClosingAndThenDeletesTheFile() throws {
        let file = try #require(app.files.first)
        try sampleImage(.png, width: 300).write(to: file, options: .atomic)
        app.running = false
        editor.poll()
        #expect(app.saved.count == 1)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func editingAgainKeepsTheOpenFile() throws {
        let file = try #require(app.files.first)
        try sampleImage(.png, width: 300).write(to: file)
        try editor.edit(clipID: 7, png: sampleImage(.png), name: "other")
        #expect(app.files == [file, file])
        editor.poll()
        #expect(app.saved.first?.1.width == 300)
        editor.stop()
    }

    @Test func deletedClipsLoseTheirFile() throws {
        editor.keepOnly([7])
        #expect(FileManager.default.fileExists(atPath: app.files[0].path))
        editor.keepOnly([])
        #expect(!FileManager.default.fileExists(atPath: app.files[0].path))
    }

    @Test func replacingAnImageKeepsNameAndMergesDuplicates() throws {
        let store = try ClipStore(path: ":memory:")
        let small = try #require(CapturedImage(data: sampleImage(.png, width: 300)))
        try store.add(CapturedClip(text: "", image: small), limit: 10)
        try store.setPinned(true, id: try store.all()[0].id)
        try store.add(CapturedClip(text: "", image: CapturedImage(data: sampleImage(.png))), limit: 10)
        let id = try #require(try store.all().first { !$0.pinned }).id
        try store.update(id: id, name: "Logo", text: nil)
        try store.replaceImage(id: id, with: small)
        let clips = try store.all()
        #expect(clips.map(\.id) == [id])
        #expect(clips[0].pinned && clips[0].name == "Logo" && clips[0].imageSize?.width == 300)
        #expect(try store.image(id: id) == small.png)
        editor.stop()
    }
}
