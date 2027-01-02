//
//  AccountsController.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import Foundation
import Observation
import SwiftUI

/// Coordinates account persistence, sandbox file access, and save-error reporting for the UI.
@MainActor
@Observable
final class AccountsController {
    let parameters: AppParametersStore
    private let store: MigrationAccountStore

    private(set) var saveErrorMessage: String?

    var accounts: [MigrationAccount] { store.accounts }
    var fileURL: URL { store.fileURL }

    /// The accounts with complete, valid configuration.
    var readyAccounts: [MigrationAccount] {
        store.accounts.filter { $0.isReady }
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

        self.parameters = parameters
        self.store = store
    }

    /// Reloads accounts when the effective accounts.json location changes.
    func syncAccountsFileURL() {
        store.setAccountsFileURL(parameters.effectiveAccountsFileURL)
    }

    func saveAccount(_ account: MigrationAccount) {
        if store.accounts.contains(where: { $0.id == account.id }) {
            store.update(account)
        } else {
            store.add(account)
        }
        captureSaveError()
    }

    func deleteAccount(_ account: MigrationAccount) {
        store.delete(account)
        captureSaveError()
    }

    func deleteAccounts(at offsets: IndexSet) {
        store.delete(at: offsets)
        captureSaveError()
    }

    func clearSaveError() {
        saveErrorMessage = nil
        store.clearLastSaveError()
    }

    private func captureSaveError() {
        saveErrorMessage = store.lastSaveError
    }
}
