// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation

/// File-backed persistence for chat transcripts. Each record is stored as one
/// JSON file (`<uuid>.json`) inside `Application Support/OrionChats/<folder>/`.
public enum OrionChatFileStore {
    private static var baseDirectory: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return root.appendingPathComponent("OrionChats", isDirectory: true)
    }

    private static func directory(for folder: String) -> URL {
        let dir = baseDirectory.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func fileURL(id: UUID, folder: String) -> URL {
        directory(for: folder).appendingPathComponent("\(id.uuidString).json")
    }

    public static func loadAll<Record: Decodable>(_ type: Record.Type, folder: String) -> [Record] {
        let decoder = JSONDecoder()
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory(for: folder),
            includingPropertiesForKeys: nil
        )) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(Record.self, from: data)
            }
    }

    @discardableResult
    public static func save<Record: Encodable>(_ record: Record, id: UUID, folder: String) -> Bool {
        guard let data = try? JSONEncoder().encode(record) else { return false }
        do {
            try data.write(to: fileURL(id: id, folder: folder), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    public static func delete(id: UUID, folder: String) {
        try? FileManager.default.removeItem(at: fileURL(id: id, folder: folder))
    }

    public static func clear(folder: String) {
        try? FileManager.default.removeItem(
            at: baseDirectory.appendingPathComponent(folder, isDirectory: true)
        )
    }
}
