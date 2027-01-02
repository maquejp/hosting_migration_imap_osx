//
//  AppParametersView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import SwiftUI
import AppKit

/// Screen for managing persisted application parameters.
@MainActor
struct AppParametersView: View {
    let parameters: AppParametersStore
    private let onDone: () -> Void

    @State private var draftAccountsLocation: String

    init(parameters: AppParametersStore, onDone: @escaping () -> Void) {
        self.parameters = parameters
        self.onDone = onDone
        _draftAccountsLocation = State(initialValue: parameters.accountsLocation)
    }

    var body: some View {
        VStack(spacing: 0) {
            AppBannerView()

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Application Parameters")
                            .font(.title3)
                            .fontWeight(.semibold)
                        Text("The first parameter defines where accounts.json is stored. Values entered here are saved between runs; a launch argument overrides them for that run.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    GroupBox {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Parameter 1")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("Accounts file location")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            HStack(spacing: 8) {
                                TextField("Directory or accounts.json path", text: $draftAccountsLocation)
                                    .textFieldStyle(.roundedBorder)

                                Button("Choose…") {
                                    chooseAccountsLocation()
                                }

                                Button("Reset to Default") {
                                    draftAccountsLocation = parameters.homeDirectoryURL.path
                                }
                            }

                            Text("Resolved file: \(resolvedDraftFileURL.path)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)

                            if let launchOverride = parameters.launchAccountsLocation {
                                Label("Overridden by launch argument: \(launchOverride)", systemImage: "info.circle")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.top, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Label("Storage", systemImage: "folder")
                            .font(.subheadline)
                            .fontWeight(.medium)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            HStack {
                Button("Cancel", action: onDone)
                    .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Save") {
                    parameters.accountsLocation = draftAccountsLocation
                    parameters.prepareFileAccess(at: resolvedDraftFileURL)
                    onDone()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(24)
        }
        .frame(width: 1024, height: 768, alignment: .top)
    }

    private var resolvedDraftFileURL: URL {
        MigrationAccountStore.resolveAccountsFileURL(
            path: draftAccountsLocation,
            homeDirectoryURL: parameters.homeDirectoryURL
        )
    }

    private func chooseAccountsLocation() {
        let panel = NSOpenPanel()
        panel.title = "Choose Accounts File Location"
        panel.prompt = "Choose"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: draftAccountsLocation)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        parameters.saveBookmark(for: url)
        draftAccountsLocation = url.path
    }
}

#Preview {
    AppParametersView(parameters: AppParametersStore(), onDone: {})
}
