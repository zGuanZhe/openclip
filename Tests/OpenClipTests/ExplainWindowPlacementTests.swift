// ExplainWindowPlacementTests.swift
// OpenClip
//
// A term selected inside an answer opens its own card under the one it came from. The placement
// rule has to put it next to that card without covering it, never off the screen, and fall back
// to the other side when there is no room below.
import XCTest
import AppKit
@testable import OpenClip

@MainActor
final class ExplainWindowPlacementTests: XCTestCase {
    private let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    private let size = CGSize(width: 340, height: 300)

    func testCardOpensBelowTheAnchor() {
        let anchor = NSRect(x: 300, y: 500, width: 360, height: 260)
        let origin = ExplainWindow.placement(below: anchor, size: size, in: screen)
        XCTAssertEqual(origin.y + size.height, anchor.minY - 10, "sits just under the card it explains")
        XCTAssertEqual(origin.x, anchor.minX, "left edges line up")
    }

    func testCardOpensAboveWhenThereIsNoRoomBelow() {
        let anchor = NSRect(x: 300, y: 120, width: 360, height: 260)
        let origin = ExplainWindow.placement(below: anchor, size: size, in: screen)
        XCTAssertEqual(origin.y, anchor.maxY + 10)
    }

    func testCardNeverCoversTheAnchor() {
        let anchor = NSRect(x: 300, y: 400, width: 360, height: 260)
        let origin = ExplainWindow.placement(below: anchor, size: size, in: screen)
        let card = NSRect(origin: origin, size: size)
        XCTAssertFalse(card.intersects(anchor), "the answer being read stays visible")
    }

    func testCardStaysInsideTheScreen() {
        let anchor = NSRect(x: 20, y: 20, width: 360, height: 260)
        let origin = ExplainWindow.placement(below: anchor, size: size, in: screen)
        XCTAssertGreaterThanOrEqual(origin.x, screen.minX + 10)
        XCTAssertGreaterThanOrEqual(origin.y, screen.minY + 10)
        XCTAssertLessThanOrEqual(origin.x + size.width, screen.maxX - 10)
        XCTAssertLessThanOrEqual(origin.y + size.height, screen.maxY - 10)
    }
}
