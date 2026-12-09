// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

public struct ChatAttachmentBadge: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let filename: String
    public let symbolName: String
    public let isImage: Bool
    public let isSkill: Bool

    public init(
        id: UUID = UUID(),
        filename: String,
        symbolName: String,
        isImage: Bool = false,
        isSkill: Bool = false
    ) {
        self.id = id
        self.filename = filename
        self.symbolName = symbolName
        self.isImage = isImage
        self.isSkill = isSkill
    }
}

public struct ChatMessage: Identifiable, Codable, Equatable, Sendable {
    public enum Role: String, Codable, Sendable {
        case user
        case orion
    }

    public let id: UUID
    public let role: Role
    public var text: String
    public var attachments: [ChatAttachmentBadge]
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        attachments: [ChatAttachmentBadge] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.attachments = attachments
        self.createdAt = createdAt
    }
}

public struct SavedChat: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public var updatedAt: Date
    public var messages: [ChatMessage]

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        messages: [ChatMessage] = []
    ) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
    }

    public var title: String {
        let firstUser = messages.first(where: { $0.role == .user })
        let rawText = firstUser?.text ?? messages.first?.text ?? ""
        let normalized = rawText
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !normalized.isEmpty {
            return normalized.count > 72 ? "\(normalized.prefix(72))..." : normalized
        }
        if let firstAttachment = firstUser?.attachments.first?.filename, !firstAttachment.isEmpty {
            return firstAttachment
        }
        return "New chat"
    }
}

public extension Notification.Name {
    static let orionChatDeleted = Notification.Name("OrionOSSChatDeleted")
    static let orionAllDataDeleted = Notification.Name("OrionOSSAllDataDeleted")
}

/// File-backed chat history store for the core chat UI.
public enum ChatHistoryStore {
    private static let folder = "Main"

    public static func load() -> [SavedChat] {
        OrionChatFileStore.loadAll(SavedChat.self, folder: folder)
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    public static func save(_ chat: SavedChat) {
        OrionChatFileStore.save(chat, id: chat.id, folder: folder)
    }

    public static func delete(id: UUID) {
        OrionChatFileStore.delete(id: id, folder: folder)
        NotificationCenter.default.post(name: .orionChatDeleted, object: id)
    }

    public static func clear() {
        OrionChatFileStore.clear(folder: folder)
    }
}
