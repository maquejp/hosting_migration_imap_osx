//
//  ContentView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

/// Main screen showing the list of migration accounts to process.
struct ContentView: View {
    @State private var store = MigrationAccountStore()
    @State private var screen: Screen = .list
    @State private var editingAccount: MigrationAccount?

    private enum Screen {
        case list
        case editor
    }

    /// Whether there is at least one account ready to migrate.
    private var canProceed: Bool {
        store.accounts.contains(where: { $0.isReady })
    }

    var body: some View {
        Group {
            switch screen {
            case .list:
                accountListView
            case .editor:
                MigrationAccountEditorView(account: editingAccount) { saved in
                    if store.accounts.contains(where: { $0.id == saved.id }) {
                        store.update(saved)
                    } else {
                        store.add(saved)
                    }
                    screen = .list
                    editingAccount = nil
                } onCancel: {
                    screen = .list
                    editingAccount = nil
                }
            }
        }
        .frame(width: 1024, height: 768, alignment: .top)
    }

    private var accountListView: some View {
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

                    Button {
                        editingAccount = nil
                        screen = .editor
                    } label: {
                        Label("Add account", systemImage: "plus")
                    }
                    .help("Add a migration account")
                }

                if store.accounts.isEmpty {
                    emptyStateView
                } else {
                    accountsList
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            HStack {
                Text(footerStatusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Proceed") {
                    // TODO: Start the migration for configured accounts.
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canProceed)
            }
            .padding(24)
        }
    }

    private var accountsList: some View {
        List {
            ForEach(store.accounts) { account in
                AccountRowView(
                    account: account,
                    onEdit: {
                        editingAccount = account
                        screen = .editor
                    },
                    onDelete: {
                        store.delete(account)
                    }
                )
                .contextMenu {
                    Button("Edit") {
                        editingAccount = account
                        screen = .editor
                    }
                    Button("Delete", role: .destructive) {
                        store.delete(account)
                    }
                }
            }
            .onDelete(perform: store.delete)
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
            Button {
                editingAccount = nil
                screen = .editor
            } label: {
                Label("Add account", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footerStatusText: String {
        let count = store.accounts.count
        let ready = store.accounts.filter { $0.isReady }.count
        if count == 0 {
            return "No accounts configured."
        } else if ready == count {
            return "\(count) account\(count == 1 ? "" : "s") ready to migrate."
        } else {
            return "\(ready) of \(count) account\(count == 1 ? "" : "s") ready to migrate."
        }
    }
}

/// A single row in the migration accounts list.
private struct AccountRowView: View {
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

#Preview {
    ContentView()
}
