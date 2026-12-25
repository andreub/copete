import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Takes the keyboard without activating Copete, so the previous app stays in front.
private final class KeyPanel: NSPanel {
    var onKeyDown: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKeyDown?(event) == true { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKeyDown?(event) == true || super.performKeyEquivalent(with: event)
    }
}

/// Reports clicks anywhere in it. The text and Quick Look views inside would otherwise keep them.
private final class ClickPanel: NSPanel {
    var onClick: (() -> Void)?
    private var pressed = false

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown where !(contentView?.hitTest(event.locationInWindow) is NSScroller):
            pressed = true
        case .leftMouseUp where pressed:
            pressed = false
            if let contentView, contentView.frame.contains(event.locationInWindow) { onClick?() }
        case .leftMouseDragged where pressed:
            break
        default:
            super.sendEvent(event)
        }
    }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    static let size = NSSize(width: 440, height: 460)
    static let previewSize = NSSize(width: 420, height: 460)

    /// Off only in demos, so that screenshots do not take the keyboard from the app in use.
    var takesKeyboard = true

    var isVisible: Bool { panel.isVisible }

    private let model: AppModel
    private let panel: KeyPanel
    private let preview: ClickPanel
    private var outsideClicks: Any?
    private var closedAt = Date.distantPast
    private var waitingToUnlock = false

    init(model: AppModel) {
        self.model = model
        panel = KeyPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        // Borderless panels cannot become key, so the main panel keeps the keyboard.
        preview = ClickPanel(contentRect: NSRect(origin: .zero, size: Self.previewSize),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()
        for window in [panel, preview] {
            window.level = .popUpMenu
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        }
        panel.delegate = self
        preview.onClick = { [weak self] in
            if let clip = self?.model.selectedClip { self?.model.edit(clip) }
        }
        panel.onKeyDown = { [weak self] in self?.handle($0) ?? false }
        model.previewChanged = { [weak self] in self?.updatePreview() }
        model.closePanel = { [weak self] in self?.close() }
        model.unlockPanel = { [weak self] in
            guard let self else { return }
            // Touch ID closes the panel: it comes back to the same place.
            unlockAndShow(topLeft: NSPoint(x: panel.frame.minX, y: panel.frame.maxY), on: panel.screen)
        }
    }

    func toggle(below button: NSStatusBarButton?) {
        // The click on the icon may already have closed the panel by taking its focus.
        if panel.isVisible || Date().timeIntervalSince(closedAt) < 0.25 { close() } else { show(below: button) }
    }

    func toggleAtCursor() {
        if panel.isVisible { return close() }
        let mouse = NSEvent.mouseLocation
        unlockAndShow(topLeft: mouse, on: NSScreen.screens.first { $0.frame.contains(mouse) })
    }

    func show(below button: NSStatusBarButton?) {
        guard let window = button?.window else { return toggleAtCursor() }
        unlockAndShow(topLeft: NSPoint(x: window.frame.minX, y: window.frame.minY - 4), on: window.screen)
    }

    /// Touch ID comes before the panel, which would close when macOS takes the keyboard to ask for it.
    private func unlockAndShow(topLeft: NSPoint, on screen: NSScreen?) {
        guard model.isLocked else { return show(topLeft: topLeft, on: screen) }
        guard !waitingToUnlock else { return }
        waitingToUnlock = true
        Task {
            let unlocked = await model.unlock()
            waitingToUnlock = false
            if unlocked, !panel.isVisible { show(topLeft: topLeft, on: screen) }
        }
    }

    private func show(topLeft: NSPoint, on screen: NSScreen?) {
        model.panelWillOpen()
        panel.appearance = model.theme.appearance
        preview.appearance = model.theme.appearance
        // A new view each time: resets scroll position and focuses the search field.
        let view = NSHostingView(rootView: PanelView(model: model))
        view.sizingOptions = []
        panel.contentView = view
        panel.setContentSize(Self.size)

        var origin = NSPoint(x: topLeft.x, y: topLeft.y - Self.size.height)
        if let area = (screen ?? NSScreen.main)?.visibleFrame {
            origin.x = max(area.minX + 8, min(origin.x, area.maxX - Self.size.width - 8))
            origin.y = max(area.minY + 8, min(origin.y, area.maxY - Self.size.height))
        }
        panel.setFrameOrigin(origin)
        if takesKeyboard { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
        if model.previewOnOpen { model.previewing = true }
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    /// Opens the context menu of the selected clip, ready to use with the arrow keys.
    func showContextMenu() {
        guard panel.isVisible, model.selectedClip != nil else { return }
        model.scrollToSelection()
        // Wait for the list to scroll before reading where the row is.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            let row = model.selectedRowFrame
            guard panel.isVisible, !row.isNull else { return }
            // SwiftUI cannot open a context menu by itself, so send it a right click...
            let click = NSEvent.mouseEvent(
                with: .rightMouseDown, location: NSPoint(x: row.minX + 60, y: Self.size.height - row.midY),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            // ...and a down arrow, which the open menu reads to select its first item.
            let arrow = String(UnicodeScalar(NSDownArrowFunctionKey)!)
            let down = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                characters: arrow, charactersIgnoringModifiers: arrow, isARepeat: false,
                keyCode: UInt16(kVK_DownArrow))
            guard let click, let down else { return }
            NSApp.postEvent(down, atStart: false)
            panel.sendEvent(click)
        }
    }

    /// For demos: a key pressed with the panel open.
    func press(_ key: String, _ modifiers: NSEvent.ModifierFlags) {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
            isARepeat: false, keyCode: 0
        ).map { _ = panel.performKeyEquivalent(with: $0) }
    }

    /// For demos: a click in the middle of the preview.
    func clickPreview() {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            NSEvent.mouseEvent(
                with: type, location: NSPoint(x: Self.previewSize.width / 2, y: Self.previewSize.height / 2),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: preview.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ).map(preview.sendEvent)
        }
    }

    private func updatePreview() {
        guard model.previewing, panel.isVisible, model.selectedClip != nil else {
            preview.orderOut(nil)
            preview.contentView = nil
            return
        }
        let view = NSHostingView(rootView: PreviewView(model: model))
        view.sizingOptions = []
        preview.contentView = view
        preview.setContentSize(Self.previewSize)
        // To the right if it fits, otherwise to the left.
        var x = panel.frame.maxX + 8
        if let area = panel.screen?.visibleFrame, x + Self.previewSize.width > area.maxX {
            x = max(area.minX, panel.frame.minX - 8 - Self.previewSize.width)
        }
        preview.setFrameOrigin(NSPoint(x: x, y: panel.frame.minY))
        preview.orderFront(nil)
    }

    func close() {
        guard panel.isVisible else { return }
        model.previewing = false
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        closedAt = Date()
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    private func handle(_ event: NSEvent) -> Bool {
        // Leave the keys alone while an accent or input method is being composed.
        if (panel.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command, let digit = event.charactersIgnoringModifiers.flatMap(Int.init) {
            model.use(at: digit == 0 ? 9 : digit - 1)
            return true
        }
        if modifiers == .command, event.charactersIgnoringModifiers == "," {
            model.openSettings()
            return true
        }
        if modifiers == .command, event.charactersIgnoringModifiers == "y" {
            model.previewing.toggle()
            return true
        }
        if modifiers == .command, event.charactersIgnoringModifiers == "e", let clip = model.selectedClip {
            model.edit(clip)
            return true
        }
        if modifiers == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "p" {
            model.privateMode.toggle()
            return true
        }
        if modifiers == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "l", model.encrypted {
            model.toggleLock()
            return true
        }
        // Control-Return is the macOS shortcut for context menus.
        if modifiers == .control, Int(event.keyCode) == kVK_Return {
            showContextMenu()
            return true
        }
        if modifiers == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "f" {
            model.plainText.toggle()
            return true
        }
        if modifiers == [.command, .shift], Int(event.keyCode) == kVK_Delete {
            model.confirmClear()
            return true
        }
        guard modifiers.isEmpty || modifiers == .option else { return false }
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            model.use(at: model.selection, togglePlainText: modifiers == .option)
        case kVK_DownArrow where modifiers.isEmpty: model.moveSelection(by: 1)
        case kVK_UpArrow where modifiers.isEmpty: model.moveSelection(by: -1)
        // While searching, these two keys belong to the text.
        case kVK_RightArrow where modifiers.isEmpty && model.query.isEmpty: showContextMenu()
        case kVK_Space where modifiers.isEmpty && model.query.isEmpty: model.previewing.toggle()
        // A preview that opens by itself closes together with the panel.
        case kVK_Escape where model.previewing && !model.previewOnOpen && model.selectedClip != nil: model.previewing = false
        case kVK_Escape: close()
        default: return false
        }
        return true
    }
}
