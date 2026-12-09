# Orion GUI

The `gui/` module provides the minimal SwiftUI interface extracted from Orion Personal AI, scrubbed of subscriptions, notifications, dynamic prompt suggestions, and proprietary apps so you can build cleanly on top of it.

## What Is Included

- **Core Chat UI (`Chat/OrionChatView.swift`)**:
  - Clean empty state with no dynamic prompt suggestions.
  - Centered model picker (`Chat/OrionModelPicker.swift`), empty by default and ready to accept your models or harnesses.
  - Empty top-right toolbar shortcut slot (switches to New Chat when messages exist).
  - Slide-over sidebar with **Apps** at the top, **Recent Chats**, and the **Chat** pill button at the bottom (no Recent Apps section and no Settings button).
  - `+` attachment bar supporting **Files**, **Photos**, and **Skills** (with on-device Apple Vision image analysis in `Chat/OrionImageAnalyzer.swift`).
  - Minimal default system prompt: `"You are Orion, a harmless, helpful AI assistant."`
- **Apps Hub (`Apps/OrionAppsView.swift`)**:
  - Clean two-column grid featuring **Orion Chat**, **Skills**, and **Settings**.
- **Skills (`Skills/OrionSkill.swift`, `Skills/OrionSkillsView.swift`)**:
  - Full create, edit, and delete workflow with zero bundled skills.
- **Settings (`Settings/OrionSettingsView.swift`)**:
  - Profile (username), Voice picker (**Ori M** and **Ori F** only), basic 500-character AI Memory persisted to `UserDefaults` (`orionManualMemory`), license notice, and Delete All Data.

## Basic Usage

```swift
import SwiftUI

struct ContentView: View {
    var body: some View {
        OrionChatView { request, onPartial in
            // Connect OrionDirectHarness, OrionToolsHarness, OrionLiteHarness,
            // or any custom model backend here.
            return "Hello from your backend."
        }
    }
}
```

## License

Licensed under the GNU General Public License v3.0. See `LICENSE` in `gui/` and `gui/Apps/`.
