import SwiftUI
import SwiftData

/// Which corpus a ``SearchView`` searches, and which result sections it renders.
///
/// - `.library`: the user's OWN content only — their subscribed podcasts plus the
///   episodes and bookmarks already in the local store. The iTunes directory is
///   NOT searched at all: no network request fires, no "From the directory"
///   section appears. This is the Library tab's toolbar search. Shows local
///   podcasts, episodes, and bookmarks.
/// - `.addPodcast`: the "find a podcast to follow" search used by the Add Podcast
///   flow and onboarding. It is podcast-focused: it shows local matching podcasts
///   (so the user can see a show they already follow) PLUS the iTunes podcast
///   directory (searched automatically as the user types). It deliberately does
///   NOT show episodes or bookmarks — when adding a podcast the user wants SHOWS,
///   not episodes.
enum SearchScope: Equatable {
    case library
    case addPodcast

    /// Whether the local "Podcasts" section renders in this scope. Both scopes show
    /// local matching podcasts.
    var showsPodcasts: Bool { true }

    /// Whether the local "Episodes" section renders. Only `.library` searches
    /// episodes; the Add-Podcast search is show-focused and omits them.
    var showsEpisodes: Bool {
        switch self {
        case .library: return true
        case .addPodcast: return false
        }
    }

    /// Whether the local "Bookmarks" section renders. Only `.library` searches
    /// bookmarks; the Add-Podcast search omits them.
    var showsBookmarks: Bool {
        switch self {
        case .library: return true
        case .addPodcast: return false
        }
    }

    /// Whether the iTunes podcast directory is searched and its "From the
    /// directory" section renders. Only `.addPodcast` reaches the network.
    var showsDirectory: Bool {
        switch self {
        case .library: return false
        case .addPodcast: return true
        }
    }
}

/// Search across local content and — in the `.addPodcast` scope only — the iTunes
/// podcast directory. The set of result sections is driven entirely by the scope
/// (see ``SearchScope``): `.library` shows local podcasts, episodes, and bookmarks
/// with no directory; `.addPodcast` is podcast-focused, showing local podcasts plus
/// the directory but no episodes or bookmarks. When the directory is in scope it is
/// searched automatically as the user types (debounced), so directory results appear
/// alongside the live local results without any extra tap. In `.library` scope the
/// directory path is fully disabled: no iTunes call, no debounce task, no directory
/// section. Results are grouped into clearly-headed sections for a logical VoiceOver
/// structure.
struct SearchView<HeaderContent: View>: View {

    /// The corpus this instance searches and the sections it renders. Defaults to
    /// `.addPodcast` so existing callers keep their directory-backed behaviour;
    /// call sites pass `.library` explicitly to scope the search to the user's own
    /// content.
    let scope: SearchScope

    /// The Library's full Add Podcast sheet supplies its own compact landing rows
    /// (categories, RSS, OPML), so it suppresses the large empty-state illustration
    /// and pins search beneath the title. Onboarding's standalone search keeps the
    /// established explanatory empty state.
    let usesCompactLanding: Bool

    /// Overrides the navigation title. The Library toolbar search keeps the default
    /// "Search"; the search-first Add Podcast screen passes "Add podcast" so the bar
    /// reads as the add flow it now is.
    private let titleOverride: String?

    /// Whether to move keyboard focus onto the search field as the screen appears,
    /// so a VoiceOver user can start typing a show to follow immediately. Off for
    /// the Library toolbar search (a push within an existing stack), on for the
    /// Add Podcast sheet where searching is the whole point. Honoured on iOS 18+,
    /// where `.searchFocused` exists; on iOS 17 the field still appears, the user
    /// just taps it to begin (no container focus is ever forced).
    private let autoFocusSearch: Bool

    /// Drives the optional search-field autofocus. Bound to the `.searchable` field
    /// via `.searchFocused` so we focus the field itself, never a container.
    @FocusState private var searchFieldFocused: Bool

    /// Caller-supplied secondary content rendered after search results. When the
    /// query is empty it is the screen's landing content; while searching it follows
    /// the results so the result set stays close to the search field. This is the
    /// reliable home for screen
    /// affordances that must stay reachable while the search field is focused and the
    /// keyboard is up: because it's ordinary `List` content (not nav-bar or keyboard
    /// chrome), VoiceOver always has it in the swipe path and scrolls it into view —
    /// unlike toolbar/keyboard-accessory items, which iOS hides or skips once
    /// `.searchable` is active. The Add Podcast screen uses this to host its
    /// "Add by RSS URL" / "Import OPML file" rows; other callers pass nothing.
    @ViewBuilder private let headerContent: HeaderContent

    init(
        scope: SearchScope = .addPodcast,
        title: String? = nil,
        autoFocusSearch: Bool = false,
        usesCompactLanding: Bool = false,
        @ViewBuilder headerContent: () -> HeaderContent = { EmptyView() }
    ) {
        self.scope = scope
        self.usesCompactLanding = usesCompactLanding
        self.titleOverride = title
        self.autoFocusSearch = autoFocusSearch
        self.headerContent = headerContent()
    }

    /// The current state of the automatic directory search.
    private enum DirectoryState: Equatable {
        case idle
        case searching
        case results([PodcastSearchResult])
        case empty
        case failed
    }

    @Environment(\.modelContext) private var context
    @Environment(PlayerService.self) private var player
    @Environment(DownloadManager.self) private var downloads
    @Environment(QuickActionStore.self) private var quickActions
    @Environment(SettingsStore.self) private var settings
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var query = ""
    @State private var matchedPodcasts: [Podcast] = []
    @State private var matchedEpisodes: [Episode] = []
    @State private var queuedEpisodeIDs: Set<PersistentIdentifier> = []
    @State private var queueMembershipTask: Task<Void, Never>?
    @State private var queueMembershipRequest = UUID()
    @State private var isSearchVisible = false
    @State private var matchedBookmarks: [Bookmark] = []
    @State private var podcastLimit = LocalSearchScanPolicy.resultPageSize
    @State private var episodeLimit = LocalSearchScanPolicy.resultPageSize
    @State private var bookmarkLimit = LocalSearchScanPolicy.resultPageSize
    @State private var hasMorePodcasts = false
    @State private var hasMoreEpisodes = false
    @State private var hasMoreBookmarks = false
    @State private var isLocalSearchPending = false
    @State private var localSearchLoaders: LocalSearchLoaders?
    @State private var localSearchTask: Task<Void, Never>?
    @State private var directoryState: DirectoryState = .idle
    @State private var directoryTask: Task<Void, Never>?
    /// The last directory summary spoken to VoiceOver. Used to suppress repeat
    /// announcements: because the search fires on a debounce as the user types,
    /// settling on the same outcome twice (e.g. two "failed" in a row, or the
    /// same result count) must not re-interrupt the user.
    @State private var lastAnnouncedSummary = ""
    @State private var showNotesEpisode: Episode?
    @State private var sharingEpisode: Episode?
    @State private var bookmarksEpisode: Episode?
    @State private var fullPodcastDescription: PodcastDescriptionPresentation?
    @State private var selectedSearchPodcast: Podcast?
    @State private var selectedSearchEpisode: Episode?
    @State private var compactSearchPodcast: Podcast?
    @State private var compactSearchEpisode: Episode?
    @State private var pendingPodcastSheetPlayID: PersistentIdentifier?
    private let itunes = ITunesSearchService()

    /// How long the query must be quiet before a directory request fires. Computed
    /// rather than stored because `SearchView` is generic (over its header content)
    /// and generic types can't hold static stored properties.
    private static var debounce: Duration { .milliseconds(350) }

    /// Whether this scope surfaced any LOCAL results to the user. Only counts the
    /// sections this scope actually renders, so the Add-Podcast scope (which hides
    /// episodes and bookmarks) doesn't treat a matching episode as a local hit.
    private var hasLocalResults: Bool {
        if !matchedPodcasts.isEmpty { return true }
        if scope.showsEpisodes && !matchedEpisodes.isEmpty { return true }
        if scope.showsBookmarks && !matchedBookmarks.isEmpty { return true }
        return false
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = scope == .library && ListDetailLayoutPolicy.usesTwoPanes(
                width: geometry.size.width, accessibilityText: dynamicTypeSize.isAccessibilitySize
            )
            HStack(spacing: 0) {
                resultsList(wide: wide)
                .frame(width: wide ? geometry.size.width * 0.5 : nil)
                .frame(maxWidth: wide ? nil : .infinity)
                if wide {
                    Divider()
                    Group {
                        if let episode = selectedSearchEpisode, !episode.isDeleted {
                            EpisodeDetailPane(episode: episode)
                        } else if let podcast = selectedSearchPodcast, !podcast.isDeleted {
                            EpisodeListView(podcast: podcast, showsPlacementStatus: scope == .library)
                                .id(podcast.persistentModelID)
                        } else {
                            ContentUnavailableView(
                                "Select a result",
                                systemImage: "magnifyingglass",
                                description: Text("Choose a podcast or episode to inspect it while keeping your search results.")
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .onChange(of: wide) { oldValue, newValue in
                if oldValue && !newValue {
                    if let episode = selectedSearchEpisode, !episode.isDeleted {
                        compactSearchEpisode = episode
                    } else if let podcast = selectedSearchPodcast, !podcast.isDeleted {
                        compactSearchPodcast = podcast
                    }
                } else if !oldValue && newValue {
                    compactSearchEpisode = nil
                    compactSearchPodcast = nil
                }
            }
        }
        .navigationTitle(titleOverride ?? "Search")
        .searchable(text: $query, placement: searchPlacement, prompt: searchPrompt)
        .modifier(SearchFieldFocus(focused: $searchFieldFocused, autoFocus: autoFocusSearch))
        // The directory search only ever fires in a directory-backed scope (Add
        // Podcast); in `.library` scope `scheduleDirectorySearch` is never wired
        // up, so no network request, debounce task, or directory state change can
        // occur.
        .onChange(of: query) { _, newValue in
            scheduleLocalSearch(for: newValue)
            if scope.showsDirectory { scheduleDirectorySearch(for: newValue) }
        }
        .onAppear {
            isSearchVisible = true
            refreshQueueMembership()
        }
        .onDisappear {
            isSearchVisible = false
            queueMembershipTask?.cancel()
            directoryTask?.cancel()
            localSearchTask?.cancel()
        }
        .onReceive(NotificationCenter.default.publisher(for: .earshotQueueDidChange)
            .receive(on: DispatchQueue.main)) { _ in
            refreshQueueMembership()
        }
        .onReceive(NotificationCenter.default.publisher(for: .earshotCloudProjectionDidApply)
            .receive(on: DispatchQueue.main)) { _ in
            refreshQueueMembership()
        }
        .onReceive(NotificationCenter.default.publisher(for: .earshotWillDeleteEpisodes)
            .receive(on: DispatchQueue.main)) { note in
            if EpisodeDetailSelection.isAffected(selectedSearchEpisode, by: note, in: context) {
                selectedSearchEpisode = nil
            }
            if EpisodeDetailSelection.isAffected(compactSearchEpisode, by: note, in: context) {
                compactSearchEpisode = nil
            }
            let deletedPodcastID = note.userInfo?[PlayerService.willDeletePodcastIDKey] as? PersistentIdentifier
            let hasEpisodeIDs = note.userInfo?[PlayerService.willDeleteEpisodeIDsKey] != nil
            let deletesAll = deletedPodcastID == nil && !hasEpisodeIDs
            if deletesAll || selectedSearchPodcast?.persistentModelID == deletedPodcastID {
                selectedSearchPodcast = nil
            }
            if deletesAll || compactSearchPodcast?.persistentModelID == deletedPodcastID {
                compactSearchPodcast = nil
            }
        }
        .navigationDestination(for: Podcast.self) {
            EpisodeListView(podcast: $0, showsPlacementStatus: scope == .library)
        }
        .sheet(item: $showNotesEpisode) { ShowNotesView(episode: $0) }
        .sheet(item: $bookmarksEpisode) { BookmarksListView(episode: $0) }
        .sheet(item: $sharingEpisode) { ShareSheet(items: shareItems(for: $0)) }
        .sheet(item: $fullPodcastDescription) { PodcastDescriptionView(presentation: $0) }
        .episodeDetailSheet($compactSearchEpisode)
        .sheet(item: $compactSearchPodcast, onDismiss: {
            guard let id = pendingPodcastSheetPlayID else { return }
            pendingPodcastSheetPlayID = nil
            guard PersistentModelLifetime.episodeExists(id, in: context),
                  let liveEpisode = context.model(for: id) as? Episode else { return }
            player.playFromEpisodeList(liveEpisode)
        }) { podcast in
            NavigationStack {
                EpisodeListView(podcast: podcast, onPlayRequest: { episode in
                    pendingPodcastSheetPlayID = episode.persistentModelID
                    compactSearchPodcast = nil
                }, showsPlacementStatus: scope == .library)
                    .id(podcast.persistentModelID)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { compactSearchPodcast = nil }
                        }
                    }
            }
        }
    }

    private func resultsList(wide: Bool) -> some View {
                List {
            if scope.showsPodcasts && !matchedPodcasts.isEmpty {
                Section(header: Text("Podcasts").accessibilityAddTraits(.isHeader)) {
                    ForEach(matchedPodcasts) { podcast in
                        Group {
                            if wide {
                                Button {
                                    selectedSearchPodcast = podcast
                                    selectedSearchEpisode = nil
                                } label: {
                                    Text(podcast.displayName)
                                }
                                .modifier(DetailSelectionTrait(
                                    selected: selectedSearchPodcast?.persistentModelID == podcast.persistentModelID
                                ))
                            } else {
                                NavigationLink(value: podcast) {
                                    Text(podcast.displayName)
                                }
                            }
                        }
                        .accessibilityLabel(PodcastRowSpeech.label(
                            title: podcast.displayName,
                            author: podcast.author,
                            isReadOnly: false
                        ))
                        .modifier(OptionalSpokenValue(value: voiceOverEnabled
                            ? PodcastRowSpeech.value(
                                for: podcast,
                                mode: settings.spokenPodcastDescriptionMode
                            )
                            : nil))
                        .rotorActions(fullDescriptionActions(for: podcast))
                    }
                    if hasMorePodcasts {
                        showMoreButton(section: .podcasts, loaded: matchedPodcasts.count)
                    }
                }
            }
            if scope.showsEpisodes && !matchedEpisodes.isEmpty {
                Section(header: Text("Episodes").accessibilityAddTraits(.isHeader)) {
                    ForEach(matchedEpisodes) { episode in
                        EpisodeRow(
                            episode: episode,
                            deferredActions: availableEpisodeActions(
                                episode: episode,
                                order: quickActions.episodeActions
                            ),
                            includesPodcastName: wide,
                            onSelect: wide ? {
                                selectedSearchEpisode = episode
                                selectedSearchPodcast = nil
                            } : nil,
                            isDetailSelected: wide && selectedSearchEpisode?.persistentModelID == episode.persistentModelID,
                            isQueued: queuedEpisodeIDs.contains(episode.persistentModelID),
                            isInInbox: isInInbox(episode),
                            performAction: { action in perform(action, for: episode) }
                        )
                    }
                    if hasMoreEpisodes {
                        showMoreButton(section: .episodes, loaded: matchedEpisodes.count)
                    }
                }
            }
            if scope.showsBookmarks && !matchedBookmarks.isEmpty {
                Section(header: Text("Bookmarks").accessibilityAddTraits(.isHeader)) {
                    ForEach(matchedBookmarks) { bookmark in
                        bookmarkRow(bookmark)
                    }
                    if hasMoreBookmarks {
                        showMoreButton(section: .bookmarks, loaded: matchedBookmarks.count)
                    }
                }
            }

            if scope.showsDirectory {
                directorySection
            }

            // Secondary add paths remain real List content and therefore stay in
            // VoiceOver's swipe path with the keyboard up. Placing them after active
            // results keeps the search field and its results together; with an empty
            // query these rows naturally become the landing content.
            headerContent
                }
                .overlay { emptyOverlay }
    }

    private enum LocalSection: String {
        case podcasts
        case episodes
        case bookmarks

        var spokenName: String { rawValue }
    }

    private func showMoreButton(section: LocalSection, loaded: Int) -> some View {
        Button("Show more \(section.spokenName), \(loaded) loaded") {
            switch section {
            case .podcasts: podcastLimit += LocalSearchScanPolicy.resultPageSize
            case .episodes: episodeLimit += LocalSearchScanPolicy.resultPageSize
            case .bookmarks: bookmarkLimit += LocalSearchScanPolicy.resultPageSize
            }
            scheduleLocalSearch(for: query, immediate: true)
        }
    }

    private func fullDescriptionActions(for podcast: Podcast) -> [QuickActionItem] {
        guard let presentation = PodcastDescriptionPresentation(
            title: podcast.displayName,
            descriptionHTML: podcast.podcastDescription
        ) else {
            return []
        }
        return [QuickActionItem(label: "Read full description", isDestructive: false) {
            fullPodcastDescription = presentation
        }]
    }

    private var searchPlacement: SearchFieldPlacement {
        switch (scope, usesCompactLanding) {
        case (.library, _) where horizontalSizeClass == .regular:
            // iPadOS 26.0 can abort in UISearchBar while its automatic placement
            // moves between navigation items as a wide detail result changes.
            // Keep the field in a stable drawer in regular-width Library search;
            // compact iPhone layouts retain their existing automatic placement.
            return .navigationBarDrawer(displayMode: .always)
        case (.addPodcast, true):
            return .navigationBarDrawer(displayMode: .always)
        default:
            return .automatic
        }
    }

    /// The prompt shown in the search field, tailored to the scope so VoiceOver and
    /// sighted users both understand what's being searched.
    private var searchPrompt: String {
        switch scope {
        case .library:
            return "Search your library"
        case .addPodcast:
            return "Search podcasts to follow"
        }
    }

    /// The placeholder shown before any query is typed, and — in `.library` scope —
    /// the "no results" message when a query matches nothing in the user's content.
    /// In `.library` scope there is no directory fallback, so an empty result set is
    /// terminal and must be announced clearly rather than implying more is coming.
    @ViewBuilder
    private var emptyOverlay: some View {
        if query.isEmpty {
            switch scope {
            case .library:
                ContentUnavailableView("Search your library", systemImage: "magnifyingglass",
                                       description: Text("Find podcasts you follow, episodes, and bookmarks."))
            case .addPodcast:
                if usesCompactLanding {
                    EmptyView()
                } else {
                    ContentUnavailableView(
                        "Find a podcast to follow",
                        systemImage: "magnifyingglass",
                        description: Text("Search by show or author. The directory is searched automatically as you type.")
                    )
                }
            }
        } else if scope == .library && !isLocalSearchPending && !hasLocalResults {
            ContentUnavailableView("No results in your library", systemImage: "magnifyingglass",
                                   description: Text("Nothing in your podcasts, episodes, or bookmarks matches “\(query)”. To find new podcasts, use Add podcast."))
        }
    }

    @ViewBuilder
    private var directorySection: some View {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            Section(header: Text("From the directory").accessibilityAddTraits(.isHeader)) {
                switch directoryState {
                case .idle:
                    EmptyView()
                case .searching:
                    HStack { ProgressView(); Text("Searching the directory…") }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Searching the directory")
                case .empty:
                    Text("No podcasts found in the directory.")
                        .foregroundStyle(.secondary)
                case .failed:
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        // Error is signalled by icon + text, not colour alone.
                        Label {
                            Text("Couldn't search the directory. Check your connection.")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                        .accessibilityElement(children: .combine)
                        Button {
                            scheduleDirectorySearch(for: query, immediate: true)
                        } label: {
                            Label("Try Again", systemImage: "arrow.clockwise")
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityHint("Retry searching the iTunes podcast directory")
                    }
                case .results(let results):
                    DirectoryPodcastResults(results: results)
                }
            }
        }
    }

    private func bookmarkRow(_ bookmark: Bookmark) -> some View {
        Button {
            guard let episode = bookmark.episode else {
                Announcer.announce("This bookmark's episode is unavailable")
                return
            }
            player.play(episode, at: Double(bookmark.positionSeconds))
            Announcer.announce("Playing from \(BookmarkLogic.spoken(bookmark.positionSeconds))")
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(bookmark.note.isEmpty ? "Bookmark" : bookmark.note).font(.body)
                if let title = bookmark.episode?.title {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Double tap to play from the bookmarked spot")
    }

    private func isInInbox(_ episode: Episode) -> Bool {
        guard scope == .library, let podcast = episode.podcast else { return false }
        return EpisodePlacementStatus.isInInbox(
            status: episode.status, dismissed: episode.inboxDismissed,
            catalogOnly: podcast.isCatalogOnly, inboxIncluded: podcast.inboxIncluded,
            inboxExcluded: podcast.inboxExcluded, optInOnly: settings.inboxOptInOnly
        )
    }

    private func refreshQueueMembership() {
        guard scope == .library, isSearchVisible else { return }
        queueMembershipTask?.cancel()
        let request = UUID()
        queueMembershipRequest = request
        let container = context.container
        queueMembershipTask = Task { @MainActor in
            guard let ids = try? await EpisodeQueueMembershipSnapshot.load(in: container),
                  !Task.isCancelled, queueMembershipRequest == request else { return }
            queuedEpisodeIDs = ids
        }
    }

    private func perform(_ action: EpisodeAction, for episode: Episode) {
        // Deliberately no `onUnfollow` (default nil), so the `.unfollow` Quick
        // Action is omitted from search rows' rotors (#572). Unfollow from
        // search already lives on the result row's Follow toggle (#499), and
        // preview episodes are detached — zero store writes (#517).
        //
        // Folder actions (#756) are gated out here for the same reason: these are
        // detached preview episodes for shows the user hasn't subscribed to yet,
        // and folder membership is a store write on a persisted episode. Passing
        // no `onAddToFolder`/`onMoveToFolder` (default nil) omits both from the
        // rotor — the user subscribes first, then files from Inbox/Library.
        buildEpisodeActions(
            episode: episode, order: [action], player: player,
            downloads: downloads, context: context, settings: settings,
            onShowNotes: { showNotesEpisode = episode }, onShare: { sharingEpisode = episode },
            onBookmarks: { bookmarksEpisode = episode }
        ).first?.run()
    }

    /// Debounces local work independently from directory requests and cancels a
    /// superseded scan. Publication is guarded by both cooperative cancellation
    /// and the exact query value, so an older result can neither replace newer
    /// rows nor cause a focus/announcement side effect. Local search is
    /// intentionally silent and never changes accessibility focus.
    private func scheduleLocalSearch(for term: String, immediate: Bool = false) {
        localSearchTask?.cancel()

        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            isLocalSearchPending = false
            matchedPodcasts = []
            matchedEpisodes = []
            matchedBookmarks = []
            podcastLimit = LocalSearchScanPolicy.resultPageSize
            episodeLimit = LocalSearchScanPolicy.resultPageSize
            bookmarkLimit = LocalSearchScanPolicy.resultPageSize
            hasMorePodcasts = false
            hasMoreEpisodes = false
            hasMoreBookmarks = false
            return
        }

        isLocalSearchPending = true

        if localSearchLoaders == nil {
            localSearchLoaders = LocalSearchLoaders(
                scope: scope,
                modelContainer: context.container
            )
        }
        guard let loaders = localSearchLoaders else { return }
        let requestedPodcastLimit = podcastLimit
        let requestedEpisodeLimit = episodeLimit
        let requestedBookmarkLimit = bookmarkLimit

        localSearchTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(175))
                if Task.isCancelled { return }
            }

            let interval = PerformanceSignposts.signposter.beginInterval("LocalSearchQuery")
            do {
                async let podcastPage = loaders.podcasts.page(
                    query: trimmed,
                    limit: requestedPodcastLimit
                )
                async let episodePage = loaders.episodes?.page(
                    query: trimmed,
                    limit: requestedEpisodeLimit
                )
                async let bookmarkPage = loaders.bookmarks?.page(
                    query: trimmed,
                    limit: requestedBookmarkLimit
                )
                let pages = try await (podcastPage, episodePage, bookmarkPage)
                try Task.checkCancellation()
                guard query == term else {
                    PerformanceSignposts.signposter.endInterval("LocalSearchQuery", interval)
                    return
                }

                matchedPodcasts = pages.0.ids.compactMap {
                    context.model(for: $0) as? Podcast
                }
                matchedEpisodes = (pages.1?.ids ?? []).compactMap {
                    context.model(for: $0) as? Episode
                }
                matchedBookmarks = (pages.2?.ids ?? []).compactMap {
                    context.model(for: $0) as? Bookmark
                }
                hasMorePodcasts = pages.0.hasMore
                hasMoreEpisodes = pages.1?.hasMore ?? false
                hasMoreBookmarks = pages.2?.hasMore ?? false
                isLocalSearchPending = false

                let returned = matchedPodcasts.count
                    + matchedEpisodes.count
                    + matchedBookmarks.count
                let inspected = pages.0.inspectedCount
                    + (pages.1?.inspectedCount ?? 0)
                    + (pages.2?.inspectedCount ?? 0)
                PerformanceSignposts.signposter.endInterval(
                    "LocalSearchQuery",
                    interval,
                    "inspectedCount=\(inspected), returnedCount=\(returned)"
                )
            } catch {
                PerformanceSignposts.signposter.endInterval("LocalSearchQuery", interval)
                guard !Task.isCancelled, query == term else { return }
                matchedPodcasts = []
                matchedEpisodes = []
                matchedBookmarks = []
                hasMorePodcasts = false
                hasMoreEpisodes = false
                hasMoreBookmarks = false
                isLocalSearchPending = false
            }
        }
    }

    /// Debounces directory searches: each keystroke cancels the previous in-flight
    /// task and schedules a fresh one after a quiet period. Whitespace-only or
    /// empty queries cancel any pending search and clear results without firing a
    /// request. Pass `immediate: true` (the retry button) to skip the debounce.
    private func scheduleDirectorySearch(for term: String, immediate: Bool = false) {
        directoryTask?.cancel()

        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            directoryState = .idle
            // Clearing the field resets the dedup token so the next real search
            // always announces its outcome.
            lastAnnouncedSummary = ""
            return
        }

        directoryState = .searching
        directoryTask = Task {
            if !immediate {
                try? await Task.sleep(for: Self.debounce)
                if Task.isCancelled { return }
            }

            #if DEBUG
            let outcome: DirectorySearchOutcome
            if ScreenshotHarness.isPreviewPagingTest {
                // Keep typed queries and the immediate retry in the same offline
                // fixture as chart pages and previews, including partial terms.
                outcome = ScreenshotHarness.directoryResult(term: trimmed, retry: immediate)
            } else {
                outcome = await itunes.search(trimmed)
            }
            #else
            let outcome = await itunes.search(trimmed)
            #endif
            if Task.isCancelled { return }

            switch outcome {
            case .results(let results) where results.isEmpty:
                directoryState = .empty
                announceDirectory("No podcasts found in the directory")
            case .results(let results):
                directoryState = .results(results)
                announceDirectory(SearchResultPosition.countAnnouncement(results.count))
            case .failure:
                directoryState = .failed
                announceDirectory("Couldn't search the directory. Check your connection.")
            }
        }
    }

    /// Speaks a directory-search summary only when it differs from the last one
    /// spoken. The search runs on a debounce as the user types, so without this
    /// guard a user who pauses several times would hear a stack of queued count
    /// announcements. Announcements stay polite (queued behind the user's current
    /// speech) so they never cut off the letter the user is typing.
    @MainActor
    private func announceDirectory(_ summary: String) {
        guard summary != lastAnnouncedSummary else { return }
        lastAnnouncedSummary = summary
        Announcer.announce(summary)
    }

    private func shareItems(for episode: Episode) -> [Any] {
        EpisodeShareItems.make(title: episode.title, audioURL: episode.audioURL)
    }
}

/// Optionally moves keyboard focus onto the `.searchable` field as the screen
/// appears. We never force focus onto a container — only the search field itself —
/// so VoiceOver lands somewhere it can type, never on a merged group summary.
///
/// Autofocus is suppressed while VoiceOver is running. Auto-popping the keyboard
/// puts `.searchable` into its active state immediately; with VoiceOver that is
/// exactly the state in which iOS-managed chrome (nav-bar items, keyboard-accessory
/// items) gets hidden or dropped from the swipe path, which previously stranded the
/// secondary add controls. Leaving the field unfocused for VoiceOver users keeps the
/// screen calm and fully swipe-navigable — they land on content, read the screen,
/// and swipe to the search field when ready. Sighted users still land in the field
/// and type straight away. The check is read once on appear; if a user toggles
/// VoiceOver while this screen is open the secondary add rows live in the List
/// content (always reachable) so nothing is stranded either way.
private struct SearchFieldFocus: ViewModifier {
    #if EARSHOT_NAVIGATION_PREVIEW
    @Environment(\.previewExplicitSearch) private var explicitSearch
    @State private var didFocus = false
    #endif
    @FocusState.Binding var focused: Bool
    let autoFocus: Bool

    func body(content: Content) -> some View {
        content
            .searchFocused($focused)
            .onAppear {
                #if EARSHOT_NAVIGATION_PREVIEW
                if explicitSearch {
                    if !didFocus {
                        didFocus = true
                        focused = true
                    }
                    return
                }
                #endif
                if autoFocus && !UIAccessibility.isVoiceOverRunning {
                    focused = true
                }
            }
    }
}

#if EARSHOT_NAVIGATION_PREVIEW
extension EnvironmentValues {
    @Entry var previewExplicitSearch = false
}
#endif
