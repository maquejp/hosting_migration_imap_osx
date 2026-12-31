# IMAP Hosting Migration

A native macOS app for migrating email accounts between hosting providers over IMAP.

Repository: [maquejp/hosting_migration_imap_osx](https://github.com/maquejp/hosting_migration_imap_osx)

## Overview

`hosting_migration_imap_app` is a SwiftUI application that aims to make moving mailboxes from one hosting provider to another straightforward: enter the source and destination IMAP server details, connect both accounts, and transfer messages without leaving macOS.

The project is under active development. The current build provides the server connection UI; live IMAP authentication and message transfer are planned next.

## Requirements

| Requirement | Value |
| --- | --- |
| Platform | macOS 15.0 or later |
| Language | Swift 5 |
| UI | SwiftUI |
| IDE | Xcode (latest stable) |
| Bundle identifier | `net.maquestiaux.hosting-migration-imap-app` |

## Getting Started

Clone the repository and open the Xcode project:

```bash
git clone https://github.com/maquejp/hosting_migration_imap_osx.git
cd hosting_migration_imap_osx
open hosting_migration_imap_app.xcodeproj
```

Select the `hosting_migration_imap_app` scheme and press **Cmd+R** to build and run, or use `xcodebuild`:

```bash
xcodebuild -project hosting_migration_imap_app.xcodeproj \
  -scheme hosting_migration_imap_app \
  -destination 'platform=macOS' build
```

Run the unit and UI tests with **Cmd+U**, or:

```bash
xcodebuild -project hosting_migration_imap_app.xcodeproj \
  -scheme hosting_migration_imap_app \
  -destination 'platform=macOS' test
```

## Current Features

- Server Connections section with side-by-side **Source Server** and **Destination Server** cards
- Host and port inputs for each server, defaulting to IMAP over SSL port `993`
- Fixed-size macOS window (`1024 x 768`) designed with SwiftUI

## Roadmap

- Credential input and secure storage (Keychain)
- IMAP over TLS connection and authentication for both servers
- Mailbox/folder discovery and message transfer with progress reporting
- Network entitlements for the sandboxed app once live IMAP connections are enabled
- Unit tests (Swift Testing) and UI tests (XCUIAutomation) covering the migration flow

## Project Structure

| Path | Description |
| --- | --- |
| `hosting_migration_imap_app/` | Main app sources (`hosting_migration_imap_appApp.swift`, `ContentView.swift`, assets) |
| `hosting_migration_imap_appTests/` | Unit test target (Swift Testing) |
| `hosting_migration_imap_appUITests/` | UI test target (XCUIAutomation) |
| `hosting_migration_imap_app.xcodeproj/` | Xcode project |
| `.gitignore` | Ignores build artifacts, Xcode user data, and packaging outputs |

## License

No license has been specified yet.
