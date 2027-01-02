//
//  ContentView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

/// Main screen showing the list of migration accounts to process.
struct ContentView: View {
    @State private var parameters: AppParametersStore
    @State private var store: MigrationAccountStore
    @State private var screen: Screen = .list
    @State private var editingAccount: MigrationAccount?
    @State private var showProceedConfirmation = false
    @State private var saveErrorMessage: String?

    private enum Screen {
        case list
        case editor
        case steps
        case parameters
    }

    init() {
        let parameters = AppParametersStore()
        let initialFileURL = parameters.startupAccountsFileURL()
        parameters.prepareFileAccess(at: initialFileURL)

        let store = MigrationAccountStore(fileURL: initialFileURL)
        store.onPrepareAccess = { url in
            parameters.prepareFileAccess(at: url)
        }
        store.onSavePermissionDenied = { url, accounts in
            try parameters.requestSaveAccess(for: accounts, suggestedURL: url)
        }

        _parameters = State(initialValue: parameters)
        _store = State(initialValue: store)
    }

    private var isSaveErrorAlertPresented: Binding<Bool> {
        Binding(
            get: { saveErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    saveErrorMessage = nil
                    store.clearLastSaveError()
                }
            }
        )
    }

    private func saveAccount(_ account: MigrationAccount) {
        if store.accounts.contains(where: { $0.id == account.id }) {
            store.update(account)
        } else {
            store.add(account)
        }
        saveErrorMessage = store.lastSaveError
        screen = .list
        editingAccount = nil
    }

    private func deleteAccount(_ account: MigrationAccount) {
        store.delete(account)
        saveErrorMessage = store.lastSaveError
    }

    private func deleteAccounts(at offsets: IndexSet) {
        store.delete(at: offsets)
        saveErrorMessage = store.lastSaveError
    }

    /// The accounts with complete, valid configuration.
    private var readyAccounts: [MigrationAccount] {
        store.accounts.filter { $0.isReady }
    }

    /// Whether there is at least one account ready to migrate.
    private var canProceed: Bool {
        !readyAccounts.isEmpty
    }

    var body: some View {
        Group {
            switch screen {
            case .list:
                accountListView
            case .editor:
                MigrationAccountEditorView(account: editingAccount) { saved in
                    saveAccount(saved)
                } onCancel: {
                    screen = .list
                    editingAccount = nil
                }
            case .steps:
                MigrationStepsView(accounts: readyAccounts) {
                    screen = .list
                }
            case .parameters:
                AppParametersView(parameters: parameters) {
                    screen = .list
                }
            }
        }
        .frame(width: 1024, height: 768, alignment: .top)
        .onChange(of: parameters.effectiveAccountsFileURL) { _, newURL in
            store.setAccountsFileURL(newURL)
        }
        .alert("Accounts Not Saved", isPresented: isSaveErrorAlertPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("\(saveErrorMessage ?? "")\n\nYour changes are only kept in memory until they can be saved to disk.")
        }
        .alert("Start Migration?", isPresented: $showProceedConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Continue") {
                screen = .steps
            }
        } message: {
            Text("Do you want to continue with \(readyAccounts.count) ready account\(readyAccounts.count == 1 ? "" : "s")? The migration steps will be shown next.")
        }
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

                    HStack(spacing: 8) {
                        Button {
                            screen = .parameters
                        } label: {
                            Label("Parameters", systemImage: "gear")
                        }
                        .help("Manage application parameters")

                        Button {
                            editingAccount = nil
                            screen = .editor
                        } label: {
                            Label("Add account", systemImage: "plus")
                        }
                        .help("Add a migration account")
                    }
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(footerStatusText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(store.fileURL.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help("Accounts file location: \(store.fileURL.path)")
                }

                Spacer()

                Button("Proceed") {
                    showProceedConfirmation = true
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
                        deleteAccount(account)
                    }
                )
                .contextMenu {
                    Button("Edit") {
                        editingAccount = account
                        screen = .editor
                    }
                    Button("Delete", role: .destructive) {
                        deleteAccount(account)
                    }
                }
            }
            .onDelete(perform: deleteAccounts)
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
