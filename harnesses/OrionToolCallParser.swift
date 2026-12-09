// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

/// A single parsed (and optionally auto-repaired) tool call extracted from
/// model output.
public struct ParsedOrionToolCall: Sendable, Equatable {
    public let name: String
    public let arguments: [String: String]
    public let wasAutoFixed: Bool
    public let fixNote: String?

    public init(
        name: String,
        arguments: [String: String],
        wasAutoFixed: Bool = false,
        fixNote: String? = nil
    ) {
        self.name = name
        self.arguments = arguments
        self.wasAutoFixed = wasAutoFixed
        self.fixNote = fixNote
    }
}

/// Self-healing `<tool_call>` parser modeled on Orion Cosmos 2.
///
/// Extracts `<tool_call>{"name":"...","...":...}</tool_call>` blocks and
/// automatically repairs common small-model formatting errors:
/// - Unclosed trailing `</tool_call>` tags
/// - Markdown code fences inside `<tool_call>` blocks
/// - Trailing commas and single-quoted JSON keys/values
/// - Nested `arguments`, `parameters`, `args`, or `input` dictionaries
/// - Alternative tool-name keys (`tool`, `function`, `action`, `tool_name`)
/// - Tool aliases and minor spelling typos (Levenshtein distance <= 2)
/// - Aliased parameter keys defined by each registered `OrionTool`
public enum OrionToolCallParser {
    /// Extracts and heals all `<tool_call>` blocks against the active registry.
    public static func extractCalls(
        from source: String,
        registry: OrionToolRegistry
    ) -> [ParsedOrionToolCall] {
        guard !registry.isEmpty else { return [] }
        let pattern = #"<tool_call>([\s\S]*?)(?:</tool_call>|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }

        let nsRange = NSRange(source.startIndex..., in: source)
        var results: [ParsedOrionToolCall] = []

        for match in regex.matches(in: source, range: nsRange) where match.numberOfRanges > 1 {
            guard let range = Range(match.range(at: 1), in: source) else { continue }
            let rawJSON = String(source[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if let call = healRawJSON(rawJSON, registry: registry) {
                results.append(call)
            }
        }
        return results
    }

    /// Strips `<tool_call>` blocks and `<think>` blocks from text shown to the user.
    public static func visibleText(from source: String) -> String {
        var text = OrionThinkTagFilter.visibleText(from: source)
        let pattern = #"<tool_call>[\s\S]*?(?:</tool_call>|$)"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            text = regex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: ""
            )
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Healing Pipeline

    public static func healRawJSON(
        _ raw: String,
        registry: OrionToolRegistry
    ) -> ParsedOrionToolCall? {
        guard !raw.isEmpty else { return nil }
        var cleaned = raw
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Remove trailing commas before closing braces or brackets.
        cleaned = cleaned.replacingOccurrences(
            of: #",\s*([}\]])"#,
            with: "$1",
            options: .regularExpression
        )

        var dict = parseJSONDictionary(cleaned)
        if dict == nil {
            let doubleQuoted = cleaned.replacingOccurrences(of: "'", with: "\"")
            dict = parseJSONDictionary(doubleQuoted)
        }
        guard var obj = dict else { return nil }

        var wasFixed = false
        var fixNotes: [String] = []

        // Flatten nested argument containers if emitted by the model.
        for nestedKey in ["arguments", "parameters", "args", "input"] {
            if let nested = obj[nestedKey] as? [String: Any] {
                for (key, value) in nested where obj[key] == nil {
                    obj[key] = value
                }
                obj.removeValue(forKey: nestedKey)
                wasFixed = true
                fixNotes.append("flattened \(nestedKey)")
            }
        }

        let rawName: String? = (obj["name"] as? String)
            ?? (obj["tool"] as? String)
            ?? (obj["function"] as? String)
            ?? (obj["action"] as? String)
            ?? (obj["tool_name"] as? String)

        guard let rawName, !rawName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        if obj["name"] == nil {
            wasFixed = true
            fixNotes.append("mapped tool key to name")
        }

        var strArgs: [String: String] = [:]
        let ignoredKeys: Set<String> = ["name", "tool", "function", "action", "tool_name"]
        for (key, value) in obj where !ignoredKeys.contains(key) {
            if let stringValue = value as? String {
                strArgs[key] = stringValue
            } else if let boolValue = value as? Bool {
                strArgs[key] = boolValue ? "true" : "false"
            } else if let numberValue = value as? NSNumber {
                strArgs[key] = numberValue.stringValue
            }
        }

        let normalizedRaw = rawName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")

        let knownNames = registry.toolNames
        let aliases = registry.aliasMap()

        var resolvedTool: String? = knownNames.contains(normalizedRaw) ? normalizedRaw : nil

        if resolvedTool == nil, let aliased = aliases[normalizedRaw] {
            resolvedTool = aliased
            wasFixed = true
            fixNotes.append("mapped alias '\(rawName)' to '\(aliased)'")
        }

        if resolvedTool == nil, let fuzzy = closestMatch(normalizedRaw, in: knownNames, maxDistance: 2) {
            resolvedTool = fuzzy
            wasFixed = true
            fixNotes.append("autocorrected '\(rawName)' to '\(fuzzy)'")
        }

        guard let finalToolName = resolvedTool,
              let registeredTool = registry.tool(named: finalToolName) else {
            return nil
        }

        // Normalize aliased argument keys defined by the registered tool.
        for (canonicalKey, aliasKeys) in registeredTool.argumentAliases {
            guard strArgs[canonicalKey] == nil else { continue }
            for alias in aliasKeys {
                if let value = strArgs.removeValue(forKey: alias) {
                    strArgs[canonicalKey] = value
                    wasFixed = true
                    fixNotes.append("mapped argument '\(alias)' to '\(canonicalKey)'")
                    break
                }
            }
        }

        return ParsedOrionToolCall(
            name: finalToolName,
            arguments: strArgs,
            wasAutoFixed: wasFixed,
            fixNote: fixNotes.isEmpty ? nil : fixNotes.joined(separator: "; ")
        )
    }

    private static func parseJSONDictionary(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any] else {
            return nil
        }
        return dict
    }

    private static func closestMatch(
        _ target: String,
        in candidates: [String],
        maxDistance: Int
    ) -> String? {
        var bestCandidate: String?
        var bestDistance = maxDistance + 1
        for candidate in candidates {
            let distance = levenshtein(target, candidate)
            if distance < bestDistance {
                bestDistance = distance
                bestCandidate = candidate
            }
        }
        return bestCandidate
    }

    private static func levenshtein(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }

        var previous = Array(0...b.count)
        var current = Array(repeating: 0, count: b.count + 1)

        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + cost
                )
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}
