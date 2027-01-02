//
//  MigrationAccount.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import Foundation

/// A single account migration definition: source and destination server + credentials.
struct MigrationAccount: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var source: ServerConnection = ServerConnection()
    var destination: ServerConnection = ServerConnection()
    var sourceAccount: AccountCredentials = AccountCredentials()
    var destinationAccount: AccountCredentials = AccountCredentials()

    /// A human-readable label for the list, based on the source email when available.
    var displayName: String {
        let trimmed = sourceAccount.email.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "New account" : trimmed
    }

    /// Whether this account has all required fields filled with valid values.
    var isReady: Bool {
        HostValidator.isValidHost(source.host)
            && HostValidator.isValidHost(destination.host)
            && EmailValidator.isValidEmail(sourceAccount.email)
            && EmailValidator.isValidEmail(destinationAccount.email)
            && !sourceAccount.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !destinationAccount.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Short summary of the destination for list display.
    var destinationSummary: String {
        let email = destinationAccount.email.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = destination.host.trimmingCharacters(in: .whitespacesAndNewlines)
        if !email.isEmpty {
            return email
        } else if !host.isEmpty {
            return host
        }
        return "No destination configured"
    }
}
