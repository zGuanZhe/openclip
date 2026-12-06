// ExplainWindowController.swift
// OpenClip
//
// A term selected inside an answer gets its own card, opened beside the one it came from. The
// reading card keeps its place and its answer, the explanation streams into the new card, and
// each card is dismissed on its own. The card is the same `ResultCardView` the main popup uses,
// so follow-ups and further "explain this word" work here exactly as they do there.
import AppKit
import SwiftUI
import Core

/// What a follow-up card explains: the term, and the answer it was picked out of.
struct ExplainRequest {
    let term: String
    /// The answer the term came from, used as context when there is no conversation to branch.
    let surrounding: String?
    /// The session the term was picked from, so the explanation is grounded in it.
    let conversation: AIConversation?
    let stepIndex: Int
    let presetID: String?
}

@MainActor
final class ExplainWindowController {
    /// Every open follow-up card, oldest first.
    private(set) var windows: [ExplainWindow] = []

    var isShowing: Bool { !windows.isEmpty }

    /// The card that currently has the keyboard, so a hotkey pressed over it explains the term
    /// selected in that card rather than in the one it was opened from.
    var keyWindow: ExplainWindow? {
        windows.first { $0.panel?.isKeyWindow == true }
    }

    /// True when `point` (screen coordinates) falls on one of the cards, so the card underneath
    /// does not read a click on this one as a click away.
    func contains(windowAt point: CGPoint) -> Bool {
        windows.contains { $0.panel?.frame.contains(point) == true }
    }

    /// Opens a follow-up card beside `anchor` and starts the explanation.
    func show(
        _ request: ExplainRequest,
        beside anchor: NSRect,
        scale: CGFloat,
        effectiveTheme: String,
        colorScheme: ColorScheme
    ) {
        let window = ExplainWindow(scale: scale, effectiveTheme: effectiveTheme, colorScheme: colorScheme)
        windows.append(window)
        window.onClose = { [weak self, weak window] in
            guard let self, let window else { return }
            self.windows.removeAll { $0 === window }
        }
        window.onChain = { [weak self] request, anchor in
            self?.show(request, beside: anchor, scale: scale, effectiveTheme: effectiveTheme, colorScheme: colorScheme)
        }
        window.open(beside: anchor)
        window.start(request)
    }

    func hideAll() {
        let open = windows
        windows.removeAll()
        for window in open { window.close() }
    }
}

/// One follow-up card: a borderless panel holding a result card, streaming an explanation.
@MainActor
final class ExplainWindow: ObservableObject {
    private(set) var panel: PopupPanel?
    @Published private(set) var payload = ResultCardPayload(
        text: "",
        isError: false,
        title: String(localized: "Explain"),
        isStreaming: true,
        canFollowUp: true
    )

    /// The term this card was opened to explain; the card it was opened from stays visible.
    private(set) var term: String = ""
    /// The answer this card explains, so a follow-up or a chain sees the same text the card shows.
    var displayedText: String { payload.text }

    let scale: CGFloat
    let colorScheme: ColorScheme
    private let effectiveTheme: String
    private var streamTask: Task<Void, Never>?
    private var conversation: AIConversation?
    private var presetID: String?
    private var dragOrigin: NSPoint?
    private var dragStart: NSPoint?

    var onClose: (@MainActor () -> Void)?
    var onChain: (@MainActor (ExplainRequest, NSRect) -> Void)?

    init(scale: CGFloat, effectiveTheme: String, colorScheme: ColorScheme) {
        self.scale = scale
        self.effectiveTheme = effectiveTheme
        self.colorScheme = colorScheme
    }

    // MARK: Presentation

    func open(beside anchor: NSRect) {
        let panel = PopupPanel()
        self.panel = panel
        panel.allowsKey = true
        panel.heightCap = NSScreen.main?.visibleFrame.height ?? 900
        panel.horizontalAnchor = .none
        panel.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: ExplainCardHost(window: self))
        panel.contentView = host
        panel.contentView?.layoutSubtreeIfNeeded()

        let size = sanitizedSize(panel.contentView?.fittingSize ?? .zero)
        panel.setFrame(NSRect(origin: Self.origin(beside: anchor, size: size), size: size), display: false)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Places the card under the one it explains, or above it when the screen has no room below.
    /// Stacking keeps the two answers readable side by side without covering either; when neither
    /// side has room, it slides along the free axis and stays inside the visible frame.
    private static func origin(beside anchor: NSRect, size: CGSize) -> NSPoint {
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return Self.placement(below: anchor, size: size, in: visible)
    }

    /// The placement rule, separate from the screen it reads so it can be checked directly.
    static func placement(below anchor: NSRect, size: CGSize, in visible: NSRect) -> NSPoint {
        let gap: CGFloat = 10
        // Below the card: the top edge sits under the anchor's bottom edge.
        var y = anchor.minY - gap - size.height
        if y < visible.minY + gap {
            // No room below: try above, then clamp.
            let above = anchor.maxY + gap
            y = above + size.height <= visible.maxY - gap ? above : visible.minY + gap
        }
        y = max(visible.minY + gap, min(y, visible.maxY - size.height - gap))
        // Line the left edges up, then keep the card on screen.
        var x = anchor.minX
        x = max(visible.minX + gap, min(x, visible.maxX - size.width - gap))
        return NSPoint(x: x, y: y)
    }

    private func sanitizedSize(_ fitting: CGSize) -> CGSize {
        let inset = PopupMetrics.popupShadowInset * 2
        let width = max(fitting.width, PopupMetrics.aiCardMinWidth * scale + inset)
        let height = max(fitting.height, PopupMetrics.aiCardMinHeight * scale + inset)
        return CGSize(width: width, height: min(height, panel?.heightCap ?? height))
    }

    /// Re-measures the card and resizes its window around it, keeping the top-left corner. The
    /// first measure of a freshly streamed chunk lands after this run-loop turn, so the size is
    /// taken again on the next pass — otherwise the window keeps the height of an earlier chunk.
    private func fit() {
        guard let panel, let content = panel.contentView else { return }
        func apply() {
            content.invalidateIntrinsicContentSize()
            content.layoutSubtreeIfNeeded()
            let size = sanitizedSize(content.fittingSize)
            panel.setFrame(NSRect(x: panel.frame.minX, y: panel.frame.maxY - size.height,
                                  width: size.width, height: size.height), display: true)
        }
        apply()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel != nil else { return }
            apply()
        }
    }

    // MARK: Content

    func start(_ request: ExplainRequest) {
        presetID = request.presetID
        term = request.term
        set(text: "", title: nil, isStreaming: true)
        let provider = AIServiceManager.shared.provider(forPresetID: request.presetID)
        let session = request.conversation

        streamTask = Task { @MainActor in
            defer { self.streamTask = nil }
            var accumulated = ""
            do {
                let stream: AsyncThrowingStream<String, Error>
                if let session, !session.steps.isEmpty {
                    stream = provider.processStream(branching: session, selection: request.term, stepIndex: request.stepIndex)
                } else {
                    stream = provider.processStream(
                        prompt: PopupWindowController.explainPrompt(base: Self.basePrompt(), surrounding: request.surrounding),
                        text: request.term
                    )
                }
                for try await chunk in stream {
                    guard !Task.isCancelled else { return }
                    accumulated += chunk
                    let cleaned = AIRequestSupport.extractResultText(accumulated)
                    if !cleaned.isEmpty { self.set(text: cleaned, title: nil, isStreaming: true) }
                }
                guard !Task.isCancelled else { return }
                let final = AIRequestSupport.extractResultText(accumulated)
                guard !final.isEmpty else {
                    self.set(text: String(localized: "No response generated"), title: nil, isError: true, isStreaming: false)
                    self.fit()
                    return
                }
                let base = session ?? AIConversation(original: request.term, steps: [])
                self.conversation = base.appendBranch(
                    instruction: AIConversation.branchInstruction(selection: request.term),
                    result: final,
                    parentIndex: request.stepIndex
                )
                self.set(text: final, title: nil, isStreaming: false)
                self.fit()
            } catch is CancellationError {
                // Closing the card cancels the stream; nothing left to show.
            } catch {
                guard !Task.isCancelled else { return }
                self.set(text: error.localizedDescription, title: nil, isError: true, isStreaming: false)
                self.fit()
            }
        }
    }

    /// A follow-up inside this card re-streams the answer in place, as in the main card.
    func followUp(_ instruction: String) {
        guard let conversation, !payload.isStreaming, !payload.isError else { return }
        let prompt = PaletteAIPrompt.instruction(from: instruction)
        guard !prompt.isEmpty else { return }
        let provider = AIServiceManager.shared.provider(forPresetID: presetID)
        let source = payload.text
        set(text: source, title: nil, isStreaming: true)
        streamTask = Task { @MainActor in
            defer { self.streamTask = nil }
            var accumulated = ""
            do {
                for try await chunk in provider.processStream(refining: conversation, instruction: prompt, currentText: source) {
                    guard !Task.isCancelled else { return }
                    accumulated += chunk
                    let cleaned = AIRequestSupport.extractResultText(accumulated)
                    if !cleaned.isEmpty { self.set(text: cleaned, title: nil, isStreaming: true) }
                }
                guard !Task.isCancelled else { return }
                let final = AIRequestSupport.extractResultText(accumulated)
                guard !final.isEmpty else {
                    self.set(text: source, title: nil, isStreaming: false)
                    return
                }
                self.conversation = conversation.appending(instruction: prompt, result: final)
                self.set(text: final, title: nil, isStreaming: false)
                self.fit()
            } catch {
                guard !Task.isCancelled else { return }
                self.set(text: source, title: nil, isStreaming: false)
            }
        }
    }

    /// A term selected inside this card opens another card beside it.
    func chain(term: String) {
        guard let panel, let conversation, !payload.isStreaming, !payload.isError else { return }
        onChain?(
            ExplainRequest(
                term: term,
                surrounding: payload.text,
                conversation: conversation,
                stepIndex: max(0, conversation.steps.count - 1),
                presetID: presetID
            ),
            panel.frame
        )
    }

    /// Opens a card for `term` picked out of this card's answer, with this card's own history as
    /// context. Returns false when this card has no settled answer to branch from, so the caller
    /// can fall back to an ordinary explanation.
    @discardableResult
    func chainFromSelection(_ term: String) -> Bool {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              SelectedRangeTracker.shouldOfferExplain(selection: trimmed, in: ""),
              let panel, !payload.isStreaming, !payload.isError else { return false }
        let source = conversation ?? AIConversation(original: payload.text, steps: [])
        onChain?(
            ExplainRequest(
                term: trimmed,
                surrounding: payload.text,
                conversation: source,
                stepIndex: max(0, source.steps.count - 1),
                presetID: presetID
            ),
            panel.frame
        )
        return true
    }

    func cancelStream() {
        streamTask?.cancel()
        streamTask = nil
        set(text: payload.text, title: nil, isStreaming: false)
    }

    func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(payload.text, forType: .string)
        close()
    }

    private func set(text: String, title: String?, isError: Bool = false, isStreaming: Bool) {
        let wasStreaming = payload.isStreaming
        payload = ResultCardPayload(
            text: text,
            isError: isError,
            title: title ?? payload.title,
            icon: payload.icon,
            isStreaming: isStreaming,
            original: nil,
            canFollowUp: !isError
        )
        // Grow with the answer while it streams, and settle once when it ends.
        if isStreaming || wasStreaming { fit() }
    }

    /// The explain preset's own instruction, whether the user kept the built-in one or edited it.
    private static func basePrompt() -> String {
        let manager = AIServiceManager.shared
        guard let preset = manager.presets.first(where: { $0.id == "explain" }) else {
            return String(localized: "Explain the selected text.")
        }
        return manager.promptForPreset(preset)
    }

    // MARK: Panel

    func drag(_ phase: ResultCardDragPhase) {
        guard let panel else { return }
        switch phase {
        case .began:
            dragOrigin = panel.frame.origin
            dragStart = NSEvent.mouseLocation
        case .changed:
            guard let dragOrigin, let dragStart else { return }
            let now = NSEvent.mouseLocation
            panel.setFrameOrigin(NSPoint(
                x: dragOrigin.x + (now.x - dragStart.x),
                y: dragOrigin.y + (now.y - dragStart.y)
            ))
        case .ended:
            dragOrigin = nil
            dragStart = nil
        }
    }

    func close() {
        streamTask?.cancel()
        streamTask = nil
        if let panel {
            panel.orderOut(nil)
        }
        panel = nil
        onClose?()
        onClose = nil
    }
}

/// The card view, subscribed to the window that owns it.
private struct ExplainCardHost: View {
    @ObservedObject var window: ExplainWindow

    var body: some View {
        card
            // The card draws itself in the popup's resolved theme, not the system's.
            .environment(\.colorScheme, window.colorScheme)
    }

    private var card: some View {
        ResultCardView(
            payload: window.payload,
            canPaste: false,
            scale: window.scale,
            onExit: { window.close() },
            onDismiss: { window.close() },
            onPaste: { window.copy() },
            onCopy: { window.copy() },
            onDrag: { phase in window.drag(phase) },
            onFollowUp: { instruction in window.followUp(instruction) },
            onCancelFollowUp: { window.cancelStream() },
            onExplainSelection: { term, _ in window.chain(term: term) },
            stepIndex: 0
        )
        .fixedSize(horizontal: false, vertical: true)
        .padding(PopupMetrics.popupShadowInset)
        // Esc closes this card only. The card it was opened from keeps its own session.
        .onKeyPress(.escape) {
            window.close()
            return .handled
        }
    }
}
