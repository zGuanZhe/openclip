// SelectableTextView.swift
// OpenClip
//
// A result-card body that reports its text selection upward, so the card can offer
// "explain this word" for the term the user picked inside an answer.
import SwiftUI
import AppKit

/// Decides whether a selection inside a result card is worth offering "explain" for.
/// A whole paragraph is not a term; a stray whitespace selection is not anything.
enum SelectedRangeTracker {
    /// Longer than this is a passage to read, not a term to explain in place.
    static let maxSelectionLength = 200

    static func shouldOfferExplain(selection: String, in text: String) -> Bool {
        let trimmed = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.count <= maxSelectionLength
    }
}

/// Reads the text selected in this app's own window through Accessibility. SwiftUI
/// `Text` and MarkdownUI expose no selection callback, but they do back the selection
/// with an AX text range, so the same probe a selection-capture tool uses works here.
enum InlineSelectionReader {
    /// The selected text inside the app's own key window, or "" when nothing is selected
    /// or the selected element is not this window's text.
    static func selectedText() -> String {
        let systemWide = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return "" }
        let element = focused as! AXUIElement
        var text: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &text) == .success,
           let selected = text as? String {
            return selected
        }
        return ""
    }
}

/// Reports the current selection of a read-only text view. Used where the card needs
/// to know what the user picked without taking over the selection itself.
struct SelectableTextView: NSViewRepresentable {
    let text: String
    let fontSize: CGFloat
    let onSelectionChange: (String) -> Void

    func makeNSView(context: Context) -> NSTextView {
        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.isRichText = false
        textView.textContainerInset = NSSize(width: 0, height: 0)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.font = .systemFont(ofSize: fontSize)
        textView.string = text
        textView.delegate = context.coordinator
        return textView
    }

    func updateNSView(_ textView: NSTextView, context: Context) {
        if textView.string != text {
            textView.string = text
            context.coordinator.onSelectionChange("")
        }
        if textView.font?.pointSize != fontSize {
            textView.font = .systemFont(ofSize: fontSize)
        }
    }

    /// The text view is sized by its content, not by an enclosing scroll view.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        guard let container = nsView.textContainer, let layout = nsView.layoutManager else { return nil }
        let width = proposal.width ?? nsView.bounds.width
        container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: layout.usedRect(for: container).height)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelectionChange: onSelectionChange)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let onSelectionChange: (String) -> Void

        init(onSelectionChange: @escaping (String) -> Void) {
            self.onSelectionChange = onSelectionChange
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            let range = textView.selectedRange()
            guard range.length > 0, range.location != NSNotFound,
                  let swiftRange = Range(range, in: textView.string) else {
                onSelectionChange("")
                return
            }
            onSelectionChange(String(textView.string[swiftRange]))
        }
    }
}
