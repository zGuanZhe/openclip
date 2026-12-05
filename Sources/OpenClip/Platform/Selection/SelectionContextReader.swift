// SelectionContextReader.swift
// OpenClip
//
// Reads the sentence around the current selection through Accessibility so an explanation can
// see the passage it sits in, not just the highlighted words. Bounded and off the main actor:
// a foreign app that hangs must never stall the trigger.
import AppKit
import ApplicationServices
import Core

struct SelectionContextReader: Sendable {
    /// Characters kept on each side of the selection. Enough for a sentence, small enough that a
    /// whole document's value never reaches the model.
    static let maxContextCharacters = 600

    /// The focused element's value with the selection located inside it, trimmed to the
    /// surrounding paragraph. Nil when the surface exposes no value or the selection is absent.
    func surroundingText(for selection: String, in pid: pid_t) async -> String? {
        guard !selection.isEmpty else { return nil }
        guard let value = await Self.readFocusedValue(pid: pid), !value.isEmpty else { return nil }
        return Self.excerpt(around: selection, in: value)
    }

    /// Pure splice: locate the selection in the full value and return the paragraph band it
    /// falls in. Falls back to a character window when the value has no line structure.
    static func excerpt(around selection: String, in value: String) -> String? {
        let needle = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        guard let range = value.range(of: needle) else { return nil }
        // Widen to the containing line (paragraph) first.
        let lineStart = value[value.startIndex..<range.lowerBound].lastIndex(of: "\n").map { value.index(after: $0) } ?? value.startIndex
        let lineEnd = value[range.upperBound...].firstIndex(of: "\n") ?? value.endIndex
        var paragraph = String(value[lineStart..<lineEnd]).trimmingCharacters(in: .whitespaces)
        if paragraph.count <= maxContextCharacters { return paragraph.isEmpty ? nil : paragraph }
        // A single very long line (web page body often exposes one): clip a window around the term.
        let before = max(0, value.distance(from: value.startIndex, to: range.lowerBound) - maxContextCharacters / 2)
        let after = min(value.count, value.distance(from: value.startIndex, to: range.upperBound) + maxContextCharacters / 2)
        let start = value.index(value.startIndex, offsetBy: before)
        let end = value.index(value.startIndex, offsetBy: after)
        paragraph = String(value[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        return paragraph.isEmpty ? nil : paragraph
    }

    static func readFocusedValue(pid: pid_t) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let app = AXUIElementCreateApplication(pid)
                var focusedRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
                      let focused = focusedRef else {
                    continuation.resume(returning: nil)
                    return
                }
                // Chromium/Electron expose the value on the containing text node, not the web area.
                var element: AXUIElement? = (focused as! AXUIElement)
                var value: String?
                for _ in 0..<4 {
                    guard let current = element else { break }
                    var valueRef: CFTypeRef?
                    if AXUIElementCopyAttributeValue(current, kAXValueAttribute as CFString, &valueRef) == .success,
                       let text = valueRef as? String, !text.isEmpty {
                        value = text
                        break
                    }
                    var parentRef: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentRef) == .success,
                          let parent = parentRef else { break }
                    element = (parent as! AXUIElement)
                }
                continuation.resume(returning: value)
            }
        }
    }
}
