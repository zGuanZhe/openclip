import XCTest
@testable import OpenClip

/// The OCR panel's three actions resolve to the right outcome without touching SwiftUI.
final class OCRResultViewTests: XCTestCase {

    func testCopyActionCopiesRecognizedText() {
        var copied: String?
        let model = OCRResultModel(text: "VLAN 是二层逻辑划分", onCopy: { copied = $0 }, onRun: { _, _ in })
        model.copy()
        XCTAssertEqual(copied, "VLAN 是二层逻辑划分")
    }

    func testTranslateRunsTranslateActionWithOCRTarget() {
        var ran: (OCRResultModel.Outcome, String)?
        let model = OCRResultModel(text: "hello", onCopy: { _ in }, onRun: { outcome, text in ran = (outcome, text) })
        model.translate()
        XCTAssertEqual(ran?.0, .translate)
        XCTAssertEqual(ran?.1, "hello")
    }

    func testExplainRunsExplainActionWithOCRTarget() {
        var ran: (OCRResultModel.Outcome, String)?
        let model = OCRResultModel(text: "hello", onCopy: { _ in }, onRun: { outcome, text in ran = (outcome, text) })
        model.explain()
        XCTAssertEqual(ran?.0, .explain)
        XCTAssertEqual(ran?.1, "hello")
    }

    func testEmptyTextDisablesAllThreeActions() {
        let model = OCRResultModel(text: "   \n", onCopy: { _ in }, onRun: { _, _ in })
        XCTAssertFalse(model.hasUsableText)
    }

    func testEmptyTextCopiesNothing() {
        var copied: String?
        let model = OCRResultModel(text: "  \n ", onCopy: { copied = $0 }, onRun: { _, _ in })
        model.copy()
        XCTAssertNil(copied)
    }

    func testEmptyTextRunsNothing() {
        var ran = false
        let model = OCRResultModel(text: "", onCopy: { _ in }, onRun: { _, _ in ran = true })
        model.translate()
        model.explain()
        XCTAssertFalse(ran)
    }

    // MARK: - SelectedRangeTracker

    func testExplainOfferAppearsForAWord() {
        XCTAssertTrue(SelectedRangeTracker.shouldOfferExplain(selection: "广播域", in: "VLAN 是二层逻辑划分，广播域是..."))
    }

    func testExplainOfferIsHiddenForAnEmptySelection() {
        XCTAssertFalse(SelectedRangeTracker.shouldOfferExplain(selection: "   ", in: "text"))
    }

    func testExplainOfferIsHiddenForAVeryLongSelection() {
        let long = String(repeating: "字", count: 400)
        XCTAssertFalse(SelectedRangeTracker.shouldOfferExplain(selection: long, in: long), "a whole paragraph is not a term")
    }

    func testExplainOfferAcceptsUpToTheLimit() {
        let atLimit = String(repeating: "字", count: 200)
        XCTAssertTrue(SelectedRangeTracker.shouldOfferExplain(selection: atLimit, in: atLimit))
    }

    // MARK: - BranchPayload

    func testBranchPayloadStartsStreamingAndKeepsItsInstruction() {
        let branch = BranchPayload(instruction: "广播域", text: "", isStreaming: true)
        XCTAssertTrue(branch.isStreaming)
        XCTAssertEqual(branch.instruction, "广播域")
    }

    func testBranchPayloadBecomesStaticWhenStreamingEnds() {
        var branch = BranchPayload(instruction: "广播域", text: "", isStreaming: true)
        branch = branch.completed(with: "Broadcast domain is ...")
        XCTAssertFalse(branch.isStreaming)
        XCTAssertEqual(branch.text, "Broadcast domain is ...")
    }
}
