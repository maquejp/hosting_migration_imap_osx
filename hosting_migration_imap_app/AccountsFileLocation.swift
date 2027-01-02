//
//  AccountsFileLocation.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import Darwin
import Foundation

/// Resolves the accounts.json file location and the real user's home directory.
/// Kept independent of the stores so both AppParametersStore and MigrationAccountStore can depend on it.
enum AccountsFileLocation {
    static let fileName = "accounts.json"

    /// Xcode-injected flags that consume the following argument as their value.
    private static let valueTakingFlags: Set<String> = [
        "-NSDocumentRevisionsDebugMode",
        "-ApplePersistenceIgnoreStateQuietly",
        "-AppleLanguages",
        "-AppleLocale",
        "-NSUserDefaults"
    ]

    /// The real user's home directory (e.g. `/Users/jeanphilippemaquestiaux`),
    /// even when App Sandbox makes FileManager report the app's container directory.
    static func realUserHomeDirectoryURL() -> URL {
        if let passwordRecord = getpwuid(getuid()), let directory = passwordRecord.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: directory), isDirectory: true).standardizedFileURL
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// Returns the first user-supplied application parameter, ignoring Xcode debug flags.
    static func firstLaunchParameter(in arguments: [String] = CommandLine.arguments) -> String? {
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

    /// Resolves accounts.json from an explicit path, the first launch argument, or the home directory.
    /// The path can be a directory (e.g. `/Users/<user>`) or an explicit JSON file path.
    static func resolveAccountsFileURL(
        path: String? = nil,
        arguments: [String] = CommandLine.arguments,
        homeDirectoryURL: URL = realUserHomeDirectoryURL()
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
}
