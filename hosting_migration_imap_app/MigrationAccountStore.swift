//
//  MigrationAccountStore.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import Foundation
import Observation

/// Persists migration accounts as a JSON file inside the app bundle.
@MainActor
@Observable
final class MigrationAccountStore {
    private(set) var accounts: [MigrationAccount] = []

    private let fileManager: FileManager
    private let fileURL: URL

    init(fileManager: FileManager = .default, directoryURL: URL? = nil) {
        self.fileManager = fileManager
        if let directoryURL {
            self.fileURL = directoryURL.appendingPathComponent("accounts.json")
        } else {
            let bundleResources = Bundle.main.resourceURL ?? Bundle.main.bundleURL
            self.fileURL = bundleResources.appendingPathComponent("accounts.json")
        }
        load()
    }

    func add(_ account: MigrationAccount) {
        accounts.append(account)
        save()
    }

    func update(_ account: MigrationAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[index] = account
        save()
    }

    func delete(at offsets: IndexSet) {
        accounts = accounts.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        save()
    }

    func delete(_ account: MigrationAccount) {
        accounts.removeAll { $0.id == account.id }
        save()
    }

    func load() {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            accounts = []
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            accounts = try JSONDecoder().decode([MigrationAccount].self, from: data)
        } catch {
            // If the file is corrupt or unreadable, start fresh rather than crashing.
            accounts = []
        }
    }

    /// Writes accounts to disk. Passwords are encrypted by AccountCredentials before being written to the JSON file.
    func save() {
        do {
            let directory = fileURL.deletingLastPathComponent()
            if !fileManager.fileExists(atPath: directory.path) {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(accounts)
            try data.write(to: fileURL, options: .atomic)
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            // Persistence errors are non-fatal for now; the in-memory list remains usable.
            print("Failed to save accounts: \(error)")
        }
    }
}
