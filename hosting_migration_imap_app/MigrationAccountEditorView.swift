//
//  MigrationAccountEditorView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

/// Form for creating or editing a single migration account.
struct MigrationAccountEditorView: View {
    @State private var draft: MigrationAccount
    private let isNew: Bool
    private let onSave: (MigrationAccount) -> Void
    private let onCancel: () -> Void

    init(
        account: MigrationAccount?,
        onSave: @escaping (MigrationAccount) -> Void,
        onCancel: @escaping () -> Void
    ) {
        let initial = account ?? MigrationAccount()
        _draft = State(initialValue: initial)
        self.isNew = (account == nil)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private var canSave: Bool {
        draft.isReady
    }

    var body: some View {
        VStack(spacing: 0) {
            AppBannerView()

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(isNew ? "Add Migration Account" : "Edit Migration Account")
                        .font(.title3)
                        .fontWeight(.semibold)

                    ConnectionSectionView(
                        source: $draft.source,
                        destination: $draft.destination
                    )

                    Divider()

                    UserInfoSectionView(
                        sourceAccount: $draft.sourceAccount,
                        destinationAccount: $draft.destinationAccount
                    )
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            HStack {
                Button("Cancel") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Save") {
                    onSave(draft)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(24)
        }
        .frame(width: 1024, height: 768, alignment: .top)
    }
}
