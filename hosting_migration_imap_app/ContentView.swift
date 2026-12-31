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
