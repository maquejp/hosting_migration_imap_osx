//
//  HostValidator.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import Foundation
import Network

/// Validates whether user-entered text is a usable IP address or hostname.
enum HostValidator {
    static func isValidHost(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return isValidIPAddress(trimmed) || isValidHostname(trimmed)
    }

    private static func isValidHostname(_ value: String) -> Bool {
        // Allow localhost, or fully qualified domain names (at least one dot and an alphabetic TLD).
        // Bare words like "zzz" or invalid labels (leading/trailing hyphen, underscores, digits-only TLD) are rejected.
        if value.lowercased() == "localhost" {
            return true
        }

        let pattern = #"^(?=.{1,253}\.?$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}\.?$"#
        return value.range(of: pattern, options: .regularExpression) != nil
    }

    private static func isValidIPAddress(_ value: String) -> Bool {
        // Support bracketed IPv6 literals such as "[2001:db8::1]".
        var address = value
        if address.hasPrefix("[") && address.hasSuffix("]") {
            address = String(address.dropFirst().dropLast())
        }

        if let ipv4 = IPv4Address(address) {
            return ipv4.debugDescription == address
        }
        return IPv6Address(address) != nil
    }
}
