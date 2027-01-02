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
}

/// A single step executed for one migration account.
struct MigrationStep: Identifiable, Equatable {
    let id: String
    let accountID: UUID
    let title: String
    let target: String
    var status: MigrationStepStatus = .pending
}

/// Displays the list of migration steps and runs them with simulated results.
@MainActor
struct MigrationStepsView: View {
    let accounts: [MigrationAccount]
    let onBack: () -> Void

    @State private var steps: [MigrationStep]
    @State private var isRunning = false

    init(accounts: [MigrationAccount], onBack: @escaping () -> Void) {
        self.accounts = accounts
        self.onBack = onBack
        _steps = State(initialValue: Self.makeSteps(for: accounts))
    }

    private static func makeSteps(for accounts: [MigrationAccount]) -> [MigrationStep] {
        accounts.flatMap { account in
            let sourceHost = account.source.host.trimmingCharacters(in: .whitespacesAndNewlines)
            let destinationHost = account.destination.host.trimmingCharacters(in: .whitespacesAndNewlines)
            return [
                MigrationStep(
                    id: "\(account.id.uuidString)-source",
                    accountID: account.id,
                    title: "Test connection source",
                    target: "\(sourceHost):\(account.source.port)"
                ),
                MigrationStep(
                    id: "\(account.id.uuidString)-destination",
                    accountID: account.id,
                    title: "Test connection destination",
                    target: "\(destinationHost):\(account.destination.port)"
                )
            ]
        }
    }

    private var completedCount: Int {
        steps.filter {
            if case .succeeded = $0.status { return true }
            return false
        }
        .count
    }

    private var footerStatusText: String {
        if isRunning {
            return "Running step \(min(completedCount + 1, steps.count)) of \(steps.count)…"
        }
        if completedCount == steps.count {
            return "All \(steps.count) steps completed (simulated)."
        }
        return "\(completedCount) of \(steps.count) steps completed."
    }

    var body: some View {
        VStack(spacing: 0) {
            AppBannerView()

            Divider()

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Migration Steps")
                        .font(.headline)
                    Text("Connection checks for \(accounts.count) account\(accounts.count == 1 ? "" : "s"). Steps are simulated for now; no IMAP connection is made.")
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

                Button("Run Again") {
                    Task { await runSteps() }
                }
                .disabled(isRunning)

                Button("Back to Accounts", action: onBack)
            }
            .padding(24)
        }
        .frame(width: 1024, height: 768, alignment: .top)
        .task {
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
            let target = steps[index].target
            steps[index].status = .running
            let result = await simulateConnectionTest(target: target)
            steps[index].status = .succeeded(result)
        }
    }

    /// Placeholder for the real IMAP connection test; reports a simulated success for now.
    private func simulateConnectionTest(target: String) async -> String {
        try? await Task.sleep(for: .milliseconds(600))
        return "Simulated connection to \(target) succeeded."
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
