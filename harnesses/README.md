# Model Harnesses

This module provides three minimal, backend-agnostic harnesses for running conversational models and agentic tool loops in Swift:

1. **`orion` (`OrionDirectHarness`)**: Direct chat with the minimal system prompt (`"You are Orion, a harmless, helpful AI assistant."`), user name and memory from Settings, rolling sliding-window chat history, and streaming `<think>` suppression.
2. **`orion-tools` (`OrionToolsHarness`)**: A scalable direct tool-calling and multi-turn agentic loop modeled on Orion Cosmos 2. Includes a self-healing `<tool_call>` parser (`OrionToolCallParser`), a clean `OrionToolRegistry` (empty by default via `OrionToolRegistry()`, or pre-populated with a single default `calculator` tool via `OrionToolRegistry.withDefaultCalculator()`), and execution traces.
3. **`orion-lite` (`OrionLiteHarness`)**: Wraps `OrionLiteEngine` in the same `OrionChatHarness` protocol so neural and rule-based responders can be swapped seamlessly.

## Plugging In Any Model Backend

Implement `OrionLLMClient` for `swift-llama-cpp`, MLX Swift, Core ML, or any remote API:

```swift
import OrionHarnesses

struct MyLLMClient: OrionLLMClient {
    func streamCompletion(
        systemPrompt: String,
        history: [OrionConversationTurn]
    ) async throws -> AsyncThrowingStream<String, Error> {
        // Stream tokens from your model runtime here.
    }

    func stop() async {}
}
```

See `Adapters/LlamaCppClientExample.swift` for a reference `swift-llama-cpp` adapter.

## Adding Custom Tools to `orion-tools`

```swift
import OrionHarnesses

struct CurrentTimeTool: OrionTool {
    let name = "current_time"
    let description = "Returns the current local time."
    let usageExample = #"{"name":"current_time"}"#

    func execute(arguments: [String: String]) async -> OrionToolExecutionResult {
        let now = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
        return OrionToolExecutionResult(summary: "Checked local time", output: now)
    }
}

var registry = OrionToolRegistry.withDefaultCalculator()
registry.register(CurrentTimeTool())

let harness = OrionToolsHarness(client: myClient, registry: registry)
```

## License

Licensed under the GNU General Public License v3.0. See `LICENSE` in this directory.
