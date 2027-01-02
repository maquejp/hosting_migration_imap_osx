//
//  ServerConnection.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import Foundation

/// Host and port settings for a single mail server.
struct ServerConnection: Codable, Equatable {
    var host: String = ""
    var port: String = PortOption.imaps.value

    /// Whether the host is valid and the port is one of the offered connection options.
    var isValid: Bool {
        HostValidator.isValidHost(host) && PortOption.all.contains { $0.value == port }
    }
}

/// A port choice offered in the server port picker.
struct PortOption: Hashable, Identifiable {
    let value: String
    let label: String

    var id: String { value }

    static let imaps = PortOption(value: "993", label: "993 — IMAPS (IMAP over SSL/TLS)")

    static let all: [PortOption] = [
        PortOption(value: "143", label: "143 — IMAP (plain / STARTTLS)"),
        imaps,
        PortOption(value: "465", label: "465 — SMTPS (SMTP over SSL/TLS)"),
        PortOption(value: "587", label: "587 — SMTP (submission / STARTTLS)"),
        PortOption(value: "25", label: "25 — SMTP (standard)")
    ]
}
