//
//  AppBannerView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

/// Introductory header shown at the top of the migration window.
struct AppBannerView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("IMAP Hosting Migration", systemImage: "envelope.arrow.triangle.branch")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Migrate your email accounts between hosting providers using IMAP. Connect your source and destination mailboxes, then transfer your messages safely.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.accentColor.opacity(0.1))
    }
}
