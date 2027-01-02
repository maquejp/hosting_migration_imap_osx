//
//  IMAPClient.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import Foundation
import Network
import os

/// Errors that can occur during IMAP connection and authentication.
enum IMAPError: LocalizedError, Equatable, Sendable {
    case invalidHostOrPort
    case connectionFailed(String)
    case serverGreetingFailed(String)
    case startTLSError(String)
    case authenticationFailed(String)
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
        let email = credentials.email.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = credentials.password

        guard !email.isEmpty else {
            throw IMAPError.authenticationFailed("Email address is empty.")
        }

        let quotedEmail = try Self.quotedString(email)
        let quotedPassword = try Self.quotedString(password)
        let parameters = Self.makeParameters(for: securityMode)
        let connection = NWConnection(host: host, port: port, using: parameters)
        let securityMode = self.securityMode
        let hostDescription = self.hostDescription
        let timeoutInterval = self.timeoutInterval

        defer {
            connection.stateUpdateHandler = nil
            connection.cancel()
        }

        return try await withThrowingTaskGroup(of: String.self) { group in
            defer { group.cancelAll() }

            group.addTask {
                try await withTaskCancellationHandler {
                    try await Self.waitUntilReady(connection, securityMode: securityMode)
                    let stream = IMAPStream(connection: connection)
                    return try await Self.authenticate(
                        transport: stream,
                        securityMode: securityMode,
                        email: email,
                        quotedEmail: quotedEmail,
                        quotedPassword: quotedPassword,
                        hostDescription: hostDescription
                    )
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

    /// Reads lines until the completion response matching `tag` is received, skipping untagged lines.
    static func readTaggedResponse(
        from transport: any IMAPLineTransport,
        tag: String,
        maxUntaggedLines: Int = 64
    ) async throws -> String {
        let prefix = "\(tag) "
        for _ in 0...maxUntaggedLines {
            let line = try await transport.readLine()
            if line.hasPrefix(prefix) {
                return line
            }
            if !line.hasPrefix("* ") && !line.hasPrefix("+ ") {
                return line
            }
        }
        throw IMAPError.authenticationFailed("Too many untagged responses before \(tag) completion.")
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
