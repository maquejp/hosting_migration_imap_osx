//
//  ConnectionSectionView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

/// Side-by-side connection settings for the source and destination servers.
struct ConnectionSectionView: View {
    @Binding var source: ServerConnection
    @Binding var destination: ServerConnection

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Server Connections")
                .font(.headline)

            Text("Enter the IMAP server details for the source and destination accounts.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 16) {
                ServerCardView(
                    title: "Source Server",
                    systemImage: "tray.and.arrow.up",
                    hostPlaceholder: "imap.source-host.com",
                    connection: $source
                )

                ServerCardView(
                    title: "Destination Server",
                    systemImage: "tray.and.arrow.down",
                    hostPlaceholder: "imap.destination-host.com",
                    connection: $destination
                )
            }
        }
    }
}
