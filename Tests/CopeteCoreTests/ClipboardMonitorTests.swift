import AppKit
import Testing
@testable import CopeteCore

/// Uses private pasteboards: never touches the real clipboard.
@MainActor @Suite struct ClipboardMonitorTests {
    final class Captured { var clips: [CapturedClip] = [] }

    let pasteboard = NSPasteboard.withUniqueName()
    let captured = Captured()
    let monitor: ClipboardMonitor

    init() {
        monitor = ClipboardMonitor(pasteboard: pasteboard) { ("com.example.front", "Front") }
        monitor.onCapture = { [captured] in captured.clips.append($0) }
    }

    func copy(_ text: String, marker: String? = nil, value: String = "") {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        if let marker { pasteboard.setString(value, forType: .init(marker)) }
        monitor.poll()
    }

    @Test func capturesOncePerCopy() {
        copy("hola")
        monitor.poll()
        #expect(captured.clips.map(\.text) == ["hola"])
        #expect(captured.clips.first?.sourceName == "Front")
    }

    @Test(arguments: RecordingPolicy.sensitiveTypes.sorted())
    func ignoresSensitive(type: String) {
        copy("secret", marker: type)
        #expect(captured.clips.isEmpty)
    }

    @Test func ignoresExcludedFrontmostApp() {
        monitor.update(policy: RecordingPolicy(excludedBundleIDs: ["com.example.front"]))
        copy("x")
        #expect(captured.clips.isEmpty)
    }

    @Test func ignoresExcludedDeclaredSource() {
        monitor.update(policy: RecordingPolicy(excludedBundleIDs: ["com.example.vault"]))
        copy("x", marker: "org.nspasteboard.source", value: "com.example.vault")
        #expect(captured.clips.isEmpty)
    }

    @Test func privateModeDoesNotRecordAfterwardsEither() {
        monitor.update(policy: RecordingPolicy(privateMode: true))
        copy("x")
        monitor.update(policy: RecordingPolicy())
        monitor.poll()
        #expect(captured.clips.isEmpty)
    }

    @Test func copyMadeJustBeforeLeavingPrivateModeIsNotRecorded() {
        monitor.update(policy: RecordingPolicy(privateMode: true))
        pasteboard.clearContents()
        pasteboard.setString("secret", forType: .string) // No poll in between.
        monitor.update(policy: RecordingPolicy())
        monitor.poll()
        #expect(captured.clips.isEmpty)
        copy("normal")
        #expect(captured.clips.map(\.text) == ["normal"])
    }

    @Test func ignoresBlankAndHugeText() {
        copy(" \n ")
        copy(String(repeating: "a", count: RecordingPolicy.maximumBytes + 1))
        #expect(captured.clips.isEmpty)
    }

    @Test func ownWritesAreNotRecorded() {
        monitor.write(text: "mine", rtf: Data([1]))
        monitor.poll()
        #expect(captured.clips.isEmpty)
        #expect(pasteboard.string(forType: .string) == "mine")
        #expect(pasteboard.data(forType: .rtf) == Data([1]))
    }
}
