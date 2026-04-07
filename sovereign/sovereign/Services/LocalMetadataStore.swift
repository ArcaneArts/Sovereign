//
//  LocalMetadataStore.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

actor LocalMetadataStore {
    private let fileManager: FileManager
    private let fileURL: URL

    init(fileManager: FileManager = .default, fileURL: URL = LocalMetadataStore.defaultFileURL()) {
        self.fileManager = fileManager
        self.fileURL = fileURL
    }

    func load(resetIfRequested: Bool) async -> LocalAppSnapshot {
        if resetIfRequested {
            try? fileManager.removeItem(at: fileURL)
            return .empty
        }

        guard fileManager.fileExists(atPath: fileURL.path) else {
            return .empty
        }

        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode(LocalAppSnapshot.self, from: data)
        } catch {
            return .empty
        }
    }

    func save(_ snapshot: LocalAppSnapshot) async throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }

    static func defaultFileURL() -> URL {
        let supportURL = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )

        return (supportURL ?? URL(fileURLWithPath: NSTemporaryDirectory()))
            .appendingPathComponent("Sovereign", isDirectory: true)
            .appendingPathComponent("wallet-metadata.json")
    }
}
