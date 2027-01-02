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
    @State private var editingAccount: MigrationAccount?
    @State private var comparisonAccounts: [MigrationAccount] = []
    @State private var showProceedConfirmation = false

    private enum Screen {
        case list
        case editor
        case steps
        case comparison
        case parameters
    }

    private var readyAccounts: [MigrationAccount] {
        accounts.readyAccounts
    }

    var body: some View {
        Group {
            switch screen {
            case .list:
                AccountListView(
                    accounts: accounts.accounts,
                    fileURL: accounts.fileURL,
                    onAddAccount: { openEditor() },
                    onEditAccount: openEditor,
                    onDeleteAccount: accounts.deleteAccount,
                    onDeleteAccounts: accounts.deleteAccounts,
                    onOpenParameters: { screen = .parameters },
                    onProceed: { showProceedConfirmation = true }
                )
            case .editor:
                MigrationAccountEditorView(account: editingAccount) { saved in
                    accounts.saveAccount(saved)
                    showList()
                } onCancel: {
                    showList()
                }
            case .steps:
                MigrationStepsView(
                    accounts: readyAccounts,
                    onBack: { showList() },
                    onCompareFolders: { authenticated in
                        comparisonAccounts = authenticated
                        screen = .comparison
                    }
                )
            case .comparison:
                FolderComparisonView(
                    accounts: comparisonAccounts,
                    onBackToSteps: { screen = .steps },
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
        .alert("Start Migration?", isPresented: $showProceedConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Continue") {
                screen = .steps
            }
        } message: {
            Text("Do you want to continue with \(readyAccounts.count) ready account\(readyAccounts.count == 1 ? "" : "s")? The migration steps will be shown next.")
        }
    }

    private func openEditor(for account: MigrationAccount? = nil) {
        editingAccount = account
        screen = .editor
    }

    private func showList() {
        editingAccount = nil
        comparisonAccounts = []
        screen = .list
    }
}

#Preview {
    ContentView()
}
