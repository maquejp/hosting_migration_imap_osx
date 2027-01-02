//
//  FolderComparisonView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import SwiftUI

/// Async loader that performs read-only IMAP inspection on both servers for one account.
typealias FolderComparisonLoader = @Sendable (MigrationAccount) async throws -> FolderComparisonResult

/// Error reporting which IMAP server(s) failed during folder comparison.
enum FolderComparisonLoadError: LocalizedError, Sendable {
    case sourceFailed(String)
    case destinationFailed(String)
    case bothFailed(source: String, destination: String)

    var errorDescription: String? {
        switch self {
        case .sourceFailed(let reason):
            return "Source server inspection failed: \(reason)"
        case .destinationFailed(let reason):
            return "Destination server inspection failed: \(reason)"
        case .bothFailed(let source, let destination):
            return "Source server failed: \(source)\nDestination server failed: \(destination)"
        }
    }
}

/// Read-only IMAP folder comparison screen showing aligned source and destination folder hierarchies.
@MainActor
struct FolderComparisonView: View {
    let accounts: [MigrationAccount]
    let onBackToSteps: () -> Void
    let onBackToAccounts: () -> Void
    private let loader: FolderComparisonLoader

    @State private var selectedAccountID: UUID
    @State private var comparisonByAccountID: [UUID: FolderComparisonResult] = [:]
    @State private var errorByAccountID: [UUID: String] = [:]
    @State private var isLoading = false
    @State private var loadTrigger = LoadTrigger(accountID: UUID(), token: UUID(), forceReload: false)
    @State private var showDifferencesOnly = false
    @State private var collapsedFolderIDs: Set<String> = []

    private struct LoadTrigger: Equatable {
        let accountID: UUID
        let token: UUID
        let forceReload: Bool
    }

    init(
        accounts: [MigrationAccount],
        onBackToSteps: @escaping () -> Void,
        onBackToAccounts: @escaping () -> Void,
        loader: @escaping FolderComparisonLoader = FolderComparisonView.liveLoader
    ) {
        self.accounts = accounts
        self.onBackToSteps = onBackToSteps
        self.onBackToAccounts = onBackToAccounts
        self.loader = loader
        let firstID = accounts.first?.id ?? UUID()
        _selectedAccountID = State(initialValue: firstID)
        _loadTrigger = State(initialValue: LoadTrigger(accountID: firstID, token: UUID(), forceReload: false))
    }

    private var selectedAccount: MigrationAccount? {
        accounts.first(where: { $0.id == selectedAccountID }) ?? accounts.first
    }

    private var currentResult: FolderComparisonResult? {
        guard let account = selectedAccount else { return nil }
        return comparisonByAccountID[account.id]
    }

    private var currentError: String? {
        guard let account = selectedAccount else { return nil }
        return errorByAccountID[account.id]
    }

    private var visibleRows: [FolderComparisonRow] {
        guard let currentResult else { return [] }
        return currentResult.visibleRows(
            differencesOnly: showDifferencesOnly,
            collapsedIDs: collapsedFolderIDs
        )
    }

    private var hasAnyExpandableFolders: Bool {
        currentResult?.rows.contains(where: \.hasChildren) == true
    }

    var body: some View {
        VStack(spacing: 0) {
            AppBannerView()

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                headerSection

                if let result = currentResult {
                    summaryBar(summary: result.summary)
                }

                if let error = currentError {
                    errorBanner(message: error)
                }

                comparisonContent
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            footerSection
        }
        .appWindowFrame()
        .onChange(of: selectedAccountID) { _, newID in
            collapsedFolderIDs = []
            loadTrigger = LoadTrigger(accountID: newID, token: UUID(), forceReload: false)
        }
        .task(id: loadTrigger) {
            await loadSelectedAccount(forceReload: loadTrigger.forceReload)
        }
    }

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("IMAP Folder Comparison")
                        .font(.headline)

                    Label("Read-Only", systemImage: "lock.fill")
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                        .help("Uses IMAP LIST and STATUS MESSAGES only. Neither server is modified.")
                }

                if let account = selectedAccount {
                    Text("\(account.displayName) → \(account.destinationSummary)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No authenticated accounts available to compare.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if accounts.count > 1 {
                Picker("Account", selection: $selectedAccountID) {
                    ForEach(accounts) { account in
                        Text(account.displayName).tag(account.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 240)
            }

            Button {
                triggerRefresh()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(isLoading || selectedAccount == nil)
            .help("Re-authenticate and re-fetch folders and message counts from both servers")
        }
    }

    private func summaryBar(summary: FolderComparisonSummary) -> some View {
        HStack(spacing: 10) {
            SummaryBadge(
                title: "Missing",
                count: summary.missingOnDestinationCount,
                tint: .red,
                systemImage: "exclamationmark.triangle.fill"
            )
            SummaryBadge(
                title: "Dest. only",
                count: summary.destinationOnlyCount,
                tint: .blue,
                systemImage: "plus.circle.fill"
            )
            SummaryBadge(
                title: "Count diff",
                count: summary.messageCountDifferenceCount,
                tint: .orange,
                systemImage: "arrow.left.arrow.right"
            )
            SummaryBadge(
                title: "Matched",
                count: summary.matchedCount,
                tint: .green,
                systemImage: "checkmark.circle.fill"
            )

            if summary.statusUnavailableCount > 0 {
                SummaryBadge(
                    title: "Unavailable",
                    count: summary.statusUnavailableCount,
                    tint: .yellow,
                    systemImage: "questionmark.circle.fill"
                )
            }

            Spacer()

            if hasAnyExpandableFolders {
                Button(collapsedFolderIDs.isEmpty ? "Collapse All" : "Expand All") {
                    toggleExpandAll()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Toggle("Differences only", isOn: $showDifferencesOnly)
                .toggleStyle(.checkbox)
                .font(.subheadline)
        }
    }

    private func errorBanner(message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.octagon.fill")
                .foregroundStyle(.red)
                .imageScale(.medium)

            Text(message)
                .font(.caption)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            Spacer()

            Button("Retry") {
                triggerRefresh()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isLoading)
        }
        .padding(10)
        .background(Color.red.opacity(0.10))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.red.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private var comparisonContent: some View {
        if let account = selectedAccount {
            if let result = currentResult {
                comparisonTable(account: account, result: result)
            } else if isLoading {
                loadingStateView(account: account)
            } else {
                emptyFailurePlaceholder
            }
        } else {
            emptyFailurePlaceholder
        }
    }

    private func loadingStateView(account: MigrationAccount) -> some View {
        VStack(spacing: 12) {
            Spacer()
            ProgressView()
                .controlSize(.regular)
            Text("Inspecting source and destination folders…")
                .font(.headline)
            Text("Authenticating to \(account.source.host):\(account.source.port) and \(account.destination.host):\(account.destination.port) using read-only LIST and STATUS MESSAGES.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 540)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.22), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var emptyFailurePlaceholder: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "folder.badge.questionmark")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("Unable to load folder comparison")
                .font(.headline)
            Text("Check the error message above and click Refresh to try again.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.22), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func comparisonTable(account: MigrationAccount, result: FolderComparisonResult) -> some View {
        VStack(spacing: 0) {
            columnHeaderRow(account: account, summary: result.summary)

            Divider()

            if visibleRows.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: showDifferencesOnly ? "checkmark.seal.fill" : "folder")
                        .font(.system(size: 32))
                        .foregroundStyle(showDifferencesOnly ? .green : .secondary)
                    Text(showDifferencesOnly ? "No differences found" : "No folders returned by either server")
                        .font(.headline)
                    if showDifferencesOnly {
                        Text("All \(result.summary.matchedCount) folders match in hierarchy and message count.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleRows) { row in
                            FolderComparisonRowView(
                                row: row,
                                isCollapsed: collapsedFolderIDs.contains(row.id),
                                onToggleCollapse: { toggleCollapse(row.id) }
                            )
                            Divider()
                        }
                    }
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .opacity(isLoading ? 0.65 : 1.0)
    }

    private func columnHeaderRow(account: MigrationAccount, summary: FolderComparisonSummary) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                Label("Source", systemImage: "tray.and.arrow.up")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("\(account.source.host):\(account.source.port)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text("\(summary.sourceFolderCount) folders · \(summary.sourceTotalMessages.formatted()) msgs")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            Text("Status")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .frame(width: 136, alignment: .center)
                .padding(.vertical, 10)

            Divider()

            HStack(spacing: 8) {
                Label("Destination", systemImage: "tray.and.arrow.down")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("\(account.destination.host):\(account.destination.port)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text("\(summary.destinationFolderCount) folders · \(summary.destinationTotalMessages.formatted()) msgs")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var footerSection: some View {
        HStack(spacing: 12) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                Text("Refreshing folder comparison (read-only)…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if let result = currentResult {
                Text(footerSummaryText(for: result))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("Read-only IMAP inspection (LIST + STATUS MESSAGES).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Back to Steps", action: onBackToSteps)
            Button("Back to Accounts", action: onBackToAccounts)
        }
        .padding(24)
    }

    private func footerSummaryText(for result: FolderComparisonResult) -> String {
        let timeString = result.fetchedAt.formatted(date: .omitted, time: .standard)
        let diffCount = result.summary.totalDifferences
        if diffCount == 0 {
            return "Last refreshed \(timeString) · All folders match (read-only)."
        }
        return "Last refreshed \(timeString) · \(diffCount) difference\(diffCount == 1 ? "" : "s") found (read-only)."
    }

    private func triggerRefresh() {
        guard let account = selectedAccount else { return }
        loadTrigger = LoadTrigger(accountID: account.id, token: UUID(), forceReload: true)
    }

    private func toggleCollapse(_ id: String) {
        if collapsedFolderIDs.contains(id) {
            collapsedFolderIDs.remove(id)
        } else {
            collapsedFolderIDs.insert(id)
        }
    }

    private func toggleExpandAll() {
        guard let currentResult else { return }
        if collapsedFolderIDs.isEmpty {
            collapsedFolderIDs = Set(currentResult.rows.filter(\.hasChildren).map(\.id))
        } else {
            collapsedFolderIDs = []
        }
    }

    private func loadSelectedAccount(forceReload: Bool) async {
        guard let account = selectedAccount else { return }
        if !forceReload, comparisonByAccountID[account.id] != nil {
            return
        }

        isLoading = true
        errorByAccountID[account.id] = nil
        defer { isLoading = false }

        do {
            let result = try await loader(account)
            guard !Task.isCancelled else { return }
            comparisonByAccountID[account.id] = result
            errorByAccountID[account.id] = nil
        } catch {
            guard !Task.isCancelled else { return }
            let description = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            errorByAccountID[account.id] = description
        }
    }

    /// Default live loader that authenticates to both servers concurrently and runs read-only `LIST` + `STATUS MESSAGES`.
    nonisolated static func liveLoader(for account: MigrationAccount) async throws -> FolderComparisonResult {
        async let sourceOutcome = fetchFoldersOutcome(
            connection: account.source,
            credentials: account.sourceAccount
        )
        async let destinationOutcome = fetchFoldersOutcome(
            connection: account.destination,
            credentials: account.destinationAccount
        )

        let (srcResult, dstResult) = await (sourceOutcome, destinationOutcome)
        try Task.checkCancellation()

        switch (srcResult, dstResult) {
        case (.success(let sourceFolders), .success(let destinationFolders)):
            return FolderComparisonBuilder.build(
                sourceFolders: sourceFolders,
                destinationFolders: destinationFolders
            )
        case (.failure(let srcError), .success):
            throw FolderComparisonLoadError.sourceFailed(srcError)
        case (.success, .failure(let dstError)):
            throw FolderComparisonLoadError.destinationFailed(dstError)
        case (.failure(let srcError), .failure(let dstError)):
            throw FolderComparisonLoadError.bothFailed(source: srcError, destination: dstError)
        }
    }

    private enum ServerFetchOutcome: Sendable {
        case success([IMAPFolder])
        case failure(String)
    }

    private nonisolated static func fetchFoldersOutcome(
        connection: ServerConnection,
        credentials: AccountCredentials
    ) async -> ServerFetchOutcome {
        do {
            let client = try IMAPClient(
                host: connection.host,
                port: connection.port,
                timeoutInterval: 60.0
            )
            let folders = try await client.fetchFolders(credentials: credentials)
            return .success(folders)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return .failure(message)
        }
    }
}

/// Compact counter pill displayed in the comparison summary bar.
private struct SummaryBadge: View {
    let title: String
    let count: Int
    let tint: Color
    let systemImage: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.caption2)
                .foregroundStyle(count > 0 ? tint : .secondary)
            Text("\(title):")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(count)")
                .font(.caption)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(count > 0 ? tint : .secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background((count > 0 ? tint : Color.secondary).opacity(0.10))
        .clipShape(Capsule())
    }
}

/// A single horizontally aligned row across Source, Status, and Destination columns.
private struct FolderComparisonRowView: View {
    let row: FolderComparisonRow
    let isCollapsed: Bool
    let onToggleCollapse: () -> Void

    private var indentWidth: CGFloat {
        CGFloat(row.depth) * 18
    }

    private var rowBackground: Color {
        switch row.status {
        case .matched:
            return .clear
        case .missingOnDestination:
            return Color.red.opacity(0.08)
        case .destinationOnly:
            return Color.blue.opacity(0.08)
        case .messageCountMismatch:
            return Color.orange.opacity(0.10)
        case .statusUnavailable:
            return Color.yellow.opacity(0.10)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            // Source column
            folderCell(
                folder: row.sourceFolder,
                isSource: true,
                showDisclosure: true
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            // Center comparison status column
            statusBadge
                .frame(width: 136, alignment: .center)
                .padding(.vertical, 7)

            Divider()

            // Destination column
            folderCell(
                folder: row.destinationFolder,
                isSource: false,
                showDisclosure: false
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(rowBackground)
    }

    @ViewBuilder
    private func folderCell(folder: IMAPFolder?, isSource: Bool, showDisclosure: Bool) -> some View {
        HStack(spacing: 6) {
            if showDisclosure {
                if row.hasChildren {
                    Button(action: onToggleCollapse) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(width: 14, height: 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(isCollapsed ? "Expand subfolders" : "Collapse subfolders")
                } else {
                    Color.clear.frame(width: 14, height: 14)
                }
            } else {
                Color.clear.frame(width: 14, height: 14)
            }

            if let folder {
                Image(systemName: folderIconName(for: folder))
                    .foregroundStyle(folderIconTint(isSource: isSource, folder: folder))
                    .frame(width: 16)

                Text(row.displayName)
                    .font(.body)
                    .fontWeight(row.depth == 0 ? .medium : .regular)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(folder.displayPath)

                Spacer(minLength: 8)

                messageCountView(for: folder)
            } else if row.isImplicitContainer && shouldShowImplicitContainer(isSource: isSource) {
                Image(systemName: "folder")
                    .foregroundStyle(.secondary)
                    .frame(width: 16)

                Text(row.displayName)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 8)

                Text("Container")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                Image(systemName: "minus")
                    .font(.caption)
                    .foregroundStyle(missingPlaceholderTint(isSource: isSource))
                    .frame(width: 16)

                Text(isSource ? "Not on source" : "Missing on destination")
                    .font(.caption)
                    .italic()
                    .foregroundStyle(missingPlaceholderTint(isSource: isSource))
                    .lineLimit(1)

                Spacer(minLength: 8)
            }
        }
        .padding(.leading, indentWidth)
    }

    private func shouldShowImplicitContainer(isSource: Bool) -> Bool {
        if isSource {
            return row.status != .destinationOnly
        }
        return row.status != .missingOnDestination
    }

    private func folderIconName(for folder: IMAPFolder) -> String {
        if row.depth == 0 && row.displayName.caseInsensitiveCompare("INBOX") == .orderedSame {
            return "tray.fill"
        }
        if !folder.isSelectable {
            return "folder"
        }
        return "folder.fill"
    }

    private func folderIconTint(isSource: Bool, folder: IMAPFolder) -> Color {
        if !folder.isSelectable {
            return .secondary
        }
        switch row.status {
        case .missingOnDestination:
            return isSource ? .red : .secondary
        case .destinationOnly:
            return isSource ? .secondary : .blue
        case .messageCountMismatch:
            return .orange
        case .statusUnavailable:
            return .yellow
        case .matched:
            return .accentColor
        }
    }

    private func missingPlaceholderTint(isSource: Bool) -> Color {
        isSource ? .secondary : .red.opacity(0.85)
    }

    @ViewBuilder
    private func messageCountView(for folder: IMAPFolder) -> some View {
        if let error = folder.statusError {
            Label("Error", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .help("STATUS MESSAGES failed: \(error)")
        } else if !folder.isSelectable {
            Text("No select")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("Non-selectable hierarchy container (\\Noselect)")
        } else if let count = folder.messageCount {
            let isMismatch: Bool = {
                if case .messageCountMismatch = row.status { return true }
                return false
            }()
            Text(count.formatted())
                .font(.caption)
                .fontWeight(isMismatch ? .semibold : .regular)
                .monospacedDigit()
                .foregroundStyle(isMismatch ? .orange : .secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background((isMismatch ? Color.orange : Color.secondary).opacity(0.12))
                .clipShape(Capsule())
                .help("\(count.formatted()) message\(count == 1 ? "" : "s")")
        } else {
            Text("—")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch row.status {
        case .matched:
            Label("Match", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)

        case .missingOnDestination:
            Label("Missing", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.red.opacity(0.14))
                .clipShape(Capsule())
                .help("Folder exists on source but not on destination.")

        case .destinationOnly:
            Label("Dest. only", systemImage: "plus.circle.fill")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(.blue)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.blue.opacity(0.14))
                .clipShape(Capsule())
                .help("Folder exists only on destination.")

        case .messageCountMismatch(let delta):
            let formattedDelta = delta > 0 ? "+\(delta.formatted())" : delta.formatted()
            Label(formattedDelta, systemImage: "arrow.left.arrow.right")
                .font(.caption)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.orange.opacity(0.16))
                .clipShape(Capsule())
                .help(mismatchTooltip(delta: delta))

        case .statusUnavailable:
            Label("Unavailable", systemImage: "questionmark.circle.fill")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.yellow.opacity(0.20))
                .clipShape(Capsule())
                .help("Could not retrieve STATUS MESSAGES from one or both servers.")
        }
    }

    private func mismatchTooltip(delta: Int) -> String {
        let sourceCount = row.sourceFolder?.messageCount ?? 0
        let destinationCount = row.destinationFolder?.messageCount ?? 0
        let sign = delta > 0 ? "+" : ""
        return "Message count differs: \(sourceCount.formatted()) on source vs \(destinationCount.formatted()) on destination (\(sign)\(delta.formatted()))."
    }
}

#Preview {
    var account = MigrationAccount()
    account.source = ServerConnection(host: "imap.old-host.example.com", port: "993")
    account.destination = ServerConnection(host: "imap.new-host.example.com", port: "993")
    account.sourceAccount = AccountCredentials(email: "alice@example.com", password: "secret")
    account.destinationAccount = AccountCredentials(email: "alice@example.com", password: "secret")

    let sampleSource: [IMAPFolder] = [
        IMAPFolder(rawName: "INBOX", delimiter: ".", messageCount: 412),
        IMAPFolder(rawName: "INBOX.Sent", delimiter: ".", messageCount: 189),
        IMAPFolder(rawName: "INBOX.Work", delimiter: ".", attributes: ["\\Noselect"]),
        IMAPFolder(rawName: "INBOX.Work.2025", delimiter: ".", messageCount: 64),
        IMAPFolder(rawName: "INBOX.Work.2026", delimiter: ".", messageCount: 15),
        IMAPFolder(rawName: "Envoy&AOk-s", delimiter: ".", messageCount: 30)
    ]

    let sampleDestination: [IMAPFolder] = [
        IMAPFolder(rawName: "INBOX", delimiter: "/", messageCount: 412),
        IMAPFolder(rawName: "INBOX/Sent", delimiter: "/", messageCount: 180),
        IMAPFolder(rawName: "INBOX/Work", delimiter: "/", attributes: ["\\Noselect"]),
        IMAPFolder(rawName: "INBOX/Work/2025", delimiter: "/", messageCount: 64),
        IMAPFolder(rawName: "Envoy&AOk-s", delimiter: "/", messageCount: 30),
        IMAPFolder(rawName: "Archive", delimiter: "/", messageCount: 12)
    ]

    return FolderComparisonView(
        accounts: [account],
        onBackToSteps: {},
        onBackToAccounts: {},
        loader: { _ in
            FolderComparisonBuilder.build(
                sourceFolders: sampleSource,
                destinationFolders: sampleDestination
            )
        }
    )
}
