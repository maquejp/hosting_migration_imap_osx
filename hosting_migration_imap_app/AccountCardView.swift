//
//  AccountCardView.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 31/12/2026.
//

import SwiftUI

/// Reusable email and password editor for one mail account, with inline email validation.
struct AccountCardView: View {
    let title: String
    let systemImage: String

    @Binding var account: AccountCredentials
    @State private var hasEditedEmail = false
    @State private var isPasswordVisible = false

    private var emailErrorMessage: String? {
        let trimmedEmail = account.email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hasEditedEmail, !trimmedEmail.isEmpty, !EmailValidator.isValidEmail(trimmedEmail) else { return nil }
        return "Enter a valid email address (e.g. user@example.com)."
    }

    var body: some View {
        GroupBox {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Email")
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)

                    ValidatedTextField(
                        placeholder: "user@example.com",
                        text: $account.email,
                        errorMessage: emailErrorMessage,
                        onEdit: { hasEditedEmail = true }
                    )
                }

                GridRow {
                    Text("Password")
                        .foregroundStyle(.secondary)

                    ZStack(alignment: .trailing) {
                        Group {
                            if isPasswordVisible {
                                TextField("Password", text: $account.password)
                            } else {
                                SecureField("Password", text: $account.password)
                            }
                        }
                        .textFieldStyle(.roundedBorder)

                        Button {
                            isPasswordVisible.toggle()
                        } label: {
                            Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                                .frame(width: 20, height: 20)
                                .background(Color(nsColor: .textBackgroundColor))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(isPasswordVisible ? "Hide password" : "Show password")
                        .accessibilityLabel(isPasswordVisible ? "Hide password" : "Show password")
                        .padding(.trailing, 8)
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
}
