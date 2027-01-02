//
//  MigrationStepsView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import SwiftUI

/// Progress state of a single migration step.
enum MigrationStepStatus: Equatable {
    case pending
    case running
    case succeeded(String)
    case failed(String)

    var symbolName: String {
        switch self {
        case .pending: "circle"
        case .running: "arrow.triangle.2.circlepath"
        case .succeeded: "checkmark.circle.fill"
        case .failed: "exclamationmark.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .pending: .secondary
        case .running: .accentColor
        case .succeeded: .green
        case .failed: .red
        }
    }

    var label: String {
        switch self {
        case .pending: "Pending"
        case .running: "Running…"
        case .succeeded: "Passed"
        case .failed: "Failed"
        }
    }

    var detail: String? {
        switch self {
        case .pending, .running: nil
        case .succeeded(let message), .failed(let message): message
        }
    }

    var isSucceeded: Bool {
        if case .succeeded = self { return true }
        return false
    }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    var isFinished: Bool {
        isSucceeded || isFailed
    }
}

/// Identifies whether a migration step targets the source or destination server.
enum MigrationEndpointRole: String, Equatable {
    case source
    case destination
}

/// A single step executed for one migration account.
struct MigrationStep: Identifiable, Equatable {
    let id: String
    let accountID: UUID
    let role: MigrationEndpointRole
    let title: String
    let target: String
    var status: MigrationStepStatus = .pending
}

/// Displays the list of migration steps and runs IMAP connection and authentication checks.
@MainActor
struct MigrationStepsView: View {
    let accounts: [MigrationAccount]
    let onBack: () -> Void
    let onCompareFolders: ([MigrationAccount]) -> Void

    @State private var steps: [MigrationStep]
    @State private var isRunning = false
    @State private var runID = UUID()

    init(
        accounts: [MigrationAccount],
        onBack: @escaping () -> Void,
        onCompareFolders: @escaping ([MigrationAccount]) -> Void = { _ in }
    ) {
        self.accounts = accounts
        self.onBack = onBack
        self.onCompareFolders = onCompareFolders
        _steps = State(initialValue: Self.makeSteps(for: accounts))
    }

    private static func makeSteps(for accounts: [MigrationAccount]) -> [MigrationStep] {
        accounts.flatMap { account in
            let endpoints: [(role: MigrationEndpointRole, title: String, connection: ServerConnection)] = [
                (.source, "Test connection source", account.source),
                (.destination, "Test connection destination", account.destination)
            ]
            return endpoints.map { endpoint in
                let host = endpoint.connection.host.trimmingCharacters(in: .whitespacesAndNewlines)
                return MigrationStep(
                    id: "\(account.id.uuidString)-\(endpoint.role.rawValue)",
                    accountID: account.id,
                    role: endpoint.role,
                    title: endpoint.title,
                    target: "\(host):\(endpoint.connection.port)"
                )
            }
        }
    }

    private var succeededCount: Int {
        steps.filter(\.status.isSucceeded).count
    }

    private var failedCount: Int {
        steps.filter(\.status.isFailed).count
    }

    private var finishedCount: Int {
        steps.filter(\.status.isFinished).count
    }

    /// Accounts for which both source and destination authentication succeeded.
    private var authenticatedAccounts: [MigrationAccount] {
        accounts.filter { account in
            let accountSteps = steps.filter { $0.accountID == account.id }
            return accountSteps.count == 2 && accountSteps.allSatisfy(\.status.isSucceeded)
        }
    }

    private var footerStatusText: String {
        if steps.isEmpty {
            return "No steps to run."
        }
        if isRunning {
            return "Running step \(min(finishedCount + 1, steps.count)) of \(steps.count)…"
        }
        if succeededCount == steps.count {
            return "All \(steps.count) steps completed."
        }
        if failedCount > 0 {
            return "\(succeededCount) of \(steps.count) steps passed, \(failedCount) failed."
        }
        return "\(succeededCount) of \(steps.count) steps completed."
    }

    var body: some View {
        VStack(spacing: 0) {
            AppBannerView()

            Divider()

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Migration Steps")
                        .font(.headline)
                    Text("Connection and authentication checks for \(accounts.count) account\(accounts.count == 1 ? "" : "s").")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                stepsList
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            HStack {
                Text(footerStatusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Back to Accounts", action: onBack)

                Button("Run Again") {
                    runID = UUID()
                }
                .disabled(isRunning)

                Button("Compare Folders") {
                    onCompareFolders(authenticatedAccounts)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isRunning || authenticatedAccounts.isEmpty)
                .help("Inspect and compare source and destination folders (read-only)")
            }
            .padding(24)
        }
        .appWindowFrame()
        .task(id: runID) {
            await runSteps()
        }
    }

    private var stepsList: some View {
        List {
            ForEach(accounts) { account in
                Section(account.displayName) {
                    ForEach(steps.filter { $0.accountID == account.id }) { step in
                        StepRowView(step: step)
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    private func runSteps() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        for index in steps.indices {
            steps[index].status = .pending
        }

        for index in steps.indices {
            guard !Task.isCancelled else { return }

            let accountID = steps[index].accountID
            let role = steps[index].role

            guard let account = accounts.first(where: { $0.id == accountID }) else { continue }
            let connection = role == .source ? account.source : account.destination
            let credentials = role == .source ? account.sourceAccount : account.destinationAccount

            steps[index].status = .running

            do {
                let client = try IMAPClient(host: connection.host, port: connection.port, timeoutInterval: 8.0)
                let message = try await client.testAuthentication(credentials: credentials)
                guard !Task.isCancelled else { return }
                steps[index].status = .succeeded(message)
            } catch {
                guard !Task.isCancelled else { return }
                let description = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                steps[index].status = .failed(description)
            }
        }
    }
}

/// A row displaying one step and its current status.
private struct StepRowView: View {
    let step: MigrationStep

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: step.status.symbolName)
                .foregroundStyle(step.status.tint)
                .imageScale(.large)

            VStack(alignment: .leading, spacing: 2) {
                Text(step.title)
                    .font(.body)
                    .fontWeight(.medium)
                Text(step.target)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let detail = step.status.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(step.status.tint)
                }
            }

            Spacer()

            Text(step.status.label)
                .font(.caption)
                .foregroundStyle(step.status.tint)
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    var account = MigrationAccount()
    account.source = ServerConnection(host: "imap.source.example.com", port: "993")
    account.destination = ServerConnection(host: "imap.dest.example.com", port: "993")
    account.sourceAccount = AccountCredentials(email: "user@source.example.com", password: "secret1")
    account.destinationAccount = AccountCredentials(email: "user@dest.example.com", password: "secret2")
    return MigrationStepsView(accounts: [account], onBack: {})
}
