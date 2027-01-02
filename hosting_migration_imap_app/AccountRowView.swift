//
//  AccountRowView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import SwiftUI

/// A single selectable row in the migration accounts list.
struct AccountRowView: View {
    let account: MigrationAccount
    let isSelected: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                .foregroundStyle(isSelected ? .primary : .secondary)
                .imageScale(.medium)
                .accessibilityHidden(true)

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

            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .imageScale(.medium)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Edit account")
            .accessibilityLabel("Edit account")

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
        .contentShape(Rectangle())
    }
}
