import XCTest
@testable import OpenClip

/// Follow-ups extend the conversation linearly; "explain this word" branches off the
/// step it was asked from and must not inherit unrelated later steps.
final class AIConversationBranchTests: XCTestCase {

    func testLinearAppendHasNoParent() {
        let conversation = AIConversation(original: "orig", steps: [.init(instruction: "first", result: "r1")])
            .appending(instruction: "second", result: "r2")
        XCTAssertNil(conversation.steps[0].parentID)
        XCTAssertNil(conversation.steps[1].parentID)
    }

    func testBranchRecordsItsParent() {
        let base = AIConversation(original: "orig", steps: [
            .init(instruction: "explain VLAN", result: "VLAN is a logical partition."),
            .init(instruction: "shorter", result: "VLAN = logical split."),
        ])
        let branched = base.appendBranch(instruction: "explain 广播域", result: "Broadcast domain is ...", parentIndex: 0)
        XCTAssertEqual(branched.steps.count, 3)
        XCTAssertEqual(branched.steps[2].parentID, 0)
        XCTAssertEqual(branched.steps[2].instruction, "explain 广播域")
    }

    func testPathToLinearStepIsItsPrefix() {
        let conversation = AIConversation(original: "orig", steps: [
            .init(instruction: "a", result: "ra"),
            .init(instruction: "b", result: "rb"),
            .init(instruction: "c", result: "rc"),
        ])
        XCTAssertEqual(conversation.pathToStep(at: 2).map(\.instruction), ["a", "b", "c"])
    }

    func testPathToBranchedStepSkipsUnrelatedSiblingSteps() {
        let base = AIConversation(original: "orig", steps: [
            .init(instruction: "explain VLAN", result: "VLAN is a logical partition."),
            .init(instruction: "shorter", result: "VLAN = logical split."),
        ])
        let branched = base.appendBranch(instruction: "explain 广播域", result: "Broadcast domain is ...", parentIndex: 0)
        let path = branched.pathToStep(at: 2)
        XCTAssertEqual(path.map(\.instruction), ["explain VLAN", "explain 广播域"])
        XCTAssertFalse(path.contains { $0.instruction == "shorter" }, "an unrelated later follow-up is not in the branch path")
    }

    func testBranchOutOfRangeIsIgnored() {
        let base = AIConversation(original: "orig", steps: [.init(instruction: "a", result: "r")])
        let branched = base.appendBranch(instruction: "x", result: "y", parentIndex: 42)
        XCTAssertEqual(branched.steps.count, 1, "an invalid parent index appends nothing")
    }

    func testBranchRequestCarriesOnlyTheBranchPath() {
        let base = AIConversation(original: "VLAN 是二层逻辑划分", steps: [
            .init(instruction: "explain this", result: "VLAN is a logical partition of a switch."),
            .init(instruction: "make it shorter", result: "VLAN = logical split."),
        ])
        let request = base.branchRequest(selection: "广播域", stepIndex: 0, customGuidelines: nil)
        let all = (request?.messages ?? []).map(\.content).joined(separator: "\n")
        XCTAssertTrue(all.contains("VLAN is a logical partition"))
        XCTAssertTrue(all.contains("广播域"))
        XCTAssertFalse(all.contains("VLAN = logical split."), "a later unrelated follow-up is not part of the branch context")
    }

    func testBranchRequestIncludesTheSelectedWordAsTheInstruction() {
        let base = AIConversation(original: "orig", steps: [.init(instruction: "explain this", result: "answer")])
        let request = base.branchRequest(selection: "广播域", stepIndex: 0, customGuidelines: nil)
        XCTAssertEqual(request?.messages.last?.role, .user)
        XCTAssertEqual(request?.messages.last?.content, "广播域")
    }

    func testBranchRequestIsNilWithoutSteps() {
        let empty = AIConversation(original: "orig", steps: [])
        XCTAssertNil(empty.branchRequest(selection: "x", stepIndex: 0, customGuidelines: nil))
    }
}
