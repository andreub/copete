import AppKit
import CopeteCore
import Testing
@testable import CopeteCLI

/// Uses a history in memory, a private pasteboard and separate settings.
/// One at a time: creating many pasteboards at once can block the pasteboard service.
@Suite(.serialized) final class ToolTests {
    let store: ClipStore
    let pasteboard = NSPasteboard.withUniqueName()
    let suite = "es.0xf1.copete.tests.\(UUID().uuidString)"
    let defaults: UserDefaults
    var out = Data()
    var errors = ""
    var notifications = 0
    var panels = 0
    var locks = 0
    var unlocks = 0
    var refuses = false
    var mayAsk: [Bool] = []
    var input: Data?
    var terminal = false
    let home = FileManager.default.temporaryDirectory.appending(path: "copete-tests-\(UUID().uuidString)")
    var environment = ["SHELL": "/bin/zsh"]

    init() throws {
        store = try ClipStore(path: ":memory:")
        defaults = try #require(UserDefaults(suiteName: suite))
    }
    deinit {
        pasteboard.releaseGlobally()
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: home)
    }

    @discardableResult func run(_ arguments: String...) -> Int32 { run(arguments) }
    @discardableResult func run(_ arguments: [String]) -> Int32 {
        out = Data()
        errors = ""
        return Tool(store: { self.mayAsk.append($0); return self.store }, pasteboard: pasteboard, defaults: defaults, input: { self.input },
                    output: { self.out += $0 }, errorOutput: { self.errors += $0 }, outputIsTerminal: terminal,
                    notifyApp: { self.notifications += 1 }, openPanel: { self.panels += 1 }, lock: { self.locks += 1 },
                    unlock: { if self.refuses { throw UnlockError.cancelled }; self.unlocks += 1 },
                    home: home, environment: environment).run(arguments)
    }
    var text: String { String(decoding: out, as: UTF8.self) }

    @Test func addListAndGet() {
        #expect(run("add", "hola", "mundo") == 0)
        #expect(text == "id:1\n")
        input = Data("línea 1\nlínea 2\n".utf8)
        #expect(run("add", "--name", "Dos líneas") == 0)
        #expect(notifications == 2)
        run("list")
        #expect(text == "  1   Dos líneas\n  2   hola mundo\n")
        run("list", "MUNDO")
        #expect(text == "  2   hola mundo\n")
        run("list", "-n", "1")
        #expect(text == "  1   Dos líneas\n")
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
        #expect(run("copy", "2") == 0)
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
        #expect(text == "  1   \(tr("Image", "Imagen")) 30 × 20\n")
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

    @Test func withoutACommandItListsAndCopies() {
        for text in ["a", "b", "c"] { run("add", text) }
        #expect(run() == 0)
        #expect(text == "  1   c\n  2   b\n  3   a\n")
        #expect(run("3") == 0)
        #expect(pasteboard.string(forType: .string) == "a")
        run()
        #expect(text == "▸ 1   a\n  2   c\n  3   b\n")
        pasteboard.clearContents() // Something else is copied, that is not in the history.
        pasteboard.setString("secret", forType: .string)
        run()
        #expect(!text.contains("▸") && !text.contains("secret"))
        #expect(run("99") == 1)
        #expect(run("2", "--plain") == 0)
        #expect(run("1", "2") == 2)
    }

    @MainActor @Test func pipedInputIsCopiedLikePbcopy() throws {
        let monitor = ClipboardMonitor(pasteboard: pasteboard) { (nil, nil) }
        var captured: [String] = []
        monitor.onCapture = { captured.append($0.text) }
        input = Data("test\n".utf8)
        #expect(run() == 0)
        #expect(out.isEmpty)
        #expect(pasteboard.string(forType: .string) == "test\n")
        monitor.poll()
        #expect(captured == ["test\n"]) // The app records it...
        monitor.update(policy: RecordingPolicy(privateMode: true))
        input = Data("secret".utf8)
        run()
        monitor.poll()
        #expect(captured.count == 1) // ...but not in private mode.
        #expect(pasteboard.string(forType: .string) == "secret")

        input = Data([0xFF, 0xFE, 0x00])
        #expect(run() == 1)
        #expect(pasteboard.string(forType: .string) == "secret") // A failure leaves the clipboard alone.
        run("add", "a")
        input = Data()
        #expect(run() == 0)
        #expect(text == "  1   a\n")
        input = Data("ignored".utf8)
        run("list") // Only without a command.
        #expect(text == "  1   a\n")
    }

    @Test func pinRenameDeleteAndClear() throws {
        for text in ["a", "b", "c"] { run("add", text) }
        run("pin", "2", "3")
        run("rename", "3", "Uno", "más")
        run("list")
        #expect(text == "  1   c\n  2 * b\n  3 * Uno más\n")
        run("rename", "3")
        run("unpin", "2")
        #expect(run("clear") == 2)
        #expect(try store.all().count == 3)
        #expect(run("clear", "--yes") == 0)
        #expect(try store.all().map(\.title) == ["a"])
        #expect(run("delete", "1") == 0)
        #expect(try store.all().isEmpty)
    }

    @Test func fixedReferencesSurviveOtherCopies() throws {
        run("add", "a")
        let reference = text.trimmingCharacters(in: .newlines)
        run("add", "b")
        run("get", reference)
        #expect(text == "a")
        #expect(run(reference) == 0)
        #expect(pasteboard.string(forType: .string) == "a")
        run("list", "--json")
        let records = try #require(JSONSerialization.jsonObject(with: out) as? [[String: Any]])
        #expect(records.map { $0["number"] as? Int } == [1, 2])
        #expect(records.map { $0["id"] as? Int } == [1, 2])
        // Both are found before deleting the first one, which moves the numbers.
        #expect(run("delete", "1", "2") == 0)
        #expect(try store.all().isEmpty)
        #expect(run("get", "0") == 1)
        #expect(run("get", "id:x") == 1)
    }

    @Test func anUnknownIDChangesNothing() throws {
        run("add", "a")
        #expect(run("delete", "1", "99") == 1)
        #expect(errors.contains("99"))
        #expect(try store.all().count == 1)
        #expect(run("get", "last", "sobra") == 2)
    }

    @Test func privateMode() throws {
        run("private", "status")
        #expect(text == "off\n")
        #expect(notifications == 0)
        #expect(run("private", "on") == 0)
        #expect(defaults.bool(forKey: "privateMode"))
        #expect(notifications == 1)
        #expect(run("add", "secreto") == 1)
        #expect(try store.all().isEmpty)
        for expected in ["off", "on", "off"] {
            #expect(run("private") == 0)
            #expect(text == "\(expected)\n")
            #expect(defaults.bool(forKey: "privateMode") == (expected == "on"))
        }
        #expect(run("private", "quizá") == 2)
    }

    @Test func usage() {
        for arguments in [["-h"], ["--help"], ["help"], ["list", "--help"]] {
            #expect(run(arguments) == 0)
            #expect(text == Tool.help)
        }
        #expect(run("nada") == 2)
        #expect(run("list", "--raro") == 2)
        #expect(run("list", "-n", "x") == 2)
        #expect(run("add") == 2)
        #expect(run("add", "--", "--name") == 0)
        run("get", "last")
        #expect(text == "--name")
        #expect(run("open") == 0)
        #expect(panels == 1)
        #expect(run("lock") == 0)
        #expect(run("lock", "x") == 2)
        #expect(locks == 1)
        #expect(run("unlock") == 0)
        #expect(run("unlock", "x") == 2)
        #expect(unlocks == 1)
        refuses = true // For example, Touch ID was cancelled.
        #expect(run("unlock") == 1)
        #expect(!errors.isEmpty)
    }

    @Test func completionKnowsEveryCommand() {
        for (name, _) in Completion.commands {
            #expect(Tool.help.contains("  \(name)"))
            run(name, "--raro") // Never reaches the action.
            #expect(!errors.contains(tr("unknown command", "no conozco la orden")), "\(name)")
        }
        run("add", "uno: dos\ttres")
        run("__ids")
        #expect(text == "1\tuno: dos tres\n")
        #expect(mayAsk.last == false) // The Tab key never brings up Touch ID.
        run("list")
        #expect(mayAsk.last == true)
        #expect(run("completion", "tcsh") == 2)
        #expect(run("completion") == 2)
    }

    @Test func completionInstallsOnceAndKeepsTheFile() throws {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let real = home.appending(path: "dotfiles-zshrc"), link = home.appending(path: ".zshrc")
        try "alias a=b".write(to: real, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        #expect(run("completion", "install") == 0)
        let first = try String(contentsOf: real, encoding: .utf8)
        #expect(first.hasPrefix("alias a=b\n\n#"))
        #expect(first.contains("copete completion zsh"))
        #expect(run("completion", "install") == 0)
        #expect(text.contains(tr("already", "ya estaba")))
        #expect(try String(contentsOf: real, encoding: .utf8) == first)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == real.path)

        #expect(run("completion", "install", "fish") == 0)
        #expect(FileManager.default.fileExists(atPath: home.appending(path: ".config/fish/completions/copete.fish").path))
        environment["SHELL"] = "/bin/tcsh"
        #expect(run("completion", "install") == 2)
    }

    @Test func listNeverPrintsTerminalSequences() {
        run("add", "a\u{1B}[31mb\u{9B}c")
        run("list")
        #expect(text == "  1   a [31mb c\n")
    }
}
