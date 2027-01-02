//
//  MigrationAccountStore.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import Foundation
import Observation

/// Persists migration accounts as a JSON file in the current user's home directory,
/// or at the location specified by the first application parameter.
@MainActor
@Observable
final class MigrationAccountStore {
    nonisolated static let fileName = "accounts.json"

    private(set) var accounts: [MigrationAccount] = []
    private(set) var fileURL: URL

    /// Set when accounts could not be written to disk, cleared on the next successful save.
    private(set) var lastSaveError: String?

    /// Called before loading/switching files so sandboxed access can be prepared.
    @ObservationIgnored var onPrepareAccess: (@MainActor (URL) -> Void)?

    /// Called when a write fails; may grant access (e.g. via a save panel) and return a writable file URL.
    @ObservationIgnored var onSavePermissionDenied: (@MainActor (URL, [MigrationAccount]) throws -> URL?)?

    private let fileManager: FileManager

    /// - Parameter directoryURL: Overrides the storage directory (used by tests).
    /// - Parameter fileURL: Overrides the exact accounts.json file location.
    ///   When neither is given, the first application parameter or the current user's
    ///   home directory is used.
    init(fileManager: FileManager = .default, directoryURL: URL? = nil, fileURL: URL? = nil) {
        self.fileManager = fileManager
        if let fileURL {
            self.fileURL = fileURL
        } else if let directoryURL {
            self.fileURL = directoryURL.appendingPathComponent(Self.fileName)
        } else {
            self.fileURL = Self.resolveAccountsFileURL()
        }
        load()
    }

    /// Switches the store to a different accounts.json file and reloads its accounts.
    func setAccountsFileURL(_ url: URL) {
        guard url != fileURL else { return }
        fileURL = url
        onPrepareAccess?(url)
        load()
    }

    func clearLastSaveError() {
        lastSaveError = nil
    }

    /// Xcode-injected flags that consume the following argument as their value.
    nonisolated private static let valueTakingFlags: Set<String> = [
        "-NSDocumentRevisionsDebugMode",
        "-ApplePersistenceIgnoreStateQuietly",
        "-AppleLanguages",
        "-AppleLocale",
        "-NSUserDefaults"
    ]

    /// Returns the first user-supplied application parameter, ignoring Xcode debug flags.
    nonisolated static func firstLaunchParameter(in arguments: [String] = CommandLine.arguments) -> String? {
        var skipNext = false
        for argument in arguments.dropFirst() {
            if skipNext {
                skipNext = false
                continue
            }
            if valueTakingFlags.contains(argument) {
                skipNext = true
                continue
            }
            if argument.hasPrefix("-") {
                continue
            }
            return argument.isEmpty ? nil : argument
        }
        return nil
    }

    /// Resolves the location of `accounts.json` from the first application parameter,
    /// falling back to the current user's home directory (e.g. `/Users/<user>/accounts.json`).
    ///
    /// The parameter can be a directory (e.g. `/Users/jeanphilippemaquestiaux`) or
    /// an explicit JSON file path (e.g. `/tmp/test/accounts.json`).
    nonisolated static func resolveAccountsFileURL(
        path: String? = nil,
        arguments: [String] = CommandLine.arguments,
        homeDirectoryURL: URL = AppParametersStore.realUserHomeDirectoryURL()
    ) -> URL {
        let selectedPath = path ?? firstLaunchParameter(in: arguments)
        if let selectedPath, !selectedPath.isEmpty {
            let candidate = URL(fileURLWithPath: (selectedPath as NSString).expandingTildeInPath)
                .standardizedFileURL
            let isFilePath = candidate.pathExtension.lowercased() == "json"
                || candidate.lastPathComponent == fileName
            return isFilePath ? candidate : candidate.appendingPathComponent(fileName)
        }
        return homeDirectoryURL.appendingPathComponent(fileName)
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

    nonisolated static func encodeAccounts(_ accounts: [MigrationAccount]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(accounts)
    }

    /// Writes accounts to disk. Passwords are encrypted by AccountCredentials before being written to the JSON file.
    func save() {
        do {
            try Self.writeAccounts(accounts, to: fileURL, fileManager: fileManager)
            lastSaveError = nil
        } catch let initialError {
            // Outside the sandbox container, writing requires user-granted file access.
            if let onSavePermissionDenied {
                do {
                    if let accessibleURL = try onSavePermissionDenied(fileURL, accounts) {
                        fileURL = accessibleURL
                        try Self.writeAccounts(accounts, to: fileURL, fileManager: fileManager)
                        lastSaveError = nil
                        return
                    }
                } catch {
                    lastSaveError = Self.saveErrorMessage(for: error, at: fileURL)
                    print("Failed to save accounts: \(error)")
                    return
                }
            }
            lastSaveError = Self.saveErrorMessage(for: initialError, at: fileURL)
            print("Failed to save accounts: \(initialError)")
        }
    }

    /// Writes accounts to a JSON file, creating its parent directory and restricting permissions to the user.
    static func writeAccounts(
        _ accounts: [MigrationAccount],
        to url: URL,
        fileManager: FileManager = .default
    ) throws {
        let directory = url.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let data = try encodeAccounts(accounts)
        try data.write(to: url, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private nonisolated static func saveErrorMessage(for error: Error, at url: URL) -> String {
        "Could not save to \(url.path): \(error.localizedDescription)"
    }
}
