//
//  AccountCredentials.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import Foundation

/// Email address and password for a single mail account.
struct AccountCredentials {
    var email: String = ""
    var password: String = ""
}

/// Validates whether user-entered text looks like an email address (name@domain.tld).
enum EmailValidator {
    static func isValidEmail(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        // Local part allows dots only between valid segments; domain labels cannot start or end with a hyphen.
        let pattern = #"^[A-Za-z0-9_%+-]+(?:\.[A-Za-z0-9_%+-]+)*@[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)*\.[A-Za-z]{2,63}$"#
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }
}
