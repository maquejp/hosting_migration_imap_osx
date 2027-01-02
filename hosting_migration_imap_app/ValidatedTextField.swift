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
    let errorMessage: String?
    let onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .onChange(of: text) { _, _ in
                    // Validate while typing as soon as the user starts entering a value.
                    onEdit()
                }
                .onSubmit(onEdit)
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(errorMessage == nil ? Color.clear : .red, lineWidth: 2)
                }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
