import Accessibility
import SwiftUI

enum WatchPlaybackDevice: String, Equatable { case watch, phone }

enum WatchHomePlaybackSummary {
    static func phoneValue(position: Double, playing: Bool,
                           usesSavedCheckpoint: Bool, isLive: Bool) -> String {
        let time = "\(Int(position / 60)) minutes, \(Int(position) % 60) seconds"
        if usesSavedCheckpoint { return "Saved iPhone position, \(time). Current iPhone state unverified." }
        if !isLive { return "Last reported iPhone playback, \(time). Current iPhone state unverified." }
        return "\(playing ? "Playing" : "Paused") on iPhone, \(time)"
    }
}

enum WatchPlaybackCompetitionPolicy {
    static func watchNeedsPhoneConfirmation(phoneReachable: Bool, phoneReportedPlaying: Bool,
                                            watchPlaying: Bool) -> Bool {
        phoneReachable && phoneReportedPlaying && !watchPlaying
    }

    static func phonePlayNeedsTransfer(watchPlaying: Bool, phonePlaying: Bool) -> Bool {
        watchPlaying && !phonePlaying
    }

    static func phoneControlTakesOwnership(command: String, accepted: Bool) -> Bool {
        accepted && command == "toggle"
    }
}

enum WatchMagicTapTarget: Equatable {
    case watch, phone, continuePhoneOnWatch, none

    static func choose(watchIsPlaying: Bool, watchHasEpisode: Bool,
                       watchOwnsPlayback: Bool, watchCheckpoint: TimeInterval?,
                       phoneIsLive: Bool, phoneIsPlaying: Bool, phoneHasEpisode: Bool,
                       phoneContinuationCheckpoint: TimeInterval?,
                       phoneControlScreen: Bool = false, watchControlScreen: Bool = false) -> Self {
        if phoneControlScreen { return phoneIsLive && phoneHasEpisode ? .phone : .none }
        if watchControlScreen {
            if phoneIsLive && phoneIsPlaying && !watchIsPlaying { return .none }
            if watchHasEpisode { return .watch }
            return phoneContinuationCheckpoint != nil ? .continuePhoneOnWatch : .none
        }
        if watchIsPlaying { return .watch }
        if phoneIsLive && phoneIsPlaying && watchOwnsPlayback { return .none }
        if phoneIsLive && phoneIsPlaying && phoneHasEpisode { return .phone }
        if let phoneContinuationCheckpoint,
           !watchHasEpisode || phoneContinuationCheckpoint > (watchCheckpoint ?? 0) {
            return .continuePhoneOnWatch
        }
        if watchOwnsPlayback && watchHasEpisode { return .watch }
        if watchHasEpisode { return .watch }
        return .none
    }
}

@MainActor
@Observable
final class WatchRuntime {
    let library: WatchLibrary
    let player: WatchPlayer
    let downloads: WatchDownloadManager
    let phone: WatchPhoneControl
    let cloud: WatchCloudSync?
    let cloudOpenError: String?
    private(set) var playbackDevice = WatchPlaybackDevice(
        rawValue: UserDefaults.standard.string(forKey: "watchPlaybackDevice") ?? "watch") ?? .watch
    private var syncTask: Task<Void, Never>?
    private var queueSyncTask: Task<Void, Never>?

    init() throws {
        library = try WatchLibrary()
        library.startObservingEntitlementUpdates()
        player = WatchPlayer(library: library)
        downloads = WatchDownloadManager(library: library)
        phone = WatchPhoneControl()
        do {
            cloud = try WatchCloudSync(library: library)
            cloudOpenError = nil
        } catch {
            cloud = nil
            cloudOpenError = error.localizedDescription
            AppLog.data.error("Watch projection unavailable: \(error.localizedDescription, privacy: .public)")
        }
        library.onLocalChange = { [weak self] in self?.scheduleSync() }
        library.onQueueChange = { [weak self] in self?.scheduleQueueSync() }
        WatchRuntimeRegistry.runtime = self
        if playbackDevice == .phone { player.relinquishRemotePlayback() }
        phone.observePlayer(player)
        player.onConfirmedPlayback = { [weak self] in self?.selectPlaybackDevice(.watch) }
        phone.processPendingDownloads(library: library, downloads: downloads)
        phone.refreshQuickActions()
    }

    func scheduleSync() {
        guard syncTask == nil else { return }
        syncTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.cloud?.reconcile()
            self?.syncTask = nil
        }
    }

    func syncNow() {
        syncTask?.cancel()
        syncTask = nil
        cloud?.reconcile()
    }

    func selectPlaybackDevice(_ device: WatchPlaybackDevice) {
        playbackDevice = device
        UserDefaults.standard.set(device.rawValue, forKey: "watchPlaybackDevice")
    }

    var watchResumeNeedsTransfer: Bool {
        WatchPlaybackCompetitionPolicy.watchNeedsPhoneConfirmation(
            phoneReachable: phone.phoneIsReachable, phoneReportedPlaying: phone.phonePlaying,
            watchPlaying: player.isPlaying)
    }

    var defaultPlaybackScreen: WatchPlaybackDevice {
        switch WatchMagicTapTarget.choose(watchIsPlaying: player.isPlaying,
                                          watchHasEpisode: player.episode != nil,
                                          watchOwnsPlayback: playbackDevice == .watch,
                                          watchCheckpoint: player.episode?.positionUpdatedAt.timeIntervalSince1970,
                                          phoneIsLive: phone.phoneSessionIsLive,
                                          phoneIsPlaying: phone.phonePlaying,
                                          phoneHasEpisode: phone.hasPhoneEpisode,
                                          phoneContinuationCheckpoint: phone.savedContinuation?.checkpointAt) {
        case .phone, .continuePhoneOnWatch: return .phone
        case .watch, .none: return playbackDevice
        }
    }

    func playOnWatch(_ episode: WatchEpisode, at position: Double? = nil) async {
        guard !watchResumeNeedsTransfer else {
            AccessibilityNotification.Announcement("Check current iPhone playback, then transfer or continue on Apple Watch.").post()
            return
        }
        await player.play(episode, at: position)
    }

    func toggleWatch() async {
        guard !watchResumeNeedsTransfer else {
            AccessibilityNotification.Announcement("Check current iPhone playback, then transfer or continue on Apple Watch.").post()
            return
        }
        await player.toggle()
    }

    /// The explicit Watch choice survives pause, navigation, and fresh phone
    /// transport updates. A phone continuation can be resumed on Watch offline.
    func performMagicTap(phoneControlScreen: Bool = false, watchControlScreen: Bool = false) {
        if phone.isPending {
            AccessibilityNotification.Announcement("Wait for the current transfer or iPhone request").post()
            return
        }
        switch WatchMagicTapTarget.choose(watchIsPlaying: player.isPlaying,
                                          watchHasEpisode: player.episode != nil,
                                          watchOwnsPlayback: playbackDevice == .watch,
                                          watchCheckpoint: player.episode?.positionUpdatedAt.timeIntervalSince1970,
                                          phoneIsLive: phone.phoneSessionIsLive,
                                          phoneIsPlaying: phone.phonePlaying,
                                          phoneHasEpisode: phone.hasPhoneEpisode,
                                          phoneContinuationCheckpoint: phone.savedContinuation?.checkpointAt,
                                          phoneControlScreen: phoneControlScreen,
                                          watchControlScreen: watchControlScreen) {
        case .phone: phone.toggle()
        case .watch: Task { await toggleWatch() }
        case .continuePhoneOnWatch:
            phone.continueOnWatch(library: library, watchPlayer: player)
        case .none:
            let message = phoneControlScreen ? "iPhone playback is unavailable" :
                (phone.phoneSessionIsLive && phone.phonePlaying
                    ? "iPhone is playing. Use Transfer to Apple Watch first."
                    : "Choose an episode to play")
            AccessibilityNotification.Announcement(message).post()
        }
    }

    private func scheduleQueueSync() {
        queueSyncTask?.cancel()
        queueSyncTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            syncTask?.cancel()
            syncTask = nil
            cloud?.reconcile()
            phone.publishQueueChanged()
            queueSyncTask = nil
        }
    }
}

@MainActor
enum WatchRuntimeRegistry {
    static var runtime: WatchRuntime?

    static func currentOrCreate() -> WatchRuntime? {
        if let runtime { return runtime }
        return try? WatchRuntime()
    }
}

@main
struct EarshotWatchApp: App {
    var body: some Scene { WindowGroup { WatchLaunchView() } }
}

struct WatchLaunchView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var runtime: WatchRuntime?
    @State private var launchError = false

    var body: some View {
        Group {
            if let runtime {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-watchUITestSpeedScreen") {
                    NavigationStack { WatchPlaybackSpeedView(runtime: runtime) }
                } else if ProcessInfo.processInfo.arguments.contains("-watchUITestChaptersScreen") {
                    NavigationStack { WatchChaptersView(runtime: runtime) }
                } else if ProcessInfo.processInfo.arguments.contains("-watchUITestSleepScreen") {
                    NavigationStack { WatchSleepTimerView(runtime: runtime) }
                } else {
                    WatchHomeView(runtime: runtime)
                }
                #else
                WatchHomeView(runtime: runtime)
                #endif
            }
            else if launchError {
                ScrollView {
                    Text("Earshot could not open its watch library. Your saved data is still on this watch.")
                    Button("Try again") { launchError = false; open() }
                }
            } else { ProgressView("Opening Earshot") }
        }
        .task { if runtime == nil && !launchError { open() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                runtime?.syncNow()
                runtime?.phone.refresh()
                runtime?.phone.refreshQueue()
            }
            if phase == .background {
                runtime?.player.saveForLifecycle()
                runtime?.phone.publishLifecycleState()
                runtime?.syncNow()
            }
        }
    }

    private func open() {
        do {
            runtime = try WatchRuntimeRegistry.runtime ?? WatchRuntime()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-watchUITestPlaybackOptions") {
                runtime?.player.loadUITestEpisode()
            }
            #endif
            Task { await runtime?.library.updateEntitlement() }
            runtime?.syncNow()
            runtime?.phone.refresh()
            runtime?.phone.refreshQueue()
        } catch {
            launchError = true
            AppLog.data.error("Watch library open failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

struct WatchHomeView: View {
    let runtime: WatchRuntime
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [String] = []
    @AccessibilityFocusState private var focusNowPlaying: Bool
    @State private var restoreNowPlayingFocus = false
    private var playbackSummary: (title: String, podcast: String, value: String) {
        if (runtime.defaultPlaybackScreen == .phone || runtime.player.episode == nil),
           let phone = runtime.phone.displayedPhoneState, phone.hasEpisode {
            let value = WatchHomePlaybackSummary.phoneValue(
                position: phone.position, playing: runtime.phone.phonePlaying,
                usesSavedCheckpoint: runtime.phone.displayUsesSavedCheckpoint,
                isLive: runtime.phone.phoneSessionIsLive)
            return (phone.title, phone.podcastTitle, value)
        }
        if let episode = runtime.player.episode {
            let otherDevice = runtime.phone.phoneSessionIsLive && runtime.phone.phonePlaying &&
                !runtime.player.isPlaying ? ". iPhone is playing; transfer before resuming on Apple Watch." : ""
            return (episode.title, episode.podcastTitle,
                    "\(runtime.player.isPlaying ? "Playing" : "Paused") on Apple Watch, \(Int(runtime.player.positionSeconds / 60)) minutes, \(Int(runtime.player.positionSeconds) % 60) seconds\(otherDevice)")
        }
        return ("No episode", "", "Nothing playing")
    }
    private var recentPodcasts: [WatchPodcast] {
        let watchedFeeds = runtime.library.episodes
            .filter { $0.positionSeconds > 0 }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map(\.feedURL)
        var seen = Set<String>()
        return watchedFeeds.compactMap { feed in
            guard seen.insert(feed).inserted else { return nil }
            return runtime.library.podcasts.first { $0.feedURL == feed }
        }.prefix(3).map { $0 }
    }
    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Listening") {
                    NavigationLink {
                        WatchNowPlayingView(runtime: runtime)
                            .onAppear { restoreNowPlayingFocus = true }
                    } label: {
                        VStack(alignment: .leading) {
                            Text("Now Playing")
                            Text(playbackSummary.title).font(.caption)
                            if !playbackSummary.podcast.isEmpty { Text(playbackSummary.podcast).font(.caption) }
                            Text(playbackSummary.value).font(.caption)
                        }
                    }
                    .accessibilityLabel(playbackSummary.podcast.isEmpty
                        ? "Now Playing, \(playbackSummary.title)"
                        : "Now Playing, \(playbackSummary.title), \(playbackSummary.podcast)")
                    .accessibilityValue(playbackSummary.value)
                    .accessibilityHint("Opens playback controls")
                    .accessibilityFocused($focusNowPlaying)
                    NavigationLink("Up Next, \(runtime.library.queue.count)") { WatchQueueView(runtime: runtime) }
                    NavigationLink("Inbox, \(runtime.library.inbox.count)") { WatchInboxView(runtime: runtime) }
                }
                Section("Podcasts") {
                    NavigationLink("Library") { WatchLibraryView(runtime: runtime) }
                        .accessibilityIdentifier("watch.library")
                    NavigationLink("Downloads, \(runtime.library.downloads.count)") { WatchDownloadsView(runtime: runtime) }
                    NavigationLink("Bookmarks, \(runtime.library.bookmarks.count)") { WatchBookmarksView(runtime: runtime) }
                    NavigationLink("Settings") { WatchSettingsView(runtime: runtime) }
                }
                if let conflicts = runtime.cloud?.conflicts, !conflicts.isEmpty {
                    Section("Synchronization") {
                        NavigationLink("Review \(conflicts.count) device changes") {
                            WatchSettingsView(runtime: runtime)
                        }
                    }
                }
                if !recentPodcasts.isEmpty {
                    Section("Recent podcasts") {
                        ForEach(recentPodcasts) { podcast in
                            NavigationLink(podcast.title) { WatchPodcastView(runtime: runtime, podcast: podcast) }
                        }
                    }
                }
                if !runtime.library.downloads.isEmpty {
                    Section("Ready offline") {
                        ForEach(runtime.library.downloads.prefix(3)) { episode in
                            WatchPlayableEpisodeRow(runtime: runtime, episode: episode, context: .downloads)
                        }
                    }
                }
                if let message = runtime.library.message { Text(message) }
            }
            .onAppear {
                if restoreNowPlayingFocus {
                    focusNowPlaying = true
                    restoreNowPlayingFocus = false
                }
            }
            .watchMagicTap(runtime)
            .navigationTitle("Earshot")
            .navigationDestination(for: String.self) { destination in
                if destination == "now-playing" { WatchNowPlayingView(runtime: runtime) }
            }
            .onOpenURL { url in
                if url.scheme == "earshot-watch", url.host == "now-playing" {
                    path.append("now-playing")
                }
            }
            .onAppear(perform: openPendingDestination)
            .onReceive(NotificationCenter.default.publisher(for: WatchNavigationRequest.changed)) { _ in
                openPendingDestination()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { openPendingDestination() }
            }
        }
    }

    private func openPendingDestination() {
        guard WatchNavigationRequest.consumeNowPlaying() else { return }
        if path.last != "now-playing" { path.append("now-playing") }
    }
}

struct WatchLibraryView: View {
    let runtime: WatchRuntime
    @State private var address = ""
    @State private var search = ""
    var body: some View {
        List {
            Section("Follow a podcast") {
                TextField("Podcast feed URL", text: $address)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityHint("Enter or dictate an HTTPS RSS feed address")
                Button("Subscribe") { Task { await runtime.library.subscribe(address) } }
                    .disabled(address.isEmpty || runtime.library.isBusy)
            }
            Button("Import subscriptions from iPhone") {
                runtime.phone.importLibrary(into: runtime.library)
            }
            Section("Your podcasts") {
                ForEach(runtime.library.podcasts.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }) { podcast in
                    NavigationLink(podcast.title) { WatchPodcastView(runtime: runtime, podcast: podcast) }
                        .accessibilityValue("Subscribed podcast")
                }
                if runtime.library.podcasts.isEmpty { Text("No podcasts yet. Add a feed above.") }
            }
            if let folders = runtime.cloud?.folders, !folders.isEmpty {
                Section("Folders") {
                    ForEach(folders) { folder in
                        NavigationLink(folder.name) { WatchFolderView(runtime: runtime, folder: folder) }
                    }
                }
            }
        }
        .watchMagicTap(runtime)
        .searchable(text: $search, prompt: "Find a podcast")
        .navigationTitle("Library")
    }
}

struct WatchFolderView: View {
    let runtime: WatchRuntime
    let folder: WatchFolderSnapshot

    var body: some View {
        List {
            ForEach(folder.members.sorted { $0.sortOrder < $1.sortOrder }, id: \.feedURL) { member in
                if let podcast = runtime.library.podcasts.first(where: { FeedURLIdentity.matches($0.feedURL, member.feedURL) }) {
                    NavigationLink(podcast.title) { WatchPodcastView(runtime: runtime, podcast: podcast) }
                }
            }
            if folder.members.isEmpty { Text("No podcasts in this folder") }
        }
        .watchMagicTap(runtime)
        .navigationTitle(folder.name)
    }
}

struct WatchPodcastView: View {
    let runtime: WatchRuntime
    let podcast: WatchPodcast
    @State private var confirmingUnfollow = false
    var body: some View {
        List {
            if !podcast.summary.isEmpty { Section("About") { Text(EpisodeSummary.plainText(podcast.summary)) } }
            Section("Episodes") {
                ForEach(runtime.library.episodes.filter { $0.feedURL == podcast.feedURL }) { episode in
                    WatchPlayableEpisodeRow(runtime: runtime, episode: episode)
                }
            }
            Button("Refresh podcast") { Task { await runtime.library.refresh(feedURL: podcast.feedURL) } }
            Button("Unfollow podcast", role: .destructive) { confirmingUnfollow = true }
        }
        .watchMagicTap(runtime)
        .navigationTitle(podcast.title)
        .task {
            if !runtime.library.episodes.contains(where: { $0.feedURL == podcast.feedURL }) {
                await runtime.library.refresh(feedURL: podcast.feedURL)
            }
        }
        .confirmationDialog("Unfollow \(podcast.title)?", isPresented: $confirmingUnfollow) {
            Button("Unfollow", role: .destructive) { runtime.library.unsubscribe(podcast) }
        } message: {
            Text("Downloads and listening history remain on this watch.")
        }
    }
}

struct WatchEpisodeLabel: View {
    let episode: WatchEpisode
    var body: some View {
        VStack(alignment: .leading) {
            Text(episode.title)
            Text(episode.podcastTitle).font(.caption).foregroundStyle(.secondary)
            Text(episode.downloadFilename == nil ? "Streaming" : "Downloaded").font(.caption)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(episode.isPlayed ? "Played" : episode.positionSeconds > 0 ? "Partly played" : "Unplayed")
    }
}

/// The first control is Play so a VoiceOver double tap starts listening.
/// Details remains a separate, discoverable control.
struct WatchPlayableEpisodeRow: View {
    enum Context: Equatable { case library, inbox, queue, downloads }
    let runtime: WatchRuntime
    let episode: WatchEpisode
    var context: Context = .library
    var orderedQueue: [WatchEpisode] = []
    var afterRemoval: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                switch context {
                case .library:
                    playButton
                case .inbox:
                    playButton
                case .queue:
                    playButton
                        .accessibilityAction(named: "Move Up") {
                            runtime.library.moveQueue(episode, offset: -1)
                            afterRemoval?()
                        }
                        .accessibilityAction(named: "Move Down") {
                            runtime.library.moveQueue(episode, offset: 1)
                            afterRemoval?()
                        }
                        .accessibilityAction(named: "Remove from Queue") {
                            runtime.library.removeFromQueue(episode)
                            afterRemoval?()
                        }
                case .downloads:
                    playButton
                }
            }
            NavigationLink("Episode details") {
                WatchEpisodeView(runtime: runtime, episode: episode)
            }
            .font(.caption)
            .accessibilityLabel("Details for \(episode.title)")
        }
    }

    private var playButton: some View {
        Button {
            Task { await runtime.playOnWatch(episode) }
        } label: {
            WatchEpisodeLabel(episode: episode)
        }
        .accessibilityLabel(context == .queue
                            ? "Play \(episode.title), \(episode.podcastTitle)"
                            : "Play \(episode.title)")
        .accessibilityValue(Self.spokenValue(for: episode, in: orderedQueue))
        .accessibilityHint("Plays on Apple Watch")
        .accessibilityActions {
            ForEach(orderedActions, id: \.self) { action in
                Button(label(for: action)) { perform(action) }
            }
        }
    }

    static func spokenValue(for episode: WatchEpisode, in queue: [WatchEpisode]) -> String {
        let state = episode.isPlayed ? "Played" : episode.positionSeconds > 0 ? "Partly played" : "Unplayed"
        guard let position = queue.firstIndex(where: { $0.identity == episode.identity }) else {
            return state
        }
        return "\(state), position \(position + 1) of \(queue.count)"
    }

    private var orderedActions: [String] {
        let supported: Set<String> = ["playNow", "addToQueueTop", "addToQueueBottom",
                                      "addToQueueFront", "download", "markPlayed", "removeFromInbox"]
        return runtime.library.episodeActionOrder.filter {
            supported.contains($0) && ($0 != "removeFromInbox" || context == .inbox)
        }
    }

    private func label(for action: String) -> String {
        switch action {
        case "playNow": "Play now"
        case "addToQueueTop": "Play next"
        case "addToQueueBottom": "Add to end of queue"
        case "addToQueueFront": "Add to top of Queue"
        case "download": episode.downloadFilename == nil ? "Download" : "Remove download"
        case "markPlayed": episode.isPlayed ? "Mark as unplayed" : "Mark as played"
        case "removeFromInbox": "Remove from Inbox"
        default: action
        }
    }

    private func perform(_ action: String) {
        switch action {
        case "playNow": Task { await runtime.playOnWatch(episode) }
        case "addToQueueTop", "addToQueueFront": runtime.library.enqueue(episode, next: true)
        case "addToQueueBottom": runtime.library.enqueue(episode, next: false)
        case "download":
            if episode.downloadFilename == nil { runtime.downloads.start(episode) }
            else { runtime.downloads.delete(episode); afterRemoval?() }
        case "markPlayed":
            runtime.library.markPlayed(episode, played: !episode.isPlayed)
            if context == .inbox || (context == .queue && episode.queuePosition == nil) { afterRemoval?() }
        case "removeFromInbox":
            runtime.library.dismissFromInbox(episode)
            afterRemoval?()
        default: break
        }
    }
}

struct WatchEpisodeView: View {
    let runtime: WatchRuntime
    let episode: WatchEpisode
    @AccessibilityFocusState private var focusDownloadAction: Bool
    var body: some View {
        List {
            Section("Episode") {
                Text(episode.title).font(.headline)
                Text(episode.podcastTitle)
                if let date = episode.publishedAt { Text(date, format: .dateTime.month().day().year()) }
                if let duration = episode.durationSeconds { Text("Duration \(duration / 60) minutes") }
                Text(episode.downloadFilename == nil ? "Available to stream" : "Downloaded to this watch")
            }
            Section("Actions") {
                Button("Play on Apple Watch") { Task { await runtime.playOnWatch(episode) } }
                Button("Play Next") { runtime.library.enqueue(episode, next: true) }
                Button("Play Later") { runtime.library.enqueue(episode, next: false) }
                Button(episode.isPlayed ? "Mark Unplayed" : "Mark Played") { runtime.library.markPlayed(episode, played: !episode.isPlayed) }
                if runtime.downloads.activeIDs.contains(episode.identity) {
                    ProgressView(value: runtime.downloads.progressByID[episode.identity] ?? 0)
                        .accessibilityLabel("Download progress")
                        .accessibilityValue("\(Int((runtime.downloads.progressByID[episode.identity] ?? 0) * 100)) percent")
                    Button("Cancel download") { runtime.downloads.cancel(episode); refocusDownloadAction() }
                        .accessibilityFocused($focusDownloadAction)
                } else if episode.downloadFilename == nil {
                    Button("Download to Apple Watch") { runtime.downloads.start(episode) }
                        .accessibilityFocused($focusDownloadAction)
                } else {
                    Button("Delete download", role: .destructive) {
                        runtime.downloads.delete(episode)
                        refocusDownloadAction()
                    }
                    .accessibilityFocused($focusDownloadAction)
                }
                Button("Add bookmark") { runtime.library.addBookmark(episode) }
            }
            if !episode.summary.isEmpty {
                Section("Show notes") {
                    ForEach(Array(EpisodeSummary.paragraphs(episode.summary).enumerated()), id: \.offset) { _, paragraph in
                        Text(paragraph)
                    }
                }
            }
            if let error = runtime.downloads.errorByID[episode.identity] ?? episode.downloadError { Text("Download error: \(error)") }
        }
        .watchMagicTap(runtime)
        .navigationTitle("Episode")
    }

    private func refocusDownloadAction() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            focusDownloadAction = true
        }
    }
}

struct WatchInboxView: View {
    let runtime: WatchRuntime
    @AccessibilityFocusState private var focusHeading: Bool
    @State private var showAllUnplayed = false
    @State private var oldestFirst = false

    private var visibleEpisodes: [WatchEpisode] {
        let feeds = Set(runtime.library.podcasts.map(\.feedURL))
        let filtered = runtime.library.episodes.filter {
            !$0.isPlayed && feeds.contains($0.feedURL) && (showAllUnplayed || !$0.inboxDismissed)
        }
        return filtered.sorted {
            let lhs = $0.publishedAt ?? .distantPast
            let rhs = $1.publishedAt ?? .distantPast
            return oldestFirst ? lhs < rhs : lhs > rhs
        }
    }
    var body: some View {
        List {
            Section("Filter and order") {
                Toggle("All unplayed episodes", isOn: $showAllUnplayed)
                Toggle("Oldest first", isOn: $oldestFirst)
            }
            Text("New episodes").font(.headline).accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focusHeading)
            ForEach(visibleEpisodes) { episode in
                WatchPlayableEpisodeRow(runtime: runtime, episode: episode, context: .inbox,
                                        afterRemoval: {
                                            Task { @MainActor in
                                                try? await Task.sleep(for: .milliseconds(350))
                                                focusHeading = true
                                            }
                                        })
            }
            if visibleEpisodes.isEmpty { Text(showAllUnplayed ? "No unplayed episodes" : "No new episodes") }
        }
        .watchMagicTap(runtime)
        .navigationTitle("Inbox")
    }
}

struct WatchQueueView: View {
    let runtime: WatchRuntime
    @AccessibilityFocusState private var focusHeading: Bool
    var body: some View {
        List {
            Text("Up Next").font(.headline).accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focusHeading)
            Text(runtime.phone.queueSyncStatus)
                .accessibilityLabel("Queue synchronization")
                .accessibilityValue(runtime.phone.queueSyncStatus)
            Button("Refresh Queue") {
                runtime.syncNow()
                runtime.phone.refreshQueue(announce: true)
            }
            let queue = runtime.library.queue
            ForEach(queue) { episode in
                WatchPlayableEpisodeRow(runtime: runtime, episode: episode, context: .queue, orderedQueue: queue,
                                        afterRemoval: {
                                            Task { @MainActor in
                                                try? await Task.sleep(for: .milliseconds(350))
                                                focusHeading = true
                                            }
                                        })
            }
            if queue.isEmpty { Text("Your queue is empty") }
        }
        .watchMagicTap(runtime)
        .navigationTitle("Up Next")
        .task { runtime.phone.refreshQueue() }
    }
}

struct WatchDownloadsView: View {
    let runtime: WatchRuntime
    @AccessibilityFocusState private var focusHeading: Bool
    var body: some View {
        List {
            Text("Downloads").font(.headline).accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focusHeading)
            if runtime.downloads.availableBytes > 0 {
                Text("Available space: \(ByteCountFormatter.string(fromByteCount: runtime.downloads.availableBytes, countStyle: .file))")
            } else { Text("Storage information unavailable") }
            ForEach(runtime.library.episodes.filter { runtime.downloads.activeIDs.contains($0.identity) }) { episode in
                VStack(alignment: .leading) {
                    Text(episode.title)
                    ProgressView(value: runtime.downloads.progressByID[episode.identity] ?? 0)
                        .accessibilityLabel("Download progress for \(episode.title)")
                        .accessibilityValue("\(Int((runtime.downloads.progressByID[episode.identity] ?? 0) * 100)) percent")
                    Button("Cancel download") { runtime.downloads.cancel(episode) }
                }
            }
            ForEach(runtime.library.downloads) { episode in
                WatchPlayableEpisodeRow(runtime: runtime, episode: episode, context: .downloads,
                                        afterRemoval: {
                                            Task { @MainActor in
                                                try? await Task.sleep(for: .milliseconds(350))
                                                focusHeading = true
                                            }
                                        })
            }
            ForEach(runtime.library.episodes.filter { $0.downloadState == "failed" }) { episode in
                VStack(alignment: .leading) {
                    Text(episode.title)
                    Text(episode.downloadError ?? "Download failed")
                    Button("Retry download") { runtime.downloads.start(episode) }
                }
            }
            if runtime.library.downloads.isEmpty && runtime.downloads.activeIDs.isEmpty {
                Text("No downloaded episodes")
            }
        }
        .watchMagicTap(runtime)
        .navigationTitle("Downloads")
    }
}

struct WatchBookmarksView: View {
    let runtime: WatchRuntime
    @AccessibilityFocusState private var focusHeading: Bool
    var body: some View {
        List {
            Text("Bookmarks").font(.headline).accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focusHeading)
            ForEach(runtime.library.bookmarks) { bookmark in
                Button("\(bookmark.episodeTitle), \(Int(bookmark.positionSeconds)) seconds") {
                    if let episode = runtime.library.episodes.first(where: { $0.identity == bookmark.episodeIdentity }) {
                        Task { await runtime.playOnWatch(episode, at: bookmark.positionSeconds) }
                    } else {
                        runtime.library.report("This bookmarked episode is not available on Apple Watch")
                    }
                }
                .accessibilityAction(named: "Delete Bookmark") {
                    runtime.library.removeBookmark(bookmark)
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        focusHeading = true
                    }
                }
            }
            if runtime.library.bookmarks.isEmpty { Text("No bookmarks") }
        }
        .watchMagicTap(runtime)
        .navigationTitle("Bookmarks")
    }
}

struct WatchSettingsView: View {
    let runtime: WatchRuntime
    var body: some View {
        List {
            @Bindable var library = runtime.library
            Stepper("Back \(library.skipBackward) seconds", value: $library.skipBackward, in: 5...60, step: 5)
            Stepper("Forward \(library.skipForward) seconds", value: $library.skipForward, in: 5...120, step: 5)
            Text(library.isPlus ? "Earshot Plus active" : "Free plan: up to 10 podcasts")
            Text("Playback on Apple Watch works without iPhone")
            Button("Synchronize now") { runtime.syncNow() }
            if let error = runtime.cloudOpenError { Text("Sync unavailable: \(error)") }
            if let error = runtime.cloud?.lastError { Text("Sync will retry: \(error)") }
            if let cloud = runtime.cloud, !cloud.conflicts.isEmpty {
                Section("Review sync changes") {
                    ForEach(cloud.conflicts, id: \.self) { conflict in Text(conflict) }
                    Button("Clear reviewed changes") { cloud.clearConflicts() }
                }
            }
        }
        .watchMagicTap(runtime)
        .navigationTitle("Settings")
    }
}

extension View {
    func watchMagicTap(_ runtime: WatchRuntime, phoneControlScreen: Bool = false,
                       watchControlScreen: Bool = false) -> some View {
        accessibilityAction(.magicTap) {
            runtime.performMagicTap(phoneControlScreen: phoneControlScreen,
                                    watchControlScreen: watchControlScreen)
        }
    }
}
