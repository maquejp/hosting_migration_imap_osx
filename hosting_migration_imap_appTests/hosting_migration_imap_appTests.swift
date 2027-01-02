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
    private var buffer: Data
    private(set) var writtenLines: [String] = []

    init(incomingLines: [String]) {
        let joined = incomingLines.map { $0 + "\r\n" }.joined()
        self.buffer = Data(joined.utf8)
    }

    init(rawPayload: String) {
        self.buffer = Data(rawPayload.utf8)
    }

    func readLine() async throws -> String {
        guard !buffer.isEmpty else {
            throw IMAPError.closedPrematurely
        }
        guard let newlineIndex = buffer.firstIndex(of: 0x0A) else {
            throw IMAPError.closedPrematurely
        }
        let lineData = buffer[buffer.startIndex..<newlineIndex]
        buffer.removeSubrange(buffer.startIndex...newlineIndex)
        return String(data: lineData, encoding: .utf8)?
            .trimmingCharacters(in: CharacterSet(charactersIn: "\r")) ?? ""
    }

    func readBytes(_ count: Int) async throws -> Data {
        guard count > 0 else { return Data() }
        guard buffer.count >= count else {
            throw IMAPError.closedPrematurely
        }
        let endIndex = buffer.index(buffer.startIndex, offsetBy: count)
        let slice = Data(buffer[buffer.startIndex..<endIndex])
        buffer.removeSubrange(buffer.startIndex..<endIndex)
        return slice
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

    @Test func inspectsFoldersUsingReadOnlyListAndStatusMessagesOnly() async throws {
        let transport = MockIMAPLineTransport(incomingLines: [
            "* OK [CAPABILITY IMAP4rev1] Dovecot ready.",
            "A0002 OK Logged in",
            #"* LIST (\HasChildren) "/" "INBOX""#,
            #"* LIST (\Noselect \HasChildren) "/" "INBOX/Work""#,
            #"* LIST (\HasNoChildren) "/" "INBOX/Work/2026""#,
            #"* LIST (\HasNoChildren \Sent) "/" "Envoy&AOk-s""#,
            "A0003 OK LIST completed",
            #"* STATUS "INBOX" (MESSAGES 42)"#,
            "A0004 OK STATUS completed",
            #"* STATUS "INBOX/Work/2026" (MESSAGES 7)"#,
            "A0005 OK STATUS completed",
            #"* STATUS "Envoy&AOk-s" (MESSAGES 15 UNSEEN 2)"#,
            "A0006 OK STATUS completed",
            "* BYE Logging out",
            "A0007 OK Logout completed"
        ])

        let folders = try await IMAPClient.inspectFolders(
            transport: transport,
            securityMode: .implicitTLS,
            quotedEmail: "\"user@example.com\"",
            quotedPassword: "\"secret\""
        )

        #expect(folders.count == 4)
        #expect(folders[0].rawName == "INBOX")
        #expect(folders[0].messageCount == 42)
        #expect(folders[1].rawName == "INBOX/Work")
        #expect(!folders[1].isSelectable)
        #expect(folders[1].messageCount == nil)
        #expect(folders[2].rawName == "INBOX/Work/2026")
        #expect(folders[2].messageCount == 7)
        #expect(folders[3].rawName == "Envoy&AOk-s")
        #expect(folders[3].leafName == "Envoyés")
        #expect(folders[3].messageCount == 15)

        let written = await transport.writtenLines
        #expect(written == [
            #"A0002 LOGIN "user@example.com" "secret""#,
            #"A0003 LIST "" "*""#,
            #"A0004 STATUS "INBOX" (MESSAGES)"#,
            #"A0005 STATUS "INBOX/Work/2026" (MESSAGES)"#,
            #"A0006 STATUS "Envoy&AOk-s" (MESSAGES)"#,
            "A0007 LOGOUT"
        ])

        // Guarantee strictly read-only inspection: no mutating or state-altering IMAP commands.
        let forbiddenCommands = ["SELECT", "EXAMINE", "CREATE", "DELETE", "RENAME", "SUBSCRIBE", "UNSUBSCRIBE", "APPEND", "STORE", "EXPUNGE", "COPY", "MOVE"]
        for line in written {
            let parts = line.split(separator: " ", maxSplits: 2)
            let command = parts.count >= 2 ? parts[1].uppercased() : ""
            #expect(!forbiddenCommands.contains(command), "Unexpected non-read-only command: \(line)")
        }
    }

    @Test func inspectsFoldersWithSynchronizingLiteralsInListAndStatus() async throws {
        let literalName = #"Folder "One""#
        let payload = [
            "* OK Ready",
            "A0002 OK Logged in",
            #"* LIST (\HasNoChildren) "/" {\#(literalName.utf8.count)}"#,
            literalName,
            "A0003 OK LIST completed",
            "* STATUS {\(literalName.utf8.count)}",
            "\(literalName) (MESSAGES 9)",
            "A0004 OK STATUS completed",
            "A0005 OK Logout completed"
        ].joined(separator: "\r\n") + "\r\n"

        let transport = MockIMAPLineTransport(rawPayload: payload)
        let folders = try await IMAPClient.inspectFolders(
            transport: transport,
            securityMode: .implicitTLS,
            quotedEmail: "\"user@example.com\"",
            quotedPassword: "\"secret\""
        )

        #expect(folders.count == 1)
        #expect(folders[0].rawName == literalName)
        #expect(folders[0].messageCount == 9)

        let written = await transport.writtenLines
        #expect(written[2] == #"A0004 STATUS "Folder \"One\"" (MESSAGES)"#)
    }

    @Test func statusFailureOnOneFolderDoesNotAbortRemainingFolders() async throws {
        let transport = MockIMAPLineTransport(incomingLines: [
            "* PREAUTH Already authenticated",
            #"* LIST (\HasNoChildren) "/" "INBOX""#,
            #"* LIST (\HasNoChildren) "/" "Restricted""#,
            #"* LIST (\HasNoChildren) "/" "Archive""#,
            "A0002 OK LIST completed",
            #"* STATUS "INBOX" (MESSAGES 10)"#,
            "A0003 OK STATUS completed",
            "A0004 NO Permission denied",
            #"* STATUS "Archive" (MESSAGES 25)"#,
            "A0005 OK STATUS completed",
            "A0006 OK Logout completed"
        ])

        let folders = try await IMAPClient.inspectFolders(
            transport: transport,
            securityMode: .plain,
            quotedEmail: "\"user@example.com\"",
            quotedPassword: "\"secret\""
        )

        #expect(folders.count == 3)
        #expect(folders[0].messageCount == 10)
        #expect(folders[1].messageCount == nil)
        #expect(folders[1].statusError == "A0004 NO Permission denied")
        #expect(folders[2].messageCount == 25)
    }

    @Test func reportsCommandFailureWhenListReturnsNo() async throws {
        let transport = MockIMAPLineTransport(incomingLines: [
            "A0002 OK Logged in",
            "A0003 NO LIST unavailable"
        ])

        await #expect(throws: IMAPError.commandFailed("A0003 NO LIST unavailable")) {
            try await IMAPClient.inspectFolders(
                transport: transport,
                securityMode: .startTLS,
                quotedEmail: "\"user@example.com\"",
                quotedPassword: "\"secret\""
            )
        }
    }
}

struct IMAPFolderParsingTests {
    @Test func decodesModifiedUTF7MailboxNames() {
        #expect(IMAPModifiedUTF7.decode("INBOX") == "INBOX")
        #expect(IMAPModifiedUTF7.decode("R&-D") == "R&D")
        #expect(IMAPModifiedUTF7.decode("Envoy&AOk-s") == "Envoyés")
        #expect(IMAPModifiedUTF7.decode("&AMk-l&AOk-ments supprim&AOk-s") == "Éléments supprimés")
        // Malformed sequence falls back cleanly without crashing.
        #expect(IMAPModifiedUTF7.decode("Broken&Sequence") == "Broken&Sequence")
        #expect(IMAPModifiedUTF7.decode("Bad&A-Name") == "Bad&A-Name")
    }

    @Test func parsesListResponsesIncludingNilAndEscapedDelimiters() {
        let quoted = IMAPListParser.parse(#"* LIST (\HasNoChildren \Sent) "/" "[Gmail]/Sent Mail""#)
        #expect(quoted?.rawName == "[Gmail]/Sent Mail")
        #expect(quoted?.delimiter == "/")
        #expect(quoted?.attributes.contains("\\sent") == true)
        #expect(quoted?.isSelectable == true)

        let flat = IMAPListParser.parse("* LIST () NIL INBOX")
        #expect(flat?.rawName == "INBOX")
        #expect(flat?.delimiter == nil)

        let backslashDelim = IMAPListParser.parse(#"* LIST (\Noselect) "\\" "Work\\2026""#)
        #expect(backslashDelim?.rawName == #"Work\2026"#)
        #expect(backslashDelim?.delimiter == "\\")
        #expect(backslashDelim?.isSelectable == false)
        #expect(backslashDelim?.pathComponents == ["Work", "2026"])

        let escapedQuotes = IMAPListParser.parse(#"* LIST (\HasNoChildren) "/" "Notes \"Important\"""#)
        #expect(escapedQuotes?.rawName == #"Notes "Important""#)
    }

    @Test func parsesStatusResponsesEvenWhenMailboxNameContainsMessagesKeyword() {
        let simple = IMAPStatusParser.parse(#"* STATUS "INBOX" (MESSAGES 123)"#)
        #expect(simple?.mailboxName == "INBOX")
        #expect(simple?.messagesCount == 123)

        let tricky = IMAPStatusParser.parse(#"* STATUS "Old (MESSAGES 999)" (UNSEEN 4 MESSAGES 12)"#)
        #expect(tricky?.mailboxName == "Old (MESSAGES 999)")
        #expect(tricky?.messagesCount == 12)

        let unquoted = IMAPStatusParser.parse("* STATUS INBOX (messages 0)")
        #expect(unquoted?.mailboxName == "INBOX")
        #expect(unquoted?.messagesCount == 0)
    }
}

struct FolderComparisonTests {
    @Test func alignsHierarchiesAcrossDifferentDelimitersAndEncodings() {
        let source: [IMAPFolder] = [
            IMAPFolder(rawName: "Inbox", delimiter: ".", messageCount: 100),
            IMAPFolder(rawName: "INBOX.Work", delimiter: ".", attributes: ["\\Noselect"]),
            IMAPFolder(rawName: "INBOX.Work.2025", delimiter: ".", messageCount: 40),
            IMAPFolder(rawName: "INBOX.Work.2026", delimiter: ".", messageCount: 15),
            IMAPFolder(rawName: "Envoy&AOk-s", delimiter: ".", messageCount: 25)
        ]

        let destination: [IMAPFolder] = [
            IMAPFolder(rawName: "INBOX", delimiter: "/", messageCount: 100),
            IMAPFolder(rawName: "INBOX/Work", delimiter: "/", attributes: ["\\Noselect"]),
            IMAPFolder(rawName: "INBOX/Work/2025", delimiter: "/", messageCount: 38),
            IMAPFolder(rawName: "Envoyés", delimiter: "/", messageCount: 25),
            IMAPFolder(rawName: "Archive", delimiter: "/", messageCount: 12)
        ]

        let result = FolderComparisonBuilder.build(sourceFolders: source, destinationFolders: destination)

        // Expected pre-order hierarchy with INBOX first, then alphabetical siblings.
        #expect(result.rows.map(\.displayName) == [
            "INBOX",
            "Work",
            "2025",
            "2026",
            "Archive",
            "Envoyés"
        ])
        #expect(result.rows.map(\.depth) == [0, 1, 2, 2, 0, 0])

        #expect(result.rows[0].status == .matched) // INBOX
        #expect(result.rows[1].status == .matched) // Work (\Noselect on both)
        #expect(result.rows[2].status == .messageCountMismatch(delta: -2)) // 2025: 40 vs 38
        #expect(result.rows[3].status == .missingOnDestination) // 2026 missing on dest
        #expect(result.rows[4].status == .destinationOnly) // Archive only on dest
        #expect(result.rows[5].status == .matched) // Envoy&AOk-s matched with Envoyés

        #expect(result.summary.sourceFolderCount == 5)
        #expect(result.summary.destinationFolderCount == 5)
        #expect(result.summary.sourceTotalMessages == 180)
        #expect(result.summary.destinationTotalMessages == 175)
        #expect(result.summary.matchedCount == 3)
        #expect(result.summary.missingOnDestinationCount == 1)
        #expect(result.summary.destinationOnlyCount == 1)
        #expect(result.summary.messageCountDifferenceCount == 1)
        #expect(result.summary.totalDifferences == 3)
    }

    @Test func synthesizesImplicitParentFoldersAndHandlesStatusErrors() {
        let source: [IMAPFolder] = [
            IMAPFolder(rawName: "Projects/Alpha", delimiter: "/", messageCount: 5),
            IMAPFolder(rawName: "Broken", delimiter: "/", messageCount: nil, statusError: "NO denied")
        ]
        let destination: [IMAPFolder] = [
            IMAPFolder(rawName: "Projects/Alpha", delimiter: "/", messageCount: 8),
            IMAPFolder(rawName: "Broken", delimiter: "/", messageCount: 10)
        ]

        let result = FolderComparisonBuilder.build(sourceFolders: source, destinationFolders: destination)

        let projects = result.rows.first(where: { $0.displayName == "Projects" })
        #expect(projects?.isImplicitContainer == true)
        #expect(projects?.hasChildren == true)
        #expect(projects?.status == .matched)

        let alpha = result.rows.first(where: { $0.displayName == "Alpha" })
        #expect(alpha?.depth == 1)
        #expect(alpha?.parentID == projects?.id)
        #expect(alpha?.status == .messageCountMismatch(delta: 3))

        let broken = result.rows.first(where: { $0.displayName == "Broken" })
        #expect(broken?.status == .statusUnavailable)
        #expect(result.summary.statusUnavailableCount == 1)
        // Implicit containers are not double-counted in matchedCount.
        #expect(result.summary.matchedCount == 0)
    }

    @Test func visibleRowsPreservesAncestorsForDifferencesAndRespectsCollapse() throws {
        let source: [IMAPFolder] = [
            IMAPFolder(rawName: "INBOX", delimiter: "/", messageCount: 10),
            IMAPFolder(rawName: "INBOX/MatchedChild", delimiter: "/", messageCount: 5),
            IMAPFolder(rawName: "INBOX/DiffChild", delimiter: "/", messageCount: 5),
            IMAPFolder(rawName: "OtherMatched", delimiter: "/", messageCount: 2)
        ]
        let destination: [IMAPFolder] = [
            IMAPFolder(rawName: "INBOX", delimiter: "/", messageCount: 10),
            IMAPFolder(rawName: "INBOX/MatchedChild", delimiter: "/", messageCount: 5),
            IMAPFolder(rawName: "INBOX/DiffChild", delimiter: "/", messageCount: 9),
            IMAPFolder(rawName: "OtherMatched", delimiter: "/", messageCount: 2)
        ]

        let result = FolderComparisonBuilder.build(sourceFolders: source, destinationFolders: destination)

        let diffOnly = result.visibleRows(differencesOnly: true, collapsedIDs: [])
        #expect(diffOnly.map(\.displayName) == ["INBOX", "DiffChild"])

        let inboxID = try #require(result.rows.first(where: { $0.displayName == "INBOX" })?.id)
        let collapsed = result.visibleRows(differencesOnly: false, collapsedIDs: [inboxID])
        #expect(collapsed.map(\.displayName) == ["INBOX", "OtherMatched"])
    }
}

@MainActor
struct AccountsControllerSelectionTests {
    private func makeTemporaryDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AccountsControllerSelectionTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func makeDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "AccountsControllerSelectionTests-\(UUID().uuidString)"))
    }

    private func makeReadyAccount(email: String) -> MigrationAccount {
        var account = MigrationAccount()
        account.source = ServerConnection(host: "imap.source.example.com", port: "993")
        account.destination = ServerConnection(host: "imap.dest.example.com", port: "993")
        account.sourceAccount = AccountCredentials(email: email, password: "secret1")
        account.destinationAccount = AccountCredentials(email: email, password: "secret2")
        return account
    }

    @Test func selectsFirstReadyAccountOnInitAndTracksManualSelection() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var incomplete = MigrationAccount()
        incomplete.sourceAccount.email = "incomplete@example.com"
        let firstReady = makeReadyAccount(email: "first@example.com")
        let secondReady = makeReadyAccount(email: "second@example.com")

        let fileURL = directory.appendingPathComponent("accounts.json")
        try MigrationAccountStore.writeAccounts([incomplete, firstReady, secondReady], to: fileURL)

        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: directory
        )
        let store = MigrationAccountStore(fileURL: fileURL)
        let controller = AccountsController(parameters: parameters, store: store)

        #expect(controller.selectedAccountID == firstReady.id)
        #expect(controller.selectedReadyAccount?.id == firstReady.id)

        controller.selectedAccountID = secondReady.id
        #expect(controller.selectedAccount?.id == secondReady.id)
        #expect(controller.selectedReadyAccount?.id == secondReady.id)

        controller.selectedAccountID = incomplete.id
        #expect(controller.selectedAccount?.id == incomplete.id)
        #expect(controller.selectedReadyAccount == nil)
    }

    @Test func savingAndDeletingAccountsReconcilesSelection() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: directory
        )
        let store = MigrationAccountStore(directoryURL: directory)
        let controller = AccountsController(parameters: parameters, store: store)
        #expect(controller.selectedAccountID == nil)

        let first = makeReadyAccount(email: "first@example.com")
        let second = makeReadyAccount(email: "second@example.com")

        controller.saveAccount(first)
        #expect(controller.selectedAccountID == first.id)

        controller.saveAccount(second)
        #expect(controller.selectedAccountID == second.id)

        controller.deleteAccount(second)
        #expect(controller.selectedAccountID == first.id)

        controller.deleteAccount(first)
        #expect(controller.selectedAccountID == nil)
    }

    @Test func switchingAccountsFileReconcilesSelection() throws {
        let firstDir = makeTemporaryDirectory()
        let secondDir = makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: firstDir)
            try? FileManager.default.removeItem(at: secondDir)
        }

        let firstAccount = makeReadyAccount(email: "first@example.com")
        let otherAccount = makeReadyAccount(email: "other@example.com")
        try MigrationAccountStore.writeAccounts([firstAccount], to: firstDir.appendingPathComponent("accounts.json"))
        try MigrationAccountStore.writeAccounts([otherAccount], to: secondDir.appendingPathComponent("accounts.json"))

        let parameters = AppParametersStore(
            defaults: try makeDefaults(),
            launchArguments: ["/path/to/App"],
            homeDirectoryURL: firstDir
        )
        let store = MigrationAccountStore(directoryURL: firstDir)
        let controller = AccountsController(parameters: parameters, store: store)
        #expect(controller.selectedAccountID == firstAccount.id)

        parameters.accountsLocation = secondDir.path
        controller.syncAccountsFileURL()
        #expect(controller.selectedAccountID == otherAccount.id)
    }
}

