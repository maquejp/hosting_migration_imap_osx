//
//  hosting_migration_imap_appTests.swift
//  hosting_migration_imap_appTests
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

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
}
