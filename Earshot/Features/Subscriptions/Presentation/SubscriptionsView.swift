import Combine
import SwiftUI
import SwiftData

private enum PodcastQuickActionEditor: Identifiable {
    case downloadCount
    case podcast(Podcast, focus: PodcastSettingsFocus)

    var id: String {
        switch self {
        case .downloadCount:
            return "download-count"
        case .podcast(let podcast, let focus):
            return "\(podcast.persistentModelID)-\(String(describing: focus))"
        }
    }
}

/// Keeps the show list in the native sidebar while the selected show's
/// existing episode screen occupies the detail column. SwiftUI collapses the
/// same selection into a navigation stack when the window becomes compact.
private struct LibrarySplitLayout<Sidebar: View>: View {
    @Binding var selectedPodcast: Podcast?
    @Binding var folderDestination: PodcastFolder?
    @Environment(\.modelContext) private var context
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var preferredCompactColumn: NavigationSplitViewColumn = .sidebar
    @ViewBuilder let sidebar: () -> Sidebar

    var body: some View {
        NavigationSplitView(
            columnVisibility: $columnVisibility,
            preferredCompactColumn: $preferredCompactColumn
        ) {
            sidebar()
        } detail: {
            NavigationStack {
                Group {
                    if let selectedPodcast,
                   PersistentModelLifetime.podcastExists(selectedPodcast.persistentModelID, in: context) {
                    EpisodeListView(
                        podcast: selectedPodcast, showsBackToShows: false,
                        showsPlacementStatus: true
                    )
                        .id(selectedPodcast.persistentModelID)
                } else {
                    ContentUnavailableView(
                        "Select a show",
                        systemImage: "books.vertical",
                        description: Text("Choose a show to read its description and browse its episodes.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .navigationDestination(item: $folderDestination) { folder in
                    FolderDetailScreen(folder: folder)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .earshotWillDeleteEpisodes)
            .receive(on: DispatchQueue.main)) { note in
            let deletedPodcastID = note.userInfo?[PlayerService.willDeletePodcastIDKey] as? PersistentIdentifier
            let hasEpisodeIDs = note.userInfo?[PlayerService.willDeleteEpisodeIDsKey] != nil
            if (deletedPodcastID == nil && !hasEpisodeIDs)
                || selectedPodcast?.persistentModelID == deletedPodcastID {
                selectedPodcast = nil
            }
        }
        .onChange(of: selectedPodcast, initial: true) { _, podcast in
            preferredCompactColumn = podcast == nil ? .sidebar : .detail
        }
    }
}

struct SubscriptionsView: View {
    #if EARSHOT_NAVIGATION_PREVIEW
    @Environment(PreviewLinks.self) private var links: PreviewLinks?
    @State private var pendingPin: PreviewLink?
    #endif
    @Binding var selectedPodcast: Podcast?
    @Binding var folderDestination: PodcastFolder?
    let isReady: Bool
    let isActive: Bool
    @Environment(AppRuntime.self) private var runtime
    @Environment(\.modelContext) private var context
    @Environment(QuickActionStore.self) private var quickActions
    @Environment(SettingsStore.self) private var settings
    @Environment(DownloadManager.self) private var downloads
    @Environment(EntitlementStore.self) private var entitlements
    // A live `@Query<Podcast>` asks Core Data to populate to-many faults for the
    // inverse `episodes` relationship. On the 242K-episode device library that
    // blocks VoiceOver even though this screen never needs those episodes.
    @State private var podcasts: [Podcast] = []
    @State private var hasLoadedPodcasts = false
    @State private var personalAudioCount = 0
    @State private var unplayedCounts: [PersistentIdentifier: Int] = [:]
    @State private var countRevision = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isRefreshing = false
    @State private var sharedRefreshInProgress = false
    @State private var sharingPodcast: Podcast?
    @State private var fullDescription: PodcastDescriptionPresentation?
    @State private var pendingUnsubscribe: Podcast?
    @State private var unfollowFeedbackState = UnfollowFeedbackState()
    @State private var quickActionEditor: PodcastQuickActionEditor?
    // The pending "Add to folder" / "Move to folder" podcast Quick Action target
    // (#756). Non-nil presents the shared `FolderPickerView` for the single podcast.
    @State private var folderPickRequest: FolderPickRequest?
    @State private var downloadAllPodcast: Podcast?
    // Multi-select (#757). `selection` drives select mode and the chosen ids;
    // `batchRequest` presents the shared picker for the whole selection.
    @State private var selection = MultiSelectState()
    @State private var batchRequest: FolderPickRequest?
    // Moves VoiceOver focus onto the list's first row when entering selection
    // mode, and re-anchors it to a still-present row after a batch or manual
    // exit — never onto a removed row. Attached to both the selectable and the
    // normal row variant, keyed on the stable PersistentIdentifier, so focus
    // rides the row across the select-mode toggle.
    @AccessibilityFocusState private var focusedRowID: PersistentIdentifier?
    @AccessibilityFocusState private var focusLaunchHeading: Bool
    @AccessibilityFocusState private var focusRefreshStatus: Bool
    // Gates the sighted-only swipe action below, mirroring Inbox's identical
    // gate: VoiceOver users already reach unfollow through the row's
    // "Unfollow" Quick Action in the rotor (`rotorActions(for:)` below), so
    // this only needs to add a second, sighted affordance — never both for the
    // same user (#597).
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    /// Library order, per the user's chosen ``LibrarySortOrder``. The `@Query`
    /// sort above is a coarse, stored-property base; both orderings are computed
    /// transforms SwiftData can't express in a `SortDescriptor`, so they run in
    /// memory. Cheap even for the largest tester libraries (low hundreds of shows).
    /// Both fall back to the article-aware alphabetical order to stay stable and
    /// deterministic (important for predictable VoiceOver focus position).
    private var sortedPodcasts: [Podcast] {
        switch settings.librarySortOrder {
        case .alphabetical:
            return LibrarySort.alphabetical(podcasts) { $0.displayName }
        case .lastPublished:
            // Sort by the stored `lastSeenPubDate` (maintained on each refresh as
            // the newest episode's pubDate) — NOT by faulting each podcast's
            // `episodes` relationship. Faulting inside the comparator iterated
            // every episode O(n log n) times on the main thread on each render,
            // which made VoiceOver sluggish for large libraries. This is a cheap
            // scalar compare. Ties and missing dates fall back to alphabetical.
            return podcasts.sorted { lhs, rhs in
                let lDate = lhs.lastSeenPubDate ?? .distantPast
                let rDate = rhs.lastSeenPubDate ?? .distantPast
                if lDate == rDate { return LibrarySort.titlesInOrder(lhs.displayName, rhs.displayName) }
                return lDate > rDate
            }
        }
    }

    private var visiblePodcasts: [Podcast] {
        sortedPodcasts.filter {
            LibraryPodcastFilter.includes(
                unplayedCount: unplayedCounts[$0.persistentModelID],
                hideCaughtUp: settings.hideCaughtUpPodcasts
            )
        }
    }

    private var refreshInProgress: Bool {
        isRefreshing || sharedRefreshInProgress
    }

    var body: some View {
        // Compute cap ranking once for this render. Doing this inside `row(for:)`
        // sorted the full library once per row (quadratic work).
        let readOnlyIDs = readOnlyPodcastIDs
        let visible = visiblePodcasts
        let visibleIDs = visible.map(\.persistentModelID)
        LibrarySplitLayout(
            selectedPodcast: $selectedPodcast,
            folderDestination: $folderDestination
        ) {
            List(selection: $selectedPodcast) {
                FeedRepairsLink(route: .library)
                NavigationLink {
                    PersonalAudioLibraryScreen()
                } label: {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading))
                        : AnyLayout(HStackLayout())
                    layout {
                        Label {
                            Text("Personal Audio")
                                .font(.body)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "waveform")
                        }
                        .dynamicTypeSize(typeSize)
                        if personalAudioCount > 0 {
                            if !typeSize.isAccessibilitySize { Spacer() }
                            Text(personalAudioCount.formatted()).foregroundStyle(.primary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Personal Audio")
                .accessibilityValue(PersonalAudioLibraryPresentation.itemCountValue(personalAudioCount))

                if hasLoadedPodcasts && podcasts.isEmpty {
                    ContentUnavailableView {
                        Label("No podcasts yet", systemImage: "music.note")
                    } description: {
                        Text("Add a podcast feed to get started.")
                    }
                } else if hasLoadedPodcasts && settings.hideCaughtUpPodcasts && visible.isEmpty {
                    ContentUnavailableView(
                        "All caught up",
                        systemImage: "checkmark.circle",
                        description: Text("To show all podcasts, turn off Hide caught-up podcasts in Library options.")
                    )
                } else {
                    ForEach(visible) { podcast in
                        rowContainer(for: podcast, readOnlyIDs: readOnlyIDs)
                            // Same focus id on whichever row variant renders, so
                            // focus rides the row when select mode toggles and can
                            // be re-anchored after a batch (#757).
                            .accessibilityFocused($focusedRowID, equals: podcast.persistentModelID)
                    }
                }
            }
            .refreshable { await performRefresh(trigger: .manualPullToRefresh) }
            .safeAreaInset(edge: .top) {
                if isActive {
                    LiveFeedRefreshInlineStatus()
                        .accessibilityFocused($focusRefreshStatus)
                }
            }
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Library")
                        .font(.headline)
                        .dynamicTypeSize(typeSize)
                        .lineLimit(1)
                        .fontWidth(typeSize.isAccessibilitySize ? .compressed : .standard)
                        .allowsTightening(true)
                        .minimumScaleFactor(0.55)
                        .frame(width: typeSize.isAccessibilitySize ? 68 : nil, height: 44)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focusLaunchHeading)
                }
                ToolbarItem(placement: .topBarLeading) {
                    // Scoped to the user's OWN content — subscribed podcasts, episodes,
                    // and bookmarks. Does NOT search the directory; finding new podcasts
                    // lives behind the "Add podcast" button instead.
                    NavigationLink {
                        SearchView(scope: .library)
                    } label: {
                        Label("Search your library", systemImage: "magnifyingglass")
                    }
                    .keyboardShortcut("f", modifiers: .command)
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        FoldersScreen()
                    } label: {
                        Label("Folders", systemImage: "folder")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await performRefresh(trigger: .manualToolbar) }
                    } label: {
                        Label(
                            refreshInProgress ? "Refreshing library" : "Refresh library",
                            systemImage: "arrow.clockwise"
                        )
                    }
                    .disabled(refreshInProgress)
                }
                if !podcasts.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        if selection.isSelecting {
                            Button("Done") { exitSelection(announce: true) }
                                .accessibilityHint("Leaves selection mode")
                        } else {
                            Menu {
                                Picker("Sort library", selection: Binding(
                                    get: { settings.librarySortOrder },
                                    set: { settings.librarySortOrder = $0 }
                                )) {
                                    ForEach(LibrarySortOrder.allCases) { order in
                                        Text(order.title).tag(order)
                                    }
                                }
                                Toggle("Hide caught-up podcasts", isOn: Binding(
                                    get: { settings.hideCaughtUpPodcasts },
                                    set: { settings.hideCaughtUpPodcasts = $0 }
                                ))
                                Button { enterSelection() } label: {
                                    Label("Select podcasts", systemImage: "checkmark.circle")
                                }
                                .disabled(visible.isEmpty)
                            } label: {
                                Label("Library options", systemImage: "ellipsis.circle")
                            }
                            .accessibilityValue(settings.librarySortOrder.title)
                        }
                    }
                }
            }
            .modifier(DiscoverEntry())
        }
        // Persistent multi-select bar (#757): its primary button's label carries
        // the live count ("Add 3 podcasts to folder") and is the count's
        // accessibility source of truth. Only "Add" and "Move" here — "Remove
        // from folder" is folder-scoped and lives in FolderDetailScreen.
        .safeAreaInset(edge: .bottom) {
            if selection.isSelecting {
                MultiSelectBar(
                    count: selection.count,
                    primary: MultiSelectAction(
                        id: "add",
                        title: MultiSelectActionLabel.addToFolder(count: selection.count, itemSingular: "podcast"),
                        systemImage: "folder",
                        handler: { presentBatch(.add) }
                    ),
                    secondary: [
                        MultiSelectAction(
                            id: "move",
                            title: MultiSelectActionLabel.moveToFolder(count: selection.count, itemSingular: "podcast"),
                            systemImage: "folder",
                            handler: { presentBatch(.move) }
                        ),
                    ],
                    announcementNoun: "podcast"
                )
                .transition(.move(edge: .bottom))
            }
        }
        // Inline title + a `.principal` heading, matching Inbox/Queue (#490). With
        // a large title the four toolbar buttons (search, folders, sort, add) are
        // all swept before the content-area title, so "Library" was announced last;
        // the principal heading is traversed before the trailing items and carries
        // the heading trait. The plain `navigationTitle` keeps back-button identity.
        #if EARSHOT_NAVIGATION_PREVIEW
        .modifier(PreviewReplacement(pending: $pendingPin))
        #endif
        .onAppear {
            // This screen remains alive while Discovery is shown from Library.
            // Reload when it becomes visible again so
            // podcasts followed from Discovery appear immediately without
            // restoring the expensive live @Query this screen intentionally
            // avoids for large libraries.
            loadPodcasts()
            loadPersonalAudioCount()
            requestLaunchHeadingFocus()
            requestTabEntryFocus()
        }
        .onChange(of: isReady) { _, ready in
            guard ready else { return }
            // Root services can finish after the split sidebar appears. Read
            // the definitive store snapshot once activation has completed.
            loadPodcasts()
            loadPersonalAudioCount()
        }
        .onChange(of: runtime.launchFocusRequest) { _, _ in
            requestLaunchHeadingFocus()
        }
        .onChange(of: runtime.tabFocusRevision) { _, _ in
            requestTabEntryFocus()
        }
        .sheet(item: $sharingPodcast) { podcast in
            ShareSheet(items: shareItems(for: podcast))
        }
        .sheet(item: $fullDescription) { presentation in
            PodcastDescriptionView(presentation: presentation)
        }
        .sheet(item: $quickActionEditor) { editor in
            switch editor {
            case .downloadCount:
                NavigationStack {
                    DownloadsSettingsView(
                        initialFocus: .autoDownloadCount,
                        showsDoneButton: true
                    )
                }
            case .podcast(let podcast, let focus):
                PodcastSettingsView(podcast: podcast, initialFocus: focus)
            }
        }
        .folderPicker($folderPickRequest)
        .sheet(item: $downloadAllPodcast) { podcast in
            PodcastDownloadAllView(podcast: podcast)
        }
        // The multi-select batch picker (#757): same shared FolderPickerView, but
        // it reports completion so we leave selection mode and re-anchor focus
        // only after a real pick (Cancel keeps the selection for a retry).
        .sheet(item: $batchRequest) { req in
            FolderPickerView(podcasts: req.podcasts, mode: req.mode) {
                finishBatch()
            }
        }
        .confirmationDialog(
            "Unfollow \(pendingUnsubscribe?.displayName ?? "this podcast")?",
            isPresented: Binding(
                get: { pendingUnsubscribe != nil },
                set: { if !$0 { pendingUnsubscribe = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingUnsubscribe
        ) { podcast in
            Button("Unfollow", role: .destructive) { unsubscribe(podcast) }
            Button("Cancel", role: .cancel) { pendingUnsubscribe = nil }
        } message: { podcast in
            Text("This removes \(podcast.displayName) and its episodes. This can't be undone.")
        }
        .unfollowFeedback($unfollowFeedbackState)
        .task {
            sharedRefreshInProgress = BackgroundFeedRefresher.isRefreshInProgress
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .earshotFeedRefreshActivityDidChange
        )) { _ in
            sharedRefreshInProgress = BackgroundFeedRefresher.isRefreshInProgress
            if !sharedRefreshInProgress { loadPodcasts() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .earshotInboxDidChange)
            .receive(on: DispatchQueue.main)) { notification in
            guard !PodcastSettingsPersistence.isInboxEligibilityOnly(notification) else { return }
            countRevision += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .earshotEpisodeUserStateDidChange)
            .receive(on: DispatchQueue.main)) { notification in
            // Position checkpoints fire during playback; only an explicit played
            // change affects this total. Never recount on each playback tick.
            if let snapshots = notification.object as? [EpisodeUserStateSnapshot],
               snapshots.contains(where: \.playedChangedExplicitly) {
                countRevision += 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .earshotSubscriptionsDidChange)
            .receive(on: DispatchQueue.main)) { notification in
            guard !PodcastSettingsPersistence.isInboxEligibilityOnly(notification) else { return }
            loadPodcasts()
        }
        .task(id: countRevision) {
            let ids = podcasts.map(\.persistentModelID)
            do {
                // Coalesce a refresh or batch edit without doing work per row.
                try await Task.sleep(for: .milliseconds(200))
                let counts = try await LibraryUnplayedCounts.load(
                    container: context.container, podcastIDs: ids
                )
                try Task.checkCancellation()
                if counts != unplayedCounts { unplayedCounts = counts }
            } catch is CancellationError {
                // A newer snapshot or leaving Library superseded this request.
            } catch {
                AppLog.data.error("Library counts failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        // Library intentionally avoids a live `@Query<Podcast>` because that
        // faults the inverse episode graph and froze large VoiceOver libraries.
        // Reload once after a completed CloudKit import so remote subscriptions
        // appear without polling or restoring that unbounded hot path.
        .onReceive(NotificationCenter.default.publisher(
            for: .earshotCloudKitImportDidFinish
        ).receive(on: DispatchQueue.main)) { _ in
            loadPodcasts()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .earshotCloudProjectionDidApply
        ).receive(on: DispatchQueue.main)) { _ in
            loadPodcasts()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .earshotPersonalAudioDidChange
        ).receive(on: DispatchQueue.main)) { _ in
            loadPersonalAudioCount()
        }
        // Confirm the reorder for VoiceOver: the menu dismisses and the list
        // silently re-sorts, so without this the change gives no feedback. Mirrors
        // StatsScreen's period Picker. Announcer no-ops when VoiceOver is off.
        .onChange(of: visibleIDs) { previousIDs, currentIDs in
            guard settings.hideCaughtUpPodcasts else { return }
            let remaining = Set(currentIDs)
            for id in selection.selectedIDs.subtracting(remaining) { selection.toggle(id) }
            if currentIDs.isEmpty && selection.isSelecting { selection.exit() }
            guard let focusedRowID, !remaining.contains(focusedRowID) else { return }
            self.focusedRowID = LibraryPodcastFilter.replacementFocus(
                removed: focusedRowID, previous: previousIDs, remaining: currentIDs
            )
            if currentIDs.isEmpty { focusLaunchHeading = true }
        }
        .onChange(of: settings.librarySortOrder) { _, newValue in
            Announcer.announce("Sorted by \(newValue.title)")
        }
        // Live entitlement transition (#635): the per-row "Read-only" label is a
        // passive disclosure — a user only hears it by landing on that specific
        // row. If Plus lapses (or is restored) while the Library is already open
        // (e.g. the background `Transaction.updates` listener in EntitlementStore
        // fires mid-session for an expiry/refund), several rows can flip status
        // at once with nothing telling the user it happened, unlike every other
        // consequential state change in this app (speed, sleep timer, queue
        // changes, etc., are all announced). Compare the read-only set just
        // before vs. just after the transition and announce only when it
        // actually changes the count — not on every `resync()` no-op.
        .onChange(of: entitlements.isEntitled) { oldValue, newValue in
            announceEntitlementTransitionIfNeeded(wasEntitled: oldValue, isNowEntitled: newValue)
        }
    }

    private func announceEntitlementTransitionIfNeeded(wasEntitled: Bool, isNowEntitled: Bool) {
        guard wasEntitled != isNowEntitled else { return }
        let grandfathered = AppSettingsStore(context: context).grandfatheredPodcastCount()
        let before = PodcastCapPolicy.readOnlyPodcastIDs(in: podcasts, isEntitled: wasEntitled, grandfatheredCount: grandfathered).count
        let after = PodcastCapPolicy.readOnlyPodcastIDs(in: podcasts, isEntitled: isNowEntitled, grandfatheredCount: grandfathered).count
        guard before != after else { return }
        if after > before {
            let newlyReadOnly = after - before
            let podcastPhrase = String(localized: "^[\(newlyReadOnly) podcast](inflect: true)")
            Announcer.announce(
                "Your Earshot Plus subscription has ended. \(podcastPhrase) in your library now read-only. Upgrade to Earshot Plus to make changes again.",
                assertive: true
            )
        } else {
            Announcer.announce("Your Earshot Plus subscription is active again. Your library is fully accessible.", assertive: true)
        }
    }

    /// The `persistentModelID`s of every podcast that is read-only right now
    /// because the free-tier cap (#635) is exceeded and Plus isn't active.
    /// Recomputed live off the current entitlement and podcast list — there is
    /// no persisted "read-only" flag anywhere, so resubscribing to Plus (or
    /// dropping back under the cap) restores full access immediately with no
    /// stale state to clear.
    private var readOnlyPodcastIDs: Set<PersistentIdentifier> {
        PodcastCapPolicy.readOnlyPodcastIDs(
            in: podcasts,
            isEntitled: entitlements.isEntitled,
            grandfatheredCount: AppSettingsStore(context: context).grandfatheredPodcastCount()
        )
    }

    /// Whichever row variant applies: a selectable checkmark row while in
    /// selection mode (#757), otherwise the normal navigate-and-swipe row.
    @ViewBuilder
    private func rowContainer(for podcast: Podcast, readOnlyIDs: Set<PersistentIdentifier>) -> some View {
        if podcast.isDeleted {
            EmptyView()
        } else if selection.isSelecting {
            SelectableRow(
                isSelected: selection.isSelected(podcast.persistentModelID),
                accessibilityLabel: rowLabel(for: podcast, isReadOnly: readOnlyIDs.contains(podcast.persistentModelID)),
                accessibilityValue: voiceOverEnabled ? PodcastRowSpeech.value(
                    for: podcast,
                    mode: settings.spokenPodcastDescriptionMode
                ) : nil,
                onToggle: { selection.toggle(podcast.persistentModelID) }
            ) {
                rowVisual(for: podcast, readOnlyIDs: readOnlyIDs)
            }
        } else {
            normalRow(for: podcast, readOnlyIDs: readOnlyIDs)
        }
    }

    /// The normal Library row: tap to open, sighted swipes for unfollow and the
    /// inbox toggle, VoiceOver rotor Quick Actions. Unchanged from before
    /// multi-select — selection mode simply swaps it out (#757).
    @ViewBuilder
    private func normalRow(for podcast: Podcast, readOnlyIDs: Set<PersistentIdentifier>) -> some View {
        // Keep only stable enum identifiers in the row; runnable UUID/closure
        // objects are constructed for the single action activated by the user.
        let actions = rotorActions(for: podcast)
        let presentations = PodcastAction.presentations(actions, for: podcast)
        let promoted = voiceOverEnabled ? ConfiguredRowDefault.action(
            configured: quickActions.podcastActions, applicable: actions
        ) : nil
        let descriptionPresentation = PodcastDescriptionPresentation(
            title: podcast.displayName,
            descriptionHTML: podcast.podcastDescription
        )
        let supplementalActions = descriptionPresentation.map { _ in
            [PodcastRowSupplementalAction(
                id: "readFullDescription",
                label: "Read full description"
            )]
        } ?? []
        let podcastID = podcast.persistentModelID
        #if EARSHOT_NAVIGATION_PREVIEW
        let pinActions = links?.actions(.show(podcastID)) { pendingPin = .show(podcastID) } ?? []
        #else
        let pinActions: [QuickActionItem] = []
        #endif
        let performAction = { (action: PodcastAction) in
            guard PersistentModelLifetime.podcastExists(podcastID, in: context) else { return }
            perform(action, for: podcast)
        }
        let link = NavigationLink(value: podcast) {
            row(
                for: podcast,
                readOnlyIDs: readOnlyIDs,
                actions: presentations,
                supplementalActions: supplementalActions, pinActions: pinActions,
                promoted: promoted,
                descriptionPresentation: descriptionPresentation,
                performAction: performAction,
                openDetail: { selectedPodcast = podcast }
            )
        }
        if voiceOverEnabled, let promoted {
            // NavigationLink always consumes VoiceOver's default activation,
            // even with a custom default action attached. Use a Button only
            // for this promoted case; ordinary touch and fallback rows keep
            // the native link. The rotor supplies Open podcast detail.
            Button {
                performAction(promoted)
            } label: {
                row(
                    for: podcast,
                    readOnlyIDs: readOnlyIDs,
                    actions: presentations,
                    supplementalActions: supplementalActions, pinActions: pinActions,
                    promoted: promoted,
                    descriptionPresentation: descriptionPresentation,
                    performAction: performAction,
                    openDetail: { selectedPodcast = podcast }
                )
            }
            .buttonStyle(.plain)
        } else if voiceOverEnabled {
            link
        } else {
            // Sighted-only swipe (#597): VoiceOver's rotor Delete action,
            // generated by `.onDelete`, crashed intermittently because that API
            // assumes the row is removed synchronously within the same gesture's
            // transaction — but the confirmation dialog (#578) defers the real
            // delete to a later, disconnected gesture. `.swipeActions` carries no
            // such assumption, so it's safe to defer.
            link
                .podcastActionsContextMenu(
                    presentations, additional: pinActions, perform: performAction
                )
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        pendingUnsubscribe = podcast
                    } label: {
                        Label("Unfollow", systemImage: "xmark.bin")
                    }
                }
                // #668/#671: the only sighted affordance to opt a podcast in/out
                // of the inbox. Leading edge so it never collides with the
                // trailing Unfollow swipe; exactly one of the two modes is active.
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    if settings.inboxOptInOnly {
                        Button {
                            toggleInboxInclude(podcast)
                        } label: {
                            Label(
                                podcast.inboxIncluded ? "Remove from Inbox" : "Add to Inbox",
                                systemImage: podcast.inboxIncluded ? "tray.and.arrow.up" : "tray.and.arrow.down"
                            )
                        }
                        .tint(.accentColor)
                    } else {
                        Button {
                            toggleInboxExclude(podcast)
                        } label: {
                            Label(
                                podcast.inboxExcluded ? "Include in Inbox" : "Exclude from Inbox",
                                systemImage: podcast.inboxExcluded ? "tray.and.arrow.down" : "tray.and.arrow.up"
                            )
                        }
                        .tint(.accentColor)
                    }
                }
        }
    }

    /// Just the row's visuals — artwork, title, author, and the read-only badge —
    /// with no accessibility label or rotor. Shared by the normal row (which adds
    /// the label + Quick Actions) and the selectable row (which owns its own
    /// label + selection trait, #757).
    private func rowVisual(for podcast: Podcast, readOnlyIDs: Set<PersistentIdentifier>) -> some View {
        let isReadOnly = readOnlyIDs.contains(podcast.persistentModelID)
        return HStack(spacing: Spacing.md) {
            PodcastArtwork(urlString: podcast.artworkURL)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(podcast.displayName).font(.headline)
                if let count = unplayedCounts[podcast.persistentModelID] {
                    Text(PodcastRowSpeech.unplayedDescription(count))
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                }
                if let author = podcast.author, !author.isEmpty {
                    Text(author)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
                if isReadOnly {
                    HStack(spacing: Spacing.xs) {
                        // Icon + text, not color alone (#635 / accessibility rules).
                        // The visible label is represented in the row's explicit
                        // accessibility label instead of being read twice.
                        Label("Read-only", systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    /// The normal row's accessible wrapper: one combined element carrying the
    /// full spoken label and the Quick Actions rotor.
    private func row(
        for podcast: Podcast,
        readOnlyIDs: Set<PersistentIdentifier>,
        actions: [DeferredActionPresentation<PodcastAction>],
        supplementalActions: [PodcastRowSupplementalAction],
        pinActions: [QuickActionItem],
        promoted: PodcastAction?,
        descriptionPresentation: PodcastDescriptionPresentation?,
        performAction: @escaping (PodcastAction) -> Void,
        openDetail: @escaping () -> Void
    ) -> some View {
        let isReadOnly = readOnlyIDs.contains(podcast.persistentModelID)
        // The complete spoken label is supplied here, so resolving and combining
        // every Text/Image child is redundant. On a real device, rapid VoiceOver
        // navigation spent seconds rebuilding that attachment graph. Ignore the
        // decorative child tree and expose one stable row.
        return rowVisual(for: podcast, readOnlyIDs: readOnlyIDs)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(rowLabel(for: podcast, isReadOnly: isReadOnly))
            .modifier(OptionalSpokenValue(value: voiceOverEnabled ? PodcastRowSpeech.value(
                for: podcast,
                mode: settings.spokenPodcastDescriptionMode
            ) : nil))
            // Rotor order goes through the shared helper, which compensates for
            // the OS emitting `.accessibilityActions` children in reverse (#572).
            .podcastActionsRotor(
                ConfiguredRowDefault.remaining(actions, promoted: promoted),
                supplementalActions: supplementalActions + (promoted == nil ? [] : [
                    PodcastRowSupplementalAction(id: "openPodcastDetail", label: "Open podcast detail")
                ]) + pinActions.map { PodcastRowSupplementalAction(id: $0.id, label: $0.label) },
                perform: performAction,
                performSupplemental: { action in
                    if action.id == "openPodcastDetail" { openDetail() }
                    else if let pin = pinActions.first(where: { $0.id == action.id }) { pin.run() }
                    else if let descriptionPresentation { fullDescription = descriptionPresentation }
                }
            )
    }

    // MARK: Multi-select (#757)

    /// Enters selection mode: announces it, then moves VoiceOver focus to the
    /// list's first row so the user lands where they can start selecting. The
    /// focus move is deferred a beat so the selectable rows exist first.
    private func enterSelection() {
        withAnimation(Motion.preferred(.easeInOut(duration: 0.2))) {
            selection.enter()
        }
        Announcer.announce("Selection mode on")
        let firstID = visiblePodcasts.first?.persistentModelID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            focusedRowID = firstID
        }
    }

    /// Leaves selection mode. `announce` is true for a manual "Done" (which says
    /// "Selection mode off"); a batch passes false because the picker has already
    /// announced its result — a second utterance would stack on it. Re-anchors
    /// focus to the first still-present row, never a removed one. `focusDelay`
    /// lets the batch path push the focus move (and its row-name utterance) PAST
    /// the picker's own +0.5s result announcement so the two don't collide.
    private func exitSelection(announce: Bool, focusDelay: TimeInterval = 0.5) {
        withAnimation(Motion.preferred(.easeInOut(duration: 0.2))) {
            selection.exit()
        }
        if announce {
            Announcer.announce("Selection mode off")
        }
        let firstID = visiblePodcasts.first?.persistentModelID
        DispatchQueue.main.asyncAfter(deadline: .now() + focusDelay) {
            focusedRowID = firstID
        }
    }

    /// Presents the shared picker for the whole selection. No-op with an empty
    /// selection (the bar's buttons are already disabled there).
    private func presentBatch(_ mode: FolderPickMode) {
        let selected = selectedPodcasts()
        guard !selected.isEmpty else { return }
        batchRequest = .podcasts(selected, mode: mode)
    }

    /// Called by the batch picker once it has applied the add/move. Leaves
    /// selection mode silently (the picker announced the result) — Library rows
    /// aren't removed by filing into a folder, so focus re-anchors to the first
    /// row, staggered past the picker's +0.5s result announcement.
    private func finishBatch() {
        exitSelection(announce: false, focusDelay: 0.9)
    }

    /// The selected podcasts, in the current display order.
    private func selectedPodcasts() -> [Podcast] {
        visiblePodcasts.filter { selection.isSelected($0.persistentModelID) }
    }

    /// The podcast Quick Actions for the row's VoiceOver rotor, in the user's
    /// configured order. "Open podcast detail" is the NavigationLink tap (a
    /// navigation row), so it's excluded from the rotor — never add it here or it
    /// double-navigates. See SWIFTUI_PLAN.md. Unsubscribe is destructive and
    /// routes through a confirmation dialog rather than firing immediately.
    private func rotorActions(for podcast: Podcast) -> [PodcastAction] {
        visiblePodcastRowActions(
            quickActions.podcastActions,
            inboxOptInOnly: settings.inboxOptInOnly
        )
    }

    private func perform(_ action: PodcastAction, for podcast: Podcast) {
        buildPodcastActions(
            podcast: podcast,
            // `.toggleInboxInclude` only does anything in opt-in mode (#668),
            // and `.toggleInboxExclude` only does anything in normal mode
            // (#671) — drop whichever one is inactive from the rotor entirely
            // so neither shows up as a confusing, no-effect-feeling action
            // outside its intended scope. The persisted Quick Action order
            // still lists both — this is a display-time filter, not a
            // stored-order change.
            order: [action],
            context: context,
            onOpenDetail: {},
            onShare: { sharingPodcast = podcast },
            onUnsubscribe: { pendingUnsubscribe = podcast },
            onChangeDownloadCount: {
                quickActionEditor = .downloadCount
            },
            onChangeQueueAgeLimit: {
                quickActionEditor = .podcast($0, focus: .queueAgeLimit)
            },
            onEditPodcastSpeed: {
                quickActionEditor = .podcast($0, focus: .playbackSpeed)
            },
            // Rotor "Add to folder" / "Move to folder" (#756): presents the
            // shared `FolderPickerView` for this single podcast. The picker files
            // it, announces, and dismisses.
            onAddToFolder: { folderPickRequest = .podcast($0, mode: .add) },
            onMoveToFolder: { folderPickRequest = .podcast($0, mode: .move) },
            onDownloadAll: { downloadAllPodcast = $0 }
        ).first?.run()
    }

    /// Shared toggle+save+announce for opting a podcast into/out of the inbox
    /// while "Opt-in podcasts only" is on (#668). Used by both the leading-edge
    /// swipe action above and, indirectly via `buildPodcastActions`, the
    /// VoiceOver rotor — this one backs the swipe so the two surfaces share the
    /// exact same effect.
    private func toggleInboxInclude(_ podcast: Podcast) {
        podcast.inboxIncluded.toggle()
        savePodcastSettingsQuickAction(podcast, in: context, "inbox-include", inboxChanged: true)
        Announcer.announce(podcast.inboxIncluded ? "Added to inbox" : "Removed from inbox")
    }

    /// Companion to `toggleInboxInclude` above for normal (non-opt-in) mode
    /// (#671). Backs the leading-edge swipe action; the VoiceOver rotor path
    /// runs the equivalent effect through `buildPodcastActions`.
    private func toggleInboxExclude(_ podcast: Podcast) {
        togglePodcastInboxExclusion(podcast, in: context)
    }

    private func unsubscribe(_ podcast: Podcast) {
        guard unfollowFeedbackState.begin(podcast) else { return }
        let previousIDs = visiblePodcasts.map(\.persistentModelID)
        let wasFocused = focusedRowID == podcast.persistentModelID
        Task {
            await UnfollowFeedbackState.holdForUITestIfRequested()
            let title = podcast.displayName
            let id = podcast.persistentModelID
            // Centralized unsubscribe (removeFromAllFolders + delete + save). The repo
            // logs failures; announce only on a successful delete (#499/#500).
            let removed = await SubscriptionRepository(context: context).unsubscribeInBackground(podcast)
            unfollowFeedbackState.finish(succeeded: removed)
            if removed {
                podcasts.removeAll { $0.persistentModelID == id }
                if selectedPodcast?.persistentModelID == id { selectedPodcast = nil }
                // Leave a surviving row alone if VoiceOver moved there while
                // the background removal was pending.
                if wasFocused && (focusedRowID == id || focusedRowID == nil) {
                    let remaining = visiblePodcasts.map(\.persistentModelID)
                    focusedRowID = LibraryPodcastFilter.replacementFocus(
                        removed: id, previous: previousIDs, remaining: remaining
                    )
                    if remaining.isEmpty { focusLaunchHeading = true }
                }
                Announcer.announce("Unfollowed \(title)")
            }
        }
    }

    private func shareItems(for podcast: Podcast) -> [Any] {
        if let url = URL(string: podcast.feedURL) {
            return [podcast.title, url]
        }
        return [podcast.title]
    }

    private func rowLabel(for podcast: Podcast, isReadOnly: Bool) -> String {
        PodcastRowSpeech.label(
            title: podcast.displayName,
            author: podcast.author,
            isReadOnly: isReadOnly,
            unplayedCount: unplayedCounts[podcast.persistentModelID]
        )
    }

    private func performRefresh(trigger: FeedRefreshTrigger) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        // Pull-to-refresh always forces (bypasses the FeedRefreshPolicy window)
        // and updates the throttle timestamp so the next background wake within
        // 15 minutes is skipped (#381).
        //
        // Capture and DELIVER the new-episode notifications this foreground pass
        // found. Because the pull stamps lastFeedRefresh, the next background
        // wake inside the 15-minute window is throttle-skipped — so whichever
        // path actually finds new episodes must be the path that notifies, or the
        // notification is lost (#421). deliver() coalesces per podcast by a stable
        // identifier, so the same show notifying from both paths can never stack.
        let podcastCount = (try? PodcastQuery.followedCount(in: context))
            ?? podcasts.count
        guard let report = await BackgroundFeedRefresher.runUserInitiatedRefresh(
            trigger: trigger,
            total: podcastCount,
            hapticFeedbackEnabled: settings.hapticFeedbackEnabled,
            operation: {
                Announcer.announce("Refreshing library")
                let report = await makeManualLibraryRefreshRepository(
                    context: context,
                    downloader: downloads,
                    isEntitled: entitlements.isEntitled
                ).refreshAllReport(
                    trigger: trigger,
                    onDurableCheckpoint: { checkpoint in
                        runtime.feedRefreshStatus.checkpoint(checkpoint)
                    },
                    onProgress: { completed, total in
                        runtime.feedRefreshStatus.progress(
                            checked: completed,
                            total: total
                        )
                    }
                )
                switch report.completion {
                case .full, .completedWithErrors:
                    AppSettingsStore(context: context).setDate(
                        Date(), for: SettingsKey.lastFeedRefresh
                    )
                case .partial, .failure:
                    break
                }
                if !report.notifications.isEmpty {
                    await NotificationService().deliver(report.notifications)
                }
                return report
            }
        ) else {
            Announcer.announce("Library refresh already in progress")
            return
        }
        // The shared finish notification already reloaded the Library before
        // runUserInitiatedRefresh returned. A remounted view loads on appear.
        Announcer.announce(report.announcement)
    }

    /// Fetches only the scalar fields needed to construct and operate Library
    /// rows. Opening a podcast can fault its remaining fields and episodes on
    /// demand; merely entering Library cannot materialize every show's inverse
    /// episode relationship.
    private func loadPodcasts() {
        let interval = PerformanceSignposts.signposter.beginInterval("LibrarySnapshotLoad")
        defer { PerformanceSignposts.signposter.endInterval("LibrarySnapshotLoad", interval) }
        let descriptor = LibraryPodcastSnapshot.descriptor()
        podcasts = (try? context.fetch(descriptor)) ?? []
        hasLoadedPodcasts = true
        countRevision += 1
    }

    private func loadPersonalAudioCount() {
        personalAudioCount = (try? context.fetchCount(FetchDescriptor<PersonalAudioItem>())) ?? 0
    }

    private func requestLaunchHeadingFocus() {
        guard runtime.consumeLaunchFocus(.library) else { return }
        focusHeadingOrRefreshStatus()
    }

    private func requestTabEntryFocus() {
        guard runtime.consumeTabFocus(.library) else { return }
        focusHeadingOrRefreshStatus()
    }

    private func focusHeadingOrRefreshStatus() {
        DispatchQueue.main.async {
            if FeedRefreshStatusPresentation.entryFocus(
                runtime.feedRefreshStatus.snapshot
            ) == .refreshStatus {
                focusRefreshStatus = true
            } else {
                focusLaunchHeading = true
            }
        }
    }
}

/// The complete scalar projection consumed by a Library row and its actions.
/// Keeping the descriptor in one testable place prevents a newly-read row field
/// from becoming an N-row fault during rapid VoiceOver navigation.
@MainActor
enum LibraryPodcastSnapshot {
    static let properties: [PartialKeyPath<Podcast>] = [
        \Podcast.feedURL,
        \Podcast.title,
        \Podcast.author,
        \Podcast.podcastDescription,
        \Podcast.artworkURL,
        \Podcast.subscriptionStateRaw,
        \Podcast.autoQueue,
        \Podcast.notificationEnabled,
        \Podcast.inboxExcluded,
        \Podcast.inboxIncluded,
        \Podcast.createdAt,
        \Podcast.lastSeenPubDate,
    ]

    static func descriptor() -> FetchDescriptor<Podcast> {
        var descriptor = PodcastQuery.followedDescriptor(
            sortBy: [SortDescriptor(\.title)]
        )
        descriptor.propertiesToFetch = properties
        return descriptor
    }
}

/// Constructs the repository used by both manual whole-library refresh triggers.
/// Keeping the queue capability here makes pull-to-refresh and the toolbar path
/// match background and single-podcast refresh routing for auto-queue shows.
@MainActor
func makeManualLibraryRefreshRepository(
    context: ModelContext,
    feed: FeedFetching = FeedService(),
    downloader: EpisodeDownloading? = nil,
    isEntitled: Bool? = nil
) -> SubscriptionRepository {
    #if DEBUG
    let effectiveFeed: FeedFetching = ScreenshotHarness.isSeeding
        && CommandLine.arguments.contains("-heldRefreshUITest")
        ? HeldRefreshUITestFeed() : feed
    #else
    let effectiveFeed = feed
    #endif
    return SubscriptionRepository(
        context: context,
        feed: effectiveFeed,
        downloader: downloader,
        queue: QueueRepository(context: context),
        isEntitled: isEntitled
    )
}

/// Count in SQLite on a worker, without materializing any episodes or reading
/// Podcast.episodes. Only immutable identifiers and integers cross executors.
enum LibraryUnplayedCounts {
    nonisolated static func load(
        container: ModelContainer, podcastIDs: [PersistentIdentifier]
    ) async throws -> [PersistentIdentifier: Int] {
        try Task.checkCancellation()
        let worker = Task.detached(priority: .utility) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            var counts: [PersistentIdentifier: Int] = [:]
            // SwiftData on iOS 26.0 rejects the guarded relationship predicate.
            // Only try it on verified runtimes. Fall back once per pass if the
            // store rejects it, never treating an error as a confirmed zero.
            var useDirectComparison = false
            if #available(iOS 27.2, *) { useDirectComparison = true }
            for id in podcastIDs {
                try Task.checkCancellation()
                // Optional chaining here scaled with every episode per show.
                // Guard orphans in the predicate, then compare the ID directly.
                if useDirectComparison {
                    let direct = FetchDescriptor<Episode>(predicate: #Predicate {
                        $0.podcast != nil && $0.podcast!.persistentModelID == id && $0.playedAt == nil
                    })
                    if let count = try? context.fetchCount(direct) {
                        counts[id] = count
                        continue
                    }
                    try Task.checkCancellation()
                    useDirectComparison = false
                }
                let descriptor = FetchDescriptor<Episode>(predicate: #Predicate {
                    $0.podcast?.persistentModelID == id && $0.playedAt == nil
                })
                counts[id] = try context.fetchCount(descriptor)
            }
            try Task.checkCancellation()
            return counts
        }
        return try await withTaskCancellationHandler {
            let counts = try await worker.value
            try Task.checkCancellation()
            return counts
        } onCancel: {
            worker.cancel()
        }
    }
}
