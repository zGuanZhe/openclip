// SpaceDoubleTapMonitor.swift
// OpenClip
//
// Global watcher for a quick double press of the Space bar. Kept separate from the action hotkeys:
// KeyboardShortcuts cannot own a bare Space without swallowing every space typed system-wide, so a
// passive NSEvent monitor observes the presses and never consumes them.
import AppKit
import Core

/// Reads the passage a selection sits in, so an explanation is grounded in the surrounding text.
/// A protocol so the monitor can be tested without an Accessibility connection.
internal protocol SelectionContextReaderProtocol: Sendable {
    func surroundingText(for selection: String, in pid: pid_t) async -> String?
}

extension SelectionContextReader: SelectionContextReaderProtocol {}

@MainActor
internal final class SpaceDoubleTapMonitor {
    /// Explains `selection` using the passage it sits in.
    internal var onExplain: (@MainActor (SelectionContext, String?) -> Void)?
    /// Called when the trigger found no readable text, so the caller can explain how to fix it.
    internal var onNoSelection: (@MainActor () -> Void)?
    /// The current selection from the passive monitor, for the app the user is in.
    internal weak var selectionMonitor: (any SelectionMonitoring)?
    internal var contextReader: any SelectionContextReaderProtocol = SelectionContextReader()
    internal var isExcludedBundle: @MainActor (String?) -> Bool = { AppFilter.isExcluded(bundleID: $0 ?? "") }
    internal var isCaptureActive: @MainActor () -> Bool = { false }
    internal var frontmostBundleIDProvider: @MainActor () -> String? = {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }
    internal var frontmostPIDProvider: @MainActor () -> pid_t? = {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }
    internal var clock: @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    private var state = DoubleTapSpaceStateMachine()
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var activationObserver: NSObjectProtocol?

    func start() {
        guard globalMonitor == nil, localMonitor == nil else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        // A local monitor observes without consuming; returning the event lets the space reach the
        // focused control.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.interrupt() }
        }
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor); self.globalMonitor = nil }
        if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
        state.interrupt()
    }

    /// Test seam: feed a keyDown directly.
    internal func handleKeyDown(keyCode: UInt16, isRepeat: Bool, timestamp: TimeInterval) {
        guard state.handleKeyDown(keyCode: keyCode, isRepeat: isRepeat, at: timestamp) else { return }
        triggerExplain()
    }

    /// Any non-Space key breaks the pair: a real sentence "a b" is not a double space.
    internal func interrupt() { state.interrupt() }

    private func handle(_ event: NSEvent) {
        // Synthetic ⌘C/⌘X posted by the copy engine are not user presses.
        let synthetic = event.cgEvent?.getIntegerValueField(.eventSourceUserData) ?? 0
        guard synthetic != KeyboardEventPoster.syntheticEventTag else { return }
        guard event.keyCode == DoubleTapSpaceStateMachine.spaceKeyCode else {
            interrupt()
            return
        }
        handleKeyDown(keyCode: event.keyCode, isRepeat: isARepeat(event), timestamp: clock())
    }

    /// AppKit flags a repeat on the event; the raw field is a second opinion for monitors that
    /// synthesize events without going through the normal repeat path.
    private func isARepeat(_ event: NSEvent) -> Bool {
        if event.isARepeat { return true }
        return event.cgEvent?.getIntegerValueField(.keyboardEventAutorepeat) == 1
    }

    private func triggerExplain() {
        guard !isCaptureActive() else { return }
        guard let pid = frontmostPIDProvider() else { return }
        let bundleID = frontmostBundleIDProvider()
        guard !isExcludedBundle(bundleID) else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            // The cached selection is only the fast path for apps AX exposes directly. Launching
            // from an app whose selection the passive monitor could not read, or whose cache has
            // aged out, must still work, so fall back to a fresh read on the main actor.
            let context = await self.resolveSelection(bundleID: bundleID, pid: pid)
            guard let context, !context.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self.reportNoSelection()
                return
            }
            let surrounding = await self.contextReader.surroundingText(for: context.text, in: pid)
            self.onExplain?(context, surrounding)
        }
    }

    private var latestCache: (context: SelectionContext, canPaste: Bool?)? { selectionMonitor?.latestSelection }

    private func cachedSelection(pid: pid_t) -> (context: SelectionContext, canPaste: Bool?)? {
        guard let latest = latestCache else { return nil }
        if let sourcePID = latest.context.sourceApp.processIdentifier, sourcePID != pid { return nil }
        return latest
    }

    /// Cached selection first, then an explicit read of the focused app. `allowsEmptyText` is off:
    /// an empty read is a miss, not a selection.
    private func resolveSelection(bundleID: String?, pid: pid_t) async -> SelectionContext? {
        let identity = AppIdentity(bundleIdentifier: bundleID, localizedName: nil, processIdentifier: pid)
        if let cached = selectionMonitor?.synchronousSelection(for: identity) ?? cachedSelection(pid: pid) {
            return cached.context
        }
        guard let monitor = selectionMonitor else { return nil }
        if let read = await monitor.currentSelection(for: identity) {
            return read.context
        }
        return nil
    }

    private func reportNoSelection() {
        onNoSelection?()
    }
}
