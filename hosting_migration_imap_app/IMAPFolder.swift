//
//  IMAPFolder.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import Foundation

/// A single mailbox returned by IMAP `LIST` with optional `STATUS (MESSAGES)` count.
struct IMAPFolder: Equatable, Hashable, Sendable {
    /// Raw mailbox name exactly as returned by the server (used when issuing `STATUS`).
    let rawName: String
    /// Hierarchy delimiter reported by `LIST` (e.g. `"/"`, `"."`), or `nil` for `NIL`.
    let delimiter: String?
    /// Lowercased mailbox flags/attributes (e.g. `\\noselect`, `\\haschildren`, `\\sent`).
    let attributes: Set<String>
    /// Message count from `STATUS <mailbox> (MESSAGES)`, or `nil` when non-selectable or unavailable.
    var messageCount: Int?
    /// Error description if `STATUS` failed for this mailbox.
    var statusError: String?

    init(
        rawName: String,
        delimiter: String?,
        attributes: Set<String> = [],
        messageCount: Int? = nil,
        statusError: String? = nil
    ) {
        self.rawName = rawName
        self.delimiter = delimiter
        self.attributes = Set(attributes.map { $0.lowercased() })
        self.messageCount = messageCount
        self.statusError = statusError
    }

    /// Whether the mailbox can be selected and queried with `STATUS`.
    var isSelectable: Bool {
        !attributes.contains("\\noselect") && !attributes.contains("\\nonexistent")
    }

    /// Decoded hierarchy components split using the server's reported delimiter.
    var pathComponents: [String] {
        let rawSegments: [String]
        if let delimiter, !delimiter.isEmpty {
            let parts = rawName.components(separatedBy: delimiter).filter { !$0.isEmpty }
            rawSegments = parts.isEmpty ? [rawName] : parts
        } else {
            rawSegments = [rawName]
        }
        return rawSegments.map { IMAPModifiedUTF7.decode($0) }
    }

    /// Canonicalized hierarchy components used to align folders across servers.
    /// Per RFC 3501, `INBOX` is case-insensitive.
    var normalizedPathComponents: [String] {
        var components = pathComponents
        if let first = components.first, first.caseInsensitiveCompare("INBOX") == .orderedSame {
            components[0] = "INBOX"
        }
        return components
    }

    /// Leaf display name of this mailbox.
    var leafName: String {
        pathComponents.last ?? IMAPModifiedUTF7.decode(rawName)
    }

    /// Full decoded display path joined with the server's delimiter (or `"/"`).
    var displayPath: String {
        let separator = (delimiter?.isEmpty == false) ? (delimiter ?? "/") : "/"
        return pathComponents.joined(separator: separator)
    }
}

/// Decodes RFC 3501 §5.1.3 Modified UTF-7 mailbox names into Unicode strings.
enum IMAPModifiedUTF7 {
    static func decode(_ input: String) -> String {
        guard input.contains("&") else { return input }

        var result = ""
        result.reserveCapacity(input.count)
        var index = input.startIndex

        while index < input.endIndex {
            let ch = input[index]
            if ch != "&" {
                result.append(ch)
                index = input.index(after: index)
                continue
            }

            let afterAmpersand = input.index(after: index)
            guard let dashIndex = input[afterAmpersand...].firstIndex(of: "-") else {
                // Unterminated shift sequence: keep remaining text literally.
                result.append(contentsOf: input[index...])
                break
            }

            if dashIndex == afterAmpersand {
                // `&-` represents a literal ampersand.
                result.append("&")
            } else {
                let encodedSlice = String(input[afterAmpersand..<dashIndex])
                if let decoded = decodeModifiedBase64UTF16BE(encodedSlice) {
                    result.append(decoded)
                } else {
                    // Preserve original sequence on malformed mUTF-7.
                    result.append(contentsOf: input[index...dashIndex])
                }
            }

            index = input.index(after: dashIndex)
        }

        return result
    }

    private static func decodeModifiedBase64UTF16BE(_ encoded: String) -> String? {
        // Modified UTF-7 replaces `/` with `,` and omits `=` padding.
        guard !encoded.contains("/") && !encoded.contains("=") else { return nil }
        var standardBase64 = encoded.replacingOccurrences(of: ",", with: "/")
        let remainder = standardBase64.count % 4
        if remainder == 1 {
            return nil
        }
        if remainder > 0 {
            standardBase64.append(String(repeating: "=", count: 4 - remainder))
        }
        guard let data = Data(base64Encoded: standardBase64), data.count % 2 == 0 else {
            return nil
        }
        return String(data: data, encoding: .utf16BigEndian)
    }
}

/// Segment of a logical IMAP response line, distinguishing normal protocol text from `{N}` literal payloads.
enum IMAPResponseSegment: Equatable, Sendable {
    case text(String)
    case literal(String)
}

/// A complete logical IMAP response, with any synchronizing `{N}` literals already resolved.
struct IMAPResponseLine: Equatable, Sendable {
    let segments: [IMAPResponseSegment]

    init(segments: [IMAPResponseSegment]) {
        self.segments = segments
    }

    init(_ text: String) {
        self.segments = [.text(text)]
    }

    /// Plain text view of the first segment (useful for tag and prefix inspection).
    var leadingText: String {
        if case .text(let value) = segments.first {
            return value
        }
        return ""
    }

    /// Combined human-readable representation for diagnostics and error messages.
    var rawSummary: String {
        segments.map { segment in
            switch segment {
            case .text(let text): return text
            case .literal(let literal): return "\"\(literal)\""
            }
        }.joined()
    }
}

/// Parses RFC 3501 `* LIST (<attributes>) <delimiter> <mailbox>` responses.
enum IMAPListParser {
    static func parse(_ line: IMAPResponseLine) -> IMAPFolder? {
        var scanner = IMAPTokenScanner(segments: line.segments)

        guard scanner.consumeWord("*"),
              scanner.consumeWord("LIST", caseInsensitive: true),
              let attributes = scanner.readParenthesizedTokens(),
              let delimiterResult = scanner.readNString(),
              let mailboxName = scanner.readMailboxName(),
              !mailboxName.isEmpty else {
            return nil
        }

        return IMAPFolder(
            rawName: mailboxName,
            delimiter: delimiterResult,
            attributes: Set(attributes)
        )
    }

    static func parse(_ rawLine: String) -> IMAPFolder? {
        parse(IMAPResponseLine(rawLine))
    }
}

/// Parses RFC 3501 `* STATUS <mailbox> (MESSAGES <count> ...)` responses.
enum IMAPStatusParser {
    struct ParsedStatus: Equatable, Sendable {
        let mailboxName: String
        let messagesCount: Int?
    }

    static func parse(_ line: IMAPResponseLine) -> ParsedStatus? {
        var scanner = IMAPTokenScanner(segments: line.segments)

        guard scanner.consumeWord("*"),
              scanner.consumeWord("STATUS", caseInsensitive: true),
              let mailboxName = scanner.readStatusMailboxName(),
              let items = scanner.readParenthesizedTokens() else {
            return nil
        }

        var messagesCount: Int?
        var idx = 0
        while idx + 1 < items.count {
            if items[idx].caseInsensitiveCompare("MESSAGES") == .orderedSame,
               let parsed = Int(items[idx + 1]),
               parsed >= 0 {
                messagesCount = parsed
                break
            }
            idx += 2
        }

        return ParsedStatus(mailboxName: mailboxName, messagesCount: messagesCount)
    }

    static func parse(_ rawLine: String) -> ParsedStatus? {
        parse(IMAPResponseLine(rawLine))
    }
}

/// Lightweight scanner over `IMAPResponseSegment`s supporting quoted strings, literals, `NIL`, and lists.
private struct IMAPTokenScanner {
    private let segments: [IMAPResponseSegment]
    private var segmentIndex = 0
    private var textOffset: String.Index?

    init(segments: [IMAPResponseSegment]) {
        self.segments = segments
        syncOffset()
    }

    private mutating func syncOffset() {
        while segmentIndex < segments.count {
            switch segments[segmentIndex] {
            case .text(let value):
                if value.isEmpty {
                    segmentIndex += 1
                    continue
                }
                textOffset = value.startIndex
                return
            case .literal:
                textOffset = nil
                return
            }
        }
        textOffset = nil
    }

    private var isAtEnd: Bool {
        segmentIndex >= segments.count
    }

    private mutating func skipSpaces() {
        while segmentIndex < segments.count {
            guard case .text(let value) = segments[segmentIndex],
                  var idx = textOffset else {
                return
            }
            while idx < value.endIndex && value[idx] == " " {
                idx = value.index(after: idx)
            }
            if idx == value.endIndex {
                segmentIndex += 1
                syncOffset()
            } else {
                textOffset = idx
                return
            }
        }
    }

    mutating func consumeWord(_ expected: String, caseInsensitive: Bool = false) -> Bool {
        skipSpaces()
        guard case .text(let value) = currentSegment,
              let start = textOffset else {
            return false
        }

        var end = start
        while end < value.endIndex && value[end] != " " {
            end = value.index(after: end)
        }
        let token = String(value[start..<end])
        let matches = caseInsensitive
            ? token.caseInsensitiveCompare(expected) == .orderedSame
            : token == expected
        guard matches else { return false }

        advanceText(to: end, in: value)
        return true
    }

    mutating func readParenthesizedTokens() -> [String]? {
        skipSpaces()
        guard case .text(let value) = currentSegment,
              let start = textOffset,
              value[start] == "(" else {
            return nil
        }

        var idx = value.index(after: start)
        var tokens: [String] = []

        while idx < value.endIndex {
            while idx < value.endIndex && value[idx] == " " {
                idx = value.index(after: idx)
            }
            guard idx < value.endIndex else { return nil }
            if value[idx] == ")" {
                advanceText(to: value.index(after: idx), in: value)
                return tokens
            }

            if value[idx] == "\"" {
                guard let (quoted, nextIdx) = parseQuotedString(in: value, from: idx) else {
                    return nil
                }
                tokens.append(quoted)
                idx = nextIdx
            } else {
                let tokenStart = idx
                while idx < value.endIndex && value[idx] != " " && value[idx] != ")" {
                    idx = value.index(after: idx)
                }
                tokens.append(String(value[tokenStart..<idx]))
            }
        }

        return nil
    }

    /// Reads an RFC 3501 `nstring`: `NIL` -> `.some(nil)`, quoted/literal string -> `.some(value)`, invalid -> `nil`.
    mutating func readNString() -> String?? {
        skipSpaces()
        guard let segment = currentSegment else { return nil }

        switch segment {
        case .literal(let literalValue):
            segmentIndex += 1
            syncOffset()
            return .some(literalValue)

        case .text(let value):
            guard let start = textOffset else { return nil }
            if value[start] == "\"" {
                guard let (quoted, nextIdx) = parseQuotedString(in: value, from: start) else {
                    return nil
                }
                advanceText(to: nextIdx, in: value)
                return .some(quoted)
            }

            var end = start
            while end < value.endIndex && value[end] != " " {
                end = value.index(after: end)
            }
            let word = String(value[start..<end])
            guard word.caseInsensitiveCompare("NIL") == .orderedSame else {
                return nil
            }
            advanceText(to: end, in: value)
            return .some(nil)
        }
    }

    /// Reads the trailing mailbox name in a `LIST` response (literal, quoted string, or unquoted name).
    mutating func readMailboxName() -> String? {
        skipSpaces()
        guard let segment = currentSegment else { return nil }

        switch segment {
        case .literal(let literalValue):
            segmentIndex += 1
            syncOffset()
            return literalValue

        case .text(let value):
            guard let start = textOffset else { return nil }
            if value[start] == "\"" {
                guard let (quoted, nextIdx) = parseQuotedString(in: value, from: start) else {
                    return nil
                }
                advanceText(to: nextIdx, in: value)
                return quoted
            }
            let remaining = String(value[start...]).trimmingCharacters(in: .whitespaces)
            advanceText(to: value.endIndex, in: value)
            return remaining.isEmpty ? nil : remaining
        }
    }

    /// Reads the mailbox name before the `(...)` status-att-list in a `STATUS` response.
    mutating func readStatusMailboxName() -> String? {
        skipSpaces()
        guard let segment = currentSegment else { return nil }

        switch segment {
        case .literal(let literalValue):
            segmentIndex += 1
            syncOffset()
            return literalValue

        case .text(let value):
            guard let start = textOffset else { return nil }
            if value[start] == "\"" {
                guard let (quoted, nextIdx) = parseQuotedString(in: value, from: start) else {
                    return nil
                }
                advanceText(to: nextIdx, in: value)
                return quoted
            }

            // Unquoted mailbox name ends before the last `(` on the line (handles both atoms and legacy unquoted spaces).
            guard let openParen = value[start...].lastIndex(of: "(") else {
                return nil
            }
            let rawName = String(value[start..<openParen]).trimmingCharacters(in: .whitespaces)
            guard !rawName.isEmpty else { return nil }
            advanceText(to: openParen, in: value)
            return rawName
        }
    }

    private var currentSegment: IMAPResponseSegment? {
        guard !isAtEnd else { return nil }
        return segments[segmentIndex]
    }

    private mutating func advanceText(to nextIndex: String.Index, in value: String) {
        if nextIndex >= value.endIndex {
            segmentIndex += 1
            syncOffset()
        } else {
            textOffset = nextIndex
        }
    }

    private func parseQuotedString(in value: String, from openingQuote: String.Index) -> (String, String.Index)? {
        var idx = value.index(after: openingQuote)
        var result = ""

        while idx < value.endIndex {
            let ch = value[idx]
            if ch == "\\" {
                let escapedIndex = value.index(after: idx)
                guard escapedIndex < value.endIndex else { return nil }
                result.append(value[escapedIndex])
                idx = value.index(after: escapedIndex)
            } else if ch == "\"" {
                return (result, value.index(after: idx))
            } else {
                result.append(ch)
                idx = value.index(after: idx)
            }
        }

        return nil
    }
}
