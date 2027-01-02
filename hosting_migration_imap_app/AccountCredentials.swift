//
//  AccountCredentials.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import Foundation

/// Email address and password for a single mail account.
/// Passwords are encrypted when encoded to JSON and decrypted when decoded.
struct AccountCredentials: Equatable {
    var email: String = ""
    var password: String = ""

    private enum CodingKeys: String, CodingKey {
        case email
        case password
    }

    /// Whether the email is valid and a non-blank password has been entered.
    var isValid: Bool {
        EmailValidator.isValidEmail(email)
            && !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

extension AccountCredentials: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        email = try container.decode(String.self, forKey: .email)
        let storedPassword = try container.decodeIfPresent(String.self, forKey: .password) ?? ""
        // Legacy JSON files may still hold plaintext passwords; decrypt handles both formats.
        password = PasswordCipher.decrypt(storedPassword) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(email, forKey: .email)
        try container.encode(PasswordCipher.encrypt(password), forKey: .password)
    }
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
