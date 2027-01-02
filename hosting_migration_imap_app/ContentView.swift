//
//  ContentView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

/// Root view coordinating navigation between the accounts, editor, steps, folder comparison, and parameters screens.
struct ContentView: View {
    @State private var accounts = AccountsController()
    @State private var screen: Screen = .list
    @State private var pendingProceedAccount: MigrationAccount?

    private enum Screen {
        case list
        case editor(MigrationAccount?)
        case steps(MigrationAccount)
        case comparison(MigrationAccount)
        case parameters
    }

    private var isProceedConfirmationPresented: Binding<Bool> {
        Binding(
            get: { pendingProceedAccount != nil },
            set: { isPresented in
                if !isPresented {
                    pendingProceedAccount = nil
                }
            }
        )
    }

    var body: some View {
        Group {
            switch screen {
            case .list:
                AccountListView(
                    accounts: accounts.accounts,
                    selectedAccountID: $accounts.selectedAccountID,
                    fileURL: accounts.fileURL,
                    onAddAccount: { openEditor() },
                    onEditAccount: openEditor,
                    onDeleteAccount: accounts.deleteAccount,
                    onDeleteAccounts: accounts.deleteAccounts,
                    onOpenParameters: { screen = .parameters },
                    onProceed: {
                        pendingProceedAccount = accounts.selectedReadyAccount
                    }
                )
            case .editor(let editingAccount):
                MigrationAccountEditorView(account: editingAccount) { saved in
                    accounts.saveAccount(saved)
                    showList()
                } onCancel: {
                    showList()
                }
            case .steps(let account):
                MigrationStepsView(
                    account: account,
                    onBack: { showList() },
                    onCompareFolders: {
                        screen = .comparison(account)
                    }
                )
            case .comparison(let account):
                FolderComparisonView(
                    account: account,
                    onBackToAccounts: { showList() }
                )
            case .parameters:
                AppParametersView(parameters: accounts.parameters) {
                    showList()
                }
            }
        }
        .appWindowFrame()
        .onChange(of: accounts.parameters.effectiveAccountsFileURL) { _, _ in
            accounts.syncAccountsFileURL()
        }
        .alert("Accounts Not Saved", isPresented: accounts.isSaveErrorAlertPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("\(accounts.saveErrorMessage ?? "")\n\nYour changes are only kept in memory until they can be saved to disk.")
        }
        .alert(
            "Start Migration?",
            isPresented: isProceedConfirmationPresented,
            presenting: pendingProceedAccount
        ) { account in
            Button("Cancel", role: .cancel) {}
            Button("Validate") {
                screen = .steps(account)
            }
        } message: { account in
            Text("Do you want to continue with \(account.displayName) (→ \(account.destinationSummary))? The connectivity check will run next.")
        }
    }

    private func openEditor(for account: MigrationAccount? = nil) {
        screen = .editor(account)
    }

    private func showList() {
        pendingProceedAccount = nil
        screen = .list
    }
}

#Preview {
    ContentView()
}
