// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

/// A single message turn in a conversation history passed to a harness.
public struct OrionConversationTurn: Sendable, Equatable, Codable {
    public enum Role: String, Sendable, Equatable, Codable {
        case system
        case user
        case assistant
    }

    public let role: Role
    public let content: String

    public init(role: Role, content: String) {
        self.role = role
        self.content = content
    }
}

/// User profile and persistent memory injected from Settings into model harnesses.
public struct OrionSettingsContext: Sendable, Equatable {
    public static let userNameDefaultsKey = "userName"
    public static let manualMemoryDefaultsKey = "orionManualMemory"
    public static let maxMemoryCharacters = 500

    public var userName: String
    public var memory: String

    public init(userName: String = "", memory: String = "") {
        self.userName = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMemory = memory.trimmingCharacters(in: .whitespacesAndNewlines)
        self.memory = String(trimmedMemory.prefix(Self.maxMemoryCharacters))
    }

    /// Reads the current user name and basic memory field from `UserDefaults`.
    public static func fromUserDefaults(_ defaults: UserDefaults = .standard) -> OrionSettingsContext {
        let name = defaults.string(forKey: userNameDefaultsKey) ?? ""
        let memory = defaults.string(forKey: manualMemoryDefaultsKey) ?? ""
        return OrionSettingsContext(userName: name, memory: memory)
    }
}

/// Minimal backend protocol implemented by any local or remote LLM runtime
/// (for example `swift-llama-cpp`, MLX Swift, or an OpenAI-compatible client).
public protocol OrionLLMClient: Sendable {
    func streamCompletion(
        systemPrompt: String,
        history: [OrionConversationTurn]
    ) async throws -> AsyncThrowingStream<String, Error>

    func stop() async
}

/// Execution trace produced by a tool invocation inside `OrionToolsHarness`.
public struct OrionToolTrace: Identifiable, Sendable, Equatable, Codable {
    public let id: UUID
    public let toolName: String
    public let title: String
    public let output: String
    public let wasAutoFixed: Bool

    public init(
        id: UUID = UUID(),
        toolName: String,
        title: String,
        output: String,
        wasAutoFixed: Bool = false
    ) {
        self.id = id
        self.toolName = toolName
        self.title = title
        self.output = output
        self.wasAutoFixed = wasAutoFixed
    }
}

/// Incremental streaming state emitted while a harness runs.
public struct OrionHarnessUpdate: Sendable, Equatable {
    public let text: String
    public let traces: [OrionToolTrace]
    public let isComplete: Bool

    public init(text: String, traces: [OrionToolTrace] = [], isComplete: Bool = false) {
        self.text = text
        self.traces = traces
        self.isComplete = isComplete
    }
}

/// Unified interface implemented by `OrionDirectHarness`, `OrionToolsHarness`,
/// and `OrionLiteHarness`.
public protocol OrionChatHarness: Sendable {
    var id: String { get }
    var title: String { get }
    var subtitle: String { get }
    var icon: String { get }

    @discardableResult
    func run(
        history: [OrionConversationTurn],
        context: OrionSettingsContext,
        onUpdate: @Sendable (OrionHarnessUpdate) async -> Void
    ) async throws -> String
}

/// Rolling sliding-window history trimmer shared across harnesses.
public enum OrionHistoryWindow {
    /// Keeps the trailing turns of `history` whose combined character count
    /// fits within `maxCharacters`, truncating the oldest retained turn if needed.
    public static func trimmed(
        _ history: [OrionConversationTurn],
        maxCharacters: Int
    ) -> [OrionConversationTurn] {
        guard maxCharacters > 0 else { return [] }
        var remaining = maxCharacters
        var trailing: [OrionConversationTurn] = []

        for turn in history.reversed() {
            guard remaining > 0 else { break }
            if turn.content.count <= remaining {
                trailing.append(turn)
                remaining -= turn.content.count
            } else {
                trailing.append(OrionConversationTurn(
                    role: turn.role,
                    content: String(turn.content.suffix(remaining))
                ))
                remaining = 0
            }
        }

        return trailing.reversed()
    }
}

/// Strips `<think>...</think>` blocks from streamed or completed model output.
public enum OrionThinkTagFilter {
    private static let openingTag = "<think>"
    private static let closingTag = "</think>"

    public static func visibleText(from source: String) -> String {
        var remaining = source[source.startIndex...]
        var answer = ""
        var isThinking = false

        while !remaining.isEmpty {
            let tag = isThinking ? closingTag : openingTag
            if let range = remaining.range(of: tag, options: .caseInsensitive) {
                if !isThinking {
                    answer += String(remaining[..<range.lowerBound])
                }
                remaining = remaining[range.upperBound...]
                isThinking.toggle()
                continue
            }

            if !isThinking {
                answer += droppingPartialSuffix(from: String(remaining), tag: openingTag)
            }
            break
        }

        return answer
    }

    private static func droppingPartialSuffix(from text: String, tag: String) -> String {
        let lowercasedText = text.lowercased()
        let lowercasedTag = tag.lowercased()
        let maxLength = min(lowercasedText.count, lowercasedTag.count - 1)
        guard maxLength > 0 else { return text }

        for length in stride(from: maxLength, through: 1, by: -1) {
            if lowercasedText.suffix(length) == lowercasedTag.prefix(length) {
                return String(text.dropLast(length))
            }
        }
        return text
    }
}
