// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import OrionHarnesses
@testable import OrionLite
@testable import OrionTTS

private actor MockLLMClient: OrionLLMClient {
    private var scriptedResponses: [String]
    private(set) var receivedSystemPrompts: [String] = []
    private(set) var receivedHistories: [[OrionConversationTurn]] = []

    init(responses: [String]) {
        self.scriptedResponses = responses
    }

    func streamCompletion(
        systemPrompt: String,
        history: [OrionConversationTurn]
    ) async throws -> AsyncThrowingStream<String, Error> {
        receivedSystemPrompts.append(systemPrompt)
        receivedHistories.append(history)
        let next = scriptedResponses.isEmpty ? "" : scriptedResponses.removeFirst()
        return AsyncThrowingStream { continuation in
            continuation.yield(next)
            continuation.finish()
        }
    }

    func stop() async {}
}

final class OrionHarnessesTests: XCTestCase {
    func testDirectHarnessInjectsPromptMemoryAndRollingWindow() async throws {
        let mock = MockLLMClient(responses: ["<think>hidden reasoning</think>Hello there!"])
        let harness = OrionDirectHarness(client: mock, promptCharacterBudget: 600)
        let context = OrionSettingsContext(userName: "Sam", memory: "Prefers Swift.")

        let history = [
            OrionConversationTurn(role: .user, content: String(repeating: "a", count: 800)),
            OrionConversationTurn(role: .user, content: "Say hello")
        ]

        let output = try await harness.run(history: history, context: context) { _ in }
        XCTAssertEqual(output, "Hello there!")

        let prompts = await mock.receivedSystemPrompts
        XCTAssertTrue(prompts[0].contains("You are Orion, a harmless, helpful AI assistant."))
        XCTAssertTrue(prompts[0].contains("Sam"))
        XCTAssertTrue(prompts[0].contains("Prefers Swift."))

        let histories = await mock.receivedHistories
        XCTAssertEqual(histories[0].last?.content, "Say hello")
    }

    func testToolsHarnessRunsCalculatorToolAndLoops() async throws {
        let mock = MockLLMClient(responses: [
            #"<tool_call>{"name":"calc","expr":"(12 + 8) * 3"}</tool_call>"#,
            "The result is 60."
        ])
        let harness = OrionToolsHarness(
            client: mock,
            registry: .withDefaultCalculator()
        )

        actor TraceRecorder {
            var traces: [OrionToolTrace] = []
            func set(_ newTraces: [OrionToolTrace]) { traces = newTraces }
        }
        let recorder = TraceRecorder()
        let finalText = try await harness.run(
            history: [OrionConversationTurn(role: .user, content: "What is (12 + 8) * 3?")],
            context: OrionSettingsContext()
        ) { update in
            await recorder.set(update.traces)
        }
        let lastTraces = await recorder.traces

        XCTAssertEqual(finalText, "The result is 60.")
        XCTAssertEqual(lastTraces.count, 1)
        XCTAssertEqual(lastTraces[0].toolName, "calculator")
        XCTAssertEqual(lastTraces[0].output, "(12 + 8) * 3 = 60")
        XCTAssertTrue(lastTraces[0].wasAutoFixed)
    }

    func testEmptyToolRegistryHasZeroToolsByDefault() {
        let registry = OrionToolRegistry()
        XCTAssertTrue(registry.isEmpty)
        XCTAssertEqual(registry.count, 0)

        let defaultRegistry = OrionToolRegistry.withDefaultCalculator()
        XCTAssertEqual(defaultRegistry.count, 1)
        XCTAssertNotNil(defaultRegistry.tool(named: "calculator"))
    }

    func testSafeMathEvaluator() throws {
        XCTAssertEqual(try SafeMathEvaluator.evaluate("2 + 3 * 4"), 14)
        XCTAssertEqual(try SafeMathEvaluator.evaluate("sqrt(81) + 2^3"), 17)
        XCTAssertThrowsError(try SafeMathEvaluator.evaluate("1 / 0"))
    }

    func testLiteHarnessMatchesStarterData() async throws {
        let harness = OrionLiteHarness(engine: OrionLiteEngine())
        let reply = try await harness.run(
            history: [OrionConversationTurn(role: .user, content: "hello")],
            context: OrionSettingsContext(userName: "Jordan")
        ) { _ in }
        XCTAssertTrue(reply.contains("Jordan"))
    }

    func testTTSSanitizationAndVoiceCatalog() {
        let clean = OrionQwen3TTSEngine.sanitized("<think>secret</think>Check **this** [link](https://example.com) ```swift\nprint(1)\n```")
        XCTAssertEqual(clean, "Check this link")
        XCTAssertEqual(OrionTTSVoice.allCases.count, 2)
        XCTAssertEqual(OrionTTSVoice.allCases.map(\.displayName), ["Ori M", "Ori F"])
    }
}
