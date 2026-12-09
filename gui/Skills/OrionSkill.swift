// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Combine
import Foundation

/// A reusable instruction pack that users can create in the Skills app and
/// attach to any chat message via the `+` attachment menu.
///
/// Orion Personal AI OSS intentionally ships with zero bundled skills.
public struct OrionSkill: Identifiable, Codable, Equatable, Sendable {
    public static let maxNameLength = 50
    public static let maxDescriptionLength = 160
    public static let maxInstructionsLength = 2_000

    public static let curatedIcons: [String] = [
        "book", "text.bubble", "chevron.left.forwardslash.chevron.right",
        "function", "atom", "pencil.and.outline", "checklist",
        "terminal", "lightbulb", "magnifyingglass", "doc.text",
        "chart.bar", "globe", "brain", "shield",
        "wand.and.stars", "hammer", "wrench.and.screwdriver", "graduationcap",
        "music.note", "paintbrush", "heart", "sparkles"
    ]

    public let id: UUID
    public var name: String
    public var description: String
    public var instructions: String
    public var iconName: String
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        description: String,
        instructions: String,
        iconName: String = "book",
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = Self.normalizeName(name)
        self.description = Self.clampDescription(description)
        self.instructions = Self.clampInstructions(instructions)
        self.iconName = iconName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "book" : iconName
        self.updatedAt = updatedAt
    }

    public static func normalizeName(_ raw: String) -> String {
        let lowercased = raw.lowercased()
        var result = ""
        result.reserveCapacity(min(lowercased.count, maxNameLength))
        var previousWasHyphen = false

        for scalar in lowercased.unicodeScalars {
            if (scalar >= "a" && scalar <= "z") || (scalar >= "0" && scalar <= "9") {
                result.unicodeScalars.append(scalar)
                previousWasHyphen = false
            } else if scalar == " " || scalar == "-" || scalar == "_" {
                if !result.isEmpty && !previousWasHyphen {
                    result.append("-")
                    previousWasHyphen = true
                }
            }
            if result.count >= maxNameLength { break }
        }

        while result.last == "-" {
            result.removeLast()
        }
        return String(result.prefix(maxNameLength))
    }

    public static func formatNameInput(_ raw: String) -> String {
        let lowercased = raw.lowercased()
        var result = ""
        result.reserveCapacity(min(lowercased.count, maxNameLength))
        var previousWasHyphen = false

        for scalar in lowercased.unicodeScalars {
            if (scalar >= "a" && scalar <= "z") || (scalar >= "0" && scalar <= "9") {
                result.unicodeScalars.append(scalar)
                previousWasHyphen = false
            } else if scalar == " " || scalar == "-" || scalar == "_" {
                if !result.isEmpty && !previousWasHyphen {
                    result.append("-")
                    previousWasHyphen = true
                }
            }
            if result.count >= maxNameLength { break }
        }
        return result
    }

    public static func clampDescription(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxDescriptionLength))
    }

    public static func clampInstructions(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxInstructionsLength))
    }
}

/// Persists user-created skills locally in Application Support.
/// Starts empty with no bundled skills.
@MainActor
public final class OrionSkillStore: ObservableObject {
    public static let shared = OrionSkillStore()

    @Published public private(set) var skills: [OrionSkill] = []

    private let baseDirectory: URL
    private let fileManager: FileManager

    public init(baseDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.baseDirectory = appSupport.appendingPathComponent("OrionOSSSkills", isDirectory: true)
        }
        reload()
    }

    private var fileURL: URL {
        baseDirectory.appendingPathComponent("skills.json")
    }

    public func reload() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([OrionSkill].self, from: data) else {
            skills = []
            return
        }
        skills = decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func save(_ skill: OrionSkill) {
        var updated = skill
        updated.updatedAt = Date()
        if let index = skills.firstIndex(where: { $0.id == updated.id }) {
            skills[index] = updated
        } else {
            skills.insert(updated, at: 0)
        }
        persist()
    }

    public func delete(_ skill: OrionSkill) {
        skills.removeAll { $0.id == skill.id }
        persist()
    }

    public func clearAll() {
        skills = []
        try? fileManager.removeItem(at: fileURL)
    }

    private func persist() {
        do {
            try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(skills)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Soft failure if disk write is unavailable.
        }
    }
}
