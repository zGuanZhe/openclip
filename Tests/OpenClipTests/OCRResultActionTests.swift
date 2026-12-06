// OCRResultActionTests.swift
// OpenClip
//
// The OCR panel's three actions are the whole panel: the text is a preview, and nothing reaches
// the model until the user picks Translate or Explain.
import XCTest
@testable import OpenClip

@MainActor
final class OCRResultActionTests: XCTestCase {
    func testCopyWritesTheRecognizedText() {
        var copied: String?
        let model = OCRResultModel(text: "VLAN 是二层逻辑划分", onCopy: { copied = $0 }, onRun: { _, _ in })
        model.copy()
        XCTAssertEqual(copied, "VLAN 是二层逻辑划分")
    }

    func testTranslateAndExplainReportTheirOutcome() {
        var outcomes: [OCRResultModel.Outcome] = []
        let model = OCRResultModel(text: "text", onCopy: { _ in }, onRun: { outcome, _ in outcomes.append(outcome) })
        model.translate()
        model.explain()
        XCTAssertEqual(outcomes, [.translate, .explain])
    }

    func testBlankTextRunsNothing() {
        var copied = false
        var ran = false
        let model = OCRResultModel(text: "   \n ", onCopy: { _ in copied = true }, onRun: { _, _ in ran = true })
        XCTAssertFalse(model.hasUsableText)
        model.copy()
        model.translate()
        model.explain()
        XCTAssertFalse(copied)
        XCTAssertFalse(ran)
    }
}
