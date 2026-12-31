//
//  UserInfoSectionView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

/// Side-by-side account credentials for the source and destination mailboxes.
struct UserInfoSectionView: View {
    @Binding var sourceAccount: AccountCredentials
    @Binding var destinationAccount: AccountCredentials

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("User Information")
                .font(.headline)

            Text("Enter the email address and password for the source and destination accounts.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 16) {
                AccountCardView(
                    title: "Source Account",
                    systemImage: "person.crop.circle",
                    account: $sourceAccount
                )

                AccountCardView(
                    title: "Destination Account",
                    systemImage: "person.crop.circle",
                    account: $destinationAccount
                )
            }
        }
    }
}
