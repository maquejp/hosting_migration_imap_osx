//
//  ServerCardView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

/// Reusable host and port editor for one server, with inline host validation.
struct ServerCardView: View {
    let title: String
    let systemImage: String
    let hostPlaceholder: String

    @Binding var connection: ServerConnection
    @State private var hasEditedHost = false

    private var hostErrorMessage: String? {
        let trimmedHost = connection.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hasEditedHost, !trimmedHost.isEmpty, !HostValidator.isValidHost(trimmedHost) else { return nil }
        return "Enter a valid domain name or IP address."
    }

    var body: some View {
        GroupBox {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Host")
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)

                    ValidatedTextField(
                        placeholder: hostPlaceholder,
                        text: $connection.host,
                        errorMessage: hostErrorMessage,
                        onEdit: { hasEditedHost = true }
                    )
                }

                GridRow {
                    Text("Port")
                        .foregroundStyle(.secondary)

                    Picker("Port", selection: $connection.port) {
                        ForEach(PortOption.all) { option in
                            Text(option.label).tag(option.value)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 260)
                }
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline)
                .fontWeight(.medium)
        }
        .frame(maxWidth: .infinity)
    }
}
