import AppKit
import CopeteCore
import Testing
@testable import CopeteCLI

/// Uses a history in memory, a private pasteboard and separate settings.
@Suite final class ToolTests {
    let store: ClipStore
    let pasteboard = NSPasteboard.withUniqueName()
    let suite = "es.0xf1.copete.tests.\(UUID().uuidString)"
    let defaults: UserDefaults
    var out = Data()
    var errors = ""
    var notifications = 0
    var panels = 0
    var input: Data?
    var terminal = false

    init() throws {
        store = try ClipStore(path: ":memory:")
        defaults = try #require(UserDefaults(suiteName: suite))
    }
    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    @discardableResult func run(_ arguments: String...) -> Int32 {
        out = Data()
        errors = ""
        return Tool(store: { self.store }, pasteboard: pasteboard, defaults: defaults, input: { self.input },
                    output: { self.out += $0 }, errorOutput: { self.errors += $0 }, outputIsTerminal: terminal,
                    notifyApp: { self.notifications += 1 }, openPanel: { self.panels += 1 }).run(arguments)
    }
    var text: String { String(decoding: out, as: UTF8.self) }

    @Test func addListAndGet() {
        #expect(run("add", "hola", "mundo") == 0)
        #expect(text == "1\n")
        input = Data("línea 1\nlínea 2\n".utf8)
        #expect(run("add", "--name", "Dos líneas") == 0)
        #expect(notifications == 2)
        run("list")
        #expect(text == "2   Dos líneas\n1   hola mundo\n")
        run("list", "MUNDO")
        #expect(text == "1   hola mundo\n")
        run("list", "-n", "1")
        #expect(text == "2   Dos líneas\n")
        run("get", "last")
        #expect(text == "línea 1\nlínea 2")
    }

    @Test func jsonHasTheWholeText() throws {
        run("add", "a\nb")
        run("list", "--json")
        let records = try #require(JSONSerialization.jsonObject(with: out) as? [[String: Any]])
        #expect(records.count == 1)
        #expect(records[0]["text"] as? String == "a\nb")
        #expect(records[0]["type"] as? String == "text")
    }

    @Test func copyKeepsFormatUnlessPlainAndMovesToTop() throws {
        try store.add(CapturedClip(text: "rich", rtf: Data([1])), limit: 9)
        try store.add(CapturedClip(text: "other"), limit: 9)
        #expect(run("copy", "1") == 0)
        #expect(pasteboard.string(forType: .string) == "rich")
        #expect(pasteboard.data(forType: .rtf) == Data([1]))
        #expect(try store.all().first?.text == "rich")
        run("copy", "1", "--plain")
        #expect(pasteboard.data(forType: .rtf) == nil)
        #expect(try store.richData(id: 1).rtf == Data([1]))
    }

    @MainActor @Test func theAppDoesNotRecordWhatTheToolCopies() throws {
        let monitor = ClipboardMonitor(pasteboard: pasteboard) { (nil, nil) }
        var captured = 0
        monitor.onCapture = { _ in captured += 1 }
        try store.add(CapturedClip(text: "a"), limit: 9)
        try store.add(CapturedClip(text: "", files: ["/tmp/a"]), limit: 9)
        for id in ["1", "2"] {
            #expect(run("copy", id) == 0)
            monitor.poll()
        }
        #expect(captured == 0)
        pasteboard.clearContents()
        pasteboard.setString("a", forType: .string)
        monitor.poll()
        #expect(captured == 1)
    }

    @Test func images() throws {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 30, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        input = png
        #expect(run("add") == 0)
        run("list")
        #expect(text == "1   Imagen 30 × 20\n")
        run("get", "1")
        #expect(out == png)
        terminal = true
        #expect(run("get", "1") == 1)
        #expect(out.isEmpty)
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(run("get", "1", "-o", file.path) == 0)
        #expect(try Data(contentsOf: file) == png)
        #expect(run("get", "1", "-o", file.path) == 1) // Never overwrites.
        #expect(run("copy", "1") == 0)
        #expect(pasteboard.data(forType: .png) == png)
        input = Data([0xFF, 0xFE, 0x00])
        #expect(run("add") == 1)
    }

    @Test func pinRenameDeleteAndClear() throws {
        for text in ["a", "b", "c"] { run("add", text) }
        run("pin", "1", "2")
        run("rename", "1", "Uno", "más")
        run("list")
        #expect(text == "2 * b\n1 * Uno más\n3   c\n")
        run("rename", "1")
        run("unpin", "2")
        #expect(run("clear") == 2)
        #expect(try store.all().count == 3)
        #expect(run("clear", "--yes") == 0)
        #expect(try store.all().map(\.title) == ["a"])
        #expect(run("delete", "1") == 0)
        #expect(try store.all().isEmpty)
    }

    @Test func anUnknownIDChangesNothing() throws {
        run("add", "a")
        #expect(run("delete", "1", "99") == 1)
        #expect(errors.contains("99"))
        #expect(try store.all().count == 1)
        #expect(run("get", "last", "sobra") == 2)
    }

    @Test func privateMode() throws {
        run("private")
        #expect(text == "off\n")
        #expect(run("private", "on") == 0)
        #expect(defaults.bool(forKey: "privateMode"))
        #expect(notifications == 1)
        #expect(run("add", "secreto") == 1)
        #expect(try store.all().isEmpty)
        run("private", "toggle")
        #expect(text == "off\n")
        #expect(run("private", "quizá") == 2)
    }

    @Test func usage() {
        #expect(run() == 0)
        #expect(text == Tool.help)
        #expect(run("nada") == 2)
        #expect(run("list", "--raro") == 2)
        #expect(run("list", "-n", "x") == 2)
        #expect(run("add") == 2)
        #expect(run("add", "--", "--name") == 0)
        run("get", "last")
        #expect(text == "--name")
        #expect(run("open") == 0)
        #expect(panels == 1)
    }

    @Test func listNeverPrintsTerminalSequences() {
        run("add", "a\u{1B}[31mb\u{9B}c")
        run("list")
        #expect(text == "1   a [31mb c\n")
    }
}
