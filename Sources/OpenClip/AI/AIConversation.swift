// AIConversation.swift
// OpenClip
//
// Result-card session history, sent to the provider as labelled, already-applied context. Capped
// to fit small on-device context windows.
import Foundation

public struct AIChatMessage: Equatable, Sendable {
    public enum Role: String, Sendable { case user, assistant }
    public let role: Role
    public let content: String

    public init(role: Role, content: String) {
        self.role = role
        self.content = content
    }
}

public struct AIConversation: Equatable, Sendable {
    public struct Step: Equatable, Sendable {
        public let instruction: String
        public let result: String
        /// Index of the step this one was asked from (an "explain this word" branch).
        /// nil for a linear follow-up, which continues the conversation in order.
        public let parentID: Int?

        public init(instruction: String, result: String, parentID: Int? = nil) {
            self.instruction = instruction
            self.result = result
            self.parentID = parentID
        }
    }

    public var original: String
    /// Oldest first. The first step's instruction is the action's own prompt.
    public var steps: [Step]

    public init(original: String, steps: [Step]) {
        self.original = original
        self.steps = steps
    }

    /// Only the most recent steps are sent; older ones are summarised as a count.
    static let maxSteps = 5
    static let maxTextLength = 1500
    static let maxInstructionLength = 300
    /// Size at which the oldest steps stop being sent as chat turns.
    static let maxChatCharacters = 24_000

    public func appending(instruction: String, result: String) -> AIConversation {
        var copy = self
        copy.steps.append(Step(instruction: instruction, result: result))
        return copy
    }

    /// Appends a branch asked from `parentIndex` (0-based). An out-of-range parent
    /// appends nothing, so a stale index can't silently attach to the wrong step.
    public func appendBranch(instruction: String, result: String, parentIndex: Int) -> AIConversation {
        guard steps.indices.contains(parentIndex) else { return self }
        var copy = self
        copy.steps.append(Step(instruction: instruction, result: result, parentID: parentIndex))
        return copy
    }

    /// Steps from the root down to `index`. A branch follows `parentID`; a linear step
    /// continues from the step before it, so its path is the linear prefix ending there
    /// and unrelated later follow-ups never enter it.
    public func pathToStep(at index: Int) -> [Step] {
        guard steps.indices.contains(index) else { return [] }
        var chain: [Step] = []
        var cursor: Int? = index
        while let i = cursor, steps.indices.contains(i) {
            chain.append(steps[i])
            cursor = steps[i].parentID ?? (i > 0 ? i - 1 : nil)
        }
        return chain.reversed()
    }

    /// Builds the request for "explain this word in your answer": the path down to
    /// `stepIndex`, then the selected word as the instruction. A sibling follow-up
    /// asked after that step is not part of the branch and stays out.
    ///
    /// Both the answer the word was picked from and the word itself are labelled and
    /// differentiated in one message, so a model that ignores chat history still knows
    /// which text is the term to explain and which is the context around it.
    func branchRequest(selection: String, stepIndex: Int, customGuidelines: String?) -> (system: String, messages: [AIChatMessage])? {
        guard let task = steps.first?.instruction else { return nil }
        let path = pathToStep(at: stepIndex)
        guard let last = path.last else { return nil }
        let system = AIRequestSupport.followUpSystemPrompt(for: task, customGuidelines: customGuidelines)
        var messages: [AIChatMessage] = []
        for step in path.dropLast() {
            messages.append(.init(role: .user, content: AIRequestSupport.userContent(for: step.result)))
            messages.append(.init(role: .assistant, content: "<result>\n\(step.result)\n</result>"))
        }
        messages.append(.init(role: .assistant, content: "<result>\n\(last.result)\n</result>"))
        messages.append(.init(role: .user, content: Self.branchInstruction(selection: selection)))
        return (system, messages)
    }

    /// The word and the answer it came from, in one prompt. The `<context>` block is the
    /// only place the model sees the surrounding text; without it the term is explained
    /// in the abstract instead of as it is used here.
    static func branchInstruction(selection: String) -> String {
        let term = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
            Explain the selected term as it is used in the answer above.

            <selected_term>
            \(term)
            </selected_term>

            Answer in the same language as the answer above. Explain ONLY the selected term: what it means here, in this sentence's context. Do not summarise or re-explain the rest of the answer. Output the explanation alone, with no greeting or closing question.
            """
    }

    /// Current instruction first, then history labelled as already applied so it is not redone.
    public func followUpTask(current instruction: String) -> String {
        var lines: [String] = []
        lines.append("CURRENT TASK (apply this to the text in the <text> block):")
        lines.append(instruction)
        lines.append("")
        lines.append("HISTORY — context only. These are the earlier steps of this session and they are ALREADY applied: do not redo them. Use them only to understand the user's intent and to keep the tone, language and formatting consistent with what they asked for before.")
        lines.append("Original selection:")
        lines.append(Self.quoted(original))
        let shown = steps.suffix(Self.maxSteps)
        let skipped = steps.count - shown.count
        if skipped > 0 {
            lines.append("(\(skipped) earlier step\(skipped == 1 ? "" : "s") omitted)")
        }
        for (offset, step) in shown.enumerated() {
            let number = skipped + offset + 1
            let isLast = offset == shown.count - 1
            lines.append("Step \(number) — the user asked: \"\(Self.clipped(step.instruction, to: Self.maxInstructionLength))\"")
            if isLast {
                lines.append("Result: the current text — it is the <text> block below.")
            } else {
                lines.append("Result:")
                lines.append(Self.quoted(step.result))
            }
        }
        if shown.isEmpty {
            lines.append("No earlier steps: the <text> block below is the original selection (or the text the card currently shows).")
        }
        lines.append("END OF HISTORY.")
        return lines.joined(separator: "\n")
    }

    private static func quoted(_ text: String) -> String {
        "\"\"\"\n\(clipped(text, to: maxTextLength))\n\"\"\""
    }

    static func clipped(_ text: String, to limit: Int) -> String {
        let collapsed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard collapsed.count > limit else { return collapsed }
        return String(collapsed.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    // MARK: - Chat turns

    /// The action prompt as system text plus the session as alternating turns, ending on `instruction`. Nil before the
    /// first result exists, when there is no turn to continue. Each assistant turn is the earlier result in the output
    /// contract, so the model keeps answering in it.
    func followUpRequest(instruction: String, customGuidelines: String?) -> (system: String, messages: [AIChatMessage])? {
        guard let task = steps.first?.instruction else { return nil }
        let system = AIRequestSupport.followUpSystemPrompt(for: task, customGuidelines: customGuidelines)
        return (system, chatMessages(instruction: instruction))
    }

    /// Drops the oldest steps until the turns fit `maxChatCharacters`; the latest result and instruction always stay.
    func chatMessages(instruction: String) -> [AIChatMessage] {
        var firstKept = 0
        while true {
            let messages = Self.turns(original: original, steps: steps, from: firstKept, instruction: instruction)
            let size = messages.reduce(0) { $0 + $1.content.count }
            if size <= Self.maxChatCharacters || firstKept >= steps.count - 1 { return messages }
            firstKept += 1
        }
    }

    private static func turns(original: String, steps: [Step], from first: Int, instruction: String) -> [AIChatMessage] {
        var messages: [AIChatMessage] = []
        for index in first..<steps.count {
            let step = steps[index]
            if index == first {
                // The first kept turn carries the text its instruction applies to: the original, or the result before it.
                let source = index == 0 ? original : steps[index - 1].result
                let opening = index == 0 ? "" : "\n\n" + step.instruction
                messages.append(.init(role: .user, content: AIRequestSupport.userContent(for: source) + opening))
            } else {
                messages.append(.init(role: .user, content: step.instruction))
            }
            messages.append(.init(role: .assistant, content: "<result>\n\(step.result)\n</result>"))
        }
        messages.append(.init(role: .user, content: instruction))
        return messages
    }
}
