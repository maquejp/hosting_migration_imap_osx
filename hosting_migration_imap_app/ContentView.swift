//  ContentView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

struct ContentView: View {
    @State private var sourceHost: String = ""
    @State private var sourcePort: String = "993"
    @State private var destinationHost: String = ""
    @State private var destinationPort: String = "993"

    var body: some View {
        VStack(spacing: 0) {
            banner
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    connectionSection
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 1024, height: 768, alignment: .top)
    }

    private var banner: some View {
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

    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Server Connections")
                .font(.headline)

            Text("Enter the IMAP server details for the source and destination accounts.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 16) {
                serverCard(
                    title: "Source Server",
                    systemImage: "tray.and.arrow.up",
                    host: $sourceHost,
                    port: $sourcePort,
                    hostPlaceholder: "imap.source-host.com"
                )

                serverCard(
                    title: "Destination Server",
                    systemImage: "tray.and.arrow.down",
                    host: $destinationHost,
                    port: $destinationPort,
                    hostPlaceholder: "imap.destination-host.com"
                )
            }
        }
    }

    private func serverCard(
        title: String,
        systemImage: String,
        host: Binding<String>,
        port: Binding<String>,
        hostPlaceholder: String
    ) -> some View {
        GroupBox {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Host")
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                    TextField(hostPlaceholder, text: host)
                        .textFieldStyle(.roundedBorder)
                }

                GridRow {
                    Text("Port")
                        .foregroundStyle(.secondary)
                    TextField("993", text: port)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 100)
                }
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline)
                .fontWeight(.medium)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    ContentView()
}
