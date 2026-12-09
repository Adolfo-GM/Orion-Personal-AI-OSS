// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

/// Minimal out-of-the-box sample data for `OrionLiteEngine`.
///
/// The full proprietary response packs are intentionally omitted from the open
/// source distribution. Extend `rules`, `reflections`, and fallback arrays below
/// (or inject your own via `OrionLiteEngine(rules:)`) to customize Orion Lite
/// for your application.
///
/// Supported placeholders in any response string:
/// - `{name}`: the user's display name prefixed with a leading space, or empty.
/// - `{time}`: the current local short time.
/// - `{date}`: the current local full date.
public enum OrionLiteResponses {
    /// Sample starter rules so Orion Lite responds immediately out of the box.
    public static let rules: [OrionLiteRule] = [
        OrionLiteRule(
            phrases: [],
            words: ["hi", "hello"],
            responses: [
                "Hello{name}!",
                "Hi{name}, how can I help you today?"
            ]
        ),
        OrionLiteRule(
            phrases: ["how are you"],
            words: ["hru"],
            responses: [
                "I am doing well, thank you for asking! How are you{name}?",
                "Doing great and running light. How are you doing{name}?"
            ]
        ),
        OrionLiteRule(
            phrases: ["thank you"],
            words: ["thanks"],
            responses: [
                "You are welcome{name}!",
                "Happy to help{name}."
            ]
        ),
        OrionLiteRule(
            phrases: [],
            words: ["bye", "goodbye"],
            responses: [
                "Goodbye{name}! Take care.",
                "See you next time{name}."
            ]
        )
    ]

    /// Empty by default. Add `OrionLiteReflection` entries to enable ELIZA-style
    /// mirrored prompts (using `{rest}` in templates).
    public static let reflections: [OrionLiteReflection] = []

    /// Minimal pronoun swap map for reflections when you add custom reflection rules.
    public static let reflectedWords: [String: String] = [
        "i": "you",
        "me": "you",
        "my": "your",
        "am": "are",
        "you": "I",
        "your": "my"
    ]

    /// Minimal stop-word list ignored when extracting a topic keyword.
    public static let stopWords: Set<String> = [
        "that", "this", "with", "from", "have", "what", "when", "where",
        "which", "their", "there", "about", "would", "could", "should"
    ]

    public static let followUpFallbacks: [String] = [
        "Tell me a bit more about {topic}."
    ]

    public static let topicFallbacks: [String] = [
        "I do not have a rule for {topic} yet. Add one in OrionLiteResponses to handle it."
    ]

    public static let topicQuestionFallbacks: [String] = [
        "I do not have an answer about {topic} yet. Add a rule in OrionLiteResponses or connect a local language model."
    ]

    public static let statementFallbacks: [String] = [
        "I am running the minimal Orion Lite starter rule set. Add your own rules in OrionLiteResponses."
    ]

    public static let questionFallbacks: [String] = [
        "I am running the minimal Orion Lite starter rule set and do not have a rule for that question yet."
    ]
}
