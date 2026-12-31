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

    private var showHostError: Bool {
        let trimmedHost = connection.host.trimmingCharacters(in: .whitespacesAndNewlines)
        return hasEditedHost && !trimmedHost.isEmpty && !HostValidator.isValidHost(trimmedHost)
    }

    var body: some View {
        GroupBox {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Host")
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)

                    VStack(alignment: .leading, spacing: 4) {
                        TextField(hostPlaceholder, text: $connection.host)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: connection.host) { _, _ in
                                // Validate while typing as soon as the user starts entering a value.
                                hasEditedHost = true
                            }
                            .onSubmit {
                                // Also mark as validated when the user commits the field.
                                hasEditedHost = true
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(showHostError ? Color.red : .clear, lineWidth: 2)
                            }

                        if showHostError {
                            Label("Enter a valid domain name or IP address.", systemImage: "exclamationmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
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
