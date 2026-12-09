// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

/// The `orion` direct-chat harness.
///
/// Injects the minimal base system prompt, user name and memory from Settings,
/// and a rolling sliding window over chat history, then streams the model's
/// direct response while suppressing any `<think>` blocks.
public struct OrionDirectHarness: OrionChatHarness {
    public static let defaultBasePrompt = "You are Orion, a harmless, helpful AI assistant."

    public let id = "orion"
    public let title = "Orion"
    public let subtitle = "Direct chat with memory and rolling history"
    public let icon = "sparkles"

    public let baseSystemPrompt: String
    public let promptCharacterBudget: Int
    private let client: any OrionLLMClient

    /// Creates a direct-chat harness backed by `client`.
    /// - Parameters:
    ///   - client: Underlying LLM client.
    ///   - baseSystemPrompt: Minimal identity prompt. Defaults to
    ///     `"You are Orion, a harmless, helpful AI assistant."`.
    ///   - promptCharacterBudget: Character budget for system prompt + rolling
    ///     history (default 9,216 chars, matching ~75% of a 4096-token window).
    public init(
        client: any OrionLLMClient,
        baseSystemPrompt: String = OrionDirectHarness.defaultBasePrompt,
        promptCharacterBudget: Int = 9_216
    ) {
        self.client = client
        self.baseSystemPrompt = baseSystemPrompt
        self.promptCharacterBudget = max(512, promptCharacterBudget)
    }

    /// Assembles the system prompt with optional user name and Settings memory.
    public func buildSystemPrompt(context: OrionSettingsContext) -> String {
        var sections: [String] = [baseSystemPrompt]

        if !context.userName.isEmpty {
            sections.append("The user's name is \(context.userName).")
        }

        if !context.memory.isEmpty {
            sections.append("User memory from Settings:\n\(context.memory)")
        }

        return sections.joined(separator: "\n\n")
    }

    /// Applies the rolling sliding window to `history` using the remaining
    /// character budget after accounting for the system prompt.
    public func windowedHistory(
        _ history: [OrionConversationTurn],
        systemPrompt: String
    ) -> [OrionConversationTurn] {
        let remaining = max(256, promptCharacterBudget - systemPrompt.count)
        return OrionHistoryWindow.trimmed(history, maxCharacters: remaining)
    }

    @discardableResult
    public func run(
        history: [OrionConversationTurn],
        context: OrionSettingsContext = .fromUserDefaults(),
        onUpdate: @Sendable (OrionHarnessUpdate) async -> Void
    ) async throws -> String {
        let systemPrompt = buildSystemPrompt(context: context)
        let trimmed = windowedHistory(history, systemPrompt: systemPrompt)
        let stream = try await client.streamCompletion(systemPrompt: systemPrompt, history: trimmed)

        var rawBuffer = ""
        var lastEmitted = ""

        for try await chunk in stream {
            try Task.checkCancellation()
            rawBuffer += chunk
            let visible = OrionThinkTagFilter.visibleText(from: rawBuffer)
            if visible != lastEmitted {
                lastEmitted = visible
                await onUpdate(OrionHarnessUpdate(text: visible, traces: [], isComplete: false))
            }
        }

        let finalText = OrionThinkTagFilter.visibleText(from: rawBuffer)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        await onUpdate(OrionHarnessUpdate(text: finalText, traces: [], isComplete: true))
        return finalText
    }
}
