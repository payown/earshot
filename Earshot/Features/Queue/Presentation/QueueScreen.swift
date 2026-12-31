import Combine
import SwiftUI
import SwiftData

private struct QueueDownloadAllRequest: Identifiable {
    let id = UUID()
    let candidates: [Episode]
    let episodes: [Episode]
    let eligibleCount: Int
    let skippedCount: Int
    let deferredCount: Int
    let scope: String

    init(candidates: [Episode], scope: String) {
        let plan = ManualDownloadBatchPlan.make(statuses: candidates.map(\.downloadStatus))
        self.candidates = candidates
        episodes = plan.selectedIndices.map { candidates[$0] }
        eligibleCount = plan.eligibleCount
        skippedCount = plan.skippedCount
        deferredCount = plan.deferredCount
        self.scope = scope
    }
}

private enum QueueLineupRequest: Identifiable {
    case save(queueCount: Int, replacing: Int)
    case apply(savedCount: Int)
    case clear(savedCount: Int)

    var id: String {
        switch self {
        case .save: "save"
        case .apply: "apply"
        case .clear: "clear"
        }
    }

    var title: String {
        switch self {
        case let .save(queueCount, replacing):
            return replacing > 0
                ? "Replace the saved lineup with \(min(queueCount, QueueLineupStore.maximumEpisodeCount)) episodes?"
                : "Save \(min(queueCount, QueueLineupStore.maximumEpisodeCount)) episodes as a lineup?"
        case let .apply(savedCount):
            return "Apply the saved \(savedCount)-episode lineup?"
        case let .clear(savedCount):
            return "Clear the saved \(savedCount)-episode lineup?"
        }
    }
}

enum QueuePickedItem: Equatable {
    case episode(PersistentIdentifier, QueueGroup.Kind?)
    case group(QueueGroup.Kind)
}

/// The play queue. Flat, grouped by podcast, or grouped by folder, with drag reorder for sighted
/// users and VoiceOver custom actions so reordering never depends on a drag.
/// Flat moves use absolute position; grouped row moves stay within the current
/// podcast or folder. Group headings move entire groups. Pick-up/drop actions
/// support exact placement while preserving group membership.
struct QueueScreen: View {
    @Environment(\.accessibilityVoiceOverEnabled) private var useVoiceOver
    @State private var tableMove: GroupTableBridge.MoveFocus?
    @Environment(AppRuntime.self) private var runtime
    @Environment(\.modelContext) private var context
    @Environment(PlayerService.self) private var player
    @Environment(DownloadManager.self) private var downloads
    @Environment(QuickActionStore.self) private var quickActions
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Query(sort: \QueueItem.position) private var items: [QueueItem]

    @State private var positionCache = QueuePlaybackPositions.Cache()
    @State private var confirmingClearQueue = false
    @State private var showNotesEpisode: Episode?
    @State private var sharingEpisode: Episode?
    @State private var bookmarksEpisode: Episode?
    @State private var exportEpisode: Episode?
    @State private var exportTranscriptEpisode: Episode?
    @State private var folderPickRequest: FolderPickRequest?
    @State private var pendingUnfollow: Podcast?
    @State private var unfollowFeedbackState = UnfollowFeedbackState()
    @State private var selectedDetailEpisode: Episode?
    @State private var compactDetailEpisode: Episode?
    @State private var isWide = false
    // The in-place `.searchable` filter (#457, Part A). Pure presentation: the
    // queue itself is never touched — rows are hidden from display only.
    @State private var searchText = ""
    @State private var downloadAllRequest: QueueDownloadAllRequest?
    @State private var lineupRequest: QueueLineupRequest?
    @State private var savedLineupCount = 0
    @State private var isEnrollingDownloads = false
    @State private var pickedItem: QueuePickedItem?
    @State private var selection = MultiSelectState()
    @State private var isBulkMutation = false
    @State private var pendingBulkPlayed: Bool?
    @State private var queueEditMode: EditMode = .inactive
    @AccessibilityFocusState private var focusSelectButton: Bool
    @AccessibilityFocusState private var focusEmptyQueue: Bool
    @AccessibilityFocusState private var focusedEpisode: PersistentIdentifier?
    @AccessibilityFocusState private var focusedGroup: QueueGroup.Kind?
    @AccessibilityFocusState private var focusLaunchHeading: Bool

    private var repo: QueueRepository { QueueRepository(context: context) }
    private var lineupStore: QueueLineupStore { QueueLineupStore(context: context) }
    private var episodes: [Episode] { items.compactMap(\.episode) }

    /// Whether the search field holds a real (non-whitespace) query. Gates the
    /// no-match state and disables drag reorder / Edit while filtering, since
    /// move indices against a partial list would be wrong (#457).
    private var searchActive: Bool { EpisodeSearchFilter.isActive(searchText) }

    /// Drives the three-way display from the persisted
    /// ``SettingsKey/groupQueueEpisodes`` setting, so the choice survives
    /// navigation and relaunch and stays in sync with the App Settings toggle.
    /// Writing through it announces the change for VoiceOver (Flutter parity).
    private var queueGrouping: Binding<QueueGrouping> {
        Binding(
            get: { settings.queueGrouping },
            set: { mode in
                settings.queueGrouping = mode
                Announcer.announce(mode.announcement)
            }
        )
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = ListDetailLayoutPolicy.usesTwoPanes(
                width: geometry.size.width, accessibilityText: dynamicTypeSize.isAccessibilitySize
            )
            HStack(spacing: 0) {
                content
                    .frame(width: wide ? geometry.size.width * 0.5 : nil)
                    .frame(maxWidth: wide ? nil : .infinity)
                if wide {
                    Divider()
                    Group {
                        if let episode = selectedDetailEpisode, !episode.isDeleted {
                            EpisodeDetailPane(episode: episode)
                        } else {
                            ContentUnavailableView(
                                "Select an episode",
                                systemImage: "list.bullet",
                                description: Text("Choose a Queue episode to read its information and show notes.")
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .onAppear { isWide = wide }
            .onChange(of: wide) { oldValue, newValue in
                isWide = newValue
                if oldValue && !newValue, compactDetailEpisode == nil {
                    compactDetailEpisode = selectedDetailEpisode
                } else if !oldValue && newValue {
                    compactDetailEpisode = nil
                }
            }
        }
            // Mirrors the Inbox pattern (#422): a plain `navigationTitle` keeps the
            // bar's title identity (back-button context) while `.inline` collapses
            // the large title out of the scrollable content area. The visible,
            // heading-trait "Queue" rides on the `.principal` toolbar item below.
            // Without this, the large title lives in the content area and VoiceOver
            // sweeps the trailing "Queue options" bar item before reaching it, so
            // options was announced before the heading (#490).
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            // In-place search filter (#457, Part A). Standard accessible
            // `.searchable` field; the match count is announced on SUBMIT only —
            // never per keystroke, never while the field is empty — while the
            // list itself narrows live as the user types.
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search queue")
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .onSubmit(of: .search) { announceMatches() }
            .toolbar { toolbar }
            .modifier(DiscoverEntry())
            .safeAreaInset(edge: .bottom) {
                if selection.isSelecting {
                    let count = episodes.filter { selection.isSelected($0.persistentModelID)
                        && EpisodeSearchFilter.matches($0, query: searchText) }.count
                    MultiSelectBar(
                        count: count,
                        primary: MultiSelectAction(
                            id: "removeFromQueue",
                            title: count == 0 ? "Remove from Queue" : "Remove \(EpisodeBatchLabel.episodePhrase(count)) from Queue",
                            systemImage: "text.badge.minus",
                            isDestructive: true,
                            handler: { removeSelectedFromQueue() }
                        ),
                        secondary: [
                            MultiSelectAction(
                                id: "download",
                                title: count == 0 ? "Download selected" : "Download \(EpisodeBatchLabel.episodePhrase(count))",
                                systemImage: "arrow.down.circle",
                                handler: {
                                    let current = repo.queue().filter {
                                        selection.isSelected($0.persistentModelID)
                                            && EpisodeSearchFilter.matches($0, query: searchText)
                                    }
                                    guard !current.isEmpty else { return }
                                    downloadAllRequest = QueueDownloadAllRequest(
                                        candidates: current, scope: "selected Queue episodes"
                                    )
                                }
                            ),
                            MultiSelectAction(
                                id: "markPlayed",
                                title: EpisodeBatchLabel.markPlayed(count: count),
                                systemImage: "checkmark.circle",
                                handler: { pendingBulkPlayed = true }
                            ),
                            MultiSelectAction(
                                id: "markUnplayed",
                                title: EpisodeBatchLabel.markUnplayed(count: count),
                                systemImage: "arrow.uturn.backward.circle",
                                handler: { pendingBulkPlayed = false }
                            ),
                        ],
                        announcementNoun: "episode"
                    )
                    .disabled(isBulkMutation)
                }
            }
            .confirmationDialog(
                pendingBulkPlayed == true ? "Mark selected Queue episodes as played?"
                    : "Mark selected Queue episodes as unplayed?",
                isPresented: Binding(
                    get: { pendingBulkPlayed != nil },
                    set: { if !$0 { pendingBulkPlayed = nil } }
                ), titleVisibility: .visible
            ) {
                if let played = pendingBulkPlayed {
                    Button(played ? "Mark as played" : "Mark as unplayed") {
                        pendingBulkPlayed = nil
                        markSelectedPlayed(played)
                    }
                }
                Button("Cancel", role: .cancel) { pendingBulkPlayed = nil }
            } message: {
                Text("Only the selected episodes still in Queue will change. Keep finished episodes in Queue determines whether played episodes remain queued.")
            }
            .alert("Clear the entire Queue?", isPresented: $confirmingClearQueue) {
                Button("Clear entire Queue", role: .destructive) {
                    let saved = repo.clear()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        focusLaunchHeading = true
                        Announcer.announce(saved ? "Queue cleared" : "Could not clear Queue. Please try again.")
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Removes all \(episodes.count) episodes from Queue, including episodes hidden by search. " + (settings.deleteDownloadAfterPlayed ? "Downloaded audio may be deleted unless it was kept until removed." : "Downloaded audio is kept."))
            }
            .confirmationDialog(
                downloadAllRequest.map {
                    $0.deferredCount > 0
                        ? "Download the next \($0.episodes.count) episodes?"
                        : "Download \($0.episodes.count) episodes?"
                }
                    ?? "Download episodes?",
                isPresented: Binding(
                    get: { downloadAllRequest != nil },
                    set: { if !$0 { downloadAllRequest = nil } }
                ),
                titleVisibility: .visible,
                presenting: downloadAllRequest
            ) { request in
                Button("Download \(request.episodes.count) episodes") {
                    startDownloadAll(request)
                    if selection.isSelecting { endSelection(announce: false) }
                }
                .disabled(request.episodes.isEmpty)
                Button("Cancel", role: .cancel) { downloadAllRequest = nil }
            } message: { request in
                if request.deferredCount > 0 {
                    Text("\(request.eligibleCount) episodes in the \(request.scope) are eligible. This starts the next \(request.episodes.count) and leaves \(request.deferredCount) for a later batch. \(request.skippedCount) downloaded or active episodes are skipped.")
                } else {
                    Text("Downloads all \(request.eligibleCount) eligible episodes in the \(request.scope). \(request.skippedCount) downloaded or active episodes are skipped.")
                }
            }
            .confirmationDialog(
                lineupRequest?.title ?? "Lineup options",
                isPresented: Binding(
                    get: { lineupRequest != nil },
                    set: { if !$0 { lineupRequest = nil } }
                ),
                titleVisibility: .visible,
                presenting: lineupRequest
            ) { request in
                switch request {
                case let .save(queueCount, replacing):
                    Button(replacing > 0 ? "Replace saved lineup" : "Save lineup") {
                        let report = lineupStore.save(episodes)
                        savedLineupCount = report.savedCount
                        lineupRequest = nil
                        Announcer.announce(report.announcement, assertive: true)
                    }
                    .disabled(queueCount == 0)
                    Button("Cancel", role: .cancel) { lineupRequest = nil }
                case .apply:
                    Button("Apply lineup") {
                        let report = lineupStore.apply(to: repo)
                        lineupRequest = nil
                        Announcer.announce(report.announcement, assertive: true)
                    }
                    Button("Cancel", role: .cancel) { lineupRequest = nil }
                case .clear:
                    Button("Clear saved lineup", role: .destructive) {
                        lineupStore.clear()
                        savedLineupCount = 0
                        lineupRequest = nil
                        Announcer.announce("Saved lineup cleared", assertive: true)
                    }
                    Button("Cancel", role: .cancel) { lineupRequest = nil }
                }
            } message: { request in
                switch request {
                case let .save(queueCount, _):
                    if queueCount > QueueLineupStore.maximumEpisodeCount {
                        Text("A lineup saves specific episodes and their order so you can add them to the front of your Queue later using Apply saved lineup. The first \(QueueLineupStore.maximumEpisodeCount) episodes will be saved; \(queueCount - QueueLineupStore.maximumEpisodeCount) later episodes will be omitted. Played or unavailable episodes are skipped when applying it. New episodes are not added to the saved lineup automatically.")
                    } else {
                        Text("A lineup saves specific episodes and their order so you can add them to the front of your Queue later using Apply saved lineup. Played or unavailable episodes are skipped when applying it. New episodes are not added to the saved lineup automatically.")
                    }
                case .apply:
                    Text("Saved episodes move to the front in order. Other queued episodes stay after them. Unavailable or played episodes are skipped.")
                case .clear:
                    Text("Removes the reusable lineup only. Your current Queue is unchanged.")
                }
            }
            .sheet(item: $showNotesEpisode) { ShowNotesView(episode: $0) }
            .sheet(item: $bookmarksEpisode) { BookmarksListView(episode: $0) }
            .sheet(item: $sharingEpisode) { episode in
                ShareSheet(items: EpisodeShareItems.make(title: episode.title, audioURL: episode.audioURL))
            }
            .episodeAudioExport($exportEpisode)
            .episodeTranscriptExport($exportTranscriptEpisode)
            .folderPicker($folderPickRequest)
            .confirmationDialog(
                "Unfollow \(pendingUnfollow?.title ?? "this podcast")?",
                isPresented: Binding(
                    get: { pendingUnfollow != nil },
                    set: { if !$0 { pendingUnfollow = nil } }
                ), titleVisibility: .visible, presenting: pendingUnfollow
            ) { podcast in
                Button("Unfollow", role: .destructive) {
                    guard unfollowFeedbackState.begin(podcast) else { return }
                    let targetID = podcast.persistentModelID
                    let focusedWasRemoved = items.contains {
                        $0.episode?.persistentModelID == focusedEpisode
                            && $0.episode?.podcast?.persistentModelID == targetID
                    }
                    let originallyFocusedID = focusedEpisode
                    Task {
                        await UnfollowFeedbackState.holdForUITestIfRequested()
                        let title = podcast.displayName
                        let removed = await SubscriptionRepository(context: context).unsubscribeInBackground(podcast)
                        pendingUnfollow = nil
                        unfollowFeedbackState.finish(succeeded: removed)
                        if removed {
                            if focusedWasRemoved {
                                DispatchQueue.main.async {
                                    // Do not take focus back from a surviving row
                                    // the listener reached during removal.
                                    guard focusedEpisode == originallyFocusedID
                                        || focusedEpisode == nil else { return }
                                    let survivingID = items.compactMap(\.episode).first {
                                        $0.podcast?.persistentModelID != targetID
                                    }?.persistentModelID
                                    if let survivingID { focusedEpisode = survivingID }
                                    else { focusLaunchHeading = true }
                                }
                            }
                            Announcer.announce("Unfollowed \(title)")
                        }
                    }
                }
                Button("Cancel", role: .cancel) { pendingUnfollow = nil }
            } message: { podcast in
                Text("This removes \(podcast.displayName) and its episodes from your library. This can't be undone.")
            }
            .unfollowFeedback($unfollowFeedbackState)
            .episodeDetailSheet($compactDetailEpisode)
        .onReceive(NotificationCenter.default.publisher(for: .earshotWillDeleteEpisodes)
            .receive(on: DispatchQueue.main)) { note in
            if EpisodeDetailSelection.isAffected(selectedDetailEpisode, by: note, in: context) {
                selectedDetailEpisode = nil
            }
            if EpisodeDetailSelection.isAffected(compactDetailEpisode, by: note, in: context) {
                compactDetailEpisode = nil
            }
        }
            .onAppear {
                savedLineupCount = lineupStore.savedCount
                requestLaunchHeadingFocus()
            }
            .onReceive(
                NotificationCenter.default.publisher(for: .earshotCloudKitImportDidFinish)
            ) { _ in
                savedLineupCount = lineupStore.savedCount
            }
            .onChange(of: runtime.launchFocusRequest) { _, _ in
                requestLaunchHeadingFocus()
            }
            .onChange(of: settings.queueGrouping) { _, _ in pickedItem = nil }
            .onChange(of: searchText) { _, _ in
                if selection.isSelecting { selection.clear() }
                if searchActive { queueEditMode = .inactive }
            }
            .onChange(of: episodes.map(\.persistentModelID)) { old, new in
                guard selection.isSelecting, let focusedEpisode,
                      old.contains(focusedEpisode), !new.contains(focusedEpisode) else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    guard selection.isSelecting, self.focusedEpisode == focusedEpisode else { return }
                    self.focusedEpisode = nil
                    if new.isEmpty { focusEmptyQueue = true }
                    else { focusSelectButton = true }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        let ordered = episodes
        if ordered.isEmpty {
            ContentUnavailableView(
                "Queue is empty",
                systemImage: "list.bullet",
                description: Text("Episodes you add to the queue appear here.")
            )
            .accessibilityFocused($focusEmptyQueue)
        } else if searchActive && EpisodeSearchFilter.filter(ordered, query: searchText).isEmpty {
            // A search is active and nothing in the queue matches — covers both
            // flat and grouped modes (a group survives filtering only if one of
            // its episodes matches, so no-match overall means no groups either).
            NoSearchMatchesView(query: searchText)
        } else if settings.queueGrouping == .none {
            flatList(ordered)
        } else {
            groupedList(positions: positionCache.positions(for: ordered))
        }
    }

    // MARK: Flat

    private func flatList(_ queueEpisodes: [Episode]) -> some View {
        // Resolve relationships once per render, not once per realized row just
        // to count the queue. Keep this local so query changes rebuild it.
        let total = queueEpisodes.count
        // Filter WITHOUT re-numbering: `index` stays each row's position in the
        // full queue, so a filtered row still speaks its true "position X of Y"
        // (#457) — X is where the episode actually sits, Y the whole queue.
        // With no search active this passes every row through unchanged.
        let indexed = Array(queueEpisodes.enumerated()).filter {
            EpisodeSearchFilter.matches($0.element, query: searchText)
        }
        return List {
            ForEach(indexed, id: \.element.persistentModelID) { index, episode in
                row(episode, position: index + 1, total: total, moveMode: .flat)
                    .moveDisabled(queueEditMode != .active || selection.isSelecting || searchActive)
            }
            // Drag reorder is suspended while a search narrows the list: move
            // destination indices refer to the visible subset, not real queue
            // positions, so a drop would land in the wrong place. The rotor
            // move actions (which address the real queue) keep working.
            .onMove { from, to in
                guard queueEditMode == .active && !searchActive && !selection.isSelecting else { return }
                handleMove(from, to)
            }
        }
        .environment(\.editMode, $queueEditMode)
    }

    // MARK: Grouped

    @ViewBuilder
    private func groupedList(positions: QueuePlaybackPositions) -> some View {
        if settings.queueGrouping == .folder {
            let folderGrouping = repo.groupedQueueByFolder()
            groupedList(
                positions: positions, groups: filtered(folderGrouping.groups),
                moveMode: .groupedByFolder(resolution: folderGrouping.resolution),
                folderGrouping: folderGrouping
            )
        } else {
            groupedList(
                positions: positions, groups: filtered(repo.groupedQueue()),
                moveMode: .grouped,
                folderGrouping: nil
            )
        }
    }

    /// Filters within each group and hides groups the search empties. The
    /// header count therefore matches the rows VoiceOver will traverse.
    private func filtered(_ groups: [QueueGroup]) -> [QueueGroup] {
        groups.compactMap { group in
            let matching = EpisodeSearchFilter.filter(group.episodes, query: searchText)
            guard !matching.isEmpty else { return nil }
            return QueueGroup(
                kind: group.kind,
                title: (group.podcast?.displayName ?? group.title),
                episodes: matching,
                podcast: group.podcast
            )
        }
    }

    @ViewBuilder
    private func groupedList(
        positions: QueuePlaybackPositions, groups: [QueueGroup],
        moveMode: QueueMoveMode,
        folderGrouping: QueueFolderGrouping?
    ) -> some View {
        if useVoiceOver && !selection.isSelecting && queueEditMode != .active,
           let presentation = GroupTableState(groups: groups, mode: moveMode, picked: pickedItem,
               detail: selectedDetailEpisode?.persistentModelID, order: quickActions.queueActions, size: dynamicTypeSize,
               positions: positions) {
            GroupTableBridge(
                moveFocus: tableMove, state: presentation,
                actions: { groupHeaderActions($0, folderGrouping: folderGrouping) },
                content: { episode, kind in
                    AnyView(row(episode, position: positions[episode.persistentModelID],
                                total: positions.total, moveMode: moveMode,
                                displayedGroups: groups, groupKind: kind)
                        .environment(runtime).environment(settings).environment(quickActions)
                        .environment(player).environment(downloads).environment(\.modelContext, context)
                        .environment(\.dynamicTypeSize, dynamicTypeSize))
                })
        } else {
            swiftUIGroupList(positions: positions, groups: groups, moveMode: moveMode, folderGrouping: folderGrouping)
        }
    }

    private func swiftUIGroupList(positions: QueuePlaybackPositions, groups: [QueueGroup], moveMode: QueueMoveMode,
                                  folderGrouping: QueueFolderGrouping?) -> some View {
        // Filter within each group and hide groups the search empties (#457).
        // The header's "N episodes" count then reflects the visible rows, which
        // is what a VoiceOver user is about to traverse.
        return List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.episodes) { episode in
                        row(
                            episode,
                            position: positions[episode.persistentModelID],
                            total: positions.total,
                            moveMode: moveMode,
                            displayedGroups: groups,
                            groupKind: group.kind
                        )
                        .moveDisabled(queueEditMode != .active || selection.isSelecting || searchActive)
                    }
                    .onMove { from, to in
                        guard queueEditMode == .active && !searchActive && !selection.isSelecting else { return }
                        handleGroupedMove(group, moveMode: moveMode, from: from, to: to)
                    }
                } header: {
                    groupHeader(group, folderGrouping: folderGrouping)
                }
            }
        }
        .environment(\.editMode, $queueEditMode)
    }

    /// A single heading element per group. It carries the `.isHeader` trait and
    /// is announced as "[Podcast], N episodes". The group-level actions
    /// live in the VoiceOver Actions rotor on this one element — no second focusable
    /// button — so reordering and playback never depend on a drag gesture.
    /// The explicit `.accessibilityLabel` overrides the child `Text`, so only
    /// one heading node exists (the SwiftUI analogue of the explicit-label +
    /// ExcludeSemantics pattern). Only Play Group starts audio; the three
    /// sort/shuffle actions reorder the group in place without starting playback.
    private func groupHeader(_ group: QueueGroup, folderGrouping: QueueFolderGrouping?) -> some View {
        let count = group.episodes.count
        let countPhrase = count == 1 ? "1 episode" : "\(count) episodes"

        return Text((group.podcast?.displayName ?? group.title))
            .foregroundStyle(AppColor.primaryText)
            .accessibilityLabel("\((group.podcast?.displayName ?? group.title)), \(countPhrase)")
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($focusedGroup, equals: group.kind)
            // Routed through the shared helper so the rotor announces Play
            // Group first and Shuffle Group last — the designed order — despite
            // the OS's reversed emission (#572, #577).
            .rotorActions(groupHeaderActions(group, folderGrouping: folderGrouping))
    }

    /// The group header's rotor actions in DESIGNED announce order. Play Group
    /// starts playback; the move and sort/shuffle actions only reorder in place
    /// (their @discardableResult Episode?, where any, is ignored) — they never
    /// start audio.
    private func groupHeaderActions(
        _ group: QueueGroup, folderGrouping: QueueFolderGrouping?
    ) -> [QuickActionItem] {
        var actions = [
            QuickActionItem(id: "playGroup", label: "Play Group", isDestructive: false) {
                if let episode = playGroup(group, folderGrouping: folderGrouping) {
                    // playFromEpisodeList so Play Group honors #562 (Item 1).
                    player.playFromEpisodeList(episode, origin: group.playbackOrigin)
                    Announcer.announce("Playing \((group.podcast?.displayName ?? group.title))")
                }
            },
            QuickActionItem(id: "moveGroupUp", label: "Move Group Up", isDestructive: false) {
                // Announce + refocus only on a real move; an edge no-op
                // (group already first / last) must stay silent.
                if moveGroupUp(group, folderGrouping: folderGrouping) {
                    Announcer.announce("Moved \((group.podcast?.displayName ?? group.title)) up")
                    refocusMovedGroup(group.kind)
                }
            },
            QuickActionItem(id: "moveGroupDown", label: "Move Group Down", isDestructive: false) {
                if moveGroupDown(group, folderGrouping: folderGrouping) {
                    Announcer.announce("Moved \((group.podcast?.displayName ?? group.title)) down")
                    refocusMovedGroup(group.kind)
                }
            },
            QuickActionItem(id: "moveGroupToTop", label: "Move Group to Top", isDestructive: false) {
                if moveGroupToTop(group, folderGrouping: folderGrouping) {
                    Announcer.announce("Moved \(group.title) to top")
                    refocusMovedGroup(group.kind)
                }
            },
            QuickActionItem(id: "moveGroupToBottom", label: "Move Group to Bottom", isDestructive: false) {
                if moveGroupToBottom(group, folderGrouping: folderGrouping) {
                    Announcer.announce("Moved \(group.title) to bottom")
                    refocusMovedGroup(group.kind)
                }
            },
            QuickActionItem(id: "sortNewest", label: "Sort Newest First", isDestructive: false) {
                sortNewest(group, folderGrouping: folderGrouping)
                Announcer.announce("Sorted newest first")
            },
            QuickActionItem(id: "sortOldest", label: "Sort Oldest First", isDestructive: false) {
                sortOldest(group, folderGrouping: folderGrouping)
                Announcer.announce("Sorted oldest first")
            },
            QuickActionItem(id: "shuffleGroup", label: "Shuffle Group", isDestructive: false) {
                shuffleGroup(group, folderGrouping: folderGrouping)
                Announcer.announce("Shuffled")
            },
        ]
        if let pickedItem {
            if case let .group(source) = pickedItem, source != group.kind {
                actions.append(QuickActionItem(id: "dropGroupBefore", label: "Drop group before", isDestructive: false) {
                    dropGroup(source, on: group, after: false, folderGrouping: folderGrouping)
                })
                actions.append(QuickActionItem(id: "dropGroupAfter", label: "Drop group after", isDestructive: false) {
                    dropGroup(source, on: group, after: true, folderGrouping: folderGrouping)
                })
            }
            actions.append(QuickActionItem(id: "cancelMove", label: "Cancel move", isDestructive: false) {
                self.pickedItem = nil
                Announcer.announce("Move cancelled")
            })
        } else {
            actions.append(QuickActionItem(id: "pickUpGroup", label: "Pick up group", isDestructive: false) {
                self.pickedItem = .group(group.kind)
                Announcer.announce("Picked up \(group.title). Find a group and choose Drop group before or after.")
            })
        }
        return actions
    }

    private func refocusMovedGroup(_ kind: QueueGroup.Kind) {
        if useVoiceOver { tableMove = .init(kind: kind) }
        focusedGroup = kind
    }

    private func dropGroup(_ source: QueueGroup.Kind, on destination: QueueGroup,
                           after: Bool, folderGrouping: QueueFolderGrouping?) {
        if repo.moveGroup(source, relativeTo: destination.kind,
                          resolution: folderGrouping?.resolution, after: after) {
            pickedItem = nil
            refocusMovedGroup(source)
            Announcer.announce("Moved group \(after ? "after" : "before") \(destination.title)")
        }
    }

    private func playGroup(_ group: QueueGroup, folderGrouping: QueueFolderGrouping?) -> Episode? {
        if let podcast = group.podcast { return repo.playGroup(podcast) }
        guard let folderGrouping else { return nil }
        return repo.playGroup(group.kind, resolution: folderGrouping.resolution)
    }

    private func moveGroupUp(_ group: QueueGroup, folderGrouping: QueueFolderGrouping?) -> Bool {
        if let podcast = group.podcast { return repo.moveGroupUp(podcast) }
        guard let folderGrouping else { return false }
        return repo.moveGroupUp(group.kind, resolution: folderGrouping.resolution)
    }

    private func moveGroupDown(_ group: QueueGroup, folderGrouping: QueueFolderGrouping?) -> Bool {
        if let podcast = group.podcast { return repo.moveGroupDown(podcast) }
        guard let folderGrouping else { return false }
        return repo.moveGroupDown(group.kind, resolution: folderGrouping.resolution)
    }

    private func moveGroupToTop(_ group: QueueGroup, folderGrouping: QueueFolderGrouping?) -> Bool {
        if let podcast = group.podcast { return repo.moveGroupToTop(podcast) }
        guard let folderGrouping else { return false }
        return repo.moveGroupToTop(group.kind, resolution: folderGrouping.resolution)
    }

    private func moveGroupToBottom(_ group: QueueGroup, folderGrouping: QueueFolderGrouping?) -> Bool {
        if let podcast = group.podcast { return repo.moveGroupToBottom(podcast) }
        guard let folderGrouping else { return false }
        return repo.moveGroupToBottom(group.kind, resolution: folderGrouping.resolution)
    }

    private func sortNewest(_ group: QueueGroup, folderGrouping: QueueFolderGrouping?) {
        if let podcast = group.podcast {
            repo.playNewestFirst(podcast)
            return
        }
        guard let folderGrouping else { return }
        repo.sortFolderGroup(group.kind, resolution: folderGrouping.resolution, newestFirst: true)
    }

    private func sortOldest(_ group: QueueGroup, folderGrouping: QueueFolderGrouping?) {
        if let podcast = group.podcast {
            repo.playOldestFirst(podcast)
            return
        }
        guard let folderGrouping else { return }
        repo.sortFolderGroup(group.kind, resolution: folderGrouping.resolution, newestFirst: false)
    }

    private func shuffleGroup(_ group: QueueGroup, folderGrouping: QueueFolderGrouping?) {
        if let podcast = group.podcast {
            repo.shuffleGroup(podcast)
            return
        }
        guard let folderGrouping else { return }
        repo.shuffleGroup(group.kind, resolution: folderGrouping.resolution)
    }

    // MARK: Row

    @ViewBuilder
    private func row(
        _ episode: Episode,
        position: Int?,
        total: Int?,
        moveMode: QueueMoveMode,
        displayedGroups: [QueueGroup] = [],
        groupKind: QueueGroup.Kind? = nil
    ) -> some View {
        if selection.isSelecting {
            EpisodeSelectableRow(
                episode: episode,
                includesPodcastName: true,
                isQueued: true,
                isInInbox: false,
                isSelected: selection.isSelected(episode.persistentModelID),
                onToggle: { selection.toggle(episode.persistentModelID) }
            )
            .disabled(isBulkMutation)
            .accessibilityFocused($focusedEpisode, equals: episode.persistentModelID)
        } else {
        QueueRow(
            episode: episode,
            isDetailSelected: selectedDetailEpisode?.persistentModelID == episode.persistentModelID,
            onSelect: {
                selectedDetailEpisode = episode
                if !isWide { compactDetailEpisode = episode }
            },
            position: position,
            total: total,
            moveMode: moveMode,
            isReordering: queueEditMode == .active,
            focusedEpisode: $focusedEpisode,
            actions: availableQueueActions(order: quickActions.queueActions, moveMode: moveMode, episode: episode)
                .filter { $0 != .pickUpToDrag || pickedItem == nil },
            supplementalActions: episodeMoveActions(episode, moveMode: moveMode, groupKind: groupKind),
            performAction: { action in
                if action == .openEpisodeDetails {
                    selectedDetailEpisode = episode
                    if !isWide { compactDetailEpisode = episode }
                    return
                }
                if action == .pickUpToDrag {
                    guard pickedItem == nil,
                          repo.queue().contains(where: { $0.persistentModelID == episode.persistentModelID })
                    else { return }
                    pickedItem = .episode(episode.persistentModelID, groupKind)
                    Announcer.announce("Picked up \(episode.title). Find an episode in this group and choose Drop before or after.")
                    return
                }
                buildQueueActions(
                    episode: episode,
                    order: [action],
                    moveMode: moveMode,
                    player: player,
                    downloads: downloads,
                    context: context,
                    onShowNotes: { showNotesEpisode = episode },
                    onFocus: { focusedEpisode = $0 },
                    onShare: { sharingEpisode = episode },
                    onBookmarks: { bookmarksEpisode = episode },
                    onExport: { exportEpisode = episode },
                    onExportTranscript: { exportTranscriptEpisode = episode },
                    onAddToFolder: { folderPickRequest = .episode($0, mode: .add) },
                    onMoveToFolder: { folderPickRequest = .episode($0, mode: .move) },
                    onUnfollow: { pendingUnfollow = episode.podcast },
                    // Resolve the displayed order only when removal is activated,
                    // never while SwiftUI is recycling queue rows.
                    visibleQueue: {
                        let ordered = displayedQueueOrder(
                            moveMode: moveMode, flat: repo.queue(), grouped: displayedGroups
                        )
                        return EpisodeSearchFilter.filter(ordered, query: searchText)
                    }
                ).first?.run()
            }
        )
        }
    }

    private func episodeMoveActions(_ episode: Episode, moveMode: QueueMoveMode,
                                    groupKind: QueueGroup.Kind?) -> [QuickActionItem] {
        let episodeID = episode.persistentModelID
        if let pickedItem {
            var actions: [QuickActionItem] = []
            if case let .episode(sourceID, sourceGroup) = pickedItem,
               sourceID != episodeID, sourceGroup == groupKind {
                actions.append(QuickActionItem(id: "dropBefore", label: "Drop before", isDestructive: false) {
                    dropEpisode(sourceID, on: episodeID, after: false, mode: moveMode)
                })
                actions.append(QuickActionItem(id: "dropAfter", label: "Drop after", isDestructive: false) {
                    dropEpisode(sourceID, on: episodeID, after: true, mode: moveMode)
                })
            }
            actions.append(QuickActionItem(id: "cancelMove", label: "Cancel move", isDestructive: false) {
                self.pickedItem = nil
                Announcer.announce("Move cancelled")
            })
            return actions
        }
        return []
    }

    private func dropEpisode(_ sourceID: PersistentIdentifier, on destinationID: PersistentIdentifier,
                             after: Bool, mode: QueueMoveMode) {
        let current = repo.queue()
        guard let source = current.first(where: { $0.persistentModelID == sourceID }),
              let destination = current.first(where: { $0.persistentModelID == destinationID }) else {
            pickedItem = nil
            Announcer.announce("Move cancelled because an episode is no longer in Queue")
            return
        }
        if repo.move(source, relativeTo: destination, after: after, mode: mode) {
            pickedItem = nil
            focusedEpisode = sourceID
            Announcer.announce("Moved \(source.title) \(after ? "after" : "before") \(destination.title)")
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // The on-screen "Queue" heading. A `.principal` bar element is traversed
        // before the trailing "Queue options", so the heading is announced first
        // (and carries the heading trait). Mirrors InboxScreen's principal heading.
        ToolbarItem(placement: .principal) {
            Text("Queue")
                .font(.headline)
                .dynamicTypeSize(dynamicTypeSize)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focusLaunchHeading)
        }
        if !episodes.isEmpty || selection.isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                if selection.isSelecting {
                    Button("Done") { endSelection() }
                        .disabled(isBulkMutation)
                        .accessibilityFocused($focusSelectButton)
                } else if queueEditMode == .active {
                    Button("Done reordering") { queueEditMode = .inactive }
                } else {
                    Button { beginSelection() } label: {
                        Label("Select episodes", systemImage: "checkmark.circle")
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityFocused($focusSelectButton)
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if selection.isSelecting {
                    Button("Select all matching episodes", systemImage: "checkmark.circle.fill") {
                        selection.selectAll(EpisodeSearchFilter.filter(episodes, query: searchText)
                            .map(\.persistentModelID))
                    }
                    Button("Invert selection", systemImage: "arrow.left.arrow.right") {
                        selection.invert(EpisodeSearchFilter.filter(episodes, query: searchText)
                            .map(\.persistentModelID))
                    }
                } else {
                if !searchActive && !episodes.isEmpty {
                    Button(queueEditMode == .active ? "Done reordering" : "Reorder Queue",
                           systemImage: "line.3.horizontal") {
                        queueEditMode = queueEditMode == .active ? .inactive : .active
                    }
                }
                Section("Organization") {
                    Picker("Group queue", selection: queueGrouping) {
                        ForEach(QueueGrouping.allCases) { mode in
                            Text(mode.optionLabel).tag(mode)
                        }
                    }
                    if episodes.count > 1 && !searchActive {
                        Button {
                            let changed = repo.sortOldestFirst(
                                keepingCurrent: player.nowPlayingEpisode
                            )
                            let wasGrouped = settings.queueGrouping != .none
                            if wasGrouped { settings.queueGrouping = .none }
                            if changed || wasGrouped {
                                Announcer.announce(
                                    wasGrouped
                                        ? "Upcoming Queue sorted oldest first. Grouping off."
                                        : "Upcoming Queue sorted oldest first."
                                )
                            } else {
                                Announcer.announce("Upcoming Queue is already oldest first")
                            }
                        } label: {
                            Label("Sort upcoming Queue oldest first", systemImage: "calendar")
                        }
                    }
                }
                if !episodes.isEmpty {
                    Section("Downloads") {
                        Button {
                            downloadAllRequest = QueueDownloadAllRequest(
                                candidates: EpisodeSearchFilter.filter(episodes, query: searchText),
                                scope: searchActive ? "current filtered Queue" : "Queue"
                            )
                        } label: {
                            Label(searchActive ? "Download filtered Queue" : "Download all", systemImage: "arrow.down.circle")
                        }
                    }
                }
                Section("Saved lineup") {
                    if !episodes.isEmpty {
                        Button {
                            lineupRequest = .save(queueCount: episodes.count, replacing: savedLineupCount)
                        } label: {
                            Label(savedLineupCount > 0 ? "Replace saved lineup" : "Save as lineup", systemImage: "bookmark")
                        }
                    }
                    if savedLineupCount > 0 {
                        Button { lineupRequest = .apply(savedCount: savedLineupCount) } label: {
                            Label("Apply saved lineup", systemImage: "text.badge.checkmark")
                        }
                        Button(role: .destructive) { lineupRequest = .clear(savedCount: savedLineupCount) } label: {
                            Label("Clear saved lineup", systemImage: "bookmark.slash")
                        }
                    }
                }
                if !episodes.isEmpty {
                    Section {
                        Button(role: .destructive) { confirmingClearQueue = true } label: {
                            Label("Clear queue", systemImage: "trash")
                        }
                    }
                }
                }
            } label: {
                Label(
                    isEnrollingDownloads ? "Preparing downloads" : selection.isSelecting ? "Selection options" : "Queue options",
                    systemImage: isEnrollingDownloads ? "arrow.down.circle" : "ellipsis.circle"
                )
            }
            // Toolbar presentation can reduce the visible Label to its icon;
            // give the menu itself a name even in that presentation.
            .accessibilityLabel(isEnrollingDownloads ? "Preparing downloads" : selection.isSelecting ? "Selection options" : "Queue options")
            .disabled(isEnrollingDownloads || isBulkMutation)
        }
    }

    private func beginSelection() {
        queueEditMode = .inactive
        selection.enter()
        Announcer.announce("Selection mode on")
        let first = EpisodeSearchFilter.filter(episodes, query: searchText).first?.persistentModelID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { focusedEpisode = first }
    }

    private func endSelection(announce: Bool = true) {
        selection.exit()
        if announce { Announcer.announce("Selection mode off") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if episodes.isEmpty { focusEmptyQueue = true }
            else { focusSelectButton = true }
        }
    }

    private func removeSelectedFromQueue() {
        // Resolve selection against CURRENT Queue membership at activation. Remove
        // the playing row last so an automatic advance cannot start a row that
        // this same batch is about to remove.
        let current = repo.queue()
        let chosen = current.filter { selection.isSelected($0.persistentModelID)
            && EpisodeSearchFilter.matches($0, query: searchText) }
        guard !chosen.isEmpty else { return }
        let playingID = player.nowPlayingEpisodeID
        let nonPlaying = chosen.filter { $0.persistentModelID != playingID }
        var removed = repo.cancelSelectedFromQueue(nonPlaying)
        if !nonPlaying.isEmpty && removed == 0 {
            Announcer.announce("Could not remove selected episodes. Please try again.", assertive: true)
            return
        }
        if let playing = chosen.first(where: { $0.persistentModelID == playingID }) {
            player.removeFromQueue(playing, context: context, keepDownload: true)
            if !repo.queue().contains(where: { $0.persistentModelID == playingID }) { removed += 1 }
        }
        if removed < chosen.count {
            Announcer.announce(
                "Removed \(removed) of \(chosen.count) episodes from Queue. Try the remaining episodes again.",
                assertive: true
            )
            return
        }
        Announcer.announce("Removed \(EpisodeBatchLabel.episodePhrase(removed)) from Queue", assertive: true)
        endSelection(announce: false)
    }

    private func markSelectedPlayed(_ played: Bool) {
        let chosen = repo.queue().filter {
            selection.isSelected($0.persistentModelID)
                && EpisodeSearchFilter.matches($0, query: searchText)
        }
        guard !chosen.isEmpty, !isBulkMutation else { return }
        let needingChange = chosen.filter { $0.isPlayed != played }.count
        isBulkMutation = true
        Task { @MainActor in
            let groups = Dictionary(grouping: chosen.compactMap { episode -> (Podcast, Episode)? in
                episode.podcast.map { ($0, episode) }
            }, by: { $0.0.persistentModelID })
            let episodeRepo = EpisodeRepository(context: context)
            var changed = 0
            for group in groups.values {
                guard let podcast = group.first?.0 else { continue }
                let ids = Set(group.map { $0.1.persistentModelID })
                changed += played
                    ? await episodeRepo.markSelectedPlayed(in: podcast, ids: ids)
                    : await episodeRepo.markSelectedUnplayed(in: podcast, ids: ids)
            }
            isBulkMutation = false
            if changed < needingChange {
                Announcer.announce(
                    "Changed (changed) of (needingChange) episodes. Check the remaining episodes and try again.",
                    assertive: true
                )
                return
            }
            Announcer.announce(
                "Marked \(EpisodeBatchLabel.episodePhrase(changed)) as \(played ? "played" : "unplayed")",
                assertive: true
            )
            endSelection(announce: false)
        }
    }

    private func startDownloadAll(_ request: QueueDownloadAllRequest) {
        downloadAllRequest = nil
        isEnrollingDownloads = true
        Task { @MainActor in
            let report = await downloads.downloadAll(request.candidates)
            isEnrollingDownloads = false
            Announcer.announce(report.announcement, assertive: true)
        }
    }

    // MARK: Drag reorder

    private func handleMove(_ from: IndexSet, _ to: Int) {
        guard let source = from.first else { return }
        let episode = episodes[source]
        repo.move(episode, toIndex: to > source ? to - 1 : to)
        focusedEpisode = episode.persistentModelID
    }

    /// Grouped drag mirrors the existing VoiceOver row actions: a row may move
    /// only within its podcast group. Applying the same repository operation
    /// repeatedly preserves the interleaved flat queue and #444/#445 parity.
    private func handleGroupedMove(
        _ group: QueueGroup, moveMode: QueueMoveMode, from: IndexSet, to: Int
    ) {
        guard let source = from.first, group.episodes.indices.contains(source) else { return }
        let episode = group.episodes[source]
        for direction in GroupedQueueDrag.directions(
            from: source,
            to: to,
            itemCount: group.episodes.count
        ) {
            switch direction {
            case .up:
                switch moveMode {
                case .grouped:
                    repo.moveUpWithinGroup(episode)
                case let .groupedByFolder(resolution):
                    repo.moveUpWithinFolderGroup(episode, resolution: resolution)
                case .flat, .none:
                    break
                }
            case .down:
                switch moveMode {
                case .grouped:
                    repo.moveDownWithinGroup(episode)
                case let .groupedByFolder(resolution):
                    repo.moveDownWithinFolderGroup(episode, resolution: resolution)
                case .flat, .none:
                    break
                }
            }
        }
        focusedEpisode = episode.persistentModelID
    }

    // MARK: Search

    /// Announces the search's match count on submit (#457). Guarded so an empty
    /// or whitespace-only field never announces; Announcer itself is a no-op
    /// with VoiceOver off.
    private func announceMatches() {
        guard searchActive else { return }
        let count = EpisodeSearchFilter.filter(episodes, query: searchText).count
        Announcer.announce(EpisodeSearchFilter.resultAnnouncement(count: count))
    }

    private func requestLaunchHeadingFocus() {
        guard runtime.consumeLaunchFocus(.queue) else { return }
        DispatchQueue.main.async { focusLaunchHeading = true }
    }

}

/// Converts SwiftUI's insertion-index `onMove` destination into the same
/// one-row-at-a-time directions exposed by the grouped VoiceOver actions.
/// Presentation-only and pure so the drag mapping can be regression-tested.
enum GroupedQueueDrag {
    enum Direction: Equatable {
        case up
        case down
    }

    static func directions(from source: Int, to destination: Int, itemCount: Int) -> [Direction] {
        guard itemCount > 1, (0..<itemCount).contains(source) else { return [] }
        let insertionAdjusted = destination > source ? destination - 1 : destination
        let target = max(0, min(insertionAdjusted, itemCount - 1))
        if target < source {
            return Array(repeating: .up, count: source - target)
        }
        if target > source {
            return Array(repeating: .down, count: target - source)
        }
        return []
    }
}

/// One queue item whose selection button's Actions rotor is the user's
/// configured queue Quick Actions (in order), so a screen-reader user can play,
/// reorder, or remove without a drag gesture. The row selects details; its
/// visible Play button starts audio for touch users. VoiceOver normally keeps
/// one stop per episode and offers Play in the Actions rotor. If a custom
/// double-tap action owns the row while Details is disabled, the trailing
/// control becomes a separate Details stop. Swipe exposes destructive actions
/// and the context menu exposes the other configured actions.
private struct QueueRow: View {
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(QuickActionStore.self) private var quickActions
    // Requires SettingsStore in the environment (injected at the app root); every
    // QueueRow renders under QueueScreen, which is under that root. Gates the
    // opt-in season/episode numbering (#452).
    @Environment(SettingsStore.self) private var settings
    // Observed now-playing identity so the row re-renders when the loaded episode
    // changes and its badge/label update (Item 2). Every QueueRow renders under
    // QueueScreen, which is under the app root that injects PlayerService.
    @Environment(PlayerService.self) private var player
    private var queueDownloadStatus: DownloadStatus {
        LocalRuntimeState.shared[queueStatus: episode.persistentModelID] ?? episode.downloadStatus
    }

    let episode: Episode
    let isDetailSelected: Bool
    let onSelect: () -> Void
    let position: Int?
    let total: Int?
    let moveMode: QueueMoveMode
    let isReordering: Bool
    @AccessibilityFocusState.Binding var focusedEpisode: PersistentIdentifier?
    let actions: [QueueItemAction]
    let supplementalActions: [QuickActionItem]
    let performAction: (QueueItemAction) -> Void
    @State private var confirmingDefaultAction = false
    @State private var pendingDefaultAction: QueueItemAction?
    @State private var pendingDefaultLabel = ""

    @ViewBuilder
    var body: some View {
        if episode.isDeleted {
            EmptyView()
        } else {
            rowContent
        }
    }

    private var rowContent: some View {
        let episodeID = episode.persistentModelID
        let presentations = QueueItemAction.presentations(actions, for: episode, moveMode: moveMode)
        let promoted = voiceOverEnabled ? ConfiguredRowDefault.action(
            configured: quickActions.queueActions, applicable: actions
        ) : nil
        let rotorPresentations = voiceOverEnabled && !actions.contains(.playNow)
            ? QueueItemAction.presentations(actions + [.playNow], for: episode, moveMode: moveMode)
            : presentations
        let remainingActions = ConfiguredRowDefault.remaining(rotorPresentations, promoted: promoted)
            .filter { promoted != nil || $0.action != .openEpisodeDetails }
        // When the listener removes Details from the Queue rotor and configures
        // another applicable double-tap default, the trailing control becomes
        // an independent Details stop. Keep the configured row default and
        // rotor untouched; selection uses a different row, and reorder mode
        // must not add this extra control.
        let separateDetails = voiceOverEnabled && !isReordering
            && promoted != nil && !actions.contains(.openEpisodeDetails)
        // Castro-style "X min left" / total length, the same treatment EpisodeRow
        // gives every other list. The Queue was the original surface this was
        // requested for but #493 only reached the shared row, not this bespoke
        // one (#504). Cheap arithmetic, safe to evaluate per realization.
        let timeText = EpisodeTimeLogic.visibleText(
            positionSeconds: episode.positionSeconds,
            durationSeconds: episode.durationSeconds,
            isPlayed: episode.isPlayed
        )

        let selectionButton = Button {
            guard PersistentModelLifetime.episodeExists(episodeID, in: context) else { return }
            if let promoted {
                if defaultNeedsConfirmation(promoted) {
                    pendingDefaultAction = promoted
                    pendingDefaultLabel = promoted.label(for: episode)
                    confirmingDefaultAction = true
                } else {
                    performAction(promoted)
                }
            } else {
                onSelect()
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(episode.title)
                    .font(.body)
                    .multilineTextAlignment(.leading)
                // Now-playing indicator (Item 2): icon + text, accent-tinted,
                // never colour alone. Hidden from VoiceOver here — the row is one
                // element and the spoken state rides in accessibilityLabel below.
                if isNowPlaying {
                    Label("Now Playing", systemImage: "waveform")
                        .labelStyle(.titleAndIcon)
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
                if let podcast = episode.podcast?.displayName {
                    Text(podcast)
                        .font(.caption)
                        .foregroundStyle(AppColor.primaryText)
                        .multilineTextAlignment(.leading)
                }
                // Season/episode badge ("S2 · E14"), matching EpisodeRow. Shown
                // only when the user opted in (off by default) and the feed
                // provides numbers; the spoken form is folded into the label below
                // so this visible Text isn't announced separately (#452).
                if settings.showEpisodeNumbers,
                   let numberBadge = EpisodeRowLabel.numberBadge(
                       season: episode.seasonNumber, episode: episode.episodeNumber
                   ) {
                    Text(numberBadge)
                        .font(.caption)
                        .foregroundStyle(AppColor.primaryText)
                }
                // Time-left / total length, matching EpisodeRow's caption +
                // secondary treatment. Absent (nil) for a played or
                // unknown-duration episode, so no "--" artifact shows.
                if let timeText {
                    Text(timeText)
                        .font(.caption)
                        .foregroundStyle(AppColor.primaryText)
                }
                // Downloaded / streaming indicator (#513), matching EpisodeRow.
                // Hidden from VoiceOver inside the badge — the spoken state is
                // folded into this row's single `accessibilityLabel` below.
                DownloadStateBadge(status: queueDownloadStatus)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A Button is already a single accessibility element with the button
        // trait, so combining its children just made VoiceOver re-walk and merge
        // the label subtree only for the explicit `.accessibilityLabel` below to
        // discard it — wasted work on every focus move. Dropping it keeps the
        // identical label/hint/actions/focus while removing that per-row cost. (#479)
        .accessibilityLabel(accessibilityLabel)
        // VoiceOver value carries the spoken time-left/length (#493/#504). The
        // label stays title-first (title, podcast, position) so quick flicking
        // still leads with the title; the time rides as the value, where a user
        // who dwells hears it without it bloating the label. Applied only when
        // there's something to speak: `.accessibilityValue("")` makes VoiceOver
        // utter a stray pause, so a played/unknown-duration row omits it.
        .accessibilityValueIfPresent(accessibilityValue)
        .accessibilityHint(promoted.map { "Double tap to \($0.label(for: episode).lowercased())" }
            ?? "Double tap to view episode details")
        .confirmationDialog(pendingDefaultLabel, isPresented: $confirmingDefaultAction) {
            if let pendingDefaultAction {
                Button(pendingDefaultLabel, role: .destructive) {
                    guard PersistentModelLifetime.episodeExists(episodeID, in: context) else { return }
                    performAction(pendingDefaultAction)
                    self.pendingDefaultAction = nil
                }
            }
            Button("Cancel", role: .cancel) { pendingDefaultAction = nil }
        }
        .modifier(DetailSelectionTrait(selected: isDetailSelected))
        .accessibilityFocused($focusedEpisode, equals: episode.persistentModelID)
        // Rotor order goes through the shared helper, which compensates for the
        // OS emitting `.accessibilityActions` children in reverse (#572). The
        // selection double-tap and hint above stay independent of those actions.
        .queueActionsRotor(remainingActions, supplementalActions: supplementalActions) { action in
            guard PersistentModelLifetime.episodeExists(episodeID, in: context) else { return }
            performAction(action)
        }
        .modifier(SightedRowActions(
            episodeID: episodeID,
            context: context,
            actions: presentations,
            performAction: performAction
        ))
        return HStack(spacing: Spacing.sm) {
            selectionButton
            Button {
                guard PersistentModelLifetime.episodeExists(episodeID, in: context) else { return }
                if separateDetails { onSelect() }
                else { player.playFromEpisodeList(episode) }
            } label: {
                Image(systemName: separateDetails ? "info.circle" : "play.fill")
                    .frame(minWidth: Spacing.minTouchTarget, minHeight: Spacing.minTouchTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(separateDetails
                ? "Open episode details for \(episode.title)" : "Play \(episode.title)")
            .accessibilityHint(separateDetails
                ? "Opens episode details" : "Starts playback immediately")
            .accessibilityIdentifier(separateDetails ? "queue.row.details" : "queue.row.play")
            .accessibilityHidden(voiceOverEnabled && !separateDetails)
        }
    }

    private func defaultNeedsConfirmation(_ action: QueueItemAction) -> Bool {
        // Unfollow's shared runner opens the podcast confirmation itself.
        action != .unfollow && action.isDestructive(for: episode)
    }

    /// True when this row's episode is the one loaded in the player, compared by
    /// persistent identity against the observed ``PlayerService/nowPlayingEpisodeID``
    /// so the row re-renders as the loaded episode changes (Item 2).
    private var isNowPlaying: Bool {
        player.nowPlayingEpisodeID == episode.persistentModelID
    }

    private var accessibilityLabel: String {
        EpisodeRowLabel.label(
            episodeTitle: episode.title,
            podcastName: episode.podcast?.displayName,
            seasonNumber: settings.showEpisodeNumbers ? episode.seasonNumber : nil,
            episodeNumber: settings.showEpisodeNumbers ? episode.episodeNumber : nil,
            isPlayed: episode.isPlayed,
            pubDate: episode.pubDate,
            downloadState: queueDownloadStatus,
            audioURL: episode.audioURL,
            isNowPlaying: isNowPlaying,
            contextDetail: position.flatMap { position in
                total.map { "position \(position) of \($0)" }
            },
            details: settings.episodeSpokenDetails
        )
    }

    /// The row's VoiceOver value: the spoken time-left/length (#493/#504), or an
    /// empty string when the episode is played or has no known duration, so
    /// VoiceOver announces no stray value.
    private var accessibilityValue: String {
        guard voiceOverEnabled else { return "" }
        return EpisodeRowSpeech.value(for: episode, details: settings.episodeSpokenDetails)
    }
}

private extension View {
    /// Applies `.accessibilityValue` only when there's something to say. An empty
    /// value string makes VoiceOver speak a stray pause (dead air), so callers
    /// with no value to communicate must omit the modifier entirely rather than
    /// set "".
    @ViewBuilder
    func accessibilityValueIfPresent(_ value: String) -> some View {
        if value.isEmpty {
            self
        } else {
            accessibilityValue(value)
        }
    }
}

/// Swipe-to-delete and the context menu for sighted users. SwiftUI promotes both
/// swipe and context-menu items into the VoiceOver Actions rotor, which duplicated
/// every action already listed by `.accessibilityActions` (the reported "Remove
/// from queue" appearing twice). With VoiceOver running these are redundant, so
/// they're omitted — leaving `.accessibilityActions` as the single rotor source.
private struct SightedRowActions: ViewModifier {
    let episodeID: PersistentIdentifier
    let context: ModelContext
    let actions: [DeferredActionPresentation<QueueItemAction>]
    let performAction: (QueueItemAction) -> Void
    // Tracked by SwiftUI, so toggling VoiceOver while the Queue is on screen
    // re-evaluates and removes/restores the swipe + context actions immediately
    // (reading UIAccessibility.isVoiceOverRunning in body would not invalidate).
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    func body(content: Content) -> some View {
        if voiceOverEnabled {
            content
        } else {
            content
                .swipeActions(edge: .trailing) {
                    ForEach(actions.filter(\.isDestructive)) { action in
                        Button(role: .destructive) {
                            guard PersistentModelLifetime.episodeExists(episodeID, in: context) else { return }
                            performAction(action.action)
                        } label: {
                            Text(action.label)
                        }
                    }
                }
                .contextMenu {
                    ForEach(actions.dropFirst()) { action in
                        Button(role: action.isDestructive ? .destructive : nil) {
                            guard PersistentModelLifetime.episodeExists(episodeID, in: context) else { return }
                            performAction(action.action)
                        } label: {
                            Text(action.label)
                        }
                    }
                }
        }
    }
}
