import Foundation
import Testing

/// The process of the tests has no event loop like that of an app, so this opens the app itself.
/// See Sources/Copete/SelfTest.swift for what it checks.
@Suite struct AppTests {
    private final class Marker {}

    @Test func theShortcutTheMenuAndTheLock() throws {
        let app = Process(), output = Pipe()
        app.executableURL = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent().appending(path: "Copete")
        app.arguments = ["--demo", "--self-test"]
        app.standardOutput = output
        try app.run()
        // It takes about 5 seconds. If it hangs, it must fail.
        let limit = DispatchWorkItem { app.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: limit)
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        app.waitUntilExit()
        limit.cancel()
        #expect(app.terminationStatus == 0, "\(text)")
        #expect(text.contains("self-test passed"), "\(text)")
        #expect(!text.contains("FAILED"), "\(text)")
    }
}
