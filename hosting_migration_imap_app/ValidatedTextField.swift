//
//  ValidatedTextField.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import SwiftUI

/// Text field that shows a red outline and an inline message once edited text is invalid.
struct ValidatedTextField: View {
    let placeholder: String
    @Binding var text: String
    /// A message when the current text is invalid, or nil when it is valid.
    let errorMessage: String?

    @State private var hasBeenEdited = false

    private var visibleErrorMessage: String? {
        hasBeenEdited ? errorMessage : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .onChange(of: text) { _, _ in
                    // Validate while typing as soon as the user starts entering a value.
                    hasBeenEdited = true
                }
                .onSubmit {
                    // Also mark as validated when the user commits the field.
                    hasBeenEdited = true
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(visibleErrorMessage == nil ? Color.clear : .red, lineWidth: 2)
                }

            if let visibleErrorMessage {
                Label(visibleErrorMessage, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
