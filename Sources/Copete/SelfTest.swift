#if DEBUG
import AppKit
import Carbon.HIToolbox
import CopeteCore

/// `Copete --demo --self-test`: checks what needs a real app with its menu bar icon. `swift test` runs it.
/// It uses the sample data, does not ask for Touch ID and presses no key for other apps.
/// It takes a few seconds, and the panel and the menu appear for a moment.
@MainActor
enum SelfTest {
    private static var failures = 0

    static func start(_ app: AppDelegate) {
        Task {
            await run(app)
            print(failures == 0 ? "self-test passed" : "self-test failed")
            exit(failures == 0 ? 0 : 1)
        }
    }

    private static func run(_ app: AppDelegate) async {
        let model = app.model!, panel = app.panel!
        // A combination that nobody uses. It is never pressed: `pressShortcut` sends its event.
        let hotKey = HotKey(code: kVK_F19, modifiers: controlKey | optionKey | cmdKey | shiftKey) { panel.toggleAtCursor() }
        check(hotKey != nil, "the shortcut is registered")
        defer { withExtendedLifetime(hotKey) {} }

        func shortcutOpensThePanel(_ when: String) async {
            check(!panel.isVisible, "the panel is closed \(when)")
            pressShortcut()
            check(await wait { panel.isVisible && !model.isLocked && !model.clips.isEmpty }, "the shortcut opens the panel \(when)")
        }

        try? await Task.sleep(for: .milliseconds(500)) // The icon needs a moment to get its place in the menu bar.
        for (type, flags) in [(NSEvent.EventType.rightMouseDown, NSEvent.ModifierFlags()), (.leftMouseDown, .control)] {
            let name = flags.isEmpty ? "a right click" : "a control click"
            click(app.statusItem, type, flags)
            check(await wait { app.statusItem.menu != nil }, "\(name) opens the menu")
            try? await Task.sleep(for: .milliseconds(300))
            app.statusItem.menu?.cancelTracking()
            check(await wait { app.statusItem.menu == nil }, "the menu closes")
            await shortcutOpensThePanel("after \(name)")
            panel.close()
        }

        guard Vault.isAvailable else { return print("skipped: no Secure Enclave") }
        model.vaultRequiresUser = false
        model.setEncrypted(true)
        check(await wait { model.encrypted && !model.changingEncryption }, "the history is encrypted")
        await shortcutOpensThePanel("with the history encrypted")
        model.lock()
        check(model.isLocked && model.clips.isEmpty && !panel.isVisible, "locking hides everything")
        await shortcutOpensThePanel("after locking")
        panel.press("L", [.command, .shift])
        check(model.isLocked && model.clips.isEmpty && panel.isVisible, "locking from the panel leaves it open and empty")
        panel.press("L", [.command, .shift])
        check(await wait { !model.isLocked && !model.clips.isEmpty && panel.isVisible }, "the same key unlocks it")
        panel.press("L", [.command, .shift])
        panel.close()
        await shortcutOpensThePanel("after locking from the panel")
    }

    private static func check(_ passed: Bool, _ what: String) {
        print("\(passed ? "ok" : "FAILED"): \(what)")
        if !passed { failures += 1 }
    }

    private static func wait(_ done: () -> Bool) async -> Bool {
        for _ in 0..<100 where !done() { try? await Task.sleep(for: .milliseconds(20)) }
        return done()
    }

    private static func pressShortcut() {
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        if let event { PostEventToQueue(GetMainEventQueue(), event, EventPriority(kEventPriorityHigh)) }
    }

    /// Without the end of the click, which the menu takes in real life.
    private static func click(_ item: NSStatusItem, _ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags) {
        guard let window = item.button?.window else { return }
        NSEvent.mouseEvent(
            with: type, location: NSPoint(x: window.frame.width / 2, y: window.frame.height / 2), modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        ).map { NSApp.postEvent($0, atStart: false) }
    }
}
#endif
