// SpaceDoubleTapMonitorTests.swift
// OpenClip
//
// Double-tapping Space explains the live selection. These pin the trigger and the two things that
// make it usable: it must not fire without a selection, and the prompt must carry the passage the
// selection sits in so the answer is grounded (the bug the user hit: an explanation that ignored
// the actual text).
import XCTest
import AppKit
@testable import OpenClip
@testable import Core

@MainActor
final class SpaceDoubleTapMonitorTests: XCTestCase {
    private var strongMonitor: MockSpaceSelectionMonitor?

    override func setUp() {
        super.setUp()
        TestIsolation.reset()
    }

    private func selection(
        _ text: String = "broadcast domain",
        bundleID: String = "com.apple.TextEdit",
        pid: pid_t = 4242
    ) -> SelectionContext {
        SelectionContext(
            text: text,
            sourceApp: AppIdentity(bundleIdentifier: bundleID, localizedName: "TextEdit", processIdentifier: pid),
            cursorPosition: CGPoint(x: 10, y: 10),
            source: .selection
        )
    }

    private func makeMonitor(
        cached: SelectionContext,
        frontAppBundleID: String = "com.apple.TextEdit"
    ) -> (SpaceDoubleTapMonitor, MockSpaceSelectionMonitor) {
        let mock = MockSpaceSelectionMonitor()
        mock.latestSelection = (cached, true)
        strongMonitor = mock
        let monitor = SpaceDoubleTapMonitor()
        monitor.selectionMonitor = mock
        monitor.isExcludedBundle = { _ in false }
        monitor.isCaptureActive = { false }
        monitor.contextReader = NoContextReader()
        monitor.frontmostBundleIDProvider = { frontAppBundleID }
        monitor.frontmostPIDProvider = { 4242 }
        monitor.clock = { 1.0 }
        return (monitor, mock)
    }

    func testDoubleSpaceExplainsTheCachedSelection() async {
        let cached = selection("VLAN")
        let (monitor, _) = makeMonitor(cached: cached)
        var explained: (SelectionContext, String?)?
        monitor.onExplain = { context, surrounding in explained = (context, surrounding) }

        monitor.handleKeyDown(keyCode: 49, isRepeat: false, timestamp: 1.0)
        XCTAssertNil(explained, "a single press is a typed space, not a trigger")
        monitor.handleKeyDown(keyCode: 49, isRepeat: false, timestamp: 1.15)
        await settle()

        XCTAssertEqual(explained?.0.text, "VLAN")
    }

    func testNoTriggerWithoutASelection() async {
        let mock = MockSpaceSelectionMonitor()
        mock.latestSelection = nil
        strongMonitor = mock
        let monitor = SpaceDoubleTapMonitor()
        monitor.selectionMonitor = mock
        monitor.isExcludedBundle = { _ in false }
        monitor.isCaptureActive = { false }
        monitor.frontmostBundleIDProvider = { "com.apple.TextEdit" }
        monitor.frontmostPIDProvider = { 4242 }
        monitor.clock = { 1.0 }
        var fired = false
        monitor.onExplain = { _, _ in fired = true }

        monitor.handleKeyDown(keyCode: 49, isRepeat: false, timestamp: 1.0)
        monitor.handleKeyDown(keyCode: 49, isRepeat: false, timestamp: 1.15)
        await settle()
        XCTAssertFalse(fired)
    }

    func testExcludedAndCapturingAppsAreIgnored() async {
        let cached = selection("term")
        let (monitor, _) = makeMonitor(cached: cached)
        var fired = false
        monitor.onExplain = { _, _ in fired = true }

        monitor.isExcludedBundle = { _ in true }
        monitor.handleKeyDown(keyCode: 49, isRepeat: false, timestamp: 1.0)
        monitor.handleKeyDown(keyCode: 49, isRepeat: false, timestamp: 1.15)
        await settle()
        XCTAssertFalse(fired, "an excluded target is never read")

        monitor.isExcludedBundle = { _ in false }
        monitor.isCaptureActive = { true }
        monitor.handleKeyDown(keyCode: 49, isRepeat: false, timestamp: 2.0)
        monitor.handleKeyDown(keyCode: 49, isRepeat: false, timestamp: 2.15)
        await settle()
        XCTAssertFalse(fired, "a capture in progress owns the keyboard")
    }

    /// The explanation must see the sentence, not just the highlighted words. This is the prompt
    /// contract that fixes "根本没有读到的选中的文字，也没有获取上下文".
    func testSurroundingPassageReachesThePrompt() throws {
        let surrounding = "A VLAN maps hosts onto an isolated broadcast domain inside one switch."
        let prompt = PopupWindowController.explainPrompt(base: "Explain the selection.", surrounding: surrounding)
        XCTAssertTrue(prompt.contains("<surrounding_passage>"))
        XCTAssertTrue(prompt.contains(surrounding))
        XCTAssertTrue(prompt.contains("Explain the selection."), "the preset's own instruction stays first")
    }

    private func settle() async {
        for _ in 0..<5 { await Task.yield() }
    }

    func testNilSurroundingLeavesThePromptUntouched() {
        XCTAssertEqual(
            PopupWindowController.explainPrompt(base: "Explain.", surrounding: nil),
            "Explain."
        )
        XCTAssertEqual(
            PopupWindowController.explainPrompt(base: "Explain.", surrounding: ""),
            "Explain."
        )
    }
}

private struct NoContextReader: SelectionContextReaderProtocol {
    func surroundingText(for selection: String, in pid: pid_t) async -> String? { nil }
}

@MainActor
private final class MockSpaceSelectionMonitor: SelectionMonitoring {
    var onSelection: ((SelectionContext, Bool?) -> Void)?
    var latestSelection: (context: SelectionContext, canPaste: Bool?)?
    var selectionGeneration: UInt64? = 0

    func synchronousSelection(for bundleID: String?) -> (context: SelectionContext, canPaste: Bool?)? { latestSelection }
    func synchronousSelection(for app: AppIdentity) -> (context: SelectionContext, canPaste: Bool?)? { latestSelection }
    func currentSelection(for bundleID: String?) async -> (context: SelectionContext, canPaste: Bool?)? { latestSelection }
    func currentSelection(for app: AppIdentity) async -> (context: SelectionContext, canPaste: Bool?)? { latestSelection }
    func clearSelection() {}
    func cancelPendingSelection() {}
    func start() {}
    func stop() {}
}

@MainActor
final class SelectionContextReaderTests: XCTestCase {
    func testExcerptReturnsTheLineContainingTheTerm() {
        let value = """
        Intro line.
        A VLAN maps hosts onto an isolated broadcast domain inside one switch.
        Closing line.
        """
        let excerpt = SelectionContextReader.excerpt(around: "broadcast domain", in: value)
        XCTAssertEqual(excerpt, "A VLAN maps hosts onto an isolated broadcast domain inside one switch.")
    }

    func testExcerptFallsBackToAWindowWhenThereIsNoLineBreak() {
        let body = String(repeating: "word ", count: 400) + "TARGET" + String(repeating: " word", count: 400)
        let excerpt = try? XCTUnwrap(SelectionContextReader.excerpt(around: "TARGET", in: body))
        XCTAssertNotNil(excerpt)
        XCTAssertLessThanOrEqual(excerpt!.count, SelectionContextReader.maxContextCharacters + "TARGET".count)
        XCTAssertTrue(excerpt!.contains("TARGET"))
    }

    func testExcerptIsNilWhenTheTermIsAbsent() {
        XCTAssertNil(SelectionContextReader.excerpt(around: "missing", in: "one two three"))
    }
}
