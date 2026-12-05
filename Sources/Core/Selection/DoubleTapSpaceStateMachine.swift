// DoubleTapSpaceStateMachine.swift
// Core
//
// Pure, deterministic detector for a quick double press of the Space bar, used to summon
// an explanation for the current selection. Only real presses count: OS key-repeat and a
// long gap between presses never fire, and each sequence fires at most once.
import Foundation

public struct DoubleTapSpaceStateMachine: Sendable, Equatable {
    public static let spaceKeyCode: UInt16 = 49
    public static let defaultMaxGap: TimeInterval = 0.35

    public let maxGap: TimeInterval
    /// Timestamp of the last qualifying press, nil until the first one.
    private var firstPressAt: TimeInterval?

    public init(maxGap: TimeInterval = DoubleTapSpaceStateMachine.defaultMaxGap) {
        self.maxGap = maxGap
    }

    /// Clears any pending first press (another key, a click, or an app switch).
    public mutating func interrupt() {
        firstPressAt = nil
    }

    /// Returns true only on the second qualifying press of a sequence.
    @discardableResult
    public mutating func handleKeyDown(keyCode: UInt16, isRepeat: Bool, at timestamp: TimeInterval) -> Bool {
        guard keyCode == Self.spaceKeyCode, !isRepeat else { return false }
        guard let first = firstPressAt else {
            firstPressAt = timestamp
            return false
        }
        let gap = timestamp - first
        // Fire, then start over so a third press begins a new sequence.
        firstPressAt = (gap >= 0 && gap <= maxGap) ? nil : timestamp
        return gap >= 0 && gap <= maxGap
    }
}
