// DoubleTapSpaceStateMachineTests.swift
// OpenClip
//
// A quick double press of Space explains the current selection. The machine must fire
// only on the second press, once per sequence, and never on a repeat or a typo.
import XCTest
@testable import Core

final class DoubleTapSpaceStateMachineTests: XCTestCase {
    private let space: UInt16 = 49

    func testSecondSpaceWithinTheGapFires() {
        var machine = DoubleTapSpaceStateMachine()
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.0))
        XCTAssertTrue(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.2))
    }

    func testSlowSecondSpaceDoesNotFire() {
        var machine = DoubleTapSpaceStateMachine()
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.0))
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 2.0))
    }

    func testThreeRapidSpacesFireOnceThenRestart() {
        var machine = DoubleTapSpaceStateMachine()
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.0))
        XCTAssertTrue(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.15))
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.25))
        XCTAssertTrue(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.4))
    }

    func testKeyRepeatNeverFires() {
        var machine = DoubleTapSpaceStateMachine()
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.0))
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: true, at: 1.05))
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: true, at: 1.10))
    }

    func testAnotherKeyBetweenSpacesResets() {
        var machine = DoubleTapSpaceStateMachine()
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.0))
        machine.interrupt()
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.1))
    }

    func testNonSpaceKeyIsIgnored() {
        var machine = DoubleTapSpaceStateMachine()
        XCTAssertFalse(machine.handleKeyDown(keyCode: 0, isRepeat: false, at: 1.0))
        XCTAssertFalse(machine.handleKeyDown(keyCode: space, isRepeat: false, at: 1.1))
    }
}
