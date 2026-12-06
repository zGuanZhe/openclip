// ExplainPromptTests.swift
// OpenClip
//
// ⌥E explains the live selection, and the prompt must carry the passage the selection sits in so
// the answer is grounded (the bug the user hit: an explanation that ignored the actual text).
import XCTest
import AppKit
@testable import OpenClip
@testable import Core

@MainActor
final class ExplainPromptTests: XCTestCase {
    /// The explanation must see the sentence, not just the highlighted words.
    func testSurroundingPassageReachesThePrompt() {
        let surrounding = "A VLAN maps hosts onto an isolated broadcast domain inside one switch."
        let prompt = PopupWindowController.explainPrompt(base: "Explain the selection.", surrounding: surrounding)
        XCTAssertTrue(prompt.contains("<surrounding_passage>"))
        XCTAssertTrue(prompt.contains(surrounding))
        XCTAssertTrue(prompt.contains("Explain the selection."), "the preset's own instruction stays first")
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
