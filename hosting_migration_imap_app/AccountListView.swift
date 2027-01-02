//
//  AccountListView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import SwiftUI

/// Screen showing the configured migration accounts, single-account selection, storage location, and Proceed action.
struct AccountListView: View {
    let accounts: [MigrationAccount]
    @Binding var selectedAccountID: UUID?
    let fileURL: URL
    let onAddAccount: () -> Void
    let onEditAccount: (MigrationAccount) -> Void
    let onDeleteAccount: (MigrationAccount) -> Void
    let onDeleteAccounts: (IndexSet) -> Void
    let onOpenParameters: () -> Void
    let onProceed: () -> Void

    /// The currently selected account, if any.
    private var selectedAccount: MigrationAccount? {
        guard let selectedAccountID else { return nil }
        return accounts.first { $0.id == selectedAccountID }
    }

    /// The currently selected account when it has complete, valid configuration.
    private var selectedReadyAccount: MigrationAccount? {
        guard let account = selectedAccount, account.isReady else { return nil }
        return account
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
                        Text("Select the account you want to migrate. Accounts are processed one at a time.")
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
                    .disabled(selectedReadyAccount == nil)
                    .help(proceedHelpText)
            }
            .padding(24)
        }
    }

    private var accountsList: some View {
        List(selection: $selectedAccountID) {
            ForEach(accounts) { account in
                AccountRowView(
                    account: account,
                    isSelected: account.id == selectedAccountID,
                    onEdit: { onEditAccount(account) },
                    onDelete: { onDeleteAccount(account) }
                )
                .tag(account.id)
            }
            .onDelete(perform: onDeleteAccounts)
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let id = ids.first, let account = accounts.first(where: { $0.id == id }) {
                Button("Edit") { onEditAccount(account) }
                Button("Delete", role: .destructive) { onDeleteAccount(account) }
            } else {
                Button("Add account", action: onAddAccount)
            }
        } primaryAction: { ids in
            if let id = ids.first, let account = accounts.first(where: { $0.id == id }) {
                onEditAccount(account)
            }
        }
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
        if accounts.isEmpty {
            return "No accounts configured."
        }
        guard let selectedAccount else {
            return "Select an account to migrate (\(accounts.count) configured)."
        }
        if selectedAccount.isReady {
            return "Selected: \(selectedAccount.displayName) — ready to migrate."
        }
        return "Selected: \(selectedAccount.displayName) — incomplete configuration."
    }

    private var proceedHelpText: String {
        if let selectedReadyAccount {
            return "Start migration steps for \(selectedReadyAccount.displayName)"
        }
        if selectedAccount != nil {
            return "Complete the selected account configuration before proceeding"
        }
        return "Select a ready account to proceed"
    }
}
