//
//  AccountListView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import SwiftUI

/// Screen showing the configured migration accounts, storage location, and Proceed action.
struct AccountListView: View {
    let accounts: [MigrationAccount]
    let fileURL: URL
    let onAddAccount: () -> Void
    let onEditAccount: (MigrationAccount) -> Void
    let onDeleteAccount: (MigrationAccount) -> Void
    let onDeleteAccounts: (IndexSet) -> Void
    let onOpenParameters: () -> Void
    let onProceed: () -> Void

    /// The accounts with complete, valid configuration.
    private var readyAccounts: [MigrationAccount] {
        accounts.filter { $0.isReady }
    }

    var body: some View {
        VStack(spacing: 0) {
            AppBannerView()

            Divider()

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Migration Accounts")
                            .font(.headline)
                        Text("Add the accounts you want to migrate. Each account defines a source mailbox and a destination mailbox.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        Button(action: onOpenParameters) {
                            Label("Parameters", systemImage: "gear")
                        }
                        .help("Manage application parameters")

                        Button(action: onAddAccount) {
                            Label("Add account", systemImage: "plus")
                        }
                        .help("Add a migration account")
                    }
                }

                if accounts.isEmpty {
                    emptyStateView
                } else {
                    accountsList
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(footerStatusText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(fileURL.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help("Accounts file location: \(fileURL.path)")
                }

                Spacer()

                Button("Proceed", action: onProceed)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(readyAccounts.isEmpty)
            }
            .padding(24)
        }
    }

    private var accountsList: some View {
        List {
            ForEach(accounts) { account in
                AccountRowView(
                    account: account,
                    onEdit: { onEditAccount(account) },
                    onDelete: { onDeleteAccount(account) }
                )
                .contextMenu {
                    Button("Edit") { onEditAccount(account) }
                    Button("Delete", role: .destructive) { onDeleteAccount(account) }
                }
            }
            .onDelete(perform: onDeleteAccounts)
        }
        .listStyle(.inset)
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "tray")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No accounts yet")
                .font(.headline)
            Text("Click “Add account” to configure a source and destination mailbox to migrate.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action: onAddAccount) {
                Label("Add account", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footerStatusText: String {
        let count = accounts.count
        let ready = readyAccounts.count
        if count == 0 {
            return "No accounts configured."
        } else if ready == count {
            return "\(count) account\(count == 1 ? "" : "s") ready to migrate."
        } else {
            return "\(ready) of \(count) account\(count == 1 ? "" : "s") ready to migrate."
        }
    }
}
