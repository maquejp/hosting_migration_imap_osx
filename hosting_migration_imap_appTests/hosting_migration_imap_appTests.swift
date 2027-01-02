//
//  hosting_migration_imap_appTests.swift
//  hosting_migration_imap_appTests
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import Foundation
import Testing
@testable import hosting_migration_imap_app

struct HostValidatorTests {
    @Test func acceptsValidHostnames() {
        for host in ["imap.example.com", "localhost", "LOCALHOST", "mail.sub.domain.co.uk", "imap.example.com."] {
            #expect(HostValidator.isValidHost(host), "Expected \(host) to be valid")
        }
    }

    @Test func acceptsValidIPAddresses() {
        for host in ["192.168.1.1", "127.0.0.1", "2001:db8::1", "[2001:db8::1]"] {
            #expect(HostValidator.isValidHost(host), "Expected \(host) to be valid")
        }
    }

    @Test func rejectsInvalidHosts() {
        for host in ["", "   ", "zzz", "imap.example.123", "-imap.example.com", "imap_.example.com", "999.999.999.999"] {
            #expect(!HostValidator.isValidHost(host), "Expected \(host) to be invalid")
        }
    }

    @Test func trimsSurroundingWhitespace() {
        #expect(HostValidator.isValidHost("  imap.example.com  "))
    }
}

struct ServerConnectionTests {
    @Test func defaultsToEmptyHostAndIMAPSPort() {
        let connection = ServerConnection()
        #expect(connection.host.isEmpty)
        #expect(connection.port == PortOption.imaps.value)
        #expect(PortOption.all.count == 5)
    }
}

struct EmailValidatorTests {
    @Test func acceptsValidEmailAddresses() {
        for email in ["user@example.com", "first.last+tag@sub.domain.co.uk", "a@b.io"] {
            #expect(EmailValidator.isValidEmail(email), "Expected \(email) to be valid")
        }
    }

    @Test func rejectsInvalidEmailAddresses() {
        for email in ["", "   ", "plainaddress", "@example.com", "user@", "user@example", "user@exam ple.com", "user..name@example.com"] {
            #expect(!EmailValidator.isValidEmail(email), "Expected \(email) to be invalid")
        }
    }

    @Test func trimsSurroundingWhitespace() {
        #expect(EmailValidator.isValidEmail("  user@example.com  "))
    }
}

struct AccountCredentialsTests {
    @Test func defaultsToEmptyEmailAndPassword() {
        let account = AccountCredentials()
        #expect(account.email.isEmpty)
        #expect(account.password.isEmpty)
    }

    @Test func passwordIsEncryptedInJSONAndRestoredOnDecode() throws {
        let credentials = AccountCredentials(email: "user@example.com", password: "superSecretPassword123")
        let data = try JSONEncoder().encode(credentials)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(!json.contains("superSecretPassword123"))
        #expect(json.contains("aes-gcm:"))

        let decoded = try JSONDecoder().decode(AccountCredentials.self, from: data)
        #expect(decoded == credentials)
    }

    @Test func identicalPasswordsProduceDifferentCiphertexts() throws {
        let first = try PasswordCipher.encrypt("samePassword")
        let second = try PasswordCipher.encrypt("samePassword")
        #expect(first != second)
        #expect(PasswordCipher.decrypt(first) == "samePassword")
        #expect(PasswordCipher.decrypt(second) == "samePassword")
    }

    @Test func legacyPlaintextPasswordCanStillBeDecoded() throws {
        let json = #"{"email":"user@example.com","password":"legacyPlaintext"}"#
        let decoded = try JSONDecoder().decode(AccountCredentials.self, from: Data(json.utf8))
        #expect(decoded.password == "legacyPlaintext")
    }
}

struct MigrationAccountTests {
    private func makeReadyAccount() -> MigrationAccount {
        var account = MigrationAccount()
        account.source = ServerConnection(host: "imap.source.example.com", port: "993")
        account.destination = ServerConnection(host: "imap.dest.example.com", port: "993")
        account.sourceAccount = AccountCredentials(email: "user@source.example.com", password: "secret1")
        account.destinationAccount = AccountCredentials(email: "user@dest.example.com", password: "secret2")
        return account
    }

    @Test func emptyAccountIsNotReady() {
        let account = MigrationAccount()
        #expect(!account.isReady)
        #expect(account.displayName == "New account")
        #expect(account.destinationSummary == "No destination configured")
    }

    @Test func completeAccountIsReady() {
        let account = makeReadyAccount()
        #expect(account.isReady)
        #expect(account.displayName == "user@source.example.com")
        #expect(account.destinationSummary == "user@dest.example.com")
    }

    @Test func invalidHostPreventsReadyState() {
        var account = makeReadyAccount()
        account.source.host = "zzz"
        #expect(!account.isReady)
    }
}

@MainActor
struct MigrationAccountStoreTests {
    private func makeTemporaryDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MigrationAccountStoreTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @Test func addUpdateDeleteAndPersistAcrossReloads() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = MigrationAccountStore(directoryURL: directory)
        #expect(store.accounts.isEmpty)

        var account = MigrationAccount()
        account.sourceAccount.email = "user@source.example.com"
        store.add(account)
        #expect(store.accounts.count == 1)

        let reloaded = MigrationAccountStore(directoryURL: directory)
        #expect(reloaded.accounts.count == 1)
        #expect(reloaded.accounts.first?.sourceAccount.email == "user@source.example.com")

        account.destinationAccount.email = "user@dest.example.com"
        reloaded.update(account)
        #expect(reloaded.accounts.first?.destinationAccount.email == "user@dest.example.com")

        reloaded.delete(account)
        #expect(reloaded.accounts.isEmpty)
        #expect(MigrationAccountStore(directoryURL: directory).accounts.isEmpty)
    }
}
