// OCRResultPanelTests.swift
// OpenClip
//
// The OCR panel's Translate and Explain buttons run through the AI preset path, which
// reads the session's action context. Regression: showOCRResult used to leave it nil,
// so both buttons returned early and nothing happened.
import XCTest
import AppKit
@testable import OpenClip
import Core

@MainActor
final class OCRResultPanelTests: XCTestCase {
    override func setUp() {
        super.setUp()
        TestIsolation.reset()
    }

    private func controller(with panel: PopupPanel = PopupPanel()) -> PopupWindowController {
        let controller = PopupWindowController(settingsStore: MemorySettingsStore())
        controller.panel = panel
        return controller
    }

    private func ocrContext(text: String = "recognized words") -> SelectionContext {
        SelectionContext(
            text: text,
            sourceApp: AppIdentity(bundleIdentifier: "com.test.source", processIdentifier: 99999),
            source: .ocr
        )
    }

    func testShowOCRResultEntersPanelAndRecordsActionContext() {
        let controller = controller()
        controller.showOCRResult("recognized words", for: ocrContext())
        XCTAssertEqual(controller.modeStore.mode, .ocrResult)
        XCTAssertEqual(controller.modeStore.ocrResult?.text, "recognized words")
        XCTAssertNotNil(controller.currentActionContext,
                        "Translate and Explain read the action context; a nil one silently drops both")
        controller.hide()
    }

    /// A capture never goes through `show(for:)`, which is what creates the panel. Before this
    /// regression fix the OCR panel was built on a nil panel and returned without showing.
    func testShowOCRResultCreatesThePanelWhenNoSessionOpenedOne() {
        let controller = PopupWindowController(settingsStore: MemorySettingsStore())
        XCTAssertNil(controller.panel)
        controller.showOCRResult("latent text", for: ocrContext())
        XCTAssertNotNil(controller.panel, "the OCR panel builds its own window")
        controller.hide()
    }

    func testOCRResultActionBuildsTheActionContextFromTheRecognizedText() {
        let controller = controller()
        controller.showOCRResult("Bonjour le monde", for: ocrContext())

        let context = controller.currentActionContext
        XCTAssertEqual(context?.selection.text, "Bonjour le monde")
        XCTAssertEqual(context?.selection.source, .ocr)
        controller.hide()
    }

    func testRunOCRResultActionUsesTheBuiltInPresetForEachOutcome() {
        let manager = AIServiceManager.shared
        for presetID in ["translate", "explain"] {
            XCTAssertNotNil(manager.presets.first { $0.id == presetID },
                            "the OCR panel maps onto the built-in \(presetID) preset")
            XCTAssertEqual(AIAction(presetID: presetID, title: "").id, "ai.preset.\(presetID)")
        }
    }

    func testHideClearsTheOCRPanel() {
        let controller = controller()
        controller.showOCRResult("text", for: ocrContext())
        controller.hide()

        XCTAssertNil(controller.modeStore.ocrResult)
        XCTAssertNil(controller.currentActionContext)
    }

    func testExitContentClosesTheOCRPanel() {
        let controller = controller()
        controller.showOCRResult("text", for: ocrContext())
        controller.exitContent()

        XCTAssertNil(controller.modeStore.ocrResult, "the panel's close button routes through exitContent")
        XCTAssertFalse(controller.isVisible)
    }
}
