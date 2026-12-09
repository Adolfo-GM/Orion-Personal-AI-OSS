// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

/// The single default tool bundled with `orion-tools`.
/// Evaluates bounded arithmetic expressions using `SafeMathEvaluator`.
public struct CalculatorTool: OrionTool {
    public let name = "calculator"
    public let description = "Evaluates a numeric math expression (+, -, *, /, ^, parentheses, pi, e, sqrt, abs, sin, cos, tan, log, exp)."
    public let usageExample = #"{"name":"calculator","expression":"(2 + 3) * 4"}"#
    public let aliases = ["evaluate", "calc", "calculate", "math"]
    public let argumentAliases: [String: [String]] = [
        "expression": ["expr", "math", "formula", "equation", "input"]
    ]

    public init() {}

    public func execute(arguments: [String: String]) async -> OrionToolExecutionResult {
        let expression = (arguments["expression"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expression.isEmpty else {
            return OrionToolExecutionResult(
                summary: "Calculator error",
                output: "Missing required 'expression' argument."
            )
        }

        do {
            let value = try SafeMathEvaluator.evaluate(expression)
            let formatted = SafeMathEvaluator.format(value)
            return OrionToolExecutionResult(
                summary: "Calculated \(expression)",
                output: "\(expression) = \(formatted)"
            )
        } catch {
            return OrionToolExecutionResult(
                summary: "Calculator error",
                output: error.localizedDescription
            )
        }
    }
}
