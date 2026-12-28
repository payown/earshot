#if DEBUG
import Foundation
import SwiftData

/// The six App Store screens the capture harness can boot directly into (#643).
enum ScreenshotScreen: String {
    case inbox
    case queue
    case library
    case episodeList
    case nowPlaying
    case settings
    case downloads
    case feedRefresh
}

/// DEBUG-only App Store screenshot harness (#643). Never compiled into a Release
/// build. Driven entirely by launch arguments passed by
/// `scripts/screenshots/capture.sh`:
///
///   -uiTestScreenshotSeed        replace the store with an in-memory one seeded
///                                from `ScreenshotFixtures` (Michael's real feeds)
///   -screenshotScreen <name>     boot straight into one `ScreenshotScreen`
///
/// See `ScreenshotFixtures` for exactly which seeded data is real vs synthesized.
enum ScreenshotHarness {
    static let feedRetryFetcher = FeedRetryScreenshotFeed()

    static let showTextDescription = """
        A quiet morning on the river begins with the call of a heron. Our hosts follow the old ferry route from the edge of the city to the mountain villages upstream. Along the way they meet a boat builder who repairs wooden hulls, a teacher whose students record the sound of the tides and a family that has kept a notebook of every spring flood for three generations. Listen for a conversation on the bridge, a letter from a former lighthouse keeper and the bells of the evening ferry. Each week brings a different voice from the river and a new chapter in the history of the valley, from the first boats that carried mail across the water to the last lights on the final crossing.
        """

    static var isOPMLTest: Bool { isSeeding && CommandLine.arguments.contains("-opmlPreviewTest") }

    @MainActor
    static func openTestOPML(in runtime: AppRuntime) {
        let url = URL.temporaryDirectory.appending(path: "Synthetic.opml")
        let document = """
        <opml><body><outline text="Reports">
        <outline text="River News" xmlUrl="https://river.invalid/rss"/>
        <outline text="Garden Hour" xmlUrl="https://garden.invalid/rss"/>
        <outline text="City News" xmlUrl="https://city.invalid/rss"/>
        <outline text="Duplicate" xmlUrl="https://CITY.invalid:443/rss"/>
        </outline></body></opml>
        """
        try! Data(document.utf8).write(to: url, options: .atomic)
        runtime.enqueueIncomingFile(url)
    }

    static var isOnboardingSearchTest: Bool {
        isPreviewPagingTest && CommandLine.arguments.contains("-onboardingSearchTest")
    }

    static var isPreviewPagingTest: Bool {
        isSeeding && CommandLine.arguments.contains("-previewPagingTest")
    }

    static func directoryResult(term: String, retry: Bool) -> DirectorySearchOutcome {
        switch term.lowercased() {
        case "empty": return .results([])
        case "retry" where !retry: return .failure
        default:
            let url = "https://preview-paging.test/49"
            return .results([PodcastSearchResult(id: url, title: "Preview paging show",
                                                 author: nil, artworkURL: nil, feedURL: url)])
        }
    }

    static var isFolderRunTest: Bool { isSeeding && CommandLine.arguments.contains("-folderRunTest") }

    static var isSeeding: Bool {
        CommandLine.arguments.contains("-uiTestScreenshotSeed")
    }

    static var requestedScreen: ScreenshotScreen? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "-screenshotScreen"), i + 1 < args.count else { return nil }
        return ScreenshotScreen(rawValue: args[i + 1])
    }

    /// True whenever any screenshot launch argument is present. The app skips its
    /// network launch work (feed refresh, entitlement resync) in this mode so the
    /// seeded store stays exactly as fixtured.
    static var isActive: Bool { isSeeding || requestedScreen != nil }

    /// Applies the requested screen from `RootView`'s launch task: selects the
    /// tab, pushes the featured show's episode list, or loads the featured
    /// episode and raises the full player. A no-op when no screen is requested.
    @MainActor
    static func apply(
        in context: ModelContext,
        player: PlayerService,
        selectTab: (RootTab) -> Void,
        pushLibrary: ([Podcast]) -> Void
    ) {
        guard let screen = requestedScreen else { return }
        switch screen {
        case .inbox:
            selectTab(.inbox)
        case .queue:
            selectTab(.queue)
        case .library:
            if CommandLine.arguments.contains("-showTextMini"),
               let episode = try? context.fetch(FetchDescriptor<Episode>()).first {
                player.load(episode)
            }
            if CommandLine.arguments.contains("-personalAudioRowTest") {
                context.insert(PersonalAudioItem(
                    title: "Field recording", originalFilename: "field.caf",
                    mediaFilename: "missing-test-media.caf", typeIdentifier: "public.audio",
                    byteSize: 1, contentHash: "personal-audio-row-test"
                ))
                try? context.save()
            }
            if isFolderRunTest {
                let folder = FolderRepository(context: context).createFolder(name: "Backlog test")
                let podcast = Podcast(feedURL: "https://folder.test/feed", title: "Folder test show")
                context.insert(podcast)
                FolderRepository(context: context).add(podcast, to: folder)
                try? context.save()
            }
            selectTab(.library)
        case .downloads:
            if CommandLine.arguments.contains("-downloadActivityTest") {
                seedDownloadActivity(in: context)
            } else if CommandLine.arguments.contains("-largeDownloadActivityTest") {
                seedLargeDownloadActivity(in: context)
            }
            selectTab(.downloads)
        case .feedRefresh:
            let podcast = Podcast(feedURL: "https://feed-retry.test/rss", title: "Feed retry test")
            context.insert(podcast)
            let episode = Episode(guid: "existing", title: "Already downloaded", audioURL: "https://feed-retry.test/audio.mp3")
            episode.podcast = podcast
            context.insert(episode)
            try? context.save()
            FeedRefreshStatusMonitor.shared.finish(SubscriptionRefreshReport(
                notifications: [], attempted: 1, total: 1, succeeded: 0,
                failed: 1, cancelled: false, intendedInsertions: 0, durableInsertions: 0,
                failures: [FeedRefreshFailure(feedURL: podcast.feedURL, podcastTitle: podcast.title,
                                             reason: "Could not download or read this feed.")]
            ))
            selectTab(.settings)
        case .settings:
            // RootView renders DownloadsSettingsView as the Settings-tab root in
            // screenshot mode, so selecting the tab is all that's needed.
            if CommandLine.arguments.contains("-largeDownloadActivityTest") {
                seedLargeDownloadActivity(in: context)
            }
            selectTab(.settings)
        case .episodeList:
            selectTab(.library)
            if let podcast = featuredPodcast(in: context) {
                pushLibrary([podcast])
            }
        case .nowPlaying:
            guard let episode = nowPlayingEpisode(in: context) else { return }
            if CommandLine.arguments.contains("-playerLayoutTransition") { episode.episodeDescription = "Layout test notes without chapters." }
            player.load(episode)
            player.pendingFullPlayerPresentation = true
            if CommandLine.arguments.contains("-playerLayoutTransition") {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(12))
                    player.currentTitle = String(repeating: "A long episode title for layout testing. ", count: 6)
                    player.currentArtist = String(repeating: "A long podcast name. ", count: 4)
                    episode.episodeDescription = nil
                    episode.artworkURL = nil
                    episode.podcast?.artworkURL = nil
                    player.setChapters([Chapter(index: 0, startTime: 0, title: "A chapter arriving after the Player opens")])
                    let folder = PodcastFolder(name: "A folder context arriving after loading")
                    context.insert(folder)
                    player.showLayoutTestFailure(folderID: folder.persistentModelID)
                    player.sleepTimer.set(.fiveMinutes)
                }
            }
        }
    }

    @MainActor
    private static func seedDownloadActivity(in context: ModelContext) {
        let podcast = Podcast(feedURL: "https://activity.test/ui", title: "Download activity test")
        context.insert(podcast)
        let failed = Episode(guid: "activity-failed", title: "Failed test episode", audioURL: "")
        let delayed = Episode(guid: "activity-delayed", title: "Delayed test episode", audioURL: "")
        for episode in [failed, delayed] {
            episode.podcast = podcast
            context.insert(episode)
        }
        ActiveDownload.setDownloadStatus(.failed, on: failed, in: context)
        ActiveDownload.setDownloadStatus(.downloading, on: delayed, in: context)
        try? context.save()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            ActiveDownload.setDownloadStatus(.failed, on: delayed, in: context)
            try? context.save()
        }
    }

    /// Populate local state directly, avoiding one fetch per episode while
    /// creating a large, deterministic library for the activity UI test.
    @MainActor
    private static func seedLargeDownloadActivity(in context: ModelContext) {
        let feed = "https://large-activity.test/feed"
        let podcast = Podcast(feedURL: feed, title: "Large activity test")
        context.insert(podcast)
        let completedPath = "large-activity-test.mp3"
        if let directory = try? DownloadPaths.downloadsDirectory() {
            let url = directory.appendingPathComponent(completedPath)
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: Data())
            }
        }
        let groups: [(String, String, DownloadStatus)] = [
            ("a-completed", "Completed", .downloaded),
            ("b-failed", "Failed", .failed),
            ("c-waiting", "Waiting", .pending),
            ("d-downloading", "Downloading", .downloading)
        ]
        for (prefix, title, status) in groups {
            for index in 0..<500 {
                let number = String(format: "%04d", index)
                let guid = "\(prefix)-\(number)"
                let path = status == .downloaded ? completedPath : nil
                let episode = Episode(guid: guid, title: "Large \(title) episode \(number)",
                                      audioURL: "", downloadStatus: status, downloadPath: path)
                episode.podcast = podcast
                context.insert(episode)
                context.insert(LocalEpisodeState(podcastFeedURL: feed, episodeGUID: guid,
                                                 downloadStatus: status, downloadPath: path))
            }
        }
        do {
            try context.save()
        } catch {
            preconditionFailure("Could not seed large download activity fixture: \(error)")
        }
    }

    @MainActor
    private static func featuredPodcast(in context: ModelContext) -> Podcast? {
        let feedURL = ScreenshotFixtures.featuredPodcastFeedURL
        var descriptor = FetchDescriptor<Podcast>(predicate: #Predicate { $0.feedURL == feedURL })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    @MainActor
    private static func nowPlayingEpisode(in context: ModelContext) -> Episode? {
        let guid = ScreenshotFixtures.nowPlayingEpisodeGUID
        var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }
}

/// A stable 100-result category and a 120-episode preview for the real
/// Discover → category → preview pagination UI path. Neither request uses
/// Apple's changing charts or a publisher's live feed.
struct PreviewPagingCategoryFetcher: ApplePodcastCategoryFetching {
    func topPodcasts(categoryID: String, storefront: String, limit: Int) async -> DirectorySearchOutcome {
        .results((0..<100).map { index in
            let title = index == 49 ? "Preview paging show" : "Fixture show \(index)"
            return PodcastSearchResult(
                id: "https://preview-paging.test/\(index)",
                title: title,
                author: nil,
                artworkURL: nil,
                feedURL: "https://preview-paging.test/\(index)"
            )
        })
    }
}

struct OPMLTestFeed: FeedFetching {
    func fetch(_ urlString: String) async throws -> ParsedFeed {
        let titles = ["river.invalid": "River News", "city.invalid": "City News", "garden.invalid": "Garden Hour"]
        guard let host = URL(string: urlString)?.host, let title = titles[host] else { throw URLError(.badURL) }
        return ParsedFeed(title: title, artworkURL: nil, description: nil, author: nil,
                          websiteURL: nil, language: nil, category: nil, episodes: [])
    }
}

struct PreviewPagingFeedFetcher: FeedFetching {
    func fetch(_ urlString: String) async throws -> ParsedFeed {
        ParsedFeed(
            title: "Preview paging show", artworkURL: nil,
            description: CommandLine.arguments.contains("-showTextTest") ? ScreenshotHarness.showTextDescription : nil,
            author: nil, websiteURL: nil, language: nil, category: nil,
            episodes: (0..<120).map { index in
                ParsedEpisode(
                    guid: "preview-\(index)", title: "Preview episode \(index)",
                    audioURL: "https://preview-paging.test/audio/\(index).mp3",
                    description: nil,
                    pubDate: Date(timeIntervalSince1970: Double(1_700_000_000 + index)),
                    durationSeconds: 60, artworkURL: nil, episodeNumber: nil,
                    seasonNumber: nil, chapterURL: nil, transcriptURL: nil
                )
            }
        )
    }
}

struct FolderRunUITestFeed: FeedFetching {
    func fetch(_ urlString: String) async throws -> ParsedFeed {
        try await Task.sleep(for: .seconds(1))
        return ParsedFeed(title: "Folder test show", episodes: (0..<60).map {
            ParsedEpisode(guid: "history-\($0)", title: "History \($0)", audioURL: "https://folder.test/audio.mp3",
                          pubDate: Date(timeIntervalSince1970: Double(1_000_000 + $0)))
        })
    }
}

/// Keeps the actual manual refresh task active while a UI test navigates and
/// invokes podcast actions. No network request or persistent store is involved.
actor HeldRefreshUITestFeed: FeedFetching {
    private var attempts = 0

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        if CommandLine.arguments.contains("-changedFeedsUITest") {
            // Space out real save checkpoints while Settings is onscreen.
            try await Task.sleep(for: .milliseconds(250))
            attempts += 1
            return ParsedFeed(title: "", episodes: [
                ParsedEpisode(guid: "arrival-\(urlString)", title: "Refresh arrival",
                              audioURL: "https://held-refresh.test/arrival-\(attempts).mp3", pubDate: .now)
            ])
        }
        attempts += 1
        if attempts == 1 { try await Task.sleep(for: .seconds(35)) }
        return ParsedFeed(title: "Held refresh", episodes: [])
    }
}
/// The first retry fails and the next returns the already-known episode.
/// Exercises the real retry controller, repository and persistence without a network.
actor FeedRetryScreenshotFeed: FeedFetching {
    private var attempts = 0

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        attempts += 1
        try await Task.sleep(for: .milliseconds(200))
        if attempts == 1 { throw HTTPError.server(status: 503) }
        return ParsedFeed(title: "Feed retry test", episodes: [
            ParsedEpisode(guid: "existing", title: "Already downloaded", audioURL: "https://feed-retry.test/audio.mp3",
                          description: nil, pubDate: nil, durationSeconds: nil)
        ])
    }
}
#endif
