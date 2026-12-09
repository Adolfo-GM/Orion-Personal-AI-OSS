// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation
import OrionLite

/// Harness adapter that exposes `OrionLiteEngine` through the same
/// `OrionChatHarness` interface as `OrionDirectHarness` and `OrionToolsHarness`.
public struct OrionLiteHarness: OrionChatHarness {
    public let id = "orion-lite"
    public let title = "Orion Lite"
    public let subtitle = "Rule-based local responder"
    public let icon = "bolt"

    private let engine: OrionLiteEngine

    public init(engine: OrionLiteEngine = .shared) {
        self.engine = engine
    }

    @discardableResult
    public func run(
        history: [OrionConversationTurn],
        context: OrionSettingsContext = .fromUserDefaults(),
        onUpdate: @Sendable (OrionHarnessUpdate) async -> Void
    ) async throws -> String {
        try Task.checkCancellation()
        let latestPrompt = history.last(where: { $0.role == .user })?.content ?? ""
        let reply = engine.reply(to: latestPrompt, userName: context.userName)
        await onUpdate(OrionHarnessUpdate(text: reply, traces: [], isComplete: true))
        return reply
    }
}
