// PopupSelectionReader.swift
// OpenClip
//
// Reads the text the user has selected inside one of OpenClip's own popup windows, so a hotkey
// pressed over an answer can explain the term picked out of it. SwiftUI's `.textSelection(.enabled)`
// renders selectable text as `AXStaticText` nodes that publish `AXSelectedText`, so the same
// Accessibility walk that reads other apps works here — bounded and off the main actor, because a
// foreign app's AX tree must never stall the trigger.
import AppKit
import ApplicationServices
import Core

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

struct PopupSelectionReader: Sendable {
    /// Longer than this is a passage to read, not a term to explain in place.
    static let maxSelectionLength = 200
    /// Depth cap for the walk; selectable text sits a handful of levels under the window.
    static let maxDepth = 12

    /// The selected text in `window`, or nil when nothing is selected or the read fails.
    @MainActor
    func selectedText(in window: NSWindow) async -> String? {
        let number = CGWindowID(window.windowNumber)
        guard number > 0 else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Self.selectedText(windowNumber: number))
            }
        }
    }

    /// Synchronous walk, called off the main actor.
    static func selectedText(windowNumber: CGWindowID) -> String? {
        let app = AXUIElementCreateApplication(getpid())
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else { return nil }
        for window in windows {
            var id: CGWindowID = 0
            guard _AXUIElementGetWindow(window, &id) == .success, id == windowNumber else { continue }
            return selectedText(in: window, depth: 0)
        }
        return nil
    }

    private static func selectedText(in element: AXUIElement, depth: Int) -> String? {
        guard depth <= maxDepth else { return nil }
        var selectedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selectedRef) == .success,
           let raw = selectedRef as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else { return nil }
        for child in children {
            if let found = selectedText(in: child, depth: depth + 1) { return found }
        }
        return nil
    }
}
