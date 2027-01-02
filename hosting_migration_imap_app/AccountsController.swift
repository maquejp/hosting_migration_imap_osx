//
//  AccountsController.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import Foundation
import Observation
import SwiftUI

/// Coordinates account persistence, selection, sandbox file access, and save-error reporting for the UI.
@MainActor
@Observable
final class AccountsController {
    let parameters: AppParametersStore
    private let store: MigrationAccountStore

    private(set) var saveErrorMessage: String?
    var selectedAccountID: UUID?

    var accounts: [MigrationAccount] { store.accounts }
    var fileURL: URL { store.fileURL }

    /// The accounts with complete, valid configuration.
    var readyAccounts: [MigrationAccount] {
        store.accounts.filter { $0.isReady }
    }

    /// The currently selected account, if it still exists in the list.
    var selectedAccount: MigrationAccount? {
        guard let selectedAccountID else { return nil }
        return store.accounts.first { $0.id == selectedAccountID }
    }

    /// The currently selected account when it is complete and ready to migrate.
    var selectedReadyAccount: MigrationAccount? {
        guard let account = selectedAccount, account.isReady else { return nil }
        return account
    }

    var isSaveErrorAlertPresented: Binding<Bool> {
        Binding(
            get: { self.saveErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    self.clearSaveError()
                }
            }
        )
    }

    convenience init() {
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

        self.init(parameters: parameters, store: store)
    }

    init(parameters: AppParametersStore, store: MigrationAccountStore) {
        self.parameters = parameters
        self.store = store
        reconcileSelection()
    }

    /// Reloads accounts when the effective accounts.json location changes.
    func syncAccountsFileURL() {
        store.setAccountsFileURL(parameters.effectiveAccountsFileURL)
        reconcileSelection()
    }

    func saveAccount(_ account: MigrationAccount) {
        if store.accounts.contains(where: { $0.id == account.id }) {
            store.update(account)
        } else {
            store.add(account)
        }
        reconcileSelection(preferring: account.id)
        captureSaveError()
    }

    func deleteAccount(_ account: MigrationAccount) {
        store.delete(account)
        reconcileSelection()
        captureSaveError()
    }

    func deleteAccounts(at offsets: IndexSet) {
        store.delete(at: offsets)
        reconcileSelection()
        captureSaveError()
    }

    func clearSaveError() {
        saveErrorMessage = nil
        store.clearLastSaveError()
    }

    /// Ensures the selection points to an existing account after loads or mutations.
    private func reconcileSelection(preferring preferredID: UUID? = nil) {
        if let preferredID, store.accounts.contains(where: { $0.id == preferredID }) {
            selectedAccountID = preferredID
            return
        }
        if let selectedAccountID, store.accounts.contains(where: { $0.id == selectedAccountID }) {
            return
        }
        selectedAccountID = store.accounts.first(where: \.isReady)?.id ?? store.accounts.first?.id
    }

    private func captureSaveError() {
        saveErrorMessage = store.lastSaveError
    }
}
