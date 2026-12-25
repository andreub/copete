import AppKit

/// Right clicks and control clicks on the menu bar icon.
///
/// They cannot be an action of the button: it would wait for the end of the click, which the menu takes.
/// Until the next click on the icon, the global shortcut would not work.
@MainActor
final class ContextClicks {
    nonisolated(unsafe) private var monitor: Any?

    init(on button: NSStatusBarButton, action: @escaping @MainActor () -> Void) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak button] event in
            let taken = MainActor.assumeIsolated {
                guard let window = button?.window, event.window === window,
                      event.type == .rightMouseDown || event.modifierFlags.contains(.control) else { return false }
                action()
                return true
            }
            return taken ? nil : event
        }
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}
