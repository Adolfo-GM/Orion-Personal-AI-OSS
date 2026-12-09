// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

public enum SafeMathError: LocalizedError, Equatable {
    case invalidExpression(String)

    public var errorDescription: String? {
        switch self {
        case .invalidExpression(let detail):
            return detail
        }
    }
}

/// A bounded recursive-descent arithmetic evaluator.
/// Never executes code and never invokes `NSExpression`.
public enum SafeMathEvaluator {
    public static func evaluate(_ expression: String) throws -> Double {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 512 else {
            throw failure
        }
        var parser = Parser(characters: Array(trimmed))
        let result = try parser.sum()
        parser.skipSpaces()
        guard parser.index == parser.characters.count, result.isFinite else {
            throw failure
        }
        return result
    }

    public static func format(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 {
            return String(Int64(value))
        }
        var text = String(format: "%.10g", value)
        if text == "-0" { text = "0" }
        return text
    }

    private static var failure: SafeMathError {
        .invalidExpression("Invalid math expression, division by zero, or non-finite result.")
    }

    private struct Parser {
        let characters: [Character]
        var index = 0

        mutating func skipSpaces() {
            while index < characters.count && characters[index].isWhitespace {
                index += 1
            }
        }

        mutating func take(_ character: Character) -> Bool {
            skipSpaces()
            guard index < characters.count, characters[index] == character else {
                return false
            }
            index += 1
            return true
        }

        mutating func sum() throws -> Double {
            var value = try product()
            while true {
                if take("+") {
                    value += try product()
                } else if take("-") {
                    value -= try product()
                } else {
                    return value
                }
            }
        }

        mutating func product() throws -> Double {
            var value = try unary()
            while true {
                if take("*") {
                    value *= try unary()
                } else if take("/") {
                    let divisor = try unary()
                    guard divisor != 0 else { throw SafeMathEvaluator.failure }
                    value /= divisor
                } else {
                    return value
                }
            }
        }

        mutating func unary() throws -> Double {
            if take("+") { return try unary() }
            if take("-") { return try -unary() }
            var value = try atom()
            if take("^") {
                value = pow(value, try unary())
            }
            return value
        }

        mutating func atom() throws -> Double {
            if take("(") {
                let value = try sum()
                guard take(")") else { throw SafeMathEvaluator.failure }
                return value
            }

            skipSpaces()
            let start = index
            while index < characters.count && characters[index].isLetter {
                index += 1
            }
            if index > start {
                let name = String(characters[start..<index]).lowercased()
                if name == "pi" { return .pi }
                if name == "e" { return exp(1) }
                guard take("(") else { throw SafeMathEvaluator.failure }
                let argument = try sum()
                guard take(")") else { throw SafeMathEvaluator.failure }
                switch name {
                case "sqrt": return sqrt(argument)
                case "abs": return abs(argument)
                case "sin": return sin(argument)
                case "cos": return cos(argument)
                case "tan": return tan(argument)
                case "log": return log(argument)
                case "exp": return exp(argument)
                default: throw SafeMathEvaluator.failure
                }
            }

            while index < characters.count && (characters[index].isNumber || characters[index] == ".") {
                index += 1
            }
            if index < characters.count && (characters[index] == "e" || characters[index] == "E") {
                index += 1
                if index < characters.count && (characters[index] == "+" || characters[index] == "-") {
                    index += 1
                }
                while index < characters.count && characters[index].isNumber {
                    index += 1
                }
            }
            guard index > start,
                  let number = Double(String(characters[start..<index])),
                  number.isFinite else {
                throw SafeMathEvaluator.failure
            }
            return number
        }
    }
}
