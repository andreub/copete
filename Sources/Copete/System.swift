import AppKit
import Carbon.HIToolbox
import CopeteCore

enum Shortcut: String, CaseIterable, Identifiable {
    case none = "", shiftCommandV = "⇧⌘V", controlCommandV = "⌃⌘V", optionCommandV = "⌥⌘V", controlSpace = "⌃Espacio"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: tr("None", "Ninguno")
        case .controlSpace: tr("⌃Space", rawValue)
        default: rawValue
        }
    }

    fileprivate var keys: (code: Int, modifiers: Int)? {
        switch self {
        case .none: nil
        case .shiftCommandV: (kVK_ANSI_V, shiftKey | cmdKey)
        case .controlCommandV: (kVK_ANSI_V, controlKey | cmdKey)
        case .optionCommandV: (kVK_ANSI_V, optionKey | cmdKey)
        case .controlSpace: (kVK_Space, controlKey)
        }
    }
}

/// A global shortcut, registered while the object is alive. Needs no permission.
@MainActor
final class HotKey {
    private static var action: (() -> Void)?
    private static var handlerInstalled = false
    nonisolated(unsafe) private var reference: EventHotKeyRef?

    convenience init?(_ shortcut: Shortcut, action: @escaping () -> Void) {
        guard let keys = shortcut.keys else { return nil }
        self.init(code: keys.code, modifiers: keys.modifiers, action: action)
    }

    init?(code: Int, modifiers: Int, action: @escaping () -> Void) {
        if !Self.handlerInstalled {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                MainActor.assumeIsolated { HotKey.action?() }
                return noErr
            }, 1, &type, nil, nil)
            guard status == noErr else { return nil }
            Self.handlerInstalled = true
        }
        let id = EventHotKeyID(signature: 0x434F_5045, id: 1) // "COPE"
        guard RegisterEventHotKey(UInt32(code), UInt32(modifiers), id,
                                  GetApplicationEventTarget(), 0, &reference) == noErr else { return nil }
        Self.action = action
    }

    deinit { if let reference { UnregisterEventHotKey(reference) } }
}

/// Sends ⌘V to the frontmost app. Needs the Accessibility permission.
@MainActor
enum Paster {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    static func requestPermission() {
        // Literal value of kAXTrustedCheckOptionPrompt, which Swift 6 rejects as a global variable.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func paste() {
        guard isAllowed else { return requestPermission() }
        // Give the previous window time to get the keyboard focus back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            let source = CGEventSource(stateID: .combinedSessionState)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
                event?.flags = .maskCommand
                event?.post(tap: .cghidEventTap)
            }
        }
    }
}
