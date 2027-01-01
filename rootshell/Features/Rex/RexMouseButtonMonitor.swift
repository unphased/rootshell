//
//  RexMouseButtonMonitor.swift
//  rootshell
//
//  The back and forward buttons of a mouse as key bindings (`mouseback`,
//  `mouseforward`). UIKit never reports these buttons on a Mac, so an AppKit
//  event monitor does. A button acts on the focused pane, as a key would:
//  navigating back repeatedly must start from where the last press went, not
//  from the pane that happens to be under the pointer.
//
//  Copyright (c) 2026 Kit Knox / Rootshell LLC
//

#if targetEnvironment(macCatalyst)
import UIKit

@MainActor
enum RexMouseButtonMonitor {
    private static var monitor: AnyObject?

    /// NSEvent button numbers: 0 left, 1 right, 2 middle, 3 back, 4 forward.
    private static let names = [3: "mouse_back", 4: "mouse_forward"]

    static func installIfNeeded() {
        guard monitor == nil,
              let eventClass = NSClassFromString("NSEvent"),
              let metaclass = object_getClass(eventClass) else { return }
        let selector = NSSelectorFromString("addLocalMonitorForEventsMatchingMask:handler:")
        guard let implementation = class_getMethodImplementation(metaclass, selector) else { return }
        typealias Handler = @convention(block) (NSObject) -> NSObject?
        typealias AddMonitor = @convention(c) (AnyClass, Selector, UInt64, Handler) -> AnyObject?
        let handler: Handler = { event in
            let button = event.value(forKey: "buttonNumber") as? Int ?? 0
            let type = event.value(forKey: "type") as? Int ?? 0
            let flags = event.value(forKey: "modifierFlags") as? Int ?? 0
            let taken = MainActor.assumeIsolated {
                guard let name = names[button], let terminal = KeyboardTracker.shared.focusedTerminalView() else { return false }
                // Bits 16 to 20 mean the same in AppKit and UIKit.
                return terminal.takeRexMouseButton(
                    name, down: type == otherMouseDown, flags: UIKeyModifierFlags(rawValue: flags & 0x1F0000))
            }
            return taken ? nil : event
        }
        monitor = unsafeBitCast(implementation, to: AddMonitor.self)(
            eventClass, selector, 1 << UInt64(otherMouseDown) | 1 << UInt64(otherMouseUp), handler)
    }

    /// NSEventTypeOtherMouseDown and NSEventTypeOtherMouseUp.
    private nonisolated static let otherMouseDown = 25
    private nonisolated static let otherMouseUp = 26
}
#endif
