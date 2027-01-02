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
        for host in ["", "   ", "zzz", "imap.example.123", "-imap.example.com", "imap_.example.com", "999.999.999.999", "imap example com", "imap/example/com", "a..b.com"] {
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

    @Test func validityRequiresValidHostAndSupportedPort() {
        #expect(!ServerConnection(port: "993").isValid)
        #expect(ServerConnection(host: "imap.example.com", port: PortOption.imaps.value).isValid)
        #expect(!ServerConnection(host: "imap.example.com", port: "9999").isValid)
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

    @Test func unsupportedPortPreventsReadyState() {
        var account = makeReadyAccount()
        account.destination.port = "9999"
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

    @Test func switchingAccountsFileReloadsAccounts() throws {
        let first = makeTemporaryDirectory()
        let second = makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }

        let store = MigrationAccountStore(directoryURL: first)
        var account = MigrationAccount()
        account.sourceAccount.email = "first@source.example.com"
        store.add(account)
        #expect(store.accounts.count == 1)

        store.setAccountsFileURL(second.appendingPathComponent("accounts.json"))
        #expect(store.accounts.isEmpty)
    }

    @Test func failedSaveRecordsErrorWithoutCrashing() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        // Use a regular file as a parent directory so creating the directory fails.
        let blockingFile = directory.appendingPathComponent("blocker")
        try Data("not a directory".utf8).write(to: blockingFile)

        let store = MigrationAccountStore(fileURL: blockingFile.appendingPathComponent("accounts.json"))
        var account = MigrationAccount()
        account.sourceAccount.email = "user@source.example.com"
        store.add(account)

        #expect(store.accounts.count == 1)
        #expect(store.lastSaveError != nil)
    }

    @Test func failedSaveRetriesWithURLFromPermissionHandler() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let blockingFile = directory.appendingPathComponent("blocker")
        try Data("not a directory".utf8).write(to: blockingFile)

        let store = MigrationAccountStore(fileURL: blockingFile.appendingPathComponent("accounts.json"))
        let accessibleFile = directory.appendingPathComponent("allowed/accounts.json")
        var requestedURL: URL?

        store.onSavePermissionDenied = { url, _ in
            requestedURL = url
            return accessibleFile
        }

        var account = MigrationAccount()
        account.sourceAccount.email = "retry@source.example.com"
        store.add(account)

        #expect(requestedURL == blockingFile.appendingPathComponent("accounts.json"))
        #expect(store.lastSaveError == nil)
        #expect(store.fileURL == accessibleFile)
        let reloaded = MigrationAccountStore(fileURL: accessibleFile)
        #expect(reloaded.accounts.map(\.sourceAccount.email) == ["retry@source.example.com"])
    }

    @Test func failedSaveWithoutPermissionHandlerKeepsInMemoryAccountsAndError() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let blockingFile = directory.appendingPathComponent("blocker")
        try Data("not a directory".utf8).write(to: blockingFile)

        let store = MigrationAccountStore(fileURL: blockingFile.appendingPathComponent("accounts.json"))
        store.onSavePermissionDenied = { _, _ in nil }

        var account = MigrationAccount()
        account.sourceAccount.email = "unsaved@source.example.com"
        store.add(account)

        #expect(store.accounts.count == 1)
        #expect(store.lastSaveError != nil)
        store.clearLastSaveError()
        #expect(store.lastSaveError == nil)
    }

    @Test func prepareAccessHookRunsWhenSwitchingFiles() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = MigrationAccountStore(directoryURL: directory)
        var preparedURLs: [URL] = []
        store.onPrepareAccess = { url in preparedURLs.append(url) }

        let newURL = directory.appendingPathComponent("other/accounts.json")
        store.setAccountsFileURL(newURL)
        #expect(preparedURLs == [newURL])
    }
}

struct AccountsFileLocationTests {
    private let home = URL(fileURLWithPath: "/Users/jeanphilippemaquestiaux", isDirectory: true)

    @Test func defaultsToHomeDirectoryWhenNoParameterIsGiven() {
        let url = AccountsFileLocation.resolveAccountsFileURL(
            arguments: ["/path/to/App"],
            homeDirectoryURL: home
        )
        #expect(url == home.appendingPathComponent("accounts.json"))
    }

    @Test func firstParameterCanBeADirectory() {
        let url = AccountsFileLocation.resolveAccountsFileURL(
            arguments: ["/path/to/App", "/tmp/migration-test", "--unused"],
            homeDirectoryURL: home
        )
        #expect(url == URL(fileURLWithPath: "/tmp/migration-test/accounts.json"))
    }

    @Test func firstParameterCanBeAnExplicitJSONFile() {
        let url = AccountsFileLocation.resolveAccountsFileURL(
            arguments: ["/path/to/App", "/tmp/custom/accounts.json"],
            homeDirectoryURL: home
        )
        #expect(url == URL(fileURLWithPath: "/tmp/custom/accounts.json"))
    }

    @Test func skipsLeadingFlagArguments() {
        let url = AccountsFileLocation.resolveAccountsFileURL(
            arguments: ["/path/to/App", "-someFlag", "/tmp/migration-test"],
            homeDirectoryURL: home
        )
        #expect(url == URL(fileURLWithPath: "/tmp/migration-test/accounts.json"))
    }

    @Test func ignoresXcodeDebugFlagsAndTheirValues() {
        let url = AccountsFileLocation.resolveAccountsFileURL(
            arguments: [
                "/path/to/App",
                "-NSDocumentRevisionsDebugMode", "YES",
                "-ApplePersistenceIgnoreStateQuietly", "YES",
                "/tmp/migration-test"
            ],
            homeDirectoryURL: home
        )
        #expect(url == URL(fileURLWithPath: "/tmp/migration-test/accounts.json"))
    }
}

@MainActor
struct AppParametersStoreTests {
    private func makeDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "AppParametersStoreTests-\(UUID().uuidString)"))
    }

    @Test func defaultsToHomeDirectory() throws {
        let home = URL(fileURLWithPath: "/Users/jeanphilippemaquestiaux", isDirectory: true)
        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: home
        )
        #expect(parameters.accountsLocation == home.path)
        #expect(parameters.effectiveAccountsFileURL == home.appendingPathComponent("accounts.json"))
        #expect(!parameters.isOverriddenByLaunchArgument)
    }

    @Test func savingAccountsLocationPersistsAcrossReloads() throws {
        let defaults = try makeDefaults()
        let home = URL(fileURLWithPath: "/Users/jeanphilippemaquestiaux", isDirectory: true)
        let parameters = AppParametersStore(
            defaults: defaults,
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: home
        )
        parameters.accountsLocation = "/tmp/migration-data"
        #expect(parameters.effectiveAccountsFileURL == URL(fileURLWithPath: "/tmp/migration-data/accounts.json"))

        let reloaded = AppParametersStore(
            defaults: defaults,
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: home
        )
        #expect(reloaded.accountsLocation == "/tmp/migration-data")
        reloaded.resetAccountsLocationToDefault()
        #expect(reloaded.accountsLocation == home.path)
    }

    @Test func launchArgumentOverridesSavedLocation() throws {
        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App", "/tmp/launch-dir"],
            homeDirectoryURL: URL(fileURLWithPath: "/Users/jeanphilippemaquestiaux", isDirectory: true)
        )
        #expect(parameters.isOverriddenByLaunchArgument)
        #expect(parameters.launchAccountsLocation == "/tmp/launch-dir")
        #expect(parameters.effectiveAccountsFileURL == URL(fileURLWithPath: "/tmp/launch-dir/accounts.json"))
    }

    @Test func defaultUsesRealUserRootInsteadOfSandboxContainer() throws {
        #expect(AccountsFileLocation.realUserHomeDirectoryURL().path == "/Users/jeanphilippemaquestiaux")
        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App", "-NSDocumentRevisionsDebugMode", "YES"]
        )
        #expect(!parameters.isOverriddenByLaunchArgument)
        #expect(parameters.accountsLocation == "/Users/jeanphilippemaquestiaux")
        #expect(parameters.effectiveAccountsFileURL == URL(fileURLWithPath: "/Users/jeanphilippemaquestiaux/accounts.json"))
    }

    private func makeTemporaryDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppParametersStoreTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func writeAccounts(_ emails: [String], to fileURL: URL) throws {
        let accounts = emails.map { email -> MigrationAccount in
            var account = MigrationAccount()
            account.sourceAccount.email = email
            return account
        }
        let data = try JSONEncoder().encode(accounts)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL)
    }

    @Test func startupChecksDefaultLocationBeforePreferencesPath() throws {
        let home = makeTemporaryDirectory()
        let preferencesDirectory = makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: home)
            try? FileManager.default.removeItem(at: preferencesDirectory)
        }

        let defaultFile = home.appendingPathComponent("accounts.json")
        let preferencesFile = preferencesDirectory.appendingPathComponent("accounts.json")
        try writeAccounts(["default@example.com"], to: defaultFile)
        try writeAccounts(["preferences@example.com"], to: preferencesFile)

        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: home
        )
        parameters.accountsLocation = preferencesDirectory.path

        let resolvedURL = parameters.startupAccountsFileURL()
        #expect(resolvedURL == defaultFile)
        let store = MigrationAccountStore(fileURL: resolvedURL)
        #expect(store.accounts.map(\.sourceAccount.email) == ["default@example.com"])
    }

    @Test func startupChecksPreferencesPathWhenDefaultFileDoesNotExist() throws {
        let home = makeTemporaryDirectory()
        let preferencesDirectory = makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: home)
            try? FileManager.default.removeItem(at: preferencesDirectory)
        }

        let preferencesFile = preferencesDirectory.appendingPathComponent("accounts.json")
        try writeAccounts(["preferences@example.com"], to: preferencesFile)

        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: home
        )
        parameters.accountsLocation = preferencesDirectory.path

        let resolvedURL = parameters.startupAccountsFileURL()
        #expect(resolvedURL == preferencesFile)
        let store = MigrationAccountStore(fileURL: resolvedURL)
        #expect(store.accounts.map(\.sourceAccount.email) == ["preferences@example.com"])
    }

    @Test func startupFallsBackToDefaultLocationWhenPreferencesFileDoesNotExist() throws {
        let home = makeTemporaryDirectory()
        let preferencesDirectory = makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: home)
            try? FileManager.default.removeItem(at: preferencesDirectory)
        }

        let defaultFile = home.appendingPathComponent("accounts.json")
        try writeAccounts(["default@example.com"], to: defaultFile)

        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: home
        )
        parameters.accountsLocation = preferencesDirectory.appendingPathComponent("missing").path

        let resolvedURL = parameters.startupAccountsFileURL()
        #expect(resolvedURL == defaultFile)
        let store = MigrationAccountStore(fileURL: resolvedURL)
        #expect(store.accounts.map(\.sourceAccount.email) == ["default@example.com"])
    }

    @Test func startupLoadsDefaultLocationWhenNoPreferencesPathIsSaved() throws {
        let home = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }

        let defaultFile = home.appendingPathComponent("accounts.json")
        try writeAccounts(["default@example.com"], to: defaultFile)

        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: home
        )

        #expect(parameters.startupAccountsFileURL() == defaultFile)
        let store = MigrationAccountStore(fileURL: parameters.startupAccountsFileURL())
        #expect(store.accounts.map(\.sourceAccount.email) == ["default@example.com"])
    }

    @Test func startupSupportsExplicitJSONFilePathInPreferences() throws {
        let home = makeTemporaryDirectory()
        let preferencesDirectory = makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: home)
            try? FileManager.default.removeItem(at: preferencesDirectory)
        }

        let customFile = preferencesDirectory.appendingPathComponent("custom-accounts.json")
        try writeAccounts(["custom@example.com"], to: customFile)

        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: home
        )
        parameters.accountsLocation = customFile.path

        #expect(parameters.startupAccountsFileURL() == customFile)
    }

    @Test func startupUsesPreferredLocationWhenNeitherFileExists() throws {
        let home = makeTemporaryDirectory()
        let preferencesDirectory = makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: home)
            try? FileManager.default.removeItem(at: preferencesDirectory)
        }

        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: home
        )
        parameters.accountsLocation = preferencesDirectory.path

        let expected = preferencesDirectory.appendingPathComponent("accounts.json")
        #expect(parameters.startupAccountsFileURL() == expected)
    }

    @Test func startupLaunchArgumentTakesPrecedenceOverPreferencesAndDefault() throws {
        let home = makeTemporaryDirectory()
        let launchDirectory = makeTemporaryDirectory()
        let preferencesDirectory = makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: home)
            try? FileManager.default.removeItem(at: launchDirectory)
            try? FileManager.default.removeItem(at: preferencesDirectory)
        }

        try writeAccounts(["default@example.com"], to: home.appendingPathComponent("accounts.json"))

        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App", launchDirectory.path],
            homeDirectoryURL: home
        )
        parameters.accountsLocation = preferencesDirectory.path

        #expect(parameters.startupAccountsFileURL() == launchDirectory.appendingPathComponent("accounts.json"))
    }

    @Test func securityScopedBookmarkIsPersistedAndResolvedAcrossStores() throws {
        let defaults = try makeDefaults()
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("accounts.json")
        try writeAccounts(["bookmark@example.com"], to: fileURL)

        let parameters = AppParametersStore(
            defaults: defaults,
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: directory
        )
        parameters.saveBookmark(for: fileURL)
        #expect(defaults.data(forKey: AppParametersStore.accountsBookmarkKey) != nil)

        let reloaded = AppParametersStore(
            defaults: defaults,
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: directory
        )
        reloaded.prepareFileAccess(at: fileURL)

        // Preparing access for an unrelated path should leave the stored bookmark untouched.
        reloaded.prepareFileAccess(at: URL(fileURLWithPath: "/tmp/unrelated/accounts.json"))
        #expect(defaults.data(forKey: AppParametersStore.accountsBookmarkKey) != nil)
    }
}

private actor MockIMAPLineTransport: IMAPLineTransport {
    private var incomingLines: [String]
    private(set) var writtenLines: [String] = []

    init(incomingLines: [String]) {
        self.incomingLines = incomingLines
    }

    func readLine() async throws -> String {
        guard !incomingLines.isEmpty else {
            throw IMAPError.closedPrematurely
        }
        return incomingLines.removeFirst()
    }

    func writeLine(_ string: String) async throws {
        writtenLines.append(string)
    }
}

struct IMAPClientTests {
    @Test func rejectsInvalidHostPortOrTimeout() {
        #expect(throws: IMAPError.invalidHostOrPort) {
            try IMAPClient(host: "", port: "993")
        }
        #expect(throws: IMAPError.invalidHostOrPort) {
            try IMAPClient(host: "   ", port: "993")
        }
        #expect(throws: IMAPError.invalidHostOrPort) {
            try IMAPClient(host: "imap.example.com", port: "0")
        }
        #expect(throws: IMAPError.invalidHostOrPort) {
            try IMAPClient(host: "imap.example.com", port: "not-a-port")
        }
        #expect(throws: IMAPError.invalidHostOrPort) {
            try IMAPClient(host: "imap.example.com", port: "993", timeoutInterval: 0)
        }
    }

    @Test func selectsExpectedDefaultSecurityModeByPort() {
        #expect(IMAPSecurityMode.defaultMode(forPort: 993) == .implicitTLS)
        #expect(IMAPSecurityMode.defaultMode(forPort: 143) == .startTLS)
        #expect(IMAPSecurityMode.defaultMode(forPort: 1143) == .plain)
    }

    @Test func parsesGreetingsAndTaggedStatuses() {
        #expect(IMAPGreeting.parse("* OK IMAP4rev1 Service Ready") == .ok)
        #expect(IMAPGreeting.parse("* ok ready") == .ok)
        #expect(IMAPGreeting.parse("* PREAUTH Logged in") == .preauth)
        #expect(IMAPGreeting.parse("* BYE Maintenance") == .invalid)
        #expect(IMAPGreeting.parse("OK Missing star") == .invalid)

        #expect(IMAPResponseStatus.parse(taggedLine: "A0002 OK Logged in", tag: "A0002") == .ok)
        #expect(IMAPResponseStatus.parse(taggedLine: "A0002 ok", tag: "A0002") == .ok)
        #expect(IMAPResponseStatus.parse(taggedLine: "A0002 NO [AUTHENTICATIONFAILED]", tag: "A0002") == .no)
        #expect(IMAPResponseStatus.parse(taggedLine: "A0002 BAD Syntax error", tag: "A0002") == .bad)
        #expect(IMAPResponseStatus.parse(taggedLine: "A0002 OKAY", tag: "A0002") == .other)
        #expect(IMAPResponseStatus.parse(taggedLine: "A0001 OK Wrong tag", tag: "A0002") == .other)
    }

    @Test func quotesStringsAndRejectsControlCharacters() throws {
        #expect(try IMAPClient.quotedString("secret") == "\"secret\"")
        #expect(try IMAPClient.quotedString(#"p@ss"word\1"#) == #""p@ss\"word\\1""#)

        #expect(throws: IMAPError.authenticationFailed("Credentials must not contain line breaks or null characters.")) {
            try IMAPClient.quotedString("pass\r\nA0009 LOGOUT")
        }
        #expect(throws: IMAPError.authenticationFailed("Credentials must not contain line breaks or null characters.")) {
            try IMAPClient.quotedString("pass\nword")
        }
    }

    @Test func rejectsEmptyEmailBeforeConnecting() async throws {
        let client = try IMAPClient(host: "imap.example.com", port: "993")
        await #expect(throws: IMAPError.authenticationFailed("Email address is empty.")) {
            try await client.testAuthentication(credentials: AccountCredentials(email: "   ", password: "secret"))
        }
    }

    @Test func authenticatesAndSkipsUntaggedResponsesBeforeTaggedOK() async throws {
        let transport = MockIMAPLineTransport(incomingLines: [
            "* OK [CAPABILITY IMAP4rev1] Dovecot ready.",
            "* CAPABILITY IMAP4rev1 LITERAL+ SASL-IR",
            "A0002 OK Logged in",
            "* BYE Logging out",
            "A0003 OK Logout completed"
        ])

        let message = try await IMAPClient.authenticate(
            transport: transport,
            securityMode: .implicitTLS,
            email: "user@example.com",
            quotedEmail: try IMAPClient.quotedString("user@example.com"),
            quotedPassword: try IMAPClient.quotedString(#"sec"ret\1"#),
            hostDescription: "imap.example.com:993"
        )

        #expect(message == "Successfully authenticated as user@example.com on imap.example.com:993.")
        let written = await transport.writtenLines
        #expect(written == [
            #"A0002 LOGIN "user@example.com" "sec\"ret\\1""#,
            "A0003 LOGOUT"
        ])
    }

    @Test func startTLSModeSkipsInitialGreetingAfterFramerUpgrade() async throws {
        let transport = MockIMAPLineTransport(incomingLines: [
            "A0002 OK Logged in",
            "A0003 OK Logout completed"
        ])

        let message = try await IMAPClient.authenticate(
            transport: transport,
            securityMode: .startTLS,
            email: "user@example.com",
            quotedEmail: "\"user@example.com\"",
            quotedPassword: "\"secret\"",
            hostDescription: "imap.example.com:143"
        )

        #expect(message == "Successfully authenticated as user@example.com on imap.example.com:143.")
        let written = await transport.writtenLines
        #expect(written == [
            #"A0002 LOGIN "user@example.com" "secret""#,
            "A0003 LOGOUT"
        ])
    }

    @Test func handlesPreauthenticatedGreetingWithoutLogin() async throws {
        let transport = MockIMAPLineTransport(incomingLines: [
            "* PREAUTH Already authenticated",
            "A0003 OK Logout completed"
        ])

        let message = try await IMAPClient.authenticate(
            transport: transport,
            securityMode: .plain,
            email: "user@example.com",
            quotedEmail: "\"user@example.com\"",
            quotedPassword: "\"secret\"",
            hostDescription: "imap.example.com:1143"
        )

        #expect(message == "Successfully authenticated as user@example.com on imap.example.com:1143.")
        let written = await transport.writtenLines
        #expect(written == ["A0003 LOGOUT"])
    }

    @Test func reportsAuthenticationFailureOnTaggedNO() async throws {
        let transport = MockIMAPLineTransport(incomingLines: [
            "* OK Ready",
            "A0002 NO [AUTHENTICATIONFAILED] Invalid credentials"
        ])

        await #expect(throws: IMAPError.authenticationFailed("A0002 NO [AUTHENTICATIONFAILED] Invalid credentials")) {
            try await IMAPClient.authenticate(
                transport: transport,
                securityMode: .implicitTLS,
                email: "user@example.com",
                quotedEmail: "\"user@example.com\"",
                quotedPassword: "\"wrong\"",
                hostDescription: "imap.example.com:993"
            )
        }
    }

    @Test func reportsGreetingFailureOnNonOKBanner() async throws {
        let transport = MockIMAPLineTransport(incomingLines: [
            "* BYE Server shutting down"
        ])

        await #expect(throws: IMAPError.serverGreetingFailed("* BYE Server shutting down")) {
            try await IMAPClient.authenticate(
                transport: transport,
                securityMode: .implicitTLS,
                email: "user@example.com",
                quotedEmail: "\"user@example.com\"",
                quotedPassword: "\"secret\"",
                hostDescription: "imap.example.com:993"
            )
        }
    }

    @Test func reportsClosedPrematurelyWhenServerDisconnects() async throws {
        let transport = MockIMAPLineTransport(incomingLines: ["* OK Ready"])

        await #expect(throws: IMAPError.closedPrematurely) {
            try await IMAPClient.authenticate(
                transport: transport,
                securityMode: .implicitTLS,
                email: "user@example.com",
                quotedEmail: "\"user@example.com\"",
                quotedPassword: "\"secret\"",
                hostDescription: "imap.example.com:993"
            )
        }
    }
}

