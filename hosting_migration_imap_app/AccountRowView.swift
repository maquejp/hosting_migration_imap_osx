//
//  AccountRowView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import SwiftUI

/// A single row in the migration accounts list.
struct AccountRowView: View {
    let account: MigrationAccount
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onEdit) {
                HStack(spacing: 12) {
                    Image(systemName: account.isReady ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(account.isReady ? .green : .orange)
                        .imageScale(.large)
                        .help(account.isReady ? "Ready to migrate" : "Incomplete configuration")

                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.displayName)
                            .font(.body)
                            .fontWeight(.medium)
                        Text("→ \(account.destinationSummary)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !account.isReady {
                        Text("Incomplete")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .imageScale(.medium)
                    .foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
            .tint(.red)
            .help("Delete account")
            .accessibilityLabel("Delete account")
        }
        .padding(.vertical, 4)
    }
}
