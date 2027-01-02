//
//  AppParametersStore.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import AppKit
import Darwin
import Foundation
import Observation

/// Persisted application parameters. Launch arguments take precedence over saved values.
@MainActor
@Observable
final class AppParametersStore {
    static let accountsLocationKey = "appParameters.accountsLocation"
    static let accountsBookmarkKey = "appParameters.accountsBookmark"

    private let defaults: UserDefaults
    private let launchArguments: [String]
    let homeDirectoryURL: URL

    /// Security-scoped URLs whose access has been started and kept for this app session.
    @ObservationIgnored private var accessedSecurityScopedURLs: [URL] = []

    /// Saved value for the first application parameter (a directory or an accounts.json path).
    var accountsLocation: String {
        didSet {
            defaults.set(accountsLocation, forKey: Self.accountsLocationKey)
        }
    }

    /// The real user's home directory (e.g. `/Users/jeanphilippemaquestiaux`),
    /// even when App Sandbox makes FileManager report the app's container directory.
    nonisolated static func realUserHomeDirectoryURL() -> URL {
        if let passwordRecord = getpwuid(getuid()), let directory = passwordRecord.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: directory), isDirectory: true).standardizedFileURL
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// The first user-supplied argument passed on launch, if any.
    var launchAccountsLocation: String? {
        MigrationAccountStore.firstLaunchParameter(in: launchArguments)
    }

    /// Whether a launch argument overrides the saved parameters.
    var isOverriddenByLaunchArgument: Bool {
        launchAccountsLocation != nil
    }

    /// Effective location of accounts.json for the current run.
    var effectiveAccountsFileURL: URL {
        MigrationAccountStore.resolveAccountsFileURL(
            path: launchAccountsLocation ?? accountsLocation,
            homeDirectoryURL: homeDirectoryURL
        )
    }

    /// Default location of accounts.json in the current user's root (home) folder.
    var defaultAccountsFileURL: URL {
        homeDirectoryURL.appendingPathComponent(MigrationAccountStore.fileName)
    }

    /// Resolves which accounts.json file to load when the application starts.
    ///
    /// A launch argument still overrides the location for that run. Otherwise it checks
    /// the default location in the user's root folder first, then the path saved in the
    /// app's preferences. If neither file exists, returns the configured preferences
    /// location so newly created accounts are saved there.
    func startupAccountsFileURL(fileManager: FileManager = .default) -> URL {
        let preferredURL = effectiveAccountsFileURL
        guard !isOverriddenByLaunchArgument else { return preferredURL }

        let defaultURL = defaultAccountsFileURL
        var candidates = [defaultURL]
        if preferredURL.standardizedFileURL != defaultURL.standardizedFileURL {
            candidates.append(preferredURL)
        }

        for candidate in candidates {
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory), !isDirectory.boolValue {
                return candidate
            }
        }
        return preferredURL
    }

    init(
        defaults: UserDefaults = .standard,
        launchArguments: [String] = CommandLine.arguments,
        homeDirectoryURL: URL = AppParametersStore.realUserHomeDirectoryURL()
    ) {
        self.defaults = defaults
        self.launchArguments = launchArguments
        self.homeDirectoryURL = homeDirectoryURL
        self.accountsLocation = defaults.string(forKey: Self.accountsLocationKey) ?? homeDirectoryURL.path
    }

    /// Resets the saved first parameter to the current user's home directory.
    func resetAccountsLocationToDefault() {
        accountsLocation = homeDirectoryURL.path
    }

    /// Persists a security-scoped bookmark for a user-selected file or directory so access
    /// survives across app launches even when App Sandbox is enabled.
    func saveBookmark(for url: URL) {
        do {
            let bookmarkData = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            defaults.set(bookmarkData, forKey: Self.accountsBookmarkKey)
        } catch {
            print("Failed to save security-scoped bookmark: \(error)")
        }
    }

    /// Starts accessing the saved security-scoped bookmark if it covers the given accounts.json URL.
    /// Access is kept active for the rest of the app session.
    func prepareFileAccess(at fileURL: URL) {
        guard let bookmarkData = defaults.data(forKey: Self.accountsBookmarkKey) else { return }
        var isStale = false
        guard let bookmarkedURL = try? URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return }

        guard Self.bookmark(bookmarkedURL, covers: fileURL) else { return }

        if !accessedSecurityScopedURLs.contains(where: { $0.standardizedFileURL == bookmarkedURL.standardizedFileURL }) {
            if bookmarkedURL.startAccessingSecurityScopedResource() {
                accessedSecurityScopedURLs.append(bookmarkedURL)
            }
        }

        if isStale {
            saveBookmark(for: bookmarkedURL)
        }
    }

    /// Shows a save panel so the user can grant write access to accounts.json (e.g. in the user root folder).
    /// Persists a security-scoped bookmark for future launches and returns the confirmed file URL,
    /// or nil if the user cancelled.
    func requestSaveAccess(for accounts: [MigrationAccount], suggestedURL: URL) throws -> URL? {
        let panel = NSSavePanel()
        panel.title = "Save Accounts File"
        panel.message = "macOS requires your permission to save accounts.json in this location. Confirm to allow the app to read and write this file."
        panel.prompt = "Save"
        panel.nameFieldStringValue = suggestedURL.lastPathComponent
        panel.directoryURL = suggestedURL.deletingLastPathComponent()
        panel.canCreateDirectories = true
        panel.showsTagField = false

        guard panel.runModal() == .OK, let chosenURL = panel.url else { return nil }

        // Write immediately so the file exists on disk and can be bookmarked reliably.
        try MigrationAccountStore.encodeAccounts(accounts).write(to: chosenURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: chosenURL.path)

        saveBookmark(for: chosenURL)
        if !accessedSecurityScopedURLs.contains(where: { $0.standardizedFileURL == chosenURL.standardizedFileURL }) {
            if chosenURL.startAccessingSecurityScopedResource() {
                accessedSecurityScopedURLs.append(chosenURL)
            }
        }

        // Keep the saved location parameter in sync with the confirmed file.
        accountsLocation = chosenURL.lastPathComponent == MigrationAccountStore.fileName
            ? chosenURL.deletingLastPathComponent().path
            : chosenURL.path

        return chosenURL
    }

    private nonisolated static func bookmark(_ bookmarkedURL: URL, covers fileURL: URL) -> Bool {
        let basePath = bookmarkedURL.standardizedFileURL.path
        let targetPath = fileURL.standardizedFileURL.path
        let directoryPrefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
        return basePath == targetPath || targetPath.hasPrefix(directoryPrefix)
    }
}
