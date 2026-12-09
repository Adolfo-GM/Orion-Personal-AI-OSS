// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

#if canImport(UIKit)
import Foundation
import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A file, photo, or skill attached to a chat message before sending.
public struct OrionChatAttachment: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case text(String)
        case image(Data)
        case skill(name: String, iconName: String, instructions: String)
    }

    public static let maxCount = 4

    public static let supportedContentTypes: [UTType] = [
        .plainText,
        .text,
        .sourceCode,
        .json,
        .commaSeparatedText,
        .xml,
        .html,
        .rtf,
        .pdf,
        .image
    ]

    public let id: UUID
    public let filename: String
    public let kind: Kind

    public init(id: UUID = UUID(), filename: String, kind: Kind) {
        self.id = id
        self.filename = filename
        self.kind = kind
    }

    public var fileExtension: String {
        (filename as NSString).pathExtension.lowercased()
    }

    public var isImage: Bool {
        if case .image = kind { return true }
        return false
    }

    public var isSkill: Bool {
        if case .skill = kind { return true }
        return false
    }

    public var symbolName: String {
        switch kind {
        case .skill(_, let iconName, _):
            return iconName
        case .image:
            return "photo"
        case .text:
            break
        }
        switch fileExtension {
        case "txt", "md", "markdown", "log", "rtf":
            return "doc.text"
        case "pdf":
            return "doc.richtext"
        case "csv", "tsv":
            return "tablecells"
        case "swift", "py", "js", "ts", "tsx", "jsx", "json", "yaml", "yml",
             "xml", "html", "css", "c", "cc", "cpp", "h", "hpp", "java",
             "kt", "go", "rs", "sh", "zsh", "sql", "rb", "php", "toml", "ini":
            return "chevron.left.forwardslash.chevron.right"
        default:
            return "doc"
        }
    }

    public var badge: ChatAttachmentBadge {
        ChatAttachmentBadge(
            id: id,
            filename: filename,
            symbolName: symbolName,
            isImage: isImage,
            isSkill: isSkill
        )
    }

    public enum LoadError: LocalizedError {
        case unreadableFile(String)
        case emptyFile(String)

        public var errorDescription: String? {
            switch self {
            case .unreadableFile(let name):
                return "Could not read \(name)."
            case .emptyFile(let name):
                return "\(name) appears to be empty."
            }
        }
    }

    /// Loads a user-picked file URL (text, code, PDF, RTF, or image).
    public static func load(from url: URL) throws -> OrionChatAttachment {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let filename = url.lastPathComponent.isEmpty ? "attachment" : url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let resourceType = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
            ?? UTType(filenameExtension: ext)

        let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "bmp", "tif", "tiff"]
        if resourceType?.conforms(to: .image) == true || imageExtensions.contains(ext) {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else { throw LoadError.emptyFile(filename) }
            return OrionChatAttachment(filename: filename, kind: .image(data))
        }

        if resourceType?.conforms(to: .pdf) == true || ext == "pdf" {
            guard let pdf = PDFDocument(url: url) else {
                throw LoadError.unreadableFile(filename)
            }
            var pageTexts: [String] = []
            for index in 0..<pdf.pageCount {
                if let pageText = pdf.page(at: index)?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !pageText.isEmpty {
                    pageTexts.append(pageText)
                }
            }
            let combined = pageTexts.joined(separator: "\n\n")
            guard !combined.isEmpty else { throw LoadError.emptyFile(filename) }
            return OrionChatAttachment(filename: filename, kind: .text(combined))
        }

        let data = try Data(contentsOf: url)
        guard !data.isEmpty else { throw LoadError.emptyFile(filename) }

        if resourceType?.conforms(to: .rtf) == true || ext == "rtf",
           let attributed = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
           ) {
            let text = attributed.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                return OrionChatAttachment(filename: filename, kind: .text(text))
            }
        }

        if let utf8 = String(data: data, encoding: .utf8) {
            return OrionChatAttachment(filename: filename, kind: .text(utf8))
        }
        if let utf16 = String(data: data, encoding: .utf16) {
            return OrionChatAttachment(filename: filename, kind: .text(utf16))
        }
        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return OrionChatAttachment(filename: filename, kind: .text(latin1))
        }

        throw LoadError.unreadableFile(filename)
    }

    /// Assembles a prompt string combining user text, attached skills,
    /// extracted file contents, and on-device Vision image analyses.
    public static func buildPrompt(
        userText: String,
        attachments: [OrionChatAttachment],
        imageAnalyzer: any OrionImageAnalyzer = AppleVisionImageAnalyzer(),
        maxFileCharacters: Int = 6_000
    ) async -> String {
        guard !attachments.isEmpty else { return userText }

        var blocks: [String] = []
        for attachment in attachments {
            switch attachment.kind {
            case .skill(let name, _, let instructions):
                blocks.append("[Skill: \(name)]\n\(instructions)")
            case .text(let content):
                let clipped = String(content.prefix(maxFileCharacters))
                blocks.append("[Attached File: \(attachment.filename)]\n\(clipped)")
            case .image(let data):
                let analysis = await imageAnalyzer.analyze(imageData: data, filename: attachment.filename)
                blocks.append("[Attached Image]\n\(analysis.formattedForPrompt)")
            }
        }

        let trimmedUser = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedUser.isEmpty {
            return blocks.joined(separator: "\n\n")
        }
        return blocks.joined(separator: "\n\n") + "\n\n" + trimmedUser
    }
}
#endif
