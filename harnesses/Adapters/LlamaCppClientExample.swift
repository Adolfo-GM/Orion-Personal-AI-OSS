// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

#if canImport(SwiftLlama)
import SwiftLlama

/// Reference `OrionLLMClient` adapter backed by `swift-llama-cpp` for local
/// GGUF inference on iOS and macOS.
///
/// Supply your own GGUF model URL (no weights are bundled in Orion Personal AI OSS)
/// and pass this client to `OrionDirectHarness` or `OrionToolsHarness`.
public actor LlamaCppClient: OrionLLMClient {
    private let modelURL: URL
    private let contextLength: UInt32
    private let batchSize: UInt32
    private var service: LlamaService?

    public init(
        modelURL: URL,
        contextLength: UInt32 = 4096,
        batchSize: UInt32 = 256
    ) {
        self.modelURL = modelURL
        self.contextLength = contextLength
        self.batchSize = batchSize
    }

    private func ensureService() -> LlamaService {
        if let service { return service }
        let config = LlamaConfig(
            batchSize: batchSize,
            maxTokenCount: contextLength,
            useGPU: true
        )
        let created = LlamaService(modelUrl: modelURL, config: config)
        self.service = created
        return created
    }

    public func streamCompletion(
        systemPrompt: String,
        history: [OrionConversationTurn]
    ) async throws -> AsyncThrowingStream<String, Error> {
        let llama = ensureService()
        var messages = [LlamaChatMessage(role: .system, content: systemPrompt)]
        messages.append(contentsOf: history.map { turn in
            let role: LlamaChatMessage.Role
            switch turn.role {
            case .system: role = .system
            case .user: role = .user
            case .assistant: role = .assistant
            }
            return LlamaChatMessage(role: role, content: turn.content)
        })

        let sampling = LlamaSamplingConfig(
            temperature: 0.7,
            seed: UInt32.random(in: UInt32.min...UInt32.max),
            topP: 0.8,
            topK: 20,
            repetitionPenaltyConfig: LlamaRepetitionPenaltyConfig(
                lastN: 64,
                repeatPenalty: 1.0,
                freqPenalty: 0,
                presentPenalty: 1.5
            )
        )

        return try await llama.streamCompletion(
            of: messages,
            samplingConfig: sampling,
            thinkingMode: .disabled
        )
    }

    public func stop() async {
        await service?.stopCompletion()
    }
}
#endif
