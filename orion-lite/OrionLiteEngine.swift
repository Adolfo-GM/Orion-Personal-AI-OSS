// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

/// A single trigger category for Orion Lite. An input matches when it contains
/// any listed phrase (word-boundary aware) or any listed single word.
public struct OrionLiteRule: Sendable, Equatable {
    public let phrases: [String]
    public let words: [String]
    public let responses: [String]

    public init(phrases: [String] = [], words: [String] = [], responses: [String]) {
        self.phrases = phrases
        self.words = words
        self.responses = responses
    }
}

/// An ELIZA-style reflection rule. When the normalized input contains `prefix`,
/// the trailing words are echoed back (with pronoun swaps) at `{rest}`.
public struct OrionLiteReflection: Sendable, Equatable {
    public let prefix: String
    public let template: String

    public init(prefix: String, template: String) {
        self.prefix = prefix
        self.template = template
    }
}

/// A scored response returned by `OrionLiteEngine`.
public struct OrionLiteResult: Sendable, Equatable {
    public let text: String
    public let confidence: Double

    public init(text: String, confidence: Double) {
        self.text = text
        self.confidence = confidence
    }
}

/// A lightweight, zero-dependency, rule-based conversational engine.
///
/// No neural network runs here. Replies are produced in priority order:
/// 1. Rule bank matching (phrases with word boundaries and single-word triggers).
///    Multiple matched categories can combine into a single reply (for example,
///    "hi, how are you?" answers both).
/// 2. Optional ELIZA-style reflections defined in `OrionLiteResponses`.
/// 3. Topic-aware follow-up replies using the most significant recent word.
/// 4. Configurable fallback lines.
///
/// The engine also tracks recently used lines to avoid repeating the same
/// response back-to-back.
public final class OrionLiteEngine: @unchecked Sendable {
    public static let shared = OrionLiteEngine()

    private let lock = NSLock()
    private let maxCombinedResponses: Int
    private var rules: [OrionLiteRule]
    private var reflections: [OrionLiteReflection]
    private var reflectedWords: [String: String]
    private var stopWords: Set<String>
    private var recentReplies: [String] = []
    private var lastTopic: String?

    public init(
        rules: [OrionLiteRule] = OrionLiteResponses.rules,
        reflections: [OrionLiteReflection] = OrionLiteResponses.reflections,
        reflectedWords: [String: String] = OrionLiteResponses.reflectedWords,
        stopWords: Set<String> = OrionLiteResponses.stopWords,
        maxCombinedResponses: Int = 3
    ) {
        self.rules = rules
        self.reflections = reflections
        self.reflectedWords = reflectedWords
        self.stopWords = stopWords
        self.maxCombinedResponses = max(1, maxCombinedResponses)
    }

    /// Replaces the active rule set at runtime.
    public func setRules(_ newRules: [OrionLiteRule]) {
        lock.lock()
        defer { lock.unlock() }
        rules = newRules
    }

    /// Appends additional rules to the active rule set.
    public func appendRules(_ additionalRules: [OrionLiteRule]) {
        lock.lock()
        defer { lock.unlock() }
        rules.append(contentsOf: additionalRules)
    }

    /// Resets session-local topic memory and recent reply history.
    public func resetSession() {
        lock.lock()
        defer { lock.unlock() }
        recentReplies.removeAll()
        lastTopic = nil
    }

    public func reply(to input: String, userName: String = "") -> String {
        scoredReply(to: input, userName: userName).text
    }

    public func scoredReply(to input: String, userName: String = "") -> OrionLiteResult {
        lock.lock()
        defer { lock.unlock() }

        let normalized = NormalizedInput(input)
        defer { rememberTopic(from: normalized) }

        var parts: [String] = []
        var matchedPhrase = false
        var matchedTokens = Set<String>()
        let normalizedJoined = normalized.orderedWords.joined(separator: " ")
        var isExactRuleMatch = false

        for rule in rules where matches(rule, in: normalized) {
            for phrase in rule.phrases where normalized.paddedWords.contains(" \(phrase) ") {
                matchedPhrase = true
                for word in phrase.split(separator: " ") {
                    matchedTokens.insert(String(word))
                }
                if normalizedJoined == phrase {
                    isExactRuleMatch = true
                }
            }
            for word in rule.words where normalized.words.contains(word) {
                matchedTokens.insert(word)
                if normalizedJoined == word {
                    isExactRuleMatch = true
                }
            }
            parts.append(pick(from: rule.responses))
            if parts.count == maxCombinedResponses {
                break
            }
        }

        if !parts.isEmpty {
            let totalWords = max(1, normalized.words.count)
            let coverage = min(1.0, Double(matchedTokens.count) / Double(totalWords))
            let score: Double
            if isExactRuleMatch || coverage >= 0.95 {
                score = 1.0
            } else {
                let base = matchedPhrase ? 0.55 : 0.45
                score = min(0.95, base + coverage * (0.95 - base))
            }
            let text = substitutePlaceholders(
                in: parts.joined(separator: " "),
                userName: userName
            )
            return OrionLiteResult(text: text, confidence: score)
        }

        if let reflection = reflectedReply(for: normalized) {
            return OrionLiteResult(
                text: substitutePlaceholders(in: reflection, userName: userName),
                confidence: 0.25
            )
        }

        if let followUp = followUpReply(for: normalized) {
            return OrionLiteResult(
                text: substitutePlaceholders(in: followUp, userName: userName),
                confidence: 0.20
            )
        }

        let fallback = fallbackReply(for: normalized)
        return OrionLiteResult(
            text: substitutePlaceholders(in: fallback, userName: userName),
            confidence: 0.0
        )
    }

    // MARK: - Matching

    private func matches(_ rule: OrionLiteRule, in input: NormalizedInput) -> Bool {
        rule.phrases.contains { input.paddedWords.contains(" \($0) ") }
            || rule.words.contains { input.words.contains($0) }
    }

    /// Picks a random response while preferring lines that have not been used
    /// recently so repeated inputs feel less robotic.
    private func pick(from bank: [String]) -> String {
        guard !bank.isEmpty else { return "" }
        let fresh = bank.filter { !recentReplies.contains($0) }
        guard let choice = (fresh.isEmpty ? bank : fresh).randomElement() else { return bank[0] }
        recentReplies.append(choice)
        if recentReplies.count > 12 {
            recentReplies.removeFirst(recentReplies.count - 12)
        }
        return choice
    }

    // MARK: - Reflections, Follow-ups, and Fallbacks

    private func reflectedReply(for input: NormalizedInput) -> String? {
        for reflection in reflections {
            guard let range = input.paddedWords.range(of: " \(reflection.prefix) ") else { continue }
            guard reflection.template.contains("{rest}") else { return reflection.template }

            let remainderWords = input.paddedWords[range.upperBound...]
                .split(separator: " ")
                .prefix(12)
                .map { reflectedWords[String($0)] ?? String($0) }
            guard !remainderWords.isEmpty else { continue }

            return reflection.template.replacingOccurrences(
                of: "{rest}",
                with: remainderWords.joined(separator: " ")
            )
        }
        return nil
    }

    private func followUpReply(for normalized: NormalizedInput) -> String? {
        guard let topic = lastTopic, normalized.orderedWords.count <= 4 else { return nil }
        let cues = ["tell me more", "go on", "why", "continue", "more"]
        guard cues.contains(where: { normalized.paddedWords.contains(" \($0) ") }) else { return nil }
        return pick(from: OrionLiteResponses.followUpFallbacks)
            .replacingOccurrences(of: "{topic}", with: topic)
    }

    private func fallbackReply(for normalized: NormalizedInput) -> String {
        if let topic = significantWord(in: normalized) {
            let bank = normalized.looksLikeQuestion
                ? OrionLiteResponses.topicQuestionFallbacks
                : OrionLiteResponses.topicFallbacks
            return pick(from: bank).replacingOccurrences(of: "{topic}", with: topic)
        }
        let bank = normalized.looksLikeQuestion
            ? OrionLiteResponses.questionFallbacks
            : OrionLiteResponses.statementFallbacks
        return pick(from: bank)
    }

    private func significantWord(in normalized: NormalizedInput) -> String? {
        var best: String?
        for word in normalized.orderedWords {
            guard word.count >= 4,
                  !stopWords.contains(word),
                  Int(word) == nil else { continue }
            if word.count >= (best?.count ?? 0) {
                best = word
            }
        }
        return best
    }

    private func rememberTopic(from normalized: NormalizedInput) {
        if let topic = significantWord(in: normalized) {
            lastTopic = topic
        }
    }

    // MARK: - Placeholders

    private func substitutePlaceholders(in response: String, userName: String) -> String {
        var output = response

        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        output = output.replacingOccurrences(of: "{name}", with: name.isEmpty ? "" : " \(name)")

        if output.contains("{time}") {
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            output = output.replacingOccurrences(of: "{time}", with: formatter.string(from: Date()))
        }

        if output.contains("{date}") {
            let formatter = DateFormatter()
            formatter.dateStyle = .full
            output = output.replacingOccurrences(of: "{date}", with: formatter.string(from: Date()))
        }

        return output
    }

    // MARK: - Normalization

    private struct NormalizedInput {
        let paddedWords: String
        let words: Set<String>
        let orderedWords: [String]
        let looksLikeQuestion: Bool

        private static let questionOpeners: Set<String> = [
            "what", "when", "where", "why", "who", "whos", "whats", "how",
            "do", "does", "did", "can", "could", "would", "will", "should",
            "is", "are", "was", "were", "am"
        ]

        init(_ source: String) {
            let folded = source
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .lowercased()
            let splitWords = folded
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            paddedWords = " \(splitWords.joined(separator: " ")) "
            words = Set(splitWords)
            orderedWords = splitWords
            looksLikeQuestion = source.contains("?")
                || splitWords.first.map { Self.questionOpeners.contains($0) } == true
        }
    }
}
