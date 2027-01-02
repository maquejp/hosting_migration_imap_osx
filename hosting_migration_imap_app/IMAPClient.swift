//
//  IMAPClient.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import Foundation
import Network
import os

/// Errors that can occur during IMAP connection, authentication, and read-only inspection.
enum IMAPError: LocalizedError, Equatable, Sendable {
    case invalidHostOrPort
    case connectionFailed(String)
    case serverGreetingFailed(String)
    case startTLSError(String)
    case authenticationFailed(String)
    case commandFailed(String)
    case timeout
    case closedPrematurely

    var errorDescription: String? {
        switch self {
        case .invalidHostOrPort:
            return "Invalid host or port."
        case .connectionFailed(let reason):
            return "Connection failed: \(reason)"
        case .serverGreetingFailed(let reason):
            return "Failed to read server greeting: \(reason)"
        case .startTLSError(let reason):
            return "STARTTLS failed: \(reason)"
        case .authenticationFailed(let reason):
            return "Authentication failed: \(reason)"
        case .commandFailed(let reason):
            return "IMAP command failed: \(reason)"
        case .timeout:
            return "Connection timed out."
        case .closedPrematurely:
            return "Connection closed prematurely by server."
        }
    }
}

/// Transport security strategy used by `IMAPClient`.
enum IMAPSecurityMode: Equatable, Sendable {
    /// Immediate TLS wrapper (IMAPS, standard port 993).
    case implicitTLS
    /// Plain TCP greeting followed by `STARTTLS` upgraded to TLS (standard port 143).
    case startTLS
    /// Plain TCP without TLS upgrade.
    case plain

    static func defaultMode(forPort port: UInt16) -> IMAPSecurityMode {
        switch port {
        case 993:
            return .implicitTLS
        case 143:
            return .startTLS
        default:
            return .plain
        }
    }
}

/// Classification of an IMAP server greeting line.
enum IMAPGreeting: Equatable, Sendable {
    case ok
    case preauth
    case invalid

    static func parse(_ line: String) -> IMAPGreeting {
        guard line.hasPrefix("* ") else { return .invalid }
        let keyword = line.dropFirst(2).prefix { $0 != " " }.uppercased()
        switch keyword {
        case "OK":
            return .ok
        case "PREAUTH":
            return .preauth
        default:
            return .invalid
        }
    }
}

/// Classification of a tagged IMAP completion response (`<tag> OK|NO|BAD ...`).
enum IMAPResponseStatus: Equatable, Sendable {
    case ok
    case no
    case bad
    case other

    static func parse(taggedLine: String, tag: String) -> IMAPResponseStatus {
        let prefix = "\(tag) "
        guard taggedLine.hasPrefix(prefix) else { return .other }
        let remainder = taggedLine.dropFirst(prefix.count)
        let keyword = remainder.prefix { $0 != " " }.uppercased()
        switch keyword {
        case "OK":
            return .ok
        case "NO":
            return .no
        case "BAD":
            return .bad
        default:
            return .other
        }
    }
}

/// Line-oriented IMAP transport abstraction used by `IMAPClient` for network I/O and unit testing.
protocol IMAPLineTransport: Sendable {
    func readLine() async throws -> String
    func readBytes(_ count: Int) async throws -> Data
    func writeLine(_ string: String) async throws
}

/// Client for performing IMAP connection and authentication checks using Network.framework.
actor IMAPClient {
    private let host: NWEndpoint.Host
    private let port: NWEndpoint.Port
    private let hostDescription: String
    private let securityMode: IMAPSecurityMode
    private let timeoutInterval: TimeInterval

    init(
        host: String,
        port: String,
        timeoutInterval: TimeInterval = 10.0,
        securityMode: IMAPSecurityMode? = nil
    ) throws {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPort = port.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty,
              let portUInt = UInt16(trimmedPort),
              portUInt > 0,
              let nwPort = NWEndpoint.Port(rawValue: portUInt),
              timeoutInterval > 0 else {
            throw IMAPError.invalidHostOrPort
        }

        self.host = NWEndpoint.Host(trimmedHost)
        self.port = nwPort
        self.hostDescription = "\(trimmedHost):\(portUInt)"
        self.securityMode = securityMode ?? IMAPSecurityMode.defaultMode(forPort: portUInt)
        self.timeoutInterval = timeoutInterval
    }

    /// Formats a value as an RFC 3501 quoted string, rejecting control characters that could split commands.
    static func quotedString(_ value: String) throws -> String {
        // Inspect Unicode scalars so CRLF ("\r\n", a single Character grapheme cluster) is caught.
        guard !value.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\n" || $0 == "\0" }) else {
            throw IMAPError.authenticationFailed("Credentials must not contain line breaks or null characters.")
        }
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    /// Tests connection, optional STARTTLS, login authentication, and logs out cleanly.
    func testAuthentication(credentials: AccountCredentials) async throws -> String {
        let (email, quotedEmail, quotedPassword) = try Self.prepareCredentials(credentials)
        let securityMode = self.securityMode
        let hostDescription = self.hostDescription

        return try await runWithConnection { stream in
            try await Self.authenticate(
                transport: stream,
                securityMode: securityMode,
                email: email,
                quotedEmail: quotedEmail,
                quotedPassword: quotedPassword,
                hostDescription: hostDescription
            )
        }
    }

    /// Authenticates and performs a strictly read-only inspection of all mailboxes (`LIST` + `STATUS MESSAGES`),
    /// then logs out without modifying any state on the server.
    func fetchFolders(credentials: AccountCredentials) async throws -> [IMAPFolder] {
        let (_, quotedEmail, quotedPassword) = try Self.prepareCredentials(credentials)
        let securityMode = self.securityMode

        return try await runWithConnection { stream in
            try await Self.inspectFolders(
                transport: stream,
                securityMode: securityMode,
                quotedEmail: quotedEmail,
                quotedPassword: quotedPassword
            )
        }
    }

    private static func prepareCredentials(_ credentials: AccountCredentials) throws -> (email: String, quotedEmail: String, quotedPassword: String) {
        let email = credentials.email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty else {
            throw IMAPError.authenticationFailed("Email address is empty.")
        }
        let quotedEmail = try quotedString(email)
        let quotedPassword = try quotedString(credentials.password)
        return (email, quotedEmail, quotedPassword)
    }

    private func runWithConnection<Result: Sendable>(
        _ operation: @escaping @Sendable (IMAPStream) async throws -> Result
    ) async throws -> Result {
        let parameters = Self.makeParameters(for: securityMode)
        let connection = NWConnection(host: host, port: port, using: parameters)
        let securityMode = self.securityMode
        let timeoutInterval = self.timeoutInterval

        defer {
            connection.stateUpdateHandler = nil
            connection.cancel()
        }

        return try await withThrowingTaskGroup(of: Result.self) { group in
            defer { group.cancelAll() }

            group.addTask {
                try await withTaskCancellationHandler {
                    try await Self.waitUntilReady(connection, securityMode: securityMode)
                    let stream = IMAPStream(connection: connection)
                    return try await operation(stream)
                } onCancel: {
                    connection.cancel()
                }
            }

            group.addTask {
                try await Task.sleep(for: .seconds(timeoutInterval))
                throw IMAPError.timeout
            }

            guard let result = try await group.next() else {
                throw IMAPError.closedPrematurely
            }
            return result
        }
    }

    private static func makeParameters(for securityMode: IMAPSecurityMode) -> NWParameters {
        switch securityMode {
        case .implicitTLS:
            return .tls
        case .startTLS:
            let parameters = NWParameters.tcp
            let startTLSOptions = NWProtocolFramer.Options(definition: IMAPSTARTTLSFramer.definition)
            parameters.defaultProtocolStack.applicationProtocols.insert(startTLSOptions, at: 0)
            return parameters
        case .plain:
            return .tcp
        }
    }

    private static func waitUntilReady(_ connection: NWConnection, securityMode: IMAPSecurityMode) async throws {
        let queue = DispatchQueue(label: "hosting_migration_imap_app.imap-connection")

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<Void, Error>?>(initialState: continuation)

            let resumeOnce: @Sendable (Result<Void, Error>) -> Void = { result in
                let activeContinuation = pending.withLock { current -> CheckedContinuation<Void, Error>? in
                    let value = current
                    current = nil
                    return value
                }
                guard let activeContinuation else { return }
                connection.stateUpdateHandler = nil
                activeContinuation.resume(with: result)
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    resumeOnce(.success(()))
                case .waiting(let error), .failed(let error):
                    resumeOnce(.failure(Self.mapConnectionError(error, securityMode: securityMode)))
                case .cancelled:
                    resumeOnce(.failure(IMAPError.closedPrematurely))
                default:
                    break
                }
            }

            connection.start(queue: queue)
        }
    }

    private static func mapConnectionError(_ error: NWError, securityMode: IMAPSecurityMode) -> IMAPError {
        if securityMode == .startTLS, case .posix(let code) = error {
            switch code {
            case .EBADMSG:
                return .serverGreetingFailed("Server did not send a valid IMAP greeting.")
            case .EPROTO:
                return .startTLSError("Server rejected STARTTLS or TLS upgrade failed.")
            case .ECONNRESET:
                return .closedPrematurely
            default:
                break
            }
        }
        return .connectionFailed(error.localizedDescription)
    }

    static func authenticate(
        transport: any IMAPLineTransport,
        securityMode: IMAPSecurityMode,
        email: String,
        quotedEmail: String,
        quotedPassword: String,
        hostDescription: String
    ) async throws -> String {
        // 1. Read greeting (already validated before TLS upgrade when using STARTTLS).
        var isPreauthenticated = false
        if securityMode != .startTLS {
            let greeting = try await transport.readLine()
            switch IMAPGreeting.parse(greeting) {
            case .ok:
                break
            case .preauth:
                isPreauthenticated = true
            case .invalid:
                throw IMAPError.serverGreetingFailed(greeting)
            }
        }

        // 2. Authenticate (LOGIN), unless the server already pre-authenticated the session.
        if !isPreauthenticated {
            let loginTag = "A0002"
            try await transport.writeLine("\(loginTag) LOGIN \(quotedEmail) \(quotedPassword)")

            let loginResponse = try await readTaggedResponse(from: transport, tag: loginTag)
            switch IMAPResponseStatus.parse(taggedLine: loginResponse, tag: loginTag) {
            case .ok:
                break
            case .no, .bad:
                throw IMAPError.authenticationFailed(loginResponse)
            case .other:
                throw IMAPError.authenticationFailed("Unexpected response: \(loginResponse)")
            }
        }

        // 3. Logout gracefully.
        let logoutTag = "A0003"
        try? await transport.writeLine("\(logoutTag) LOGOUT")
        _ = try? await readTaggedResponse(from: transport, tag: logoutTag)

        return "Successfully authenticated as \(email) on \(hostDescription)."
    }

    /// Authenticates on `transport`, retrieves all folders via `LIST "" "*"` and message counts
    /// via `STATUS <mailbox> (MESSAGES)` for selectable folders, then sends `LOGOUT`.
    /// Strictly read-only: never selects, creates, deletes, renames, or modifies any mailbox.
    static func inspectFolders(
        transport: any IMAPLineTransport,
        securityMode: IMAPSecurityMode,
        quotedEmail: String,
        quotedPassword: String
    ) async throws -> [IMAPFolder] {
        var nextTagNumber = 2
        func makeTag() -> String {
            defer { nextTagNumber += 1 }
            return String(format: "A%04d", nextTagNumber)
        }

        // 1. Read greeting (already validated before TLS upgrade when using STARTTLS).
        var isPreauthenticated = false
        if securityMode != .startTLS {
            let greeting = try await transport.readLine()
            switch IMAPGreeting.parse(greeting) {
            case .ok:
                break
            case .preauth:
                isPreauthenticated = true
            case .invalid:
                throw IMAPError.serverGreetingFailed(greeting)
            }
        }

        // 2. Authenticate (LOGIN), unless the server already pre-authenticated the session.
        if !isPreauthenticated {
            let loginTag = makeTag()
            try await transport.writeLine("\(loginTag) LOGIN \(quotedEmail) \(quotedPassword)")

            let (loginResponse, _) = try await readTaggedResponseCollectingUntagged(
                from: transport,
                tag: loginTag,
                maxUntaggedLines: 64
            )
            switch IMAPResponseStatus.parse(taggedLine: loginResponse, tag: loginTag) {
            case .ok:
                break
            case .no, .bad:
                throw IMAPError.authenticationFailed(loginResponse)
            case .other:
                throw IMAPError.authenticationFailed("Unexpected response: \(loginResponse)")
            }
        }

        // 3. Retrieve complete folder hierarchy via read-only LIST.
        let listTag = makeTag()
        try await transport.writeLine("\(listTag) LIST \"\" \"*\"")
        let (listCompletion, listUntagged) = try await readTaggedResponseCollectingUntagged(
            from: transport,
            tag: listTag,
            maxUntaggedLines: 10_000
        )
        switch IMAPResponseStatus.parse(taggedLine: listCompletion, tag: listTag) {
        case .ok:
            break
        case .no, .bad, .other:
            let logoutTag = makeTag()
            try? await transport.writeLine("\(logoutTag) LOGOUT")
            throw IMAPError.commandFailed(listCompletion)
        }

        // Parse and deduplicate folders while preserving server order.
        var folders: [IMAPFolder] = []
        var indexByRawName: [String: Int] = [:]
        for line in listUntagged {
            guard let parsed = IMAPListParser.parse(line) else { continue }
            if let existingIndex = indexByRawName[parsed.rawName] {
                let existing = folders[existingIndex]
                var mergedAttributes = existing.attributes.union(parsed.attributes)
                // If either duplicate entry is selectable, clear \noselect so we still query STATUS.
                if existing.isSelectable || parsed.isSelectable {
                    mergedAttributes.remove("\\noselect")
                    mergedAttributes.remove("\\nonexistent")
                }
                folders[existingIndex] = IMAPFolder(
                    rawName: existing.rawName,
                    delimiter: existing.delimiter ?? parsed.delimiter,
                    attributes: mergedAttributes
                )
            } else {
                indexByRawName[parsed.rawName] = folders.count
                folders.append(parsed)
            }
        }

        // 4. Query message counts using strictly read-only STATUS (MESSAGES) for selectable folders.
        for index in folders.indices {
            try Task.checkCancellation()
            guard folders[index].isSelectable else { continue }

            let rawName = folders[index].rawName
            let quotedMailbox: String
            do {
                quotedMailbox = try quotedString(rawName)
            } catch {
                folders[index].statusError = "Mailbox name contains unsupported control characters."
                continue
            }

            let statusTag = makeTag()
            try await transport.writeLine("\(statusTag) STATUS \(quotedMailbox) (MESSAGES)")
            let (statusCompletion, statusUntagged) = try await readTaggedResponseCollectingUntagged(
                from: transport,
                tag: statusTag,
                maxUntaggedLines: 64
            )

            switch IMAPResponseStatus.parse(taggedLine: statusCompletion, tag: statusTag) {
            case .ok:
                let parsedStatuses = statusUntagged.compactMap { IMAPStatusParser.parse($0) }
                let matchingStatus = parsedStatuses.first(where: { status in
                    status.mailboxName == rawName
                        || (rawName.caseInsensitiveCompare("INBOX") == .orderedSame
                            && status.mailboxName.caseInsensitiveCompare("INBOX") == .orderedSame)
                }) ?? parsedStatuses.first

                if let count = matchingStatus?.messagesCount {
                    folders[index].messageCount = count
                } else {
                    folders[index].statusError = "Server did not return a MESSAGES count."
                }
            case .no, .bad, .other:
                folders[index].statusError = statusCompletion
            }
        }

        // 5. Logout gracefully.
        let logoutTag = makeTag()
        try? await transport.writeLine("\(logoutTag) LOGOUT")
        _ = try? await readTaggedResponse(from: transport, tag: logoutTag)

        return folders
    }

    /// Reads lines until the completion response matching `tag` is received, skipping untagged lines.
    static func readTaggedResponse(
        from transport: any IMAPLineTransport,
        tag: String,
        maxUntaggedLines: Int = 64
    ) async throws -> String {
        let (completionLine, _) = try await readTaggedResponseCollectingUntagged(
            from: transport,
            tag: tag,
            maxUntaggedLines: maxUntaggedLines
        )
        return completionLine
    }

    /// Reads logical IMAP responses until the tagged completion line for `tag` is received,
    /// resolving any `{N}` synchronizing literals along the way.
    static func readTaggedResponseCollectingUntagged(
        from transport: any IMAPLineTransport,
        tag: String,
        maxUntaggedLines: Int = 64
    ) async throws -> (completionLine: String, untaggedLines: [IMAPResponseLine]) {
        let prefix = "\(tag) "
        var untagged: [IMAPResponseLine] = []

        for _ in 0...maxUntaggedLines {
            let logicalLine = try await readLogicalLine(from: transport)
            let leading = logicalLine.leadingText
            if leading.hasPrefix(prefix) {
                return (logicalLine.rawSummary, untagged)
            }
            if leading.hasPrefix("* ") || leading.hasPrefix("+ ") {
                untagged.append(logicalLine)
                continue
            }
            return (logicalLine.rawSummary, untagged)
        }
        throw IMAPError.authenticationFailed("Too many untagged responses before \(tag) completion.")
    }

    /// Reads a complete logical IMAP response line, consuming any trailing `{N}` literal payloads.
    static func readLogicalLine(
        from transport: any IMAPLineTransport,
        maxLiteralsPerLine: Int = 16,
        maxLiteralBytes: Int = 65_536
    ) async throws -> IMAPResponseLine {
        var segments: [IMAPResponseSegment] = []
        var currentLine = try await transport.readLine()

        for _ in 0..<maxLiteralsPerLine {
            guard let literalInfo = trailingLiteralCount(in: currentLine) else {
                segments.append(.text(currentLine))
                return IMAPResponseLine(segments: segments)
            }
            guard literalInfo.count <= maxLiteralBytes else {
                throw IMAPError.connectionFailed("IMAP literal exceeded maximum supported length.")
            }

            if !literalInfo.prefix.isEmpty {
                segments.append(.text(literalInfo.prefix))
            }

            let rawBytes = literalInfo.count > 0 ? try await transport.readBytes(literalInfo.count) : Data()
            let decodedLiteral = String(data: rawBytes, encoding: .utf8)
                ?? String(data: rawBytes, encoding: .isoLatin1)
                ?? ""
            segments.append(.literal(decodedLiteral))

            currentLine = try await transport.readLine()
        }

        segments.append(.text(currentLine))
        return IMAPResponseLine(segments: segments)
    }

    /// Detects a trailing RFC 3501 literal size marker (`{123}` or `{123+}`) at the end of a line.
    private static func trailingLiteralCount(in line: String) -> (prefix: String, count: Int)? {
        guard line.hasSuffix("}"),
              let openBrace = line.lastIndex(of: "{") else {
            return nil
        }
        // RFC 3501 literal marker must either start the line or follow whitespace/delimiter.
        if openBrace > line.startIndex {
            let previous = line[line.index(before: openBrace)]
            guard previous == " " || previous == "(" else { return nil }
        }
        let insideStart = line.index(after: openBrace)
        var insideEnd = line.index(before: line.endIndex)
        // Support LITERAL+ `{N+}` just in case a server echoes it.
        if insideEnd > insideStart && line[line.index(before: insideEnd)] == "+" {
            insideEnd = line.index(before: insideEnd)
        }
        let digits = line[insideStart..<insideEnd]
        guard !digits.isEmpty,
              digits.allSatisfy({ $0.isASCII && $0.isNumber }),
              let count = Int(digits),
              count >= 0 else {
            return nil
        }
        return (String(line[..<openBrace]), count)
    }
}

/// Custom `NWProtocolFramer` that reads the plain IMAP greeting, runs `STARTTLS`,
/// and prepends `NWProtocolTLS` above itself before marking the connection ready.
private final class IMAPSTARTTLSFramer: NWProtocolFramerImplementation {
    static let label = "IMAPSTARTTLS"
    static let definition = NWProtocolFramer.Definition(implementation: IMAPSTARTTLSFramer.self)

    private static let maxLineBytes = 8192
    private static let maxUntaggedLines = 64

    private enum State {
        case awaitingGreeting
        case awaitingStartTLS(untaggedCount: Int)
        case passthrough
        case failed
    }

    private var state: State = .awaitingGreeting

    required init(framer: NWProtocolFramer.Instance) {}

    func start(framer: NWProtocolFramer.Instance) -> NWProtocolFramer.StartResult {
        .willMarkReady
    }

    func handleInput(framer: NWProtocolFramer.Instance) -> Int {
        while true {
            switch state {
            case .passthrough, .failed:
                return 0
            case .awaitingGreeting, .awaitingStartTLS:
                break
            }

            var parsedLine: String?
            var reachedEOF = false
            var lineTooLong = false
            var nextMinimumBytes = 1

            let didParse = framer.parseInput(
                minimumIncompleteLength: 1,
                maximumLength: Self.maxLineBytes
            ) { buffer, isComplete in
                guard let buffer else {
                    if isComplete { reachedEOF = true }
                    return 0
                }
                let bytes = UnsafeRawBufferPointer(buffer)
                if let newlineIndex = bytes.firstIndex(of: 0x0A) {
                    let lineData = Data(bytes[0..<newlineIndex])
                    parsedLine = String(data: lineData, encoding: .utf8)?
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\r")) ?? ""
                    return newlineIndex + 1
                }
                if isComplete {
                    reachedEOF = true
                    return 0
                }
                if bytes.count >= Self.maxLineBytes {
                    lineTooLong = true
                    return 0
                }
                nextMinimumBytes = bytes.count + 1
                return 0
            }

            if reachedEOF {
                fail(framer: framer, code: .ECONNRESET)
                return 0
            }
            if lineTooLong {
                fail(framer: framer, code: .EPROTO)
                return 0
            }
            guard didParse, let line = parsedLine else {
                return nextMinimumBytes
            }

            handleLine(line, framer: framer)
        }
    }

    func handleOutput(
        framer: NWProtocolFramer.Instance,
        message: NWProtocolFramer.Message,
        messageLength: Int,
        isComplete: Bool
    ) {
        try? framer.writeOutputNoCopy(length: messageLength)
    }

    func wakeup(framer: NWProtocolFramer.Instance) {}

    func stop(framer: NWProtocolFramer.Instance) -> Bool {
        true
    }

    func cleanup(framer: NWProtocolFramer.Instance) {}

    private func handleLine(_ line: String, framer: NWProtocolFramer.Instance) {
        switch state {
        case .awaitingGreeting:
            guard IMAPGreeting.parse(line) == .ok else {
                fail(framer: framer, code: .EBADMSG)
                return
            }
            state = .awaitingStartTLS(untaggedCount: 0)
            framer.writeOutput(data: Data("A0001 STARTTLS\r\n".utf8))

        case .awaitingStartTLS(let untaggedCount):
            if line.hasPrefix("* ") {
                guard untaggedCount < Self.maxUntaggedLines else {
                    fail(framer: framer, code: .EPROTO)
                    return
                }
                state = .awaitingStartTLS(untaggedCount: untaggedCount + 1)
                return
            }

            guard IMAPResponseStatus.parse(taggedLine: line, tag: "A0001") == .ok else {
                fail(framer: framer, code: .EPROTO)
                return
            }

            do {
                try framer.prependApplicationProtocol(options: NWProtocolTLS.Options())
                framer.passThroughInput()
                framer.passThroughOutput()
                state = .passthrough
                framer.markReady()
            } catch {
                fail(framer: framer, code: .EPROTO)
            }

        case .passthrough, .failed:
            break
        }
    }

    private func fail(framer: NWProtocolFramer.Instance, code: POSIXErrorCode) {
        state = .failed
        framer.markFailed(error: .posix(code))
    }
}

/// Helper for reading and writing IMAP lines over an `NWConnection`.
private actor IMAPStream: IMAPLineTransport {
    private static let maxLineBytes = 65_536

    private let connection: NWConnection
    private var buffer = Data()

    init(connection: NWConnection) {
        self.connection = connection
    }

    func readLine() async throws -> String {
        while true {
            if let newlineIndex = buffer.firstIndex(of: 0x0A) { // \n
                let lineData = buffer[buffer.startIndex..<newlineIndex]
                buffer.removeSubrange(buffer.startIndex...newlineIndex)
                return String(data: lineData, encoding: .utf8)?
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\r")) ?? ""
            }

            if buffer.count >= Self.maxLineBytes {
                throw IMAPError.connectionFailed("Server response line exceeded maximum length.")
            }

            let chunk = try await readChunk()
            if chunk.isEmpty {
                throw IMAPError.closedPrematurely
            }
            buffer.append(chunk)
        }
    }

    func readBytes(_ count: Int) async throws -> Data {
        guard count > 0 else { return Data() }
        guard count <= Self.maxLineBytes else {
            throw IMAPError.connectionFailed("IMAP literal exceeded maximum length.")
        }

        while buffer.count < count {
            let chunk = try await readChunk()
            if chunk.isEmpty {
                throw IMAPError.closedPrematurely
            }
            buffer.append(chunk)
        }

        let endIndex = buffer.index(buffer.startIndex, offsetBy: count)
        let result = Data(buffer[buffer.startIndex..<endIndex])
        buffer.removeSubrange(buffer.startIndex..<endIndex)
        return result
    }

    func writeLine(_ string: String) async throws {
        let payload = Data((string + "\r\n").utf8)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: payload, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            })
        }
    }

    private func readChunk() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: data ?? Data())
                }
            }
        }
    }
}
