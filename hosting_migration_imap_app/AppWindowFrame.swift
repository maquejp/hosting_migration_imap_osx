//
//  AppWindowFrame.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import SwiftUI

/// Standard fixed size applied to the migration screens.
private struct AppWindowFrame: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(width: 1024, height: 768, alignment: .top)
    }
}

extension View {
    func appWindowFrame() -> some View {
        modifier(AppWindowFrame())
    }
}
