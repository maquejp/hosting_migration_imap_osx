//
//  FolderComparison.swift
//  hosting_migration_imap_app
//
//  Created by Jean-Philippe Maquestiaux on 02/01/2027.
//

import Foundation

/// Outcome of comparing one aligned folder position between source and destination servers.
enum FolderComparisonStatus: Equatable, Sendable {
    /// Folder exists on both servers with equal message counts (or both are empty/non-selectable containers).
    case matched
    /// Folder exists on source server but is missing on destination server.
    case missingOnDestination
    /// Folder exists only on destination server.
    case destinationOnly
    /// Folder exists on both servers, but message counts differ (`delta = destination - source`).
    case messageCountMismatch(delta: Int)
    /// Folder exists on both servers, but `STATUS MESSAGES` failed on at least one server.
    case statusUnavailable

    /// Whether this status highlights a discrepancy between source and destination.
    var isDifference: Bool {
        self != .matched
    }
}

/// A single aligned row in the hierarchical source-vs-destination folder comparison.
struct FolderComparisonRow: Identifiable, Equatable, Sendable {
    /// Unique canonical path identifier for this node (unit-separator joined to avoid collisions with `/` or `.`).
    let id: String
    /// Canonical decoded hierarchy components from root to this folder.
    let pathComponents: [String]
    /// Display name for this folder level.
    let displayName: String
    /// Zero-based hierarchy depth used for visual indentation.
    let depth: Int
    /// Parent row identifier, or `nil` for root-level folders.
    let parentID: String?
    /// Whether this folder has child rows beneath it in the full hierarchy.
    let hasChildren: Bool
    /// Folder details from the source server, if present.
    let sourceFolder: IMAPFolder?
    /// Folder details from the destination server, if present.
    let destinationFolder: IMAPFolder?
    /// `true` when this node was synthesized only to preserve parent-child hierarchy for nested folders.
    let isImplicitContainer: Bool
    /// Comparison classification for this row.
    let status: FolderComparisonStatus
}

/// Aggregate metrics across a folder comparison.
struct FolderComparisonSummary: Equatable, Sendable {
    let sourceFolderCount: Int
    let destinationFolderCount: Int
    let sourceTotalMessages: Int
    let destinationTotalMessages: Int
    let matchedCount: Int
    let missingOnDestinationCount: Int
    let destinationOnlyCount: Int
    let messageCountDifferenceCount: Int
    let statusUnavailableCount: Int

    /// Total number of folders exhibiting any discrepancy.
    var totalDifferences: Int {
        missingOnDestinationCount
            + destinationOnlyCount
            + messageCountDifferenceCount
            + statusUnavailableCount
    }
}

/// Complete immutable result of a read-only IMAP folder comparison between source and destination.
struct FolderComparisonResult: Equatable, Sendable {
    let rows: [FolderComparisonRow]
    let summary: FolderComparisonSummary
    let fetchedAt: Date

    /// Returns visible rows after applying optional differences-only filtering and collapsed folder state,
    /// while preserving ancestor hierarchy rows for every matching descendant.
    func visibleRows(differencesOnly: Bool, collapsedIDs: Set<String>) -> [FolderComparisonRow] {
        let rowsByID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })

        let includedIDs: Set<String>?
        if differencesOnly {
            var kept = Set<String>()
            for row in rows where row.status.isDifference {
                kept.insert(row.id)
                var currentParentID = row.parentID
                while let parentID = currentParentID {
                    kept.insert(parentID)
                    currentParentID = rowsByID[parentID]?.parentID
                }
            }
            includedIDs = kept
        } else {
            includedIDs = nil
        }

        return rows.filter { row in
            if let includedIDs, !includedIDs.contains(row.id) {
                return false
            }
            var currentParentID = row.parentID
            while let parentID = currentParentID {
                if collapsedIDs.contains(parentID) {
                    return false
                }
                currentParentID = rowsByID[parentID]?.parentID
            }
            return true
        }
    }
}

/// Merges source and destination `IMAPFolder` lists into a sorted, hierarchy-preserving aligned comparison.
enum FolderComparisonBuilder {
    private static let keySeparator = "\u{1F}"

    private final class TreeNode {
        let id: String
        let pathComponents: [String]
        let displayName: String
        let parentID: String?
        var sourceFolder: IMAPFolder?
        var destinationFolder: IMAPFolder?
        var hasSourceDescendant = false
        var hasDestinationDescendant = false
        var children: [String: TreeNode] = [:]

        init(id: String, pathComponents: [String], displayName: String, parentID: String?) {
            self.id = id
            self.pathComponents = pathComponents
            self.displayName = displayName
            self.parentID = parentID
        }
    }

    static func build(
        sourceFolders: [IMAPFolder],
        destinationFolders: [IMAPFolder],
        fetchedAt: Date = Date()
    ) -> FolderComparisonResult {
        var roots: [String: TreeNode] = [:]

        func insert(_ folder: IMAPFolder, isSource: Bool) {
            let components = folder.normalizedPathComponents
            guard !components.isEmpty else { return }

            var currentPath: [String] = []
            var parentNode: TreeNode?

            for (index, component) in components.enumerated() {
                currentPath.append(component)
                let nodeID = currentPath.joined(separator: keySeparator)
                let node: TreeNode

                if let parent = parentNode {
                    if let existing = parent.children[component] {
                        node = existing
                    } else {
                        let created = TreeNode(
                            id: nodeID,
                            pathComponents: currentPath,
                            displayName: component,
                            parentID: parent.id
                        )
                        parent.children[component] = created
                        node = created
                    }
                } else {
                    if let existing = roots[component] {
                        node = existing
                    } else {
                        let created = TreeNode(
                            id: nodeID,
                            pathComponents: currentPath,
                            displayName: component,
                            parentID: nil
                        )
                        roots[component] = created
                        node = created
                    }
                }

                if isSource {
                    node.hasSourceDescendant = true
                } else {
                    node.hasDestinationDescendant = true
                }

                if index == components.count - 1 {
                    if isSource {
                        node.sourceFolder = folder
                    } else {
                        node.destinationFolder = folder
                    }
                }

                parentNode = node
            }
        }

        for folder in sourceFolders {
            insert(folder, isSource: true)
        }
        for folder in destinationFolders {
            insert(folder, isSource: false)
        }

        var rows: [FolderComparisonRow] = []
        var matchedCount = 0
        var missingCount = 0
        var destinationOnlyCount = 0
        var mismatchCount = 0
        var unavailableCount = 0

        func sortNodes(_ nodes: [TreeNode], depth: Int) -> [TreeNode] {
            nodes.sorted { lhs, rhs in
                if depth == 0 {
                    let lhsInbox = lhs.displayName.caseInsensitiveCompare("INBOX") == .orderedSame
                    let rhsInbox = rhs.displayName.caseInsensitiveCompare("INBOX") == .orderedSame
                    if lhsInbox != rhsInbox {
                        return lhsInbox
                    }
                }
                let cmp = lhs.displayName.localizedStandardCompare(rhs.displayName)
                if cmp != .orderedSame {
                    return cmp == .orderedAscending
                }
                return lhs.displayName < rhs.displayName
            }
        }

        func appendSubtree(_ nodes: [TreeNode], depth: Int) {
            for node in sortNodes(nodes, depth: depth) {
                let isImplicit = (node.sourceFolder == nil && node.destinationFolder == nil)
                let status = classify(node: node)

                if !isImplicit {
                    switch status {
                    case .matched:
                        matchedCount += 1
                    case .missingOnDestination:
                        missingCount += 1
                    case .destinationOnly:
                        destinationOnlyCount += 1
                    case .messageCountMismatch:
                        mismatchCount += 1
                    case .statusUnavailable:
                        unavailableCount += 1
                    }
                }

                let sortedChildren = Array(node.children.values)
                rows.append(
                    FolderComparisonRow(
                        id: node.id,
                        pathComponents: node.pathComponents,
                        displayName: node.displayName,
                        depth: depth,
                        parentID: node.parentID,
                        hasChildren: !sortedChildren.isEmpty,
                        sourceFolder: node.sourceFolder,
                        destinationFolder: node.destinationFolder,
                        isImplicitContainer: isImplicit,
                        status: status
                    )
                )

                if !sortedChildren.isEmpty {
                    appendSubtree(sortedChildren, depth: depth + 1)
                }
            }
        }

        appendSubtree(Array(roots.values), depth: 0)

        let summary = FolderComparisonSummary(
            sourceFolderCount: sourceFolders.count,
            destinationFolderCount: destinationFolders.count,
            sourceTotalMessages: sourceFolders.compactMap(\.messageCount).reduce(0, +),
            destinationTotalMessages: destinationFolders.compactMap(\.messageCount).reduce(0, +),
            matchedCount: matchedCount,
            missingOnDestinationCount: missingCount,
            destinationOnlyCount: destinationOnlyCount,
            messageCountDifferenceCount: mismatchCount,
            statusUnavailableCount: unavailableCount
        )

        return FolderComparisonResult(rows: rows, summary: summary, fetchedAt: fetchedAt)
    }

    private static func classify(node: TreeNode) -> FolderComparisonStatus {
        switch (node.sourceFolder, node.destinationFolder) {
        case (let source?, let destination?):
            if source.statusError != nil || destination.statusError != nil {
                return .statusUnavailable
            }
            if !source.isSelectable && !destination.isSelectable {
                return .matched
            }
            let sourceCount = source.messageCount ?? 0
            let destinationCount = destination.messageCount ?? 0
            if sourceCount == destinationCount {
                return .matched
            }
            return .messageCountMismatch(delta: destinationCount - sourceCount)

        case (.some, nil):
            return .missingOnDestination

        case (nil, .some):
            return .destinationOnly

        case (nil, nil):
            // Implicit hierarchy container synthesized from child paths.
            if node.hasSourceDescendant && !node.hasDestinationDescendant {
                return .missingOnDestination
            }
            if !node.hasSourceDescendant && node.hasDestinationDescendant {
                return .destinationOnly
            }
            return .matched
        }
    }
}
