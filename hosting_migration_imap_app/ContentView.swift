//
//  ContentView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

struct ContentView: View {
    @State private var source = ServerConnection()
    @State private var destination = ServerConnection()
    @State private var sourceAccount = AccountCredentials()
    @State private var destinationAccount = AccountCredentials()

    /// Whether all required fields are valid and ready to proceed.
    private var canProceed: Bool {
        HostValidator.isValidHost(source.host)
            && HostValidator.isValidHost(destination.host)
            && EmailValidator.isValidEmail(sourceAccount.email)
            && EmailValidator.isValidEmail(destinationAccount.email)
            && !sourceAccount.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !destinationAccount.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            AppBannerView()
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ConnectionSectionView(
                        source: $source,
                        destination: $destination
                    )

                    Divider()

                    UserInfoSectionView(
                        sourceAccount: $sourceAccount,
                        destinationAccount: $destinationAccount
                    )
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            HStack {
                Spacer()
                Button("Proceed") {
                    // TODO: Start the migration.
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canProceed)
            }
            .padding(24)
        }
        .frame(width: 1024, height: 768, alignment: .top)
    }

    /// Convenience facade delegating host validation to HostValidator.
    static func isValidHost(_ value: String) -> Bool {
        HostValidator.isValidHost(value)
    }
}

#Preview {
    ContentView()
}
