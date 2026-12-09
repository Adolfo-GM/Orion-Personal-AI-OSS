# Orion Lite

Orion Lite is a lightweight, deterministic, rule-based conversational engine written in pure Swift with zero external dependencies. It is designed to run instantaneously with negligible memory overhead, either as a standalone responder or as a fallback when a neural language model is not loaded.

## What Is Included

- `OrionLiteEngine.swift`: Word-boundary phrase matching, single-word trigger matching, multi-rule composition, placeholder substitution (`{name}`, `{time}`, `{date}`), anti-repetition tracking, ELIZA-style reflection hooks, and topic-aware fallbacks.
- `OrionLiteResponses.swift`: A clean, minimal starter data bank containing sample rules for `hi`, `hello`, `how are you`, `hru`, `thank you`, `bye`, and `goodbye`.

## Adding Your Own Rules

Pass custom rules when constructing an engine instance or extend `OrionLiteResponses.rules`:

```swift
import OrionLite

let engine = OrionLiteEngine(rules: OrionLiteResponses.rules + [
    OrionLiteRule(
        phrases: ["what time is it"],
        words: ["time"],
        responses: ["It is currently {time}."]
    )
])

let reply = engine.reply(to: "hi, what time is it?", userName: "Alex")
```

## License

Licensed under the GNU General Public License v3.0. See `LICENSE` in this directory.
