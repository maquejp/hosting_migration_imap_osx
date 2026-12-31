//  ContentView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import Network
import SwiftUI

struct ContentView: View {
    private enum Field: Hashable {
        case sourceHost
        case sourcePort
        case destinationHost
        case destinationPort
    }

    @State private var sourceHost: String = ""
    @State private var sourcePort: String = "993"
    @State private var destinationHost: String = ""
    @State private var destinationPort: String = "993"
    @State private var sourceHostEdited = false
    @State private var destinationHostEdited = false
    @State private var sourcePortEdited = false
    @State private var destinationPortEdited = false
    @FocusState private var focusedField: Field?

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
        .onChange(of: focusedField) { oldValue, _ in
            // Validate when the user leaves a host or port field (losing focus).
            switch oldValue {
            case .sourceHost:
                sourceHostEdited = true
            case .destinationHost:
                destinationHostEdited = true
            case .sourcePort:
                sourcePortEdited = true
            case .destinationPort:
                destinationPortEdited = true
            case .none:
                break
            }
        }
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
                    hostPlaceholder: "imap.source-host.com",
                    isHostEdited: $sourceHostEdited,
                    isPortEdited: $sourcePortEdited,
                    hostField: .sourceHost,
                    portField: .sourcePort
                )

                serverCard(
                    title: "Destination Server",
                    systemImage: "tray.and.arrow.down",
                    host: $destinationHost,
                    port: $destinationPort,
                    hostPlaceholder: "imap.destination-host.com",
                    isHostEdited: $destinationHostEdited,
                    isPortEdited: $destinationPortEdited,
                    hostField: .destinationHost,
                    portField: .destinationPort
                )
            }
        }
    }

    private func serverCard(
        title: String,
        systemImage: String,
        host: Binding<String>,
        port: Binding<String>,
        hostPlaceholder: String,
        isHostEdited: Binding<Bool>,
        isPortEdited: Binding<Bool>,
        hostField: Field,
        portField: Field
    ) -> some View {
        let trimmedHost = host.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let showHostError = isHostEdited.wrappedValue && !trimmedHost.isEmpty && !Self.isValidHost(trimmedHost)
        let showPortError = isPortEdited.wrappedValue && !Self.isValidPort(port.wrappedValue)

        return GroupBox {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Host")
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                    VStack(alignment: .leading, spacing: 4) {
                        TextField(hostPlaceholder, text: host)
                            .textFieldStyle(.roundedBorder)
                            .focused($focusedField, equals: hostField)
                            .onChange(of: host.wrappedValue) { _, _ in
                                // Validate while typing as soon as the user starts entering a value.
                                isHostEdited.wrappedValue = true
                            }
                            .onSubmit {
                                // Also mark as validated when the user commits the field.
                                isHostEdited.wrappedValue = true
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(showHostError ? Color.red : .clear, lineWidth: 2)
                            }

                        if showHostError {
                            Label("Enter a valid domain name or IP address.", systemImage: "exclamationmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                GridRow {
                    Text("Port")
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("993", text: port)
                            .textFieldStyle(.roundedBorder)
                            .focused($focusedField, equals: portField)
                            .onChange(of: port.wrappedValue) { _, _ in
                                // Validate port while typing.
                                isPortEdited.wrappedValue = true
                            }
                            .onSubmit {
                                isPortEdited.wrappedValue = true
                            }
                            .frame(width: 100)
                            .overlay {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(showPortError ? Color.red : .clear, lineWidth: 2)
                            }

                        if showPortError {
                            Label("Enter a server port from 1 to 49151.", systemImage: "exclamationmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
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

    static func isValidHost(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return isValidIPAddress(trimmed) || isValidHostname(trimmed)
    }

    static func isValidPort(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only ASCII digits are accepted (rejects signs, decimals, letters, and non-ASCII numerals).
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0 >= "0" && $0 <= "9" }) else {
            return false
        }
        guard let port = Int(trimmed) else { return false }
        // Limit to IANA system (0-1023) and registered (1024-49151) server ports (e.g. IMAP 143, IMAPS 993).
        // Exclude 49152-65535, which are dynamic/ephemeral ports assigned to outgoing client connections.
        return (1...49151).contains(port)
    }

    private static func isValidHostname(_ value: String) -> Bool {
        // Allow localhost, or fully qualified domain names (at least one dot and an alphabetic TLD).
        // Bare words like "zzz" or invalid labels (leading/trailing hyphen, underscores, digits-only TLD) are rejected.
        if value.lowercased() == "localhost" {
            return true
        }

        let pattern = #"^(?=.{1,253}\.?$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}\.?$"#
        return value.range(of: pattern, options: .regularExpression) != nil
    }

    private static func isValidIPAddress(_ value: String) -> Bool {
        // Support bracketed IPv6 literals such as "[2001:db8::1]".
        var address = value
        if address.hasPrefix("[") && address.hasSuffix("]") {
            address = String(address.dropFirst().dropLast())
        }

        if let ipv4 = IPv4Address(address) {
            return ipv4.debugDescription == address
        }
        return IPv6Address(address) != nil
    }
}

#Preview {
    ContentView()
}
