import SwiftUI
import SwiftData

/// Inline, expandable folder hierarchy with create, sibling reorder, and delete.
/// Tapping a folder opens its detail; expansion only changes this screen's
/// session-local presentation and never mutates folder data.
struct FoldersScreen: View {
    #if EARSHOT_NAVIGATION_PREVIEW
    @Environment(PreviewLinks.self) private var links: PreviewLinks?
    @State private var pendingPin: PreviewLink?
    #endif
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Query(sort: [SortDescriptor(\PodcastFolder.sortOrder), SortDescriptor(\PodcastFolder.name)])
    private var folders: [PodcastFolder]
    @Query private var memberships: [FolderMembership]

    @State private var showingCreate = false
    @State private var pendingDelete: PodcastFolder?
    @State private var runFolder: PodcastFolder?
    @State private var expandedFolderIDs = Set<PersistentIdentifier>()
    @AccessibilityFocusState private var focusedFolderID: PersistentIdentifier?
    @AccessibilityFocusState private var focusEmptyState: Bool

    private var repository: FolderRepository { FolderRepository(context: context) }

    private var visibleItems: [FolderTreeItem] {
        FolderLogic.visibleHierarchy(from: folders) { folder in
            expandedFolderIDs.contains(folder.persistentModelID)
        }
    }

    var body: some View {
        Group {
            if folders.isEmpty {
                ContentUnavailableView {
                    Label("No folders yet", systemImage: "folder")
                } description: {
                    Text("Group your podcasts into folders to organize your library.")
                } actions: {
                    Button("Create folder") { startCreate() }
                }
                .accessibilityFocused($focusEmptyState)
            } else {
                let items = visibleItems
                let counts = membershipCounts
                let byParent = siblingsByParent
                List {
                    ForEach(Array(items.enumerated()), id: \.element.folder.persistentModelID) { index, item in
                        folderTreeRow(item, index: index, total: items.count,
                                      count: counts[item.folder.persistentModelID, default: 0],
                                      siblings: byParent[item.folder.parent?.persistentModelID, default: []])
                    }
                    // Dragging never reparents a folder. The flattened result is
                    // reduced back to the dragged folder's sibling group, so
                    // crossing expanded descendants only changes sibling order.
                    .onMove { offsets, destination in
                        moveVisible(offsets, destination: destination, items: items)
                    }
                }
            }
        }
        .navigationTitle("Folders")
        #if EARSHOT_NAVIGATION_PREVIEW
        .modifier(PreviewReplacement(pending: $pendingPin))
        #endif
        .navigationDestination(item: $runFolder) { FolderRunScreen(folder: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink("Folder run status") { FolderRunScreen() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    startCreate()
                } label: {
                    Label("Create folder", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingCreate) {
            FolderCreationSheet(
                actionTitle: "Create folder",
                explanation: "Choose Top level or a parent folder before creating. The new folder may be empty."
            ) { name, parentID in
                let created = try repository.createAndFile(
                    named: name, under: parentID, mode: nil
                )
                for ancestorID in created.ancestorIDs {
                    expandedFolderIDs.insert(ancestorID)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    Announcer.announce("Created folder \(created.spokenPath)")
                    focusedFolderID = created.id
                }
            }
        }
        .confirmationDialog(
            "Delete folder \(pendingDelete?.name ?? "this folder")?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { folder in
            Button("Delete folder", role: .destructive) { confirmDelete(folder) }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { _ in
            Text("This removes the folder. Your podcasts and their episodes are kept.")
        }
    }

    @ViewBuilder
    private func folderTreeRow(_ item: FolderTreeItem, index: Int, total: Int,
                               count: Int, siblings: [PodcastFolder]) -> some View {
        let folder = item.folder
        #if EARSHOT_NAVIGATION_PREVIEW
        let linkID = PreviewLink.folder(folder.persistentModelID)
        let actions = rowActions(for: item, siblings: siblings) + (links?.actions(linkID) { pendingPin = linkID } ?? [])
        #else
        let actions = rowActions(for: item, siblings: siblings)
        #endif
        let link = NavigationLink {
            FolderDetailScreen(folder: folder)
        } label: {
            rowContent(for: item, podcastCount: count)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityLabel(rowLabel(for: item, index: index, total: total, podcastCount: count))
        .accessibilityHint(rowHint(for: item))
        .accessibilityFocused($focusedFolderID, equals: folder.persistentModelID)
        .rotorActions(actions)

        let row = HStack(spacing: Spacing.sm) {
            link
            if item.hasChildren {
                Button {
                    toggle(item)
                } label: {
                    Image(systemName: item.isExpanded ? "chevron.down.circle" : "chevron.right.circle")
                        .accessibilityHidden(true)
                        .frame(minWidth: Spacing.minTouchTarget, minHeight: Spacing.minTouchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // The folder row already exposes this command through its
                // Actions rotor. Keep the visual control touchable without
                // adding a second VoiceOver flick stop.
                .accessibilityHidden(true)
            }
        }

        if voiceOverEnabled {
            row
        } else {
            // VoiceOver receives one explicit action source on the link. Sighted
            // users get the same stable actions through long-press plus the
            // existing delete swipe, without duplicating rotor entries.
            row
                .quickActionsContextMenu(actions)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        pendingDelete = folder
                    } label: {
                        Label("Delete folder", systemImage: "trash")
                    }
                }
        }
    }

    private func rowContent(for item: FolderTreeItem, podcastCount: Int) -> some View {
        let folder = item.folder
        let childCount = folder.children?.count ?? 0
        // Cap visual indentation so a deeply nested tree remains readable at
        // large Dynamic Type. VoiceOver receives the complete breadcrumb.
        let visualDepth = min(item.depth, 4)
        return HStack(spacing: Spacing.md) {
            Image(systemName: item.isExpanded ? "folder.fill" : "folder")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(folder.name).font(.headline)
                Text("^[\(childCount) subfolder](inflect: true), ^[\(podcastCount) podcast](inflect: true)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, CGFloat(visualDepth) * Spacing.lg)
    }

    private func rowLabel(for item: FolderTreeItem, index: Int, total: Int, podcastCount: Int) -> String {
        FolderTreeLabel.row(
            path: FolderLogic.folderPath(item.folder).map(\.name),
            subfolderCount: item.folder.children?.count ?? 0,
            podcastCount: podcastCount,
            isExpanded: item.hasChildren ? item.isExpanded : nil,
            position: index + 1,
            total: total
        )
    }

    // Derive both displays from this render’s query results. Keep duplicate
    // memberships and the existing sibling tie breakers.
    private var membershipCounts: [PersistentIdentifier: Int] {
        return memberships.reduce(into: [:]) { counts, membership in
            if let id = membership.folder?.persistentModelID { counts[id, default: 0] += 1 }
        }
    }

    private var siblingsByParent: [PersistentIdentifier?: [PodcastFolder]] {
        return Dictionary(grouping: folders) { $0.parent?.persistentModelID }
            .mapValues { $0.sorted(by: FolderLogic.siblingOrder) }
    }

    private func rowHint(for item: FolderTreeItem) -> String {
        if item.hasChildren {
            return "Opens this folder. Use the Actions rotor to expand, collapse, move, or delete it without dragging."
        }
        return "Opens this folder. Use the Actions rotor to move or delete it without dragging."
    }

    private func rowActions(for item: FolderTreeItem, siblings: [PodcastFolder]) -> [QuickActionItem] {
        let folder = item.folder
        guard let siblingIndex = siblings.firstIndex(where: {
            $0.persistentModelID == folder.persistentModelID
        }) else {
            return deleteAction(for: folder)
        }

        var actions: [QuickActionItem] = []
        if item.hasChildren {
            actions.append(
                QuickActionItem(
                    id: "toggleChildren",
                    label: FolderTreeLabel.toggleAction(isExpanded: item.isExpanded),
                    isDestructive: false
                ) {
                    toggle(item)
                }
            )
        }
        actions += QuickActionMoveLogic.targets(index: siblingIndex, count: siblings.count)
            .map { target in
                QuickActionItem(id: target.label, label: target.label, isDestructive: false) {
                    move(folder, within: siblings, target: target)
                }
            }
        actions += deleteAction(for: folder)
        actions.append(QuickActionItem(id: "playUnheardOldestFirst", label: "Play unplayed oldest first", isDestructive: false) {
            runFolder = folder
        })
        return actions
    }

    private func deleteAction(for folder: PodcastFolder) -> [QuickActionItem] {
        [
            QuickActionItem(
                id: "deleteFolder",
                label: "Delete folder",
                isDestructive: true
            ) {
                pendingDelete = folder
            },
        ]
    }

    private func toggle(_ item: FolderTreeItem) {
        let id = item.folder.persistentModelID
        let nowExpanded: Bool
        if expandedFolderIDs.contains(id) {
            expandedFolderIDs.remove(id)
            nowExpanded = false
        } else {
            expandedFolderIDs.insert(id)
            nowExpanded = true
        }
        Announcer.announce(
            FolderTreeLabel.toggleAnnouncement(
                name: item.folder.name,
                childCount: item.folder.children?.count ?? 0,
                isExpanded: nowExpanded
            )
        )
        // The disclosure button and any disappearing descendants should never
        // become a stranded VoiceOver target. Re-anchor on the stable folder row
        // after SwiftUI applies the visible-tree change.
        DispatchQueue.main.async {
            focusedFolderID = id
        }
    }

    private func startCreate() {
        showingCreate = true
    }

    /// Reorders only the dragged folder's siblings. Moving across visible rows
    /// from another level never reparents a folder.
    private func moveVisible(
        _ offsets: IndexSet,
        destination: Int,
        items: [FolderTreeItem]
    ) {
        guard offsets.count == 1, let source = offsets.first, items.indices.contains(source) else {
            return
        }
        guard let reorderedSiblings = FolderLogic.siblingOrderAfterVisibleMove(
            items,
            source: source,
            destination: destination
        ) else { return }
        repository.reorderFolders(reorderedSiblings)
    }

    private func move(
        _ folder: PodcastFolder,
        within siblings: [PodcastFolder],
        target: QuickActionMoveTarget
    ) {
        guard let index = siblings.firstIndex(where: {
            $0.persistentModelID == folder.persistentModelID
        }) else { return }
        var reordered = siblings
        reordered.move(fromOffsets: IndexSet(integer: index), toOffset: target.destinationOffset)
        repository.reorderFolders(reordered)
        Announcer.announce(
            FolderDetailLabel.moveAnnouncement(
                name: folder.name,
                position: target.resultingIndex + 1,
                count: siblings.count
            )
        )
        focusedFolderID = folder.persistentModelID
    }

    private func confirmDelete(_ folder: PodcastFolder) {
        let items = visibleItems
        let deletedIndex = items.firstIndex(where: {
            $0.folder.persistentModelID == folder.persistentModelID
        })
        let neighborID: PersistentIdentifier? = deletedIndex.flatMap { index in
            if items.indices.contains(index + 1) {
                return items[index + 1].folder.persistentModelID
            }
            if index > 0 {
                return items[index - 1].folder.persistentModelID
            }
            return nil
        }
        let id = folder.persistentModelID
        let name = folder.name
        expandedFolderIDs.remove(id)
        pendingDelete = nil
        repository.delete(folder)
        Announcer.announce("Deleted folder \(name)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if let neighborID {
                focusedFolderID = neighborID
            } else {
                focusEmptyState = true
            }
        }
    }
}
