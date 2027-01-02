//
//  PasswordCipher.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import CryptoKit
import Foundation

/// Encrypts password values written to accounts.json using AES-256-GCM with a fresh random nonce per value.
///
/// The symmetric key is derived from an app-embedded secret, so this keeps passwords out of plain sight
/// in the JSON file but does not protect against someone who has the app binary. Stronger protection
/// would require a Keychain item or a user-supplied passphrase.
enum PasswordCipher {
    private static let prefix = "aes-gcm:"
    private static let key = SymmetricKey(data: Data(SHA256.hash(data: Data("hosting_migration_imap_app.password.v1".utf8))))

    static func encrypt(_ plaintext: String) throws -> String {
        guard !plaintext.isEmpty else { return "" }
        let sealedBox = try AES.GCM.seal(Data(plaintext.utf8), using: key)
        guard let combined = sealedBox.combined else {
            return ""
        }
        return prefix + combined.base64EncodedString()
    }

    /// Decrypts an encrypted value, or returns the input unchanged for legacy plaintext entries.
    static func decrypt(_ stored: String) -> String? {
        guard stored.hasPrefix(prefix) else { return stored }
        guard let data = Data(base64Encoded: String(stored.dropFirst(prefix.count))),
              let sealedBox = try? AES.GCM.SealedBox(combined: data),
              let plaintext = try? AES.GCM.open(sealedBox, using: key) else {
            return nil
        }
        return String(data: plaintext, encoding: .utf8)
    }
}
