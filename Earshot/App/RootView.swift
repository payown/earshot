import Combine
import SwiftUI
import SwiftData

private struct PlayerCompletionDismissal: ViewModifier {
    let player: PlayerService
    let settings: SettingsStore
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.onChange(of: player.completedPlaybackStopID) { _, completionID in
            guard completionID != nil,
                  settings.dismissPlayerWhenPlaybackEnds,
                  isPresented else { return }
            isPresented = false
        }
    }
}

private struct CleartextPlaybackWarningPresenter: ViewModifier {
    let player: PlayerService
    let isActiveWindow: Bool

    private var isPresented: Binding<Bool> {
        Binding(
            get: { isActiveWindow && player.pendingCleartextPlaybackWarning != nil },
            set: { isPresented in
                if isActiveWindow, !isPresented,
                   player.pendingCleartextPlaybackWarning != nil {
                    player.cancelPendingCleartextPlayback()
                }
            }
        )
    }

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Unsecured audio connection",
            isPresented: isPresented,
            titleVisibility: .visible
        ) {
            Button("Play episode") { player.approvePendingCleartextPlayback() }
            Button("Cancel", role: .cancel) { player.cancelPendingCleartextPlayback() }
        } message: {
            Text(CleartextPlaybackWarning.message)
        }
    }
}

import UIKit

/// Computes the two root-tab badges on a private SwiftData model actor. These
/// counts are app chrome, so neither may monopolize the main actor while
/// VoiceOver is resolving the next focused element (#736 follow-up).
///
/// Only scalar counts cross the actor boundary. The Inbox count deliberately
/// preserves the exact existing membership rules: SwiftData cannot predicate on
/// the stored Codable enum reliably, so the final status check remains in
/// memory, just no longer on the interaction actor.
struct TabBadgeSnapshot: Sendable, Equatable {
    let count: Int
    let executedStoreWorkOnMainThread: Bool
}

enum TabBadgeSnapshotLoader {
    @concurrent
    static func inboxCount(
        modelContainer: ModelContainer,
        optInOnly: Bool
    ) async -> TabBadgeSnapshot {
        inboxCountSynchronously(
            modelContainer: modelContainer,
            optInOnly: optInOnly
        )
    }

    private static func inboxCountSynchronously(
        modelContainer: ModelContainer,
        optInOnly: Bool
    ) -> TabBadgeSnapshot {
        let context = ModelContext(modelContainer)
        let onMainThread = Thread.isMainThread
        let descriptor = FetchDescriptor<Episode>(
            predicate: InboxQuery.unplayedPredicate(optInOnly: optInOnly)
        )
        let candidates = (try? context.fetch(descriptor)) ?? []
        let count = candidates.lazy.filter {
            $0.status == .newEpisode && $0.podcast?.isCatalogOnly != true
        }.count
        return TabBadgeSnapshot(
            count: count,
            executedStoreWorkOnMainThread: onMainThread || Thread.isMainThread
        )
    }

    @concurrent
    static func queueCount(
        modelContainer: ModelContainer
    ) async -> TabBadgeSnapshot {
        queueCountSynchronously(modelContainer: modelContainer)
    }

    private static func queueCountSynchronously(
        modelContainer: ModelContainer
    ) -> TabBadgeSnapshot {
        let context = ModelContext(modelContainer)
        let onMainThread = Thread.isMainThread
        let descriptor = FetchDescriptor<QueueItem>(
            predicate: #Predicate { $0.episode != nil }
        )
        let count = (try? context.fetchCount(descriptor)) ?? 0
        return TabBadgeSnapshot(
            count: count,
            executedStoreWorkOnMainThread: onMainThread || Thread.isMainThread
        )
    }
}

/// Owns the Inbox badge count separately from RootView so changing playback
/// position cannot make RootView evaluate Inbox relationships.
///
/// It does NOT use a live `@Query`, and it deliberately does NOT observe
/// `ModelContext.didSave` (#736). A `@Query` re-materializes its whole result
/// set on every context save, and `PlayerService` saves the playback position
/// every ~5 seconds — so on a large library the badge was fetching and filtering
/// the entire unplayed backlog ~18 times a minute during playback, sustained
/// main-thread CPU that ran the phone hot. `#732`'s `playedAt == nil` bound
/// stopped the earlier `cpu_resource_fatal` crash but left that residual cost.
///
/// Instead the count is recomputed ONLY on the events that can actually change
/// it — an explicit `.earshotInboxDidChange` (ingest, play, dismiss, caps), a
/// queue change, opt-in-mode change, and app-foreground (which self-heals any
/// signal we didn't get). A playback-position save triggers nothing here, so the
/// badge does zero work on the hot path. On a tab switch the native badge is
/// re-asserted from the cached count (SwiftData rebuilds the tab items and drops
/// the manually set `badgeValue`) — a pure UIKit re-apply, no store work.
private struct InboxTabBadge: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    let optInOnly: Bool
    let selectedTab: RootTab?

    @State private var count = 0
    @State private var reloadTask: Task<Void, Never>?
    @State private var reloadScheduled = false

    var body: some View {
        TabBarBadgeApplier(tab: .inbox, count: count)
            .onAppear { scheduleReload() }
            .onDisappear { reloadTask?.cancel() }
            .onChange(of: optInOnly) { _, _ in scheduleReload() }
            // Foreground heals any inbox change we didn't get an explicit signal
            // for (a background feed refresh, a podcast include/exclude).
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { scheduleReload() }
            }
            // Re-assert the native badge after a tab switch drops it. No store
            // work — just re-apply the cached count.
            .onChange(of: selectedTab) { _, _ in
                TabBarBadgeApplier.apply(tab: .inbox, count: count)
            }
            // Recompute only on real inbox changes — never on a position save.
            // Delivered on main since a background context can post these.
            .onReceive(NotificationCenter.default.publisher(for: .earshotInboxDidChange).receive(on: DispatchQueue.main)) { _ in
                scheduleReload()
            }
            .onReceive(NotificationCenter.default.publisher(for: .earshotQueueDidChange).receive(on: DispatchQueue.main)) { change in
                if change.requiresInboxReload { scheduleReload() }
            }
    }

    /// Inbox and Queue notifications can describe the same durable mutation.
    /// Collapse a run-loop burst before cancelling/restarting the actor request.
    private func scheduleReload() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        DispatchQueue.main.async {
            reloadScheduled = false
            reload()
        }
    }

    private func reload() {
        reloadTask?.cancel()
        let modelContainer = context.container
        let requestedOptInOnly = optInOnly
        reloadTask = Task { @MainActor in
            let interval = PerformanceSignposts.signposter.beginInterval("InboxReload")
            let loaded = await TabBadgeSnapshotLoader.inboxCount(
                modelContainer: modelContainer,
                optInOnly: requestedOptInOnly
            )
            PerformanceSignposts.signposter.endInterval("InboxReload", interval)
            guard !Task.isCancelled, requestedOptInOnly == optInOnly else { return }
            count = loaded.count
        }
    }
}

/// Event-driven Queue badge that keeps the entire QueueItem collection out of
/// RootView. A root-level `@Query` is invalidated by main-context saves unrelated
/// to the queue; on a refresh-heavy launch that repeatedly makes SwiftUI inspect
/// and update the whole tab tree while VoiceOver is navigating Settings.
private struct QueueTabBadge: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    let selectedTab: RootTab?

    @State private var count = 0
    @State private var reloadTask: Task<Void, Never>?
    @State private var reloadScheduled = false

    var body: some View {
        TabBarBadgeApplier(tab: .queue, count: count)
            .onAppear { scheduleReload() }
            .onDisappear { reloadTask?.cancel() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { scheduleReload() }
            }
            .onChange(of: selectedTab) { _, _ in
                TabBarBadgeApplier.apply(tab: .queue, count: count)
            }
            .onReceive(
                NotificationCenter.default.publisher(for: .earshotQueueDidChange)
                    .receive(on: DispatchQueue.main)
            ) { _ in
                scheduleReload()
            }
    }

    private func scheduleReload() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        DispatchQueue.main.async {
            reloadScheduled = false
            reload()
        }
    }

    private func reload() {
        reloadTask?.cancel()
        let modelContainer = context.container
        reloadTask = Task { @MainActor in
            let loaded = await TabBadgeSnapshotLoader.queueCount(
                modelContainer: modelContainer
            )
            guard !Task.isCancelled else { return }
            count = loaded.count
        }
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppRuntime.self) private var runtime
    @Environment(PlayerService.self) private var player
    @Environment(QuickActionStore.self) private var quickActions
    @Environment(DownloadManager.self) private var downloads
    @Environment(SettingsStore.self) private var settings
    @Environment(TipsStore.self) private var tips
    @Environment(OPMLImportProgress.self) private var importProgress
    @Environment(OPMLImportCoordinator.self) private var opmlImportCoordinator
    @Environment(NotificationRouter.self) private var notificationRouter
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showOnboarding = false
    @State private var rootServicesActivated = false
    @State private var showsFullPlayer = false
    @State private var isFocusedWindow = false
    @State private var windowReference = WeakWindowReference()

    /// Which tab is selected. Optional so the first paint can resolve the saved
    /// launch-screen preference synchronously (#492) instead of rendering Inbox
    /// and then jumping. `nil` means "not chosen yet" — the selection binding
    /// below falls back to ``resolvedLaunchTab`` until either the user navigates
    /// or the `.task` seeds it from the initial preference. A notification tap can
    /// also set it to switch to Library.
    @State private var selectedTab: RootTab?
    #if EARSHOT_NAVIGATION_PREVIEW
    @AppStorage(PreviewOrder.enabledKey) private var previewEnabled = false
    @SceneStorage("earshot.navigationPreview.v1.selected") private var previewSelection = ""
    #endif
    // SceneStorage is keyed per window. A second Earshot window starts with its
    // own tab and restores that tab independently of the first window.
    @SceneStorage("earshot.selectedTab") private var restoredTab = ""
    @SceneStorage("earshot.libraryPodcastFeedURL") private var restoredLibraryPodcastFeedURL = ""
    @State private var launchPreferences = RootLaunchPreferences()
    /// A selection in this window's Library sidebar. The feed URL in
    /// SceneStorage restores it without sharing navigation between windows.
    @State private var selectedLibraryPodcast: Podcast?
    @State private var searchNotesEpisode: Episode?
    /// Item-driven folder destination used by Now Playing's "Playing from"
    /// route. It presents in the Library detail stack independently of the
    /// selected podcast.
    @State private var libraryFolderDestination: PodcastFolder?

    /// Drives the app-background durability anchor for playback position/stats
    /// (#736): the ~5s tick no longer writes to the store, so persist on
    /// background instead.
    @Environment(\.scenePhase) private var scenePhase

    private var playerTabSelected: Bool {
        #if EARSHOT_NAVIGATION_PREVIEW
        previewEnabled && previewSelection == PreviewTab.nowPlaying.rawValue
        #else
        false
        #endif
    }

    private var currentTab: RootTab {
        selectedTab ?? RootTab(rawValue: restoredTab) ?? resolvedLaunchTab
    }

    var body: some View {
        // Live unplayed-inbox count from the same source of truth as the Inbox
        // heading. Shown via a native `UITabBarItem` badge applied by
        // `TabBarBadgeApplier` (below), NOT SwiftUI's `.badge`. Both render the
        // count as its own VoiceOver element on top of the tab button, so the
        // count was announced twice when flicking past the Inbox tab; the applier
        // sets the visible badge and hides that duplicate element. The
        // `InboxTabBadge` owns the same store-level membership query as the
        // Inbox screen. It never walks Episode→Podcast relationships in Swift,
        // which keeps a playback-position save from fanning out into inverse
        // relationship faults. The bubble is hidden automatically at 0.
        // Selection binding that honors the saved Launch screen on cold launch
        // (#492): while `selectedTab` is still nil it reports the persisted launch
        // tab (read synchronously), so the first frame already shows the right
        // tab. Any user tap — or the `.task` seed / notification routing — writes
        // a concrete tab, after which `resolvedLaunchTab` is no longer consulted.
        // Appearance preferences resolved once per body evaluation (#461).
        let appearance = resolvedAppearance

        let tabSelection = Binding<RootTab>(
            get: { currentTab },
            set: { newTab in
                let oldTab = currentTab
                selectedTab = newTab
                guard oldTab != newTab else { return }
                switch newTab {
                case .inbox:
                    runtime.requestTabFocus(.inbox)
                case .library:
                    runtime.requestTabFocus(.library)
                case .queue, .downloads, .settings:
                    break
                }
            }
        )

        rootTabs(selection: tabSelection)
        // On iOS 26, make the player a native persistent tab accessory. Unlike
        // a per-tab safe-area inset, the system owns its geometry relative to
        // the floating tab bar, so VoiceOver Explore by Touch finds the player
        // where it is visibly presented (#840).
        .modifier(TabPlayerAccessory(playerTabSelected: playerTabSelected))
        // Native UITabBarItem badge for the Inbox unread count (#321 follow-up):
        // re-applies whenever `inboxBadgeCount` changes. Replaces SwiftUI's
        // `.badge`, which double-announced the count under VoiceOver.
        .background(InboxTabBadge(optInOnly: settings.inboxOptInOnly, selectedTab: selectedTab))
        // Native UITabBarItem badge for the Queue episode count (#491): same
        // mechanism and VoiceOver folding as the Inbox badge above, on tab 1.
        .background(QueueTabBadge(selectedTab: selectedTab))
        #if EARSHOT_NAVIGATION_PREVIEW
        .onChange(of: previewEnabled) { _, _ in TabBarBadgeApplier.refreshPositions() }
        #endif
        .background(AppIconBadgeObserver())
        .background(FeedRepairScheduler())
        .background {
            KeyWindowProbe { window in
                windowReference.value = window
                isFocusedWindow = window?.isKeyWindow == true
                    && window?.traitCollection.activeAppearance == .active
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIWindow.didBecomeKeyNotification)) { note in
            if let window = note.object as? UIWindow, window === windowReference.value {
                isFocusedWindow = window.traitCollection.activeAppearance == .active
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIWindow.didResignKeyNotification)) { note in
            if let window = note.object as? UIWindow, window === windowReference.value {
                isFocusedWindow = false
            }
        }
        .onChange(of: isFocusedWindow) { _, active in
            guard active else { return }
            presentPendingFullPlayer()
            routePendingNotification()
            if rootServicesActivated {
                handlePendingIncomingFile()
            }
        }
        .onChange(of: selectedTab) { _, tab in
            if let tab { restoredTab = tab.rawValue }
        }
        .onChange(of: selectedLibraryPodcast) { _, podcast in
            restoredLibraryPodcastFeedURL = podcast.flatMap { $0.isDeleted ? nil : $0.feedURL } ?? ""
        }
        // Route a notification tap / action into the Library tab + podcast detail
        // (#72). Reacting on the published intent keeps the delegate decoupled
        // from the view tree.
        .modifier(LibrarySearchPresentation(
            episode: $searchNotesEpisode,
            windowReference: windowReference,
            isReady: rootServicesActivated && !showOnboarding && isFocusedWindow,
            route: routeSearch
        ))
        .onChange(of: notificationRouter.pendingIntent) { _, intent in
            if intent != nil { routePendingNotification() }
        }
        // The app host owns Open-in routing so a file handed to Earshot before
        // the data-bound root exists is retained. Consume it once this final
        // container's RootView is ready (#781).
        .onChange(of: runtime.pendingIncomingFileURL) { _, url in
            if url != nil, rootServicesActivated, isFocusedWindow { handlePendingIncomingFile() }
        }
        // Appearance preferences (#461): theme override, accent tint, and layout
        // density, applied at the root so every tab, push, and sheet follows.
        // SettingsStore is observed, so a change in Settings → Appearance
        // re-applies live. `resolvedAppearance` serves the persisted values
        // synchronously on the first launch frames, so an overridden theme
        // doesn't flash the system appearance while settings load.
        .appearance(theme: appearance.theme, accent: appearance.accent, density: appearance.density)
        // VoiceOver magic tap (two-finger double tap) toggles playback anywhere.
        .accessibilityAction(.magicTap) {
            player.togglePlayPause()
        }
        // Announce play-state transitions once, at the single TabView root. The
        // mini player is now inset into each of the five tabs (#366), so the
        // announcement cannot live on NowPlayingBar without firing up to five
        // times per toggle. Announcer no-ops when VoiceOver is off.
        .onChange(of: player.isPlaying) { _, isPlaying in
            if isFocusedWindow { Announcer.announce(isPlaying ? "Playing" : "Paused") }
        }
        // Durably persist playback position + listening stats when the app goes
        // to the background (#736). The ~5s playback tick no longer writes to the
        // store — it records to UserDefaults — so this is the anchor that flushes
        // to SwiftData when the user locks the phone or switches apps.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { player.persistForBackground() }
        }
        .modifier(OPMLImportPresenter(active: rootServicesActivated && isFocusedWindow && !showOnboarding))
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView()
                .modifier(OPMLImportPresenter(active: isFocusedWindow && showOnboarding))
                // Designed-for-iPhone apps on macOS host full-screen covers in
                // a separate presentation graph. Inject the shared observable
                // services explicitly so first-launch onboarding cannot lose
                // them while that graph is being constructed.
                .environment(runtime)
                .environment(settings)
                .environment(importProgress)
                .environment(opmlImportCoordinator)
                .environment(downloads)
                .environment(entitlements)
        }
        // Raise the full player when the user plays an episode from a row and the
        // "open player on play" setting is on (#562). Presented here at the single
        // TabView root, not on NowPlayingBar — the mini bar is inset into all five
        // tabs (#366), so a per-bar sheet would present up to five times. The row
        // "Play now" action sets `pendingFullPlayerPresentation`; the binding
        // clears it on dismiss so it never re-presents.
        .sheet(isPresented: $showsFullPlayer) {
            NowPlayingScreen()
        }
        .onChange(of: player.pendingFullPlayerPresentation) { _, pending in
            if pending { presentPendingFullPlayer() }
        }
        .modifier(PlayerCompletionDismissal(
            player: player, settings: settings, isPresented: $showsFullPlayer
        ))
        .modifier(CleartextPlaybackWarningPresenter(player: player, isActiveWindow: isFocusedWindow))
        // Re-apply playback speed immediately when its setting changes.
        .onChange(of: settings.globalSpeed) { _, _ in
            player.reapplyRate()
        }
        // Keep the lock-screen / Control Center skip buttons in sync with the
        // skip-interval settings (#... review P1-5). Set once at launch, then
        // updated here so a change in Settings takes effect immediately.
        .onChange(of: settings.skipForwardSeconds) { _, _ in
            player.updateRemoteSkipIntervals()
        }
        .onChange(of: settings.skipBackSeconds) { _, _ in
            player.updateRemoteSkipIntervals()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .earshotCloudSettingsProjectionDidApply)
                .receive(on: DispatchQueue.main)
        ) { _ in
            settings.configure(context: modelContext)
            player.refreshPodcastDisplayName()
            player.refreshPodcastOutroSkip()
        }
        .onReceive(NotificationCenter.default.publisher(for: .earshotPodcastNamesDidChange)) { _ in
            player.refreshPodcastDisplayName()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .earshotFolderSyncConflictRepaired)
                .receive(on: DispatchQueue.main)
        ) { _ in
            Announcer.announce("A folder sync conflict was repaired.")
        }
        .task { await activateRoot() }
        // A separate view-owned task keeps the legacy cleanup off the critical
        // root-activation path and automatically cancels it if this container's
        // RootView disappears during recovery/reset. Each batch is already
        // durable, so the next RootView or launch safely resumes (#729).
        .task(id: rootServicesActivated) {
            guard rootServicesActivated else { return }
            await dismissLegacyPlayedInboxRows()
        }
        .task(id: rootServicesActivated) {
            guard rootServicesActivated else { return }
            await runtime.finishDeferredRootStartup(container: modelContext.container)
        }
        .task(id: rootServicesActivated) {
            guard rootServicesActivated else { return }
            await opmlImportCoordinator.restorePendingImport()
        }
        // Keep this outermost so RootView-owned presentations, especially the
        // automatic Now Playing sheet above, inherit the folder route as well as
        // the tab content. Placing it directly on TabView hides the origin button
        // in that sheet because the sheet sees the unavailable default action.
        .environment(
            \.playbackFolderNavigation,
            PlaybackFolderNavigationAction { folderID in
                routeToPlaybackFolder(folderID)
            }
        )
    }

    private func selectRoot(_ tab: RootTab) {
        #if EARSHOT_NAVIGATION_PREVIEW
        if previewEnabled {
            previewSelection = PreviewTab(tab).rawValue
            return
        }
        #endif
        selectedTab = tab
    }

    @ViewBuilder
    private func rootTabs(selection: Binding<RootTab>) -> some View {
        #if EARSHOT_NAVIGATION_PREVIEW
        if previewEnabled {
            PreviewRootTabs(
                storedSelection: $previewSelection, launch: resolvedLaunchTab,
                selectedPodcast: $selectedLibraryPodcast, folder: $libraryFolderDestination,
                isReady: rootServicesActivated
            )
        } else {
            legacyTabs(selection)
        }
        #else
        legacyTabs(selection)
        #endif
    }

    private func legacyTabs(_ tabSelection: Binding<RootTab>) -> some View {
        TabView(selection: tabSelection) {
            NavigationStack {
                InboxFolderSource(isActive: currentTab == .inbox)
            }
            .modifier(TabChrome())
            .tabItem { Label("Inbox", systemImage: "tray") }
            .tag(RootTab.inbox)

            NavigationStack {
                DeferredTabContent(isSelected: currentTab == .queue) {
                    QueueScreen()
                }
            }
            .modifier(TabChrome())
            .tabItem { Label("Queue", systemImage: "list.bullet") }
            .tag(RootTab.queue)

            SubscriptionsView(
                selectedPodcast: $selectedLibraryPodcast,
                folderDestination: $libraryFolderDestination,
                isReady: rootServicesActivated,
                isActive: currentTab == .library
            )
            .modifier(TabChrome())
            .tabItem { Label("Library", systemImage: "books.vertical") }
            .tag(RootTab.library)

            NavigationStack {
                DeferredTabContent(isSelected: currentTab == .downloads) {
                    DownloadsScreen()
                }
            }
            .modifier(TabChrome())
            .tabItem { Label("Downloads", systemImage: "arrow.down.circle") }
            .tag(RootTab.downloads)

            NavigationStack {
                #if DEBUG
                // App Store screenshot capture (#643): the "Settings with
                // auto-download" shot needs DownloadsSettingsView, which is a
                // pushed destination in production. Rather than convert Settings'
                // rows to value-based navigation just for a screenshot, render it
                // as the tab root in screenshot mode only. No production change.
                if ScreenshotHarness.requestedScreen == .feedRefresh {
                    FeedRefreshSettingsView(feed: ScreenshotHarness.feedRetryFetcher)
                } else if ScreenshotHarness.requestedScreen == .settings {
                    DownloadsSettingsView()
                } else {
                    SettingsScreen()
                }
                #else
                SettingsScreen()
                #endif
            }
            .modifier(TabChrome())
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(RootTab.settings)
        }
    }

    private func activateRoot() async {
        if selectedTab == nil { selectedTab = currentTab }
        let activationCompleted = await runtime.preparePlaybackServices(
            container: modelContext.container,
            deferNoncriticalMaintenance: true
        )
        guard activationCompleted else { return }
        if selectedLibraryPodcast == nil, !restoredLibraryPodcastFeedURL.isEmpty {
            let feedURL = restoredLibraryPodcastFeedURL
            let descriptor = FetchDescriptor<Podcast>(
                predicate: #Predicate { $0.feedURL == feedURL }
            )
            if let podcast = try? modelContext.fetch(descriptor).first {
                selectedLibraryPodcast = podcast
            }
        }
        showOnboarding = !settings.onboardingComplete
        #if DEBUG
        if ScreenshotHarness.isActive && !ScreenshotHarness.isOnboardingSearchTest {
            showOnboarding = false
            if ScreenshotHarness.isOPMLTest { ScreenshotHarness.openTestOPML(in: runtime) }
            ScreenshotHarness.apply(
                in: modelContext,
                player: player,
                selectTab: { selectRoot($0) },
                pushLibrary: { selectedLibraryPodcast = $0.last }
            )
        }
        #endif
        rootServicesActivated = true
        if isFocusedWindow {
            routePendingNotification()
            handlePendingIncomingFile()
        }
        presentPendingFullPlayer()
    }

    private func dismissLegacyPlayedInboxRows() async {
        let maintenance = await InboxHistoryMaintenance.makeBackground(
            modelContainer: modelContext.container
        )
        do {
            let report = try await maintenance.dismissPlayedEpisodes()
            if report.dismissed > 0 {
                AppLog.data.info(
                    "Dismissed \(report.dismissed) legacy played Inbox rows in \(report.batches) batches (#729)"
                )
                NotificationCenter.default.post(name: .earshotInboxDidChange, object: nil)
            }
        } catch is CancellationError {
            AppLog.data.info(
                "Legacy played Inbox cleanup paused; durable progress will resume next launch (#729)"
            )
        } catch {
            AppLog.data.error(
                "Legacy played Inbox cleanup failed and will retry next launch: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    // MARK: Launch tab (#492)

    /// Resolves the live folder only when the player requests navigation. The
    /// Now Playing control already disappears when its query cannot resolve the
    /// origin; this second guard closes a deletion race during modal dismissal.
    private func routeToPlaybackFolder(_ folderID: PersistentIdentifier) {
        guard let folder = FolderRepository(context: modelContext).folders().first(where: {
            $0.persistentModelID == folderID
        }) else { return }

        selectRoot(.library)
        selectedLibraryPodcast = nil
        libraryFolderDestination = nil
        DispatchQueue.main.async {
            libraryFolderDestination = folder
        }
    }

    /// The launch tab resolved straight from persisted settings, read
    /// synchronously so the very first render already shows the user's chosen tab
    /// rather than flashing Inbox and jumping (#492). `settings.launchScreen` is
    /// still the default at first body evaluation (it loads in `.task`), so this
    /// reads ``AppSettingsStore`` directly. Consulted only while `selectedTab` is
    /// nil. The root caches this first-paint snapshot and seeds the selection
    /// before awaiting startup services.
    private var resolvedLaunchTab: RootTab {
        launchPreferences.value(in: modelContext).tab
    }

    // MARK: Appearance (#461)

    /// The appearance preferences to apply this frame. Reads the observed
    /// SettingsStore properties FIRST — unconditionally — so Observation always
    /// registers them as dependencies and a change in Settings → Appearance
    /// re-renders RootView. While the store hasn't loaded yet (the handful of
    /// launch frames before the `.task` runs `configure`), the persisted values
    /// are read synchronously from ``AppSettingsStore`` instead, so a saved
    /// theme override is already applied on the first paint with no
    /// default-theme flash (mirrors ``resolvedLaunchTab``, #492).
    private var resolvedAppearance: (theme: ThemeOverride, accent: AccentChoice, density: LayoutDensity) {
        var theme = settings.themeOverride
        var accent = settings.accentColor
        var density = settings.layoutDensity
        if !settings.loaded {
            let initial = launchPreferences.value(in: modelContext)
            theme = initial.theme
            accent = initial.accent
            density = initial.density
        }
        return (theme, accent, density)
    }

    // MARK: Incoming OPML file (share sheet / Open in)

    private func handlePendingIncomingFile() {
        guard let url = runtime.takePendingIncomingFile() else { return }
        handleIncomingFile(url)
    }

    /// Handles a file handed to Earshot via the share sheet or "Open in". Only
    /// acts on `.opml`/`.xml` file URLs (the document types we registered);
    /// anything else is ignored gracefully. Routes through the shared importer so
    /// the read + security-scope + import + announce logic is identical to the
    /// in-app Settings picker, using this view's main container context.
    private func handleIncomingFile(_ url: URL) {
        guard url.isFileURL else { return }
        let ext = url.pathExtension.lowercased()
        guard ext == "opml" || ext == "xml" else { return }
        Task {
            await OPMLFileImporter.previewFile(at: url, coordinator: opmlImportCoordinator)
        }
    }

    private func routeSearch(_ request: SearchContent) {
        guard !showOnboarding, rootServicesActivated else { return }
        defer { LibraryIntentBridge.shared.clear() }
        guard LibrarySearchIndex.isEnabled else { return }
        let feed = request.feedURL
        var shows = FetchDescriptor<Podcast>(predicate: #Predicate { $0.feedURL == feed })
        shows.fetchLimit = 1
        guard let podcast = try? modelContext.fetch(shows).first else { return }
        if let guid = request.guid {
            var episodes = FetchDescriptor<Episode>(predicate: #Predicate {
                $0.guid == guid && $0.podcast?.feedURL == feed
            })
            episodes.fetchLimit = 1
            guard let episode = try? modelContext.fetch(episodes).first else { return }
            searchNotesEpisode = episode
        } else {
            selectRoot(.library)
            libraryFolderDestination = nil
            selectedLibraryPodcast = podcast
        }
    }

    // MARK: Notification routing (#72)

    private func presentPendingFullPlayer() {
        guard isFocusedWindow, player.pendingFullPlayerPresentation else { return }
        player.pendingFullPlayerPresentation = false
        showsFullPlayer = true
    }

    private func routePendingNotification() {
        guard isFocusedWindow, rootServicesActivated,
              let intent = notificationRouter.takePendingIntent() else { return }
        route(intent)
    }

    /// Resolves a notification intent against the model graph, performs any
    /// action (enqueue / play), switches to the Library tab, and pushes the
    /// podcast's detail screen. Clears the router when done. Missing podcasts /
    /// episodes are logged and skipped — never crash on a stale notification.
    private func route(_ intent: NotificationIntent) {
        guard let podcast = try? PodcastIdentityService(context: modelContext)
            .existingFollowed(feedURL: intent.feedURL) else {
            AppLog.notifications.error("Notification routing: podcast not found for feed")
            return
        }

        switch intent {
        case .openPodcast:
            break
        case let .addEpisodeToQueue(_, episodeGUID):
            if let episode = episode(guid: episodeGUID, in: podcast) {
                QueueRepository(context: modelContext).add(episode)
                Announcer.announce("Added to queue")
            }
        case let .playEpisode(_, episodeGUID):
            if let episode = episode(guid: episodeGUID, in: podcast) {
                player.playWithHandoff(episode)
            }
        }

        // Select the show in this window's Library sidebar.
        selectRoot(.library)
        selectedLibraryPodcast = podcast
    }

    /// Finds an episode by guid within a podcast's loaded episodes.
    private func episode(guid: String, in podcast: Podcast) -> Episode? {
        podcast.episodes?.first { $0.guid == guid }
    }
}

/// The five root tabs. Backs the `TabView` selection so notification routing can
/// switch to Library programmatically (#72). Internal (not private) so the
/// launch-screen mapping is unit-testable (#492).
enum RootTab: String, Hashable {
    case inbox, queue, library, downloads, settings

    /// Maps a persisted ``LaunchScreen`` preference to the tab Earshot opens on
    /// cold launch (#492). `LaunchScreen` has no Settings case, so every case
    /// maps to its matching content tab.
    init(launchScreen: LaunchScreen) {
        switch launchScreen {
        case .inbox: self = .inbox
        case .queue: self = .queue
        case .library: self = .library
        case .downloads: self = .downloads
        }
    }
}

/// Per-tab chrome for systems before iOS 26. The legacy mini-player inset stays
/// on each tab's `NavigationStack`; attaching that inset to the `TabView` itself
/// overlaps and hides the system tab bar (#366). iOS 26 instead uses the native
/// `tabViewBottomAccessory` installed by ``TabPlayerAccessory`` below (#840).
private struct TabChrome: ViewModifier {
    var isPlayerTab = false
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // The TabView-level accessory supplies the mini player on iOS 26.
            // Keep the content priority that established the desired flick
            // order in #730 without creating five hidden player instances.
            content
                .accessibilitySortPriority(1)
        } else {
            content
            // Reading order (#730): the mini player sits visually at the BOTTOM
            // (just above the tab bar) and touch exploration finds it there, but
            // safeAreaInset content is declared first, so VoiceOver flick order
            // announced it FIRST. The inset content and this tab content are
            // same-container peers; VoiceOver orders peers by DESCENDING sort
            // priority, so giving the whole tab content a higher priority than
            // the bar (0, below) makes flick order match the visual bottom
            // placement — content first, "Now Playing" group last. This modifier
            // MUST come before .safeAreaInset so it lands on the content node,
            // not on the combined composite (which would tag both equally).
            .accessibilitySortPriority(1)
            .safeAreaInset(edge: .bottom) {
                if !isPlayerTab {
                    NowPlayingBar()
                        .accessibilitySortPriority(0)
                }
            }
        }
    }
}

/// Hosts the mini player in the system-managed tab accessory introduced in
/// iOS 26. Earlier systems retain the proven per-tab safe-area inset above.
private struct TabPlayerAccessory: ViewModifier {
    let playerTabSelected: Bool
    @Environment(PlayerService.self) private var player

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            // An empty accessory leaves a visible capsule beside the vertical
            // tab bar on Duo. Keep the native accessory attached to the same
            // TabView, but let the system hide it until a title is loaded.
            content
                .tabViewBottomAccessory(isEnabled: !playerTabSelected && player.currentTitle != nil) {
                    NowPlayingBar(nativeAccessory: true)
                        .accessibilitySortPriority(0)
                }
        } else if #available(iOS 26.0, *) {
            content
                .tabViewBottomAccessory {
                    if !playerTabSelected {
                        NowPlayingBar(nativeAccessory: true)
                            .accessibilitySortPriority(0)
                    }
                }
        } else {
            content
        }
    }
}

/// TabView may construct a tab before selecting it. Delay data-bound screens
/// until first entry, then retain their identity and navigation state thereafter.
/// The tab item and NavigationStack themselves are always present.
struct DeferredTabContent<Content: View>: View {
    let isSelected: Bool
    @ViewBuilder let content: () -> Content
    @State private var hasBeenSelected = false

    var body: some View {
        Group {
            if isSelected || hasBeenSelected {
                content()
            }
        }
        .onChange(of: isSelected, initial: true) { _, selected in
            if selected { hasBeenSelected = true }
        }
    }
}


#if EARSHOT_NAVIGATION_PREVIEW
private struct PreviewPlayerDestination: View {
    let isTab: Bool
    @Environment(PlayerService.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if player.currentTitle != nil {
            NowPlayingScreen(isTab: isTab)
        } else {
            ContentUnavailableView {
                Label("Nothing Playing", systemImage: "play.circle")
            } description: {
                Text("Choose an episode or personal audio to start listening.")
            } actions: {
                if !isTab { Button("Done") { dismiss() } }
            }
        }
    }
}

private struct PreviewRootTabs: View {
    @Environment(\.modelContext) private var context
    @State private var links = PreviewLinks()
    @Environment(AppRuntime.self) private var runtime
    @AppStorage(PreviewOrder.orderKey) private var storedOrder = ""
    @AppStorage(PreviewOrder.destinationsKey) private var destinationOrder = ""
    @Binding var storedSelection: String
    let launch: RootTab
    @Binding var selectedPodcast: Podcast?
    @Binding var folder: PodcastFolder?
    let isReady: Bool
    @State private var detail: PreviewTab?
    @State private var editing = false
    @State private var editingDestinations = false
    @State private var quickSearch = false
    @State private var downloadSettings = false
    @State private var showingPlayer = false
    @AccessibilityFocusState private var origin: PreviewTab?

    private var order: PreviewOrder { PreviewOrder(storedOrder) }
    private var destination: PreviewTab { PreviewTab(rawValue: storedSelection) ?? PreviewTab(launch) }
    private var selected: PreviewTab { order.resolve(destination).selection }

    private func select(_ target: PreviewTab) {
        let route = order.resolve(target)
        let old = selected
        if let hidden = route.detail, hidden.link != nil,
           !PreviewOrder(destinationOrder, destinations: true).pins.contains(hidden) {
            detail = nil
            storedSelection = PreviewTab.navigate.rawValue
            return
        }
        if route.detail == .nowPlaying {
            // Use the existing modal when unpinned. Never nest the player's
            // NavigationStack inside Navigate or change the listener's pins.
            storedSelection = PreviewTab.navigate.rawValue
            showingPlayer = true
            return
        }
        if let hidden = route.detail { detail = hidden }
        storedSelection = route.selection.rawValue
        guard old != target else { return }
        if target == .inbox { runtime.requestTabFocus(.inbox) }
        if target == .library { runtime.requestTabFocus(.library) }
    }

    var body: some View {
        TabView(selection: Binding(get: { selected }, set: select)) {
            ForEach(order.tabs) { tab in
                tabContent(tab)
                    .modifier(TabChrome(isPlayerTab: tab == .nowPlaying))
                    .tabItem { Label(links.title(tab), systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .environment(links)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) {
            links.invalidateDeleted($0)
        }
        .onChange(of: [storedOrder, destinationOrder], initial: true) { _, _ in
            links.reload(in: context)
            if let detail, detail.link != nil, !links.listed.contains(detail) { self.detail = nil }
        }
        .onChange(of: destination, initial: true) { _, target in
            if order.resolve(target).detail != nil { select(target) }
        }
        .onChange(of: selected) { _, _ in TabBarBadgeApplier.refreshPositions() }
        .onChange(of: order, initial: true) { _, next in
            TabBarBadgeApplier.refreshPositions()
            if let detail, next.pins.contains(detail) { self.detail = nil }
            if next.resolve(destination).detail != nil { select(destination) }
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: PreviewTab) -> some View {
        switch tab {
        case .library:
            SubscriptionsView(
                selectedPodcast: $selectedPodcast, folderDestination: $folder,
                isReady: isReady, isActive: selected == .library
            )
        case .nowPlaying:
            ZStack {
                if selected == .nowPlaying { PreviewPlayerDestination(isTab: true) }
            }
        case .navigate:
            NavigationStack {
                List {
                    Section {
                        ForEach(PreviewOrder(destinationOrder, destinations: true).pins) { target in
                            PreviewShortcutRow(tab: target, select: { select(target) }) { action in
                                switch action {
                                case .manageNavigate: editingDestinations = true
                                case .manageTabs: editing = true
                                case .search: quickSearch = true
                                case .downloadSettings: downloadSettings = true
                                }
                            }
                            .accessibilityFocused($origin, equals: target)
                        }
                    }
                    Button("Manage Tabs") { editing = true }
                    Button("Manage Navigate") { editingDestinations = true }
                    Button("Search Podcasts") { quickSearch = true }
                }
                .navigationTitle("Navigate")
                .navigationDestination(item: $detail) { target in
                    screen(target)
                }
                // Open the same search-first screen on this stack. The
                // listener's existing Discover path and query remain intact.
                .navigationDestination(isPresented: $quickSearch) {
                    AddPodcastView().environment(\.previewExplicitSearch, true)
                }
                .navigationDestination(isPresented: $downloadSettings) {
                    DownloadsSettingsView()
                }
                .onChange(of: downloadSettings) { previous, current in
                    if previous && !current && selected == .navigate { origin = .downloads }
                }
                .onChange(of: detail) { previous, current in
                    if current == nil { origin = previous }
                }
                .sheet(isPresented: $editing) { PreviewTabEditor() }
                .sheet(isPresented: $editingDestinations) { PreviewTabEditor(destinations: true) }
                .sheet(isPresented: $showingPlayer, onDismiss: {
                    if selected == .navigate { origin = .nowPlaying }
                }) { PreviewPlayerDestination(isTab: false) }
            }
        default:
            NavigationStack {
                DeferredTabContent(isSelected: selected == tab) {
                    screen(tab)
                }
            }
        }
    }

    @ViewBuilder
    private func screen(_ tab: PreviewTab) -> some View {
        switch tab {
        case .inbox:
            InboxFolderSource(isActive: selected == .inbox || (selected == .navigate && detail == .inbox))
        case .queue: QueueScreen()
        case .downloads: DownloadsScreen()
        case .settings: SettingsScreen()
        case .discover: AddPodcastView()
        case .personalAudio: PersonalAudioLibraryScreen()
        case .shortcut(let link): PreviewLinkDestination(link: link)
        case .library, .navigate, .nowPlaying: EmptyView() // Never a pushed detail.
        }
    }
}
#endif
