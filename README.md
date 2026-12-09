<p align="center">
  <img src="assets/banner.png" alt="Orion Personal AI Open Source Core" width="100%" />
</p>

<h1 align="center">Orion Personal AI OSS</h1>

<p align="center">
  The open-source core of Orion Personal AI: minimal SwiftUI chat interface, scalable model harnesses, deterministic Orion Lite engine, on-device Qwen3-TTS with voice cloning, and GPL-3.0 VRM avatars.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL%20v3.0-7c4dff?style=flat-square" alt="License: GPL v3.0" /></a>
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square" alt="Swift 5.9+" />
  <img src="https://img.shields.io/badge/Platforms-iOS%2017%2B%20%7C%20macOS%2014%2B-1c1c1e?style=flat-square" alt="Platforms: iOS 17+ | macOS 14+" />
</p>

---

## Overview

Orion Personal AI OSS distributes the foundational building blocks of Orion Personal AI as clean, self-contained Swift modules and assets with zero bloat. Subscriptions, paywalls, notifications, prompt-suggestion engines, proprietary character packs, and pre-bundled skill libraries are intentionally excluded so developers and researchers can adopt, extend, or embed only the pieces they need.

Every module and bundled asset in this repository is licensed under the GNU General Public License v3.0 (`GPL-3.0`).

---

## Repository Architecture

| Path | Module | Description | License |
| :--- | :--- | :--- | :--- |
| `gui/` | `OrionGUI` | Core SwiftUI chat interface, Apps hub (Orion Chat, Skills, Settings), attachment pipeline, and empty Skills store. | GPL-3.0 |
| `harnesses/` | `OrionHarnesses` | Three backend-agnostic model harnesses: `orion` (direct chat), `orion-tools` (scalable agentic tool loop with a single default `calculator` tool), and `orion-lite`. | GPL-3.0 |
| `orion-lite/` | `OrionLite` | Pure-Swift, zero-dependency rule-based conversational engine with minimal starter data (`hi`, `hello`, `how are you`, `hru`, `thank you`, `bye`, `goodbye`). | GPL-3.0 |
| `tts/` | `OrionTTS` | On-device Qwen3-TTS inference wrapper, zero-shot voice cloning pipeline, and the two reference voice clips (`Ori M` and `Ori F`) with transcripts. | GPL-3.0 |
| `models-3d/` | Assets | Bundled VRM humanoid 3D character models for `Ori M` and `Ori F` for use in any VRM-compatible runtime. | GPL-3.0 |

---

## Core Modules

### 1. GUI (`gui/`)

A clean SwiftUI foundation designed for iOS 17+ with adaptive Liquid Glass styling on iOS 26+ and native material fallbacks on earlier releases.

- **Chat Interface (`gui/Chat/OrionChatView.swift`)**: Minimal empty state with no dynamic prompt suggestions, an empty pluggable model picker (`OrionModelPicker`), an empty pluggable top-right toolbar shortcut slot, and the minimal default system prompt: `"You are Orion, a harmless, helpful AI assistant."`
- **Sidebar**: Preserves Orion's full-height navigation layout with **Apps** at the top, **Recent Chats** in the middle, and the **Chat** composer button at the bottom. Recent Apps and bottom-corner Settings shortcuts are intentionally omitted.
- **Attachments (`gui/Chat/OrionChatAttachment.swift`)**: Composer `+` menu supporting **Files** (plain text, source code, JSON, CSV, RTF, PDF, images), **Photos** (`PhotosPicker` with on-device Apple Vision OCR and classification via `OrionImageAnalyzer`), and **Skills**.
- **Apps Hub (`gui/Apps/OrionAppsView.swift`)**: Fullscreen two-column launcher containing **Orion Chat**, **Skills**, and **Settings**.
- **Skills (`gui/Skills/`)**: Full create, edit, and delete workflow for reusable custom instructions. Ships completely empty with zero bundled skills.
- **Settings (`gui/Settings/OrionSettingsView.swift`)**: Includes user profile name, a two-option voice picker (**Ori M** and **Ori F** with audio preview), a 500-character persistent **AI Memory** field (`orionManualMemory`), license notice, and local data reset. No paywall, subscription UI, or notification system.

```swift
import SwiftUI
import OrionGUI

struct RootView: View {
    var body: some View {
        OrionChatView { request, onPartial in
            // Wire OrionDirectHarness, OrionToolsHarness, OrionLiteHarness,
            // or your own inference backend here.
            return "Connected to your backend."
        }
    }
}
```

---

### 2. Model Harnesses (`harnesses/`)

All three harnesses conform to `OrionChatHarness` and remain decoupled from any single inference runtime via `OrionLLMClient`. A reference `swift-llama-cpp` adapter is provided in `harnesses/Adapters/LlamaCppClientExample.swift`.

#### `orion` (`OrionDirectHarness`)
Direct conversational harness that injects:
- The minimal base system prompt (`"You are Orion, a harmless, helpful AI assistant."`)
- User name and basic memory from Settings (`OrionSettingsContext`)
- Rolling sliding-window chat history trimmed to a configurable character budget
- Live `<think>` tag suppression during streaming

#### `orion-tools` (`OrionToolsHarness`)
A scalable direct tool-calling and multi-turn agentic loop modeled on Orion Cosmos 2:
- Extracts `<tool_call>{"name":"...","...":...}</tool_call>` blocks via `OrionToolCallParser` with automatic repair for common small-model formatting errors (unclosed tags, trailing commas, nested `arguments`/`parameters` containers, tool aliases, fuzzy Levenshtein name recovery, and aliased parameter keys).
- Backed by `OrionToolRegistry`, which starts empty (`OrionToolRegistry()`) or with one default tool (`OrionToolRegistry.withDefaultCalculator()`).
- Ships with a single default tool: **`calculator`** (`harnesses/Tools/CalculatorTool.swift`), powered by `SafeMathEvaluator`, a bounded recursive-descent arithmetic parser that never invokes `NSExpression` or executes arbitrary code.

```swift
import OrionHarnesses

struct WeatherTool: OrionTool {
    let name = "weather"
    let description = "Returns a weather summary for a given city."
    let usageExample = #"{"name":"weather","city":"Cupertino"}"#

    func execute(arguments: [String: String]) async -> OrionToolExecutionResult {
        let city = arguments["city"] ?? "unknown location"
        return OrionToolExecutionResult(summary: "Checked weather", output: "Clear skies in \(city).")
    }
}

var registry = OrionToolRegistry.withDefaultCalculator()
registry.register(WeatherTool())

let harness = OrionToolsHarness(client: myLLMClient, registry: registry)
```

#### `orion-lite` (`OrionLiteHarness`)
Wraps `OrionLiteEngine` behind `OrionChatHarness` so your application can run or fall back to deterministic rule-based replies without changing UI code.

---

### 3. Orion Lite (`orion-lite/`)

`OrionLiteEngine` is a pure-Swift, zero-dependency symbolic responder that runs instantaneously in negligible memory. It supports word-boundary phrase matching, single-word triggers, multi-rule composition, dynamic placeholders (`{name}`, `{time}`, `{date}`), anti-repetition history, ELIZA-style reflections, and topic-aware fallbacks.

All proprietary rule packs have been removed. `OrionLiteResponses.swift` includes only a minimal starter dataset (`hi`, `hello`, `how are you`, `hru`, `thank you`, `bye`, `goodbye`) so the engine works immediately out of the box.

```swift
import OrionLite

let engine = OrionLiteEngine()
let response = engine.reply(to: "hi, how are you?", userName: "Alex")
```

---

### 4. Qwen3-TTS and Voice Cloning (`tts/`)

Provides Orion's on-device Qwen3-TTS inference wrapper (`OrionQwen3TTSEngine`), zero-shot voice cloning pipeline (`OrionVoiceCloning`), and playback controller (`OrionSpeechController`), without bundling a standalone TTS Playground application.

- **Bundled Voice References**: `tts/voices/ori_m_intro.mp3`, `tts/voices/ori_f_intro.mp3`, and their exact transcripts in `tts/voices/transcripts.json`.
- **Voice Cloning Pipeline**: `OrionReferenceAudioLoader` decodes MP3, WAV, or M4A reference clips into 24 kHz mono Float32 PCM arrays via `AVAudioFile` and `AVAudioConverter` for `Qwen3TTSModel.generateVoiceClone(...)`.
- **Pre-Encoded Voice Prompts**: Automatically uses `.safetensors` pre-encoded voice prompts when present under `<modelDir>/voices/` for low-latency synthesis.
- **Text Processing and Export**: Includes Markdown/LaTeX sanitization, sentence-aligned chunking, and peak-normalized 16-bit mono WAV output.

To run neural speech synthesis on Apple Silicon, link `swift-qwen3-tts` and `mlx-swift` and supply a Qwen3-TTS Base model directory containing speaker encoder and speech tokenizer encoder weights (model weights are not stored in this repository).

```swift
import OrionTTS

let config = OrionQwen3TTSConfiguration(
    modelDirectory: qwenModelURL,
    voicesDirectory: voicesDirectoryURL
)
let engine = OrionQwen3TTSEngine(configuration: config)
let audioURL = try await engine.synthesize(
    text: "Hello from Orion running locally on Apple Silicon.",
    voice: .oriF
)
```

---

### 5. 3D Models (`models-3d/`)

Includes the two open-source VRM 1.0 humanoid avatars distributed under GPL-3.0:

- `models-3d/Ori M.vrm`
- `models-3d/Ori F.vrm`

No Ori application UI is included. Developers are free to render, rig, animate, or integrate these models in SceneKit, RealityKit, Unity, Three.js, or any VRM-compatible engine under the terms of GPL-3.0.

---

## Building and Testing

The Swift package builds and runs unit tests for `OrionLite`, `OrionHarnesses`, and `OrionTTS` directly via Swift Package Manager on macOS 14+ and iOS 17+:

```bash
swift build
swift test
```

To integrate the iOS UI (`OrionGUI`) in an Xcode project, add this repository as a Swift package dependency (or import `gui/` directly into your iOS target) and bundle `tts/voices/` if you want voice previews in Settings.

---

## Security and Privacy Notes

- No model weights (`.gguf` or `.safetensors`), API keys, endpoints, analytics SDKs, or personal identifiers are included in this repository.
- All chat persistence (`OrionChatFileStore`), skill storage (`OrionSkillStore`), and Settings memory (`orionManualMemory`) remain strictly on-device.

---

## License

Orion Personal AI OSS, including `gui/`, `gui/Apps/`, `harnesses/`, `orion-lite/`, `tts/`, and `models-3d/` (`Ori M.vrm` and `Ori F.vrm`), is licensed under the **GNU General Public License v3.0 (GPL-3.0)**.

See [LICENSE](LICENSE) for the complete license text.
