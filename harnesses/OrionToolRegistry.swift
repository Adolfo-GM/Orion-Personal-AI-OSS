// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

/// Output returned by an `OrionTool` execution.
public struct OrionToolExecutionResult: Sendable, Equatable {
    public let summary: String
    public let output: String

    public init(summary: String, output: String) {
        self.summary = summary
        self.output = output
    }
}

/// Protocol for pluggable tools executed by `OrionToolsHarness`.
///
/// Implement this protocol and register instances on `OrionToolRegistry` to
/// extend the agentic tool loop with any capability you need.
public protocol OrionTool: Sendable {
    /// Canonical lowercase tool name (for example `"calculator"`).
    var name: String { get }

    /// Concise description injected into the model's system prompt.
    var description: String { get }

    /// Example JSON invocation shown in the tool catalog prompt.
    var usageExample: String { get }

    /// Optional alternative names automatically redirected to `name`.
    var aliases: [String] { get }

    /// Optional map of canonical argument keys to accepted alias keys.
    var argumentAliases: [String: [String]] { get }

    /// Executes the tool with normalized string arguments.
    func execute(arguments: [String: String]) async -> OrionToolExecutionResult
}

public extension OrionTool {
    var aliases: [String] { [] }
    var argumentAliases: [String: [String]] { [:] }
}

/// Scalable registry of tools available to `OrionToolsHarness`.
///
/// Starts completely empty when initialized with `OrionToolRegistry()`, or use
/// `OrionToolRegistry.withDefaultCalculator()` to start with the single bundled
/// `calculator` tool.
public struct OrionToolRegistry: Sendable {
    private var orderedNames: [String] = []
    private var toolsByName: [String: any OrionTool] = [:]

    /// Creates an empty tool registry with no tools registered.
    public init() {}

    /// Creates a tool registry initialized with the provided tools.
    public init(tools: [any OrionTool]) {
        for tool in tools {
            register(tool)
        }
    }

    /// Creates a registry containing only the single default `calculator` tool.
    public static func withDefaultCalculator() -> OrionToolRegistry {
        OrionToolRegistry(tools: [CalculatorTool()])
    }

    public var isEmpty: Bool { orderedNames.isEmpty }
    public var count: Int { orderedNames.count }

    public var allTools: [any OrionTool] {
        orderedNames.compactMap { toolsByName[$0] }
    }

    public var toolNames: [String] { orderedNames }

    public mutating func register(_ tool: any OrionTool) {
        let key = tool.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return }
        if toolsByName[key] == nil {
            orderedNames.append(key)
        }
        toolsByName[key] = tool
    }

    public mutating func unregister(named name: String) {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        toolsByName.removeValue(forKey: key)
        orderedNames.removeAll { $0 == key }
    }

    public func tool(named name: String) -> (any OrionTool)? {
        toolsByName[name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    /// Builds a lookup table mapping every tool alias to its canonical name.
    public func aliasMap() -> [String: String] {
        var map: [String: String] = [:]
        for tool in allTools {
            let canonical = tool.name.lowercased()
            for alias in tool.aliases {
                let normalized = alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !normalized.isEmpty {
                    map[normalized] = canonical
                }
            }
        }
        return map
    }

    /// Formats the registered tools for injection into the system prompt.
    public func promptCatalog() -> String {
        guard !allTools.isEmpty else {
            return "(No tools are currently registered.)"
        }
        return allTools.map { tool in
            "- \(tool.usageExample) \(tool.description)"
        }.joined(separator: "\n")
    }
}
