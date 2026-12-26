import XCTest
import AVFoundation
import SwiftData
import UserNotifications
import os
@testable import Earshot

/// `@unchecked Sendable`: the fetcher is handed to `FeedRefreshActor` (a
/// background `@ModelActor`). Tests only mutate `feed` while no refresh is in
/// flight and read results after `await` completes, so there's no concurrent
/// access in practice.
private final class FakeFeedFetcher: FeedFetching, @unchecked Sendable {
    var feed: ParsedFeed
    init(_ feed: ParsedFeed) { self.feed = feed }
    func fetch(_ urlString: String) async throws -> ParsedFeed { feed }
}

/// Returns a distinct, independently-mutable feed per URL (keyed by the exact
/// `feedURL` string), unlike ``FakeFeedFetcher`` which returns the same feed for
/// every URL. Needed to construct multi-podcast `refreshAll()` scenarios where
/// only some podcasts discover a genuinely new episode in a given pass (#639).
/// Locked because `FeedRefreshActor` reads it off the main actor.
private final class PerURLFeedFetcher: FeedFetching, @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: [String: ParsedFeed]())
    func setFeed(_ feed: ParsedFeed, for url: String) {
        lock.withLock { $0[url] = feed }
    }
    func fetch(_ urlString: String) async throws -> ParsedFeed {
        guard let feed = lock.withLock({ $0[urlString] }) else {
            throw NSError(domain: "PerURLFeedFetcher", code: 1, userInfo: [NSLocalizedDescriptionKey: "No feed registered for \(urlString)"])
        }
        return feed
    }
}

/// Records which episodes were passed to ``download(_:)`` without touching
/// the network or filesystem.
private final class FakeDownloader: EpisodeDownloading {
    private(set) var downloaded: [Episode] = []
    private(set) var queuedDownloadSweeps = 0
    func download(_ episode: Episode) async { downloaded.append(episode) }
    func downloadQueuedIfEnabled() async { queuedDownloadSweeps += 1 }
    /// Clears recorded calls so a test can isolate the auto-download trigger it's
    /// asserting (e.g. refresh) from an earlier one (e.g. the initial subscribe).
    func reset() {
        downloaded.removeAll()
        queuedDownloadSweeps = 0
    }
}

/// Returns the same feed for every URL but counts how many times ``fetch(_:)``
/// is called, so `refreshAll`'s per-iteration cancellation guard (#381) can be
/// asserted: a cancelled run must stop issuing fetches early.
private final class CountingFeedFetcher: FeedFetching, @unchecked Sendable {
    var feed: ParsedFeed
    // Serialized so the actor's off-main increments and the test's main-actor
    // reads (taken only after `await` completes) don't race. OSAllocatedUnfairLock
    // is async-safe (NSLock is not, under the Swift 6 checker).
    private let count = OSAllocatedUnfairLock(initialState: 0)
    var fetchCount: Int { count.withLock { $0 } }
    init(_ feed: ParsedFeed) { self.feed = feed }
    func fetch(_ urlString: String) async throws -> ParsedFeed {
        count.withLock { $0 += 1 }
        return feed
    }
}

/// Holds the first fetch until the test releases it. Used with
/// ``ConcurrentTaskBarrier`` so both subscribe calls have started before either
/// can commit its natural-key insert.
private actor ConcurrentSubscribeFeedFetcher: FeedFetching {
    private let feed: ParsedFeed
    private var calls = 0
    private var fetchStartedWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    init(_ feed: ParsedFeed) { self.feed = feed }

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        calls += 1
        if calls == 1 {
            let waiters = fetchStartedWaiters
            fetchStartedWaiters.removeAll()
            for waiter in waiters { waiter.resume() }
            await withCheckedContinuation { continuation in
                releaseWaiter = continuation
            }
        }
        return feed
    }

    func waitUntilFirstFetchStarts() async {
        guard calls == 0 else { return }
        await withCheckedContinuation { continuation in
            fetchStartedWaiters.append(continuation)
        }
    }

    func releaseFirstFetch() {
        releaseWaiter?.resume()
        releaseWaiter = nil
    }

    func fetchCount() -> Int { calls }
}

private actor ConcurrentTaskBarrier {
    private let target: Int
    private var arrivals = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(target: Int) { self.target = target }

    func arriveAndWait() async {
        arrivals += 1
        if arrivals == target {
            let queued = waiters
            waiters.removeAll()
            for waiter in queued { waiter.resume() }
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }
}

@MainActor
final class SubscriptionRepositoryTests: XCTestCase {
    func testRefreshCheckpointsUpdateHeldShowsWithoutChangingQueueOrPosition() async throws {
        let context = TestStore.freshContext()
        let fetcher = PerURLFeedFetcher()
        let queue = QueueRepository(context: context)
        let repo = SubscriptionRepository(context: context, feed: fetcher, queue: queue)
        var shows: [Podcast] = []
        var originals: [Episode] = []
        // Cross multiple save boundaries and both refault paths. One third
        // unchanged, one third with one new episode, one third with two.
        for index in 0..<24 {
            let url = "https://fixture.invalid/refresh-\(index).xml"
            let existing = episode("old-\(index)", d1)
            fetcher.setFeed(feed([existing]), for: url)
            let show = try await repo.subscribe(feedURL: url)
            let old = try XCTUnwrap(show.episodes?.first)
            originals.append(old)
            shows.append(show)
            var incoming = [existing]
            if index % 3 > 0 { incoming.append(episode("new-\(index)", d2)) }
            if index % 3 == 2 { incoming.append(episode("latest-\(index)", d3)) }
            fetcher.setFeed(feed(incoming), for: url)
        }
        queue.add([originals[2], originals[0], originals[1]])
        originals[2].positionSeconds = 137
        try context.save()
        let descriptor = FetchDescriptor<QueueItem>(sortBy: [SortDescriptor(\.position)])
        let before = try context.fetch(descriptor).compactMap { $0.episode?.persistentModelID }
        XCTAssertEqual(before.count, 3)
        var checkpoints = 0
        let result = await repo.refreshAllReport(
            trigger: .manualToolbar,
            onDurableCheckpoint: { _ in checkpoints += 1 }
        )
        XCTAssertGreaterThan(checkpoints, 1)
        XCTAssertEqual(result.succeeded, 24)
        XCTAssertEqual(result.durableInsertions, 24)
        for (index, show) in shows.enumerated() {
            XCTAssertEqual(show.episodes?.count, 1 + index % 3)
            XCTAssertEqual(show.lastSeenPubDate, [d1, d2, d3][index % 3])
        }
        let fresh = ModelContext(context.container)
        let after = try fresh.fetch(descriptor).compactMap(\.episode)
        XCTAssertEqual(after.map(\.persistentModelID), before)
        XCTAssertEqual(after.first?.positionSeconds, 137)
    }

    func testRefreshReportAnnouncementsDistinguishFullPartialAndFailure() {
        func report(
            succeeded: Int, total: Int, failed: Int, cancelled: Bool = false
        ) -> SubscriptionRefreshReport {
            SubscriptionRefreshReport(
                notifications: [], attempted: succeeded + failed, total: total,
                succeeded: succeeded, failed: failed, cancelled: cancelled,
                intendedInsertions: 0, durableInsertions: 0
            )
        }

        XCTAssertEqual(
            report(succeeded: 3, total: 3, failed: 0).announcement,
            "Library refreshed"
        )
        XCTAssertEqual(
            report(succeeded: 2, total: 3, failed: 1).announcement,
            "Library refreshed, 1 feed failed"
        )
        XCTAssertEqual(
            report(succeeded: 2, total: 3, failed: 0, cancelled: true).announcement,
            "Library partially refreshed, 2 of 3 feeds"
        )
        XCTAssertEqual(
            report(succeeded: 0, total: 3, failed: 3).announcement,
            "Library refresh failed"
        )
        XCTAssertEqual(
            report(succeeded: 0, total: 3, failed: 0, cancelled: true).announcement,
            "Library refresh failed"
        )
    }

    private let d1 = Date(timeIntervalSince1970: 1_700_000_000)
    private let d2 = Date(timeIntervalSince1970: 1_700_100_000)
    private let d3 = Date(timeIntervalSince1970: 1_700_200_000)

    private func episode(_ guid: String, _ date: Date) -> ParsedEpisode {
        ParsedEpisode(
            guid: guid, title: "Ep \(guid)", audioURL: "https://x/\(guid).mp3",
            description: nil, pubDate: date, durationSeconds: nil, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
    }

    private func feed(_ episodes: [ParsedEpisode]) -> ParsedFeed {
        ParsedFeed(
            title: "Show", artworkURL: nil, description: nil, author: "Host",
            websiteURL: nil, language: nil, category: nil, episodes: episodes
        )
    }

    private func preview(feedURL: String, guid: String) -> PreviewEpisode {
        PreviewEpisode(
            podcastFeedURL: feedURL, podcastTitle: "Directory Show",
            podcastArtworkURL: "https://x/show.jpg", id: guid,
            title: "Preview \(guid)", pubDate: d1, durationSeconds: 900,
            audioURL: "https://x/\(guid).mp3",
            episodeDescription: "Notes", searchableDescription: "Notes",
            artworkURL: nil, episodeNumber: 1, seasonNumber: 1,
            chapterURL: "https://x/chapters.json",
            transcriptURL: "https://x/transcript.vtt"
        )
    }

    /// Subscribing seeds the newest N episodes (N = global `inboxDefaultCount`,
    /// default 3) into the inbox rather than dismissing the whole backlog, so a
    /// fresh subscribe is not an empty inbox (Flutter parity). With 2 episodes and
    /// the default seed of 3, both surface.
    func testSubscribeCreatesPodcastAndSeedsInbox() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")

        XCTAssertEqual(podcast.episodes?.count, 2)
        // Both episodes are within the default seed (3), so both are in the inbox.
        XCTAssertTrue((podcast.episodes ?? []).allSatisfy { !$0.inboxDismissed && $0.status == .newEpisode })
        XCTAssertEqual(InboxRepository(context: ctx).inboxEpisodes().count, 2)
        XCTAssertEqual(podcast.lastSeenPubDate, d2)
        XCTAssertEqual(podcast.author, "Host")
    }

    func testDirectoryFollowAnonymousFeedBecomesEligibleAtNativeSettingsWriter() async throws {
        defer { MockURLProtocol.reset() }
        let feedURL = "https://example.com/directory.xml"
        let directoryBody = Data("""
        {"results":[{"collectionName":"Synthetic Public Show","feedUrl":"\(feedURL)"}]}
        """.utf8)
        MockURLProtocol.setOutcomes([.response(statusCode: 200, data: directoryBody)])
        let search = await ITunesSearchService(session: MockURLProtocol.makeAnonymousFeedSession())
            .search("synthetic")
        guard case .results(let results) = search, let result = results.first else {
            return XCTFail("Expected synthetic directory result")
        }
        XCTAssertNotNil(result.directoryResponseURL)

        let feedBody = Data("""
        <rss version="2.0"><channel><title>Synthetic Public Show</title>
        <item><guid>directory-episode</guid><title>Episode</title>
        <enclosure url="https://example.com/episode.mp3" type="audio/mpeg"/></item>
        </channel></rss>
        """.utf8)
        MockURLProtocol.setOutcomes([.response(statusCode: 200, data: feedBody)])
        let context = TestStore.freshContext()
        let fallback = CountingFeedFetcher(feed([episode("fallback", d1)]))
        let repository = SubscriptionRepository(context: context, feed: fallback)
        let podcast = try await repository.subscribe(directoryResult: result,
            anonymousSession: MockURLProtocol.makeAnonymousFeedSession())
        XCTAssertEqual(fallback.fetchCount, 0, "The verified path uses one isolated feed fetch")
        XCTAssertEqual(podcast.feedURL, feedURL)
        XCTAssertTrue(try ListeningPlacesPublicFeedApproval.approvedKeys(in: ModelContext(context.container))
            .contains(ListeningPlacesPublicFeedApproval.key(feedURL)))

        _ = try await repository.refresh(podcast)
        XCTAssertEqual(fallback.fetchCount, 1,
            "Ordinary refresh must not invent another directory approval")

        let listening = try XCTUnwrap((podcast.episodes ?? []).first)
        listening.positionSeconds = 25
        try context.save()
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "directory-proof-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = ListeningPlacesService()
        service.configure(context: context)
        let deviceID = try XCTUnwrap(AppSettingsStore(context: context).rawValue(
            SettingsKey.listeningPlacesDeviceID
        ))
        try ListeningPlacesEventJournal.stageLocalMutation(
            of: listening, in: context, deviceID: deviceID
        )
        try context.save()
        await service.chooseFolder(directory)
        let devices = directory.appending(path: "Listening Places/devices")
        let files = try FileManager.default.contentsOfDirectory(
            at: devices, includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "json" }
        let owned = try Data(contentsOf: XCTUnwrap(files.first))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: owned) as? [String: Any])
        let rows = try XCTUnwrap(root["records"] as? [[String: Any]])
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?["position_ms"] as? Int, 25_000)

        try ListeningPlacesFeedPrivacy.stageDeviceOnly(feedURL: feedURL, in: context)
        try context.save()
        await service.writeNow()
        let withdrawn = try Data(contentsOf: XCTUnwrap(files.first))
        let withdrawnRoot = try XCTUnwrap(JSONSerialization.jsonObject(with: withdrawn) as? [String: Any])
        XCTAssertTrue(try XCTUnwrap(withdrawnRoot["records"] as? [[String: Any]]).isEmpty)
        XCTAssertTrue(try ListeningPlacesPublicFeedApproval.approvedKeys(in: ModelContext(context.container))
            .isEmpty, "Device-only must revoke the previous public proof")
        try ListeningPlacesFeedPrivacy.clearForExplicitSharing(feedURL: feedURL, in: context)
        try context.save()
        await service.writeNow()
        XCTAssertTrue(try ListeningPlacesPublicFeedApproval.approvedKeys(in: ModelContext(context.container))
            .isEmpty, "Clearing device-only does not revive old proof")
        XCTAssertEqual(listening.positionSeconds, 25)
        service.releasePersistence()
    }

    func testDirectoryFollowRedirectAndAuthFallbackNeverApproveSharing() async throws {
        defer { MockURLProtocol.reset() }
        let feedURL = "https://example.com/unverified.xml"
        let result = PodcastSearchResult(id: feedURL, title: "Synthetic", author: nil,
            artworkURL: nil, feedURL: feedURL,
            directoryResponseURL: "https://itunes.apple.com/search?media=podcast")
        for status in [302, 401] {
            MockURLProtocol.reset()
            let validRSS = Data("<rss version=\"2.0\"><channel><title>Rejected</title></channel></rss>".utf8)
            MockURLProtocol.setOutcomes([.response(statusCode: status, data: validRSS)])
            let context = TestStore.freshContext()
            let fallback = CountingFeedFetcher(feed([episode("fallback", d1)]))
            let podcast = try await SubscriptionRepository(context: context, feed: fallback)
                .subscribe(directoryResult: result,
                    anonymousSession: MockURLProtocol.makeAnonymousFeedSession())
            XCTAssertEqual(podcast.feedURL, feedURL)
            XCTAssertEqual(fallback.fetchCount, 1)
            XCTAssertTrue(try ListeningPlacesPublicFeedApproval.approvedKeys(
                in: ModelContext(context.container)).isEmpty)
        }

        MockURLProtocol.reset()
        let context = TestStore.freshContext()
        let fallback = CountingFeedFetcher(feed([episode("fallback", d1)]))
        let typedResult = PodcastSearchResult(id: feedURL, title: "Synthetic", author: nil,
            artworkURL: nil, feedURL: feedURL)
        _ = try await SubscriptionRepository(context: context, feed: fallback)
            .subscribe(directoryResult: typedResult,
                anonymousSession: MockURLProtocol.makeAnonymousFeedSession())
        XCTAssertEqual(fallback.fetchCount, 1)
        XCTAssertTrue(MockURLProtocol.requestedURLs.isEmpty,
            "A typed or unverified result must not get a proof-only network probe")
        XCTAssertTrue(try ListeningPlacesPublicFeedApproval.approvedKeys(
            in: ModelContext(context.container)).isEmpty)

        MockURLProtocol.reset()
        let cookieContext = TestStore.freshContext()
        let cookieFallback = CountingFeedFetcher(feed([episode("fallback", d1)]))
        _ = try await SubscriptionRepository(context: cookieContext, feed: cookieFallback)
            .subscribe(directoryResult: result,
                anonymousSession: MockURLProtocol.makeSession())
        XCTAssertEqual(cookieFallback.fetchCount, 1)
        XCTAssertTrue(MockURLProtocol.requestedURLs.isEmpty,
            "A cookie-capable session must not make an eligibility probe")
        XCTAssertTrue(try ListeningPlacesPublicFeedApproval.approvedKeys(
            in: ModelContext(cookieContext.container)).isEmpty)

        for privateURL in ["https://localhost/feed.xml",
                           "https://192.168.1.2/feed.xml",
                           "https://device.local/feed.xml"] {
            MockURLProtocol.reset()
            let privateContext = TestStore.freshContext()
            let privateFallback = CountingFeedFetcher(feed([episode("fallback", d1)]))
            let privateResult = PodcastSearchResult(id: privateURL, title: "Synthetic",
                author: nil, artworkURL: nil, feedURL: privateURL,
                directoryResponseURL: "https://itunes.apple.com/search?media=podcast")
            _ = try await SubscriptionRepository(context: privateContext, feed: privateFallback)
                .subscribe(directoryResult: privateResult,
                    anonymousSession: MockURLProtocol.makeAnonymousFeedSession())
            XCTAssertEqual(privateFallback.fetchCount, 1)
            XCTAssertTrue(MockURLProtocol.requestedURLs.isEmpty,
                "A private host must not receive an eligibility probe")
            XCTAssertTrue(try ListeningPlacesPublicFeedApproval.approvedKeys(
                in: ModelContext(privateContext.container)).isEmpty)
        }
    }

    /// The returned `Podcast` must be a valid MAIN-context object — re-fetched by
    /// persistentModelID after the background actor saved — so callers like
    /// `OPMLImportService` can attach relationships (folder membership) to it. A
    /// background-context object would either fault wrong or fail a relationship
    /// insert on the main context.
    func testSubscribeReturnsMainContextPodcastUsableForRelationships() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")

        // The returned object resolves to the SAME row a fresh main-context fetch finds.
        let fetched = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Podcast>()).first)
        XCTAssertEqual(podcast.persistentModelID, fetched.persistentModelID)

        // It is a live main-context object: attach a folder membership to it (the
        // OPML import path) and save without error.
        let folder = PodcastFolder(name: "News")
        ctx.insert(folder)
        ctx.insert(FolderMembership(folder: folder, podcast: podcast))
        XCTAssertNoThrow(try ctx.save())
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<FolderMembership>()).count, 1)
    }

    func testSubscribeTwiceReturnsExistingWithoutDuplicates() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        let first = try await repo.subscribe(feedURL: "https://x/feed.xml")
        let second = try await repo.subscribe(feedURL: "https://x/feed.xml")

        XCTAssertEqual(first.persistentModelID, second.persistentModelID)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Episode>()).count, 1)
    }

    func testSubscribeCanonicalizesFeedIdentityAcrossEntryPointVariants() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = CountingFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        let first = try await repo.subscribe(feedURL: " HTTPS://Example.COM:443/feed.xml#one ")
        let second = try await repo.subscribe(feedURL: "https://example.com/feed.xml")

        XCTAssertEqual(first.persistentModelID, second.persistentModelID)
        XCTAssertEqual(first.feedURL, "https://example.com/feed.xml")
        XCTAssertEqual(fetcher.fetchCount, 1)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Podcast>()), 1)
    }

    func testConcurrentSubscribeConvergesToOneNaturalKey() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = ConcurrentSubscribeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let start = ConcurrentTaskBarrier(target: 2)

        async let first: PersistentIdentifier = { @MainActor in
            await start.arriveAndWait()
            return try await repo.subscribe(feedURL: "HTTPS://Example.COM:443/feed.xml#one")
                .persistentModelID
        }()
        async let second: PersistentIdentifier = { @MainActor in
            await start.arriveAndWait()
            return try await repo.subscribe(feedURL: "https://example.com/feed.xml")
                .persistentModelID
        }()
        await fetcher.waitUntilFirstFetchStarts()
        await fetcher.releaseFirstFetch()
        let resolved = try await [first, second]
        let fetchCount = await fetcher.fetchCount()

        XCTAssertEqual(fetchCount, 2, "Network parsing is intentionally lock-free; commit still rechecks identity")
        XCTAssertEqual(Set(resolved).count, 1)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Podcast>()), 1)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Episode>()), 1)
    }

    func testSubscribePromotesCatalogShellAndPreservesEpisodeUserState() async throws {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(
            feedURL: "https://x/feed.xml", title: "Catalog title",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue,
            speedOverride: 1.7, inboxMaxEpisodes: 1
        )
        let existing = Episode(
            guid: "a", title: "Catalog episode", audioURL: "https://old/a.mp3",
            pubDate: d1, status: .inQueue, positionSeconds: 321,
            inboxDismissed: true
        )
        existing.podcast = podcast
        let queueItem = QueueItem(episode: existing, position: 4)
        let bookmark = Bookmark(episode: existing, positionSeconds: 120, note: "Keep")
        ctx.insert(podcast)
        ctx.insert(existing)
        ctx.insert(queueItem)
        ctx.insert(bookmark)
        try PendingCloudUnfollowIntent.set(feedURL: podcast.feedURL, in: ctx)
        try PendingCloudRemoteActivationIntent.set(feedURL: podcast.feedURL, in: ctx)
        try ctx.save()
        let podcastID = podcast.persistentModelID
        let episodeID = existing.persistentModelID
        let fetcher = FakeFeedFetcher(feed([episode("a", d2), episode("b", d3)]))

        let promoted = try await SubscriptionRepository(context: ctx, feed: fetcher)
            .subscribe(feedURL: "https://x/feed.xml")

        XCTAssertEqual(promoted.persistentModelID, podcastID)
        XCTAssertTrue(promoted.isFollowed)
        XCTAssertEqual(promoted.speedOverride, 1.7)
        XCTAssertEqual(promoted.inboxMaxEpisodes, 1)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Podcast>()), 1)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Episode>()), 2)
        let retained = try XCTUnwrap(
            try ctx.fetch(FetchDescriptor<Episode>()).first { $0.persistentModelID == episodeID }
        )
        XCTAssertEqual(retained.positionSeconds, 321)
        XCTAssertEqual(retained.status, .inQueue)
        XCTAssertTrue(retained.inboxDismissed)
        XCTAssertEqual(retained.queueItem?.position, 4)
        XCTAssertEqual(retained.bookmarks?.first?.note, "Keep")
        XCTAssertEqual(retained.title, "Ep a", "Feed-authored metadata refreshes in place")
        let newlyInserted = try XCTUnwrap(
            try ctx.fetch(FetchDescriptor<Episode>()).first { $0.guid == "b" }
        )
        XCTAssertFalse(newlyInserted.inboxDismissed, "Only genuinely new feed rows are inbox-seeded")
        XCTAssertTrue(try PendingCloudFollowIntent.exists(feedURL: podcast.feedURL, in: ctx))
        XCTAssertFalse(try PendingCloudUnfollowIntent.feedURLs(in: ctx).contains(podcast.feedURL))
        XCTAssertFalse(
            try PendingCloudRemoteActivationIntent.exists(feedURL: podcast.feedURL, in: ctx)
        )
    }

    func testConcurrentCatalogAddAndFollowConvergeWithoutQueueLoss() async throws {
        let ctx = TestStore.freshContext()
        let feedURL = "https://x/concurrent-catalog.xml"
        let queueRepository = CatalogEpisodeQueueRepository(container: ctx.container)
        let subscriptionRepository = SubscriptionRepository(
            context: ctx,
            feed: FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        )
        let episodePreview = preview(feedURL: feedURL, guid: "a")

        async let addResult: Result<CatalogEpisodeQueueOutcome, CatalogEpisodeQueueFailure> = {
            @MainActor in await queueRepository.add(episodePreview)
        }()
        async let followedID: PersistentIdentifier = { @MainActor in
            try await subscriptionRepository.subscribe(feedURL: feedURL).persistentModelID
        }()
        let (add, promotedID) = try await (addResult, followedID)

        XCTAssertEqual(add, .success(.added))
        let fresh = ModelContext(ctx.container)
        XCTAssertEqual(
            try PodcastIdentityService(context: fresh).existingFollowed(feedURL: feedURL)?
                .persistentModelID,
            promotedID
        )
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Podcast>()), 1)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Episode>()), 2)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<QueueItem>()), 1)
        XCTAssertEqual(
            try fresh.fetch(FetchDescriptor<QueueItem>()).first?.episode?.guid,
            "a"
        )
    }

    func testSubscribeCatalogAtCapFailsBeforeNetwork() async throws {
        let ctx = TestStore.freshContext()
        for index in 0..<10 {
            ctx.insert(Podcast(feedURL: "https://x/followed\(index).xml", title: "Followed"))
        }
        ctx.insert(Podcast(
            feedURL: "https://x/catalog.xml", title: "Catalog",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue
        ))
        try ctx.save()
        let fetcher = CountingFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, isEntitled: false)

        do {
            _ = try await repo.subscribe(feedURL: "https://x/catalog.xml")
            XCTFail("Catalog promotion consumes a followed-library slot")
        } catch SubscriptionError.podcastCapReached(let count, let limit) {
            XCTAssertEqual(count, 10)
            XCTAssertEqual(limit, 10)
        }
        XCTAssertEqual(fetcher.fetchCount, 0)
        XCTAssertFalse(try XCTUnwrap(
            PodcastIdentityService(context: ctx).existingAnyState(feedURL: "https://x/catalog.xml")
        ).isFollowed)
    }

    func testConcurrentLastSlotSubscriptionsCommitOnlyOne() async throws {
        let ctx = TestStore.freshContext()
        for index in 0..<9 {
            ctx.insert(Podcast(feedURL: "https://x/existing\(index).xml", title: "Existing"))
        }
        try ctx.save()
        let fetcher = ConcurrentSubscribeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, isEntitled: false)
        let start = ConcurrentTaskBarrier(target: 2)

        async let first: Bool = { @MainActor in
            await start.arriveAndWait()
            do { _ = try await repo.subscribe(feedURL: "https://x/first.xml"); return true }
            catch SubscriptionError.podcastCapReached { return false }
        }()
        async let second: Bool = { @MainActor in
            await start.arriveAndWait()
            do { _ = try await repo.subscribe(feedURL: "https://x/second.xml"); return true }
            catch SubscriptionError.podcastCapReached { return false }
        }()
        await fetcher.waitUntilFirstFetchStarts()
        await fetcher.releaseFirstFetch()

        let outcomes = try await [first, second]
        XCTAssertEqual(outcomes.filter { $0 }.count, 1)
        XCTAssertEqual(try PodcastQuery.followedCount(in: ctx), 10)
    }

    func testRefreshAddsOnlyNewEpisodesAndSurfacesThemInInbox() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")

        // Feed gains a newer episode "c" at d3.
        fetcher.feed = feed([episode("a", d1), episode("b", d2), episode("c", d3)])
        try await repo.refresh(podcast)

        XCTAssertEqual(podcast.episodes?.count, 3)
        let c = try XCTUnwrap(podcast.episodes?.first { $0.guid == "c" })
        XCTAssertFalse(c.inboxDismissed) // newer than the mark -> inbox
        XCTAssertEqual(podcast.lastSeenPubDate, d3)
    }

    func testRefreshIsIdempotentWhenNoNewEpisodes() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")

        try await repo.refresh(podcast)
        XCTAssertEqual(podcast.episodes?.count, 1)
    }

    func testFirstRefreshBackfillsMigratedShellPreDismissed() async throws {
        let ctx = TestStore.freshContext()
        // A migrated shell: subscribed, but no episodes and no high-water mark.
        let shell = Podcast(feedURL: "https://x/feed.xml", title: "Shell")
        ctx.insert(shell)
        try ctx.save()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        try await repo.refresh(shell)

        XCTAssertEqual(shell.episodes?.count, 2)
        XCTAssertTrue((shell.episodes ?? []).allSatisfy { $0.inboxDismissed }) // backlog pre-dismissed
        XCTAssertEqual(shell.lastSeenPubDate, d2)
        XCTAssertEqual(InboxRepository(context: ctx).inboxEpisodes().count, 0) // inbox starts empty
    }

    func testFutureDatedEpisodeDoesNotAdvanceMarkOnSubscribe() async throws {
        let ctx = TestStore.freshContext()
        let future = Date(timeIntervalSinceNow: 60 * 60 * 24 * 30) // 30 days ahead
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("future", future)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")

        // Mark is the newest NON-future date, not the future one (#296).
        XCTAssertEqual(podcast.lastSeenPubDate, d1)
    }

    func testFutureDatedEpisodeDoesNotAdvanceMarkOnRefresh() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml") // mark = d1

        let future = Date(timeIntervalSinceNow: 60 * 60 * 24 * 30)
        fetcher.feed = feed([episode("a", d1), episode("future", future)])
        try await repo.refresh(podcast)

        // The future episode must not poison the mark past real dates (#296).
        XCTAssertEqual(podcast.lastSeenPubDate, d1)
    }

    // MARK: Auto-download on subscribe

    func testSubscribeAutoDownloadsNMostRecentEpisodes() async throws {
        let ctx = TestStore.freshContext()
        // Set autoDownloadCount = 3 in settings.
        AppSettingsStore(context: ctx).setInt(3, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2), episode("c", d3)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)

        _ = try await repo.subscribe(feedURL: "https://x/feed.xml")

        // All 3 episodes should be downloaded; the most-recent-first sort means
        // "c" (d3), "b" (d2), "a" (d1) are the top 3 of 3.
        XCTAssertEqual(fakeDownloader.downloaded.count, 3)
        let downloadedGUIDs = Set(fakeDownloader.downloaded.map(\.guid))
        XCTAssertEqual(downloadedGUIDs, ["a", "b", "c"])
    }

    func testSubscribeAutoDownloadsOnlyNMostRecentWhenFeedHasMore() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(2, for: SettingsKey.autoDownloadCount)
        let d0 = Date(timeIntervalSince1970: 1_699_900_000) // older than d1
        let fetcher = FakeFeedFetcher(
            feed([episode("old", d0), episode("a", d1), episode("b", d2), episode("c", d3)])
        )
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)

        _ = try await repo.subscribe(feedURL: "https://x/feed.xml")

        // Only the 2 most recent (c, b) should be downloaded.
        XCTAssertEqual(fakeDownloader.downloaded.count, 2)
        let downloadedGUIDs = Set(fakeDownloader.downloaded.map(\.guid))
        XCTAssertTrue(downloadedGUIDs.contains("c"))
        XCTAssertTrue(downloadedGUIDs.contains("b"))
        XCTAssertFalse(downloadedGUIDs.contains("old"))
    }

    func testSubscribeWithAutoDownloadCountZeroDoesNotDownload() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(0, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)

        _ = try await repo.subscribe(feedURL: "https://x/feed.xml")

        XCTAssertEqual(fakeDownloader.downloaded.count, 0)
    }

    func testStreamOverrideSuppressesRefreshWhenGlobalAutomaticallyDownloads() async throws {
        let ctx = TestStore.freshContext()
        let settings = AppSettingsStore(context: ctx)
        settings.setInt(3, for: SettingsKey.autoDownloadCount)
        settings.setPodcastDownloadPolicy(.streamOnDemand, forFeedURL: "https://x/feed.xml")
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        XCTAssertTrue(fakeDownloader.downloaded.isEmpty)

        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        let outcome = try await repo.refresh(podcast)

        XCTAssertEqual(outcome.newEpisodeIDs.count, 1)
        XCTAssertTrue(fakeDownloader.downloaded.isEmpty)
        XCTAssertEqual(settings.podcastDownloadPolicy(forFeedURL: podcast.feedURL), .streamOnDemand)
    }

    func testAutomaticOverrideDownloadsNewEpisodeWhenGlobalStreams() async throws {
        let ctx = TestStore.freshContext()
        let settings = AppSettingsStore(context: ctx)
        settings.setInt(0, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        fakeDownloader.reset()
        settings.setPodcastDownloadPolicy(.automaticallyDownload, forFeedURL: podcast.feedURL)

        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        let outcome = try await repo.refresh(podcast)

        XCTAssertEqual(outcome.newEpisodeIDs.count, 1)
        XCTAssertEqual(fakeDownloader.downloaded.map(\.guid), ["b"])
        XCTAssertEqual(settings.effectiveAutoDownloadCount(forFeedURL: podcast.feedURL), 3)
    }

    func testDownloadPolicyReadsOnlyTheCountsNeededByThisFeed() {
        var reads: [String] = []
        func read(_ name: String, _ value: Int) -> Int {
            reads.append(name)
            return value
        }
        for (policy, global, expected, keys) in [
            (PodcastDownloadPolicy.streamOnDemand, 5, 0, []),
            (.useGlobal, 0, 0, ["global"]),
            (.useGlobal, 5, 5, ["global"]),
            (.automaticallyDownload, 5, 5, ["global"]),
            (.automaticallyDownload, 0, 3, ["global", "preferred"])
        ] {
            reads = []
            XCTAssertEqual(policy.effectiveCount(
                globalCount: read("global", global), preferredCount: read("preferred", 3)
            ), expected)
            XCTAssertEqual(reads, keys, "Unexpected settings work for \(policy) with global count \(global)")
        }
    }

    func testMixedAutomaticOverridesStillHonorFreeLimitWhenGlobalStreams() async throws {
        let ctx = TestStore.freshContext()
        let settings = AppSettingsStore(context: ctx)
        settings.setInt(0, for: SettingsKey.autoDownloadCount)
        let downloads = FakeDownloader()
        let repository = SubscriptionRepository(context: ctx, downloader: downloads, isEntitled: false)
        var episodes: [Episode] = []
        for i in 0..<12 {
            let show = Podcast(feedURL: "https://x/\(i)", title: "Show \(i)",
                               createdAt: Date(timeIntervalSince1970: Double(i + 1)))
            ctx.insert(show)
            let episode = Episode(guid: "g\(i)", title: "Ep", audioURL: "https://x/\(i).mp3", pubDate: d1)
            ctx.insert(episode)
            episode.podcast = show
            episodes.append(episode)
        }
        try ctx.save()
        let groups = episodes.map { [$0.persistentModelID] }
        await repository.autoDownloadRecent(episodeIDsPerPodcast: groups)
        XCTAssertTrue(downloads.downloaded.isEmpty)
        for i in [1, 9, 10] {
            settings.setPodcastDownloadPolicy(.automaticallyDownload, forFeedURL: "https://x/\(i)")
        }
        await repository.autoDownloadRecent(episodeIDsPerPodcast: groups)
        XCTAssertEqual(downloads.downloaded.map(\.guid), ["g1", "g9"])
    }

    func testDownloadPolicyInheritsConfiguredGlobalCountAndPersists() {
        let ctx = TestStore.freshContext()
        let settings = AppSettingsStore(context: ctx)
        let feedURL = "https://x/feed.xml"
        settings.setInt(5, for: SettingsKey.autoDownloadCount)
        XCTAssertEqual(settings.podcastDownloadPolicy(forFeedURL: feedURL), .useGlobal)
        XCTAssertEqual(settings.effectiveAutoDownloadCount(forFeedURL: feedURL), 5)

        settings.setPodcastDownloadPolicy(.streamOnDemand, forFeedURL: feedURL)
        let reloaded = AppSettingsStore(context: ModelContext(TestStore.container))
        XCTAssertEqual(reloaded.podcastDownloadPolicy(forFeedURL: feedURL), .streamOnDemand)
        XCTAssertEqual(reloaded.effectiveAutoDownloadCount(forFeedURL: feedURL), 0)
    }

    func testSubscribeWithNoDownloaderDoesNotDownload() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(3, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        // downloader omitted -- nil by default
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        // Should complete without error; no downloads fired.
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        XCTAssertEqual(podcast.episodes?.count, 2)
    }

    // MARK: Auto-download on refresh (#639)

    /// Bug 1 (#639): an ORDINARY refresh of an already-subscribed podcast (pull-to-
    /// refresh, cold-launch throttled refresh, foreground-resume, BGTaskScheduler
    /// background refresh) must trigger auto-download for genuinely new episodes,
    /// not just the one-time first-subscribe path. Before the fix, `refresh(_:)`
    /// never called any download trigger at all.
    func testRefreshAutoDownloadsNewEpisodes() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(3, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        // Subscribe itself already auto-downloads "a" -- clear it so the assertion
        // below isolates the refresh-path trigger, which is what #639 is about.
        fakeDownloader.reset()

        // A genuinely new episode "b" appears on the next refresh.
        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        _ = try await repo.refresh(podcast)

        XCTAssertEqual(
            fakeDownloader.downloaded.map(\.guid), ["b"],
            "refresh(_:) must trigger auto-download for genuinely new episodes, not just subscribe(_:)"
        )
    }

    /// Auto-queue and auto-download are orthogonal (#639): a new episode routed
    /// into the queue instead of the inbox is still eligible for auto-download.
    func testRefreshAutoDownloadsNewEpisodeEvenWhenAutoQueued() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(3, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let fakeDownloader = FakeDownloader()
        let queueRepo = QueueRepository(context: ctx)
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader, queue: queueRepo)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        podcast.autoQueue = true
        try ctx.save()
        fakeDownloader.reset()

        let queueChange = expectation(description: "auto-queue publishes queue change")
        queueChange.assertForOverFulfill = true
        let token = NotificationCenter.default.addObserver(
            forName: .earshotQueueDidChange,
            object: nil,
            queue: nil
        ) { _ in
            queueChange.fulfill()
        }
        defer { NotificationCenter.default.removeObserver(token) }

        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        _ = try await repo.refresh(podcast)

        let b = try XCTUnwrap(podcast.episodes?.first { $0.guid == "b" })
        XCTAssertEqual(b.status, .inQueue, "b is auto-queued")
        XCTAssertEqual(
            fakeDownloader.downloaded.map(\.guid), ["b"],
            "Auto-queued episodes are still eligible for auto-download"
        )
        await fulfillment(of: [queueChange], timeout: 1)
    }

    /// Removing an auto-queued episode is a durable user decision. Seeing the
    /// same GUID in a later copy of the feed must neither queue nor download it
    /// again; only a genuinely new feed item may enter those paths.
    func testRefreshDoesNotRequeueOrRedownloadRemovedAutoQueuedEpisode() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(3, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let downloader = FakeDownloader()
        let queue = QueueRepository(context: ctx)
        let repo = SubscriptionRepository(
            context: ctx, feed: fetcher, downloader: downloader, queue: queue
        )
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        podcast.autoQueue = true
        try ctx.save()

        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        _ = try await repo.refresh(podcast)
        let b = try XCTUnwrap(podcast.episodes?.first { $0.guid == "b" })
        XCTAssertEqual(queue.queue().map(\.guid), ["b"])
        XCTAssertEqual(downloader.downloaded.map(\.guid).last, "b")

        XCTAssertTrue(queue.cancelFromQueue(b))
        downloader.reset()
        _ = try await repo.refresh(podcast)

        XCTAssertTrue(queue.queue().isEmpty)
        XCTAssertTrue(b.inboxDismissed)
        XCTAssertTrue(downloader.downloaded.isEmpty)
    }

    /// A backfill refresh (migrated shell) must NOT auto-download -- its inserted
    /// episodes are pre-existing catalog, matching the existing `wasBackfill`
    /// notification gate (#72 / #639).
    func testBackfillRefreshDoesNotAutoDownload() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(3, for: SettingsKey.autoDownloadCount)
        let shell = Podcast(feedURL: "https://x/feed.xml", title: "Shell")
        ctx.insert(shell)
        try ctx.save()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)

        _ = try await repo.refresh(shell)

        XCTAssertTrue(fakeDownloader.downloaded.isEmpty, "Backfilled catalog episodes must not auto-download")
    }

    /// Bug 1 also applies to the whole-library refresh path: `refreshAll()` must
    /// auto-download genuinely-new episodes discovered per podcast, matching
    /// `refresh(_:)`'s single-podcast behavior.
    func testLibraryRefreshHonorsOppositePodcastPoliciesWithoutPlayback() async throws {
        let context = TestStore.freshContext()
        let settings = AppSettingsStore(context: context)
        settings.setInt(0, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("old", d1)]))
        let downloads = FakeDownloader()
        let repo = makeManualLibraryRefreshRepository(
            context: context, feed: fetcher, downloader: downloads, isEntitled: true
        )
        let inherited = try await repo.subscribe(feedURL: "https://x/inherited.xml")
        let custom = try await repo.subscribe(feedURL: "https://x/custom.xml")
        settings.setInt(1, for: SettingsKey.autoDownloadCount)
        settings.setPodcastDownloadPolicy(.streamOnDemand, forFeedURL: custom.feedURL)
        XCTAssertTrue(downloads.downloaded.isEmpty)
        fetcher.feed = feed([episode("old", d1), episode("first", d2)])
        _ = await repo.refreshAllReport()
        XCTAssertEqual(downloads.downloaded.map(\.guid), ["first"])
        XCTAssertEqual(downloads.downloaded.first?.podcast?.feedURL, inherited.feedURL)
        downloads.reset()
        settings.setInt(0, for: SettingsKey.autoDownloadCount)
        settings.setPodcastDownloadPolicy(.automaticallyDownload, forFeedURL: custom.feedURL)
        _ = await repo.refreshAllReport()
        XCTAssertTrue(downloads.downloaded.isEmpty, "Changing policy must not enroll the back catalog")
        fetcher.feed = feed([episode("old", d1), episode("first", d2), episode("second", d3)])
        _ = await repo.refreshAllReport()
        XCTAssertEqual(downloads.downloaded.map(\.guid), ["second"])
        XCTAssertEqual(downloads.downloaded.first?.podcast?.feedURL, custom.feedURL)
        _ = await repo.refreshAllReport()
        XCTAssertEqual(downloads.downloaded.count, 1)
        XCTAssertTrue(QueueRepository(context: context).queue().isEmpty)

        // Simulate only completion of the recorded request, with no network.
        // Switch back to streaming before first playback. A saved copy still wins.
        let saved = try XCTUnwrap(downloads.downloaded.first)
        let file = try DownloadPaths.downloadsDirectory().appendingPathComponent(UUID().uuidString + ".wav")
        let player = PlayerService()
        defer {
            player.stopAndUnload()
            try? FileManager.default.removeItem(at: file)
        }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 80000))
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData?[0].initialize(repeating: 0, count: Int(buffer.frameLength))
        try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer)
        saved.downloadPath = file.lastPathComponent
        ActiveDownload.setDownloadStatus(.downloaded, on: saved, in: context)
        try context.save()
        settings.setPodcastDownloadPolicy(.streamOnDemand, forFeedURL: custom.feedURL)
        XCTAssertEqual(saved.localAudioURL?.lastPathComponent, file.lastPathComponent)
        player.configure(context: context)
        player.play(saved)
        for _ in 0..<200 where !player.isActuallyPlaying { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(player.isActuallyPlaying)
        XCTAssertEqual(downloads.downloaded.count, 1)
    }

    func testRefreshAllAutoDownloadsNewEpisodesAcrossPodcasts() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(1, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)
        _ = try await repo.subscribe(feedURL: "https://x/one.xml")
        _ = try await repo.subscribe(feedURL: "https://x/two.xml")
        fakeDownloader.reset()

        // Both podcasts share the same fetcher (FakeFeedFetcher ignores the URL),
        // so each discovers "b" as a genuinely new episode.
        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        _ = await repo.refreshAll()

        XCTAssertEqual(fakeDownloader.downloaded.count, 2, "One new-episode download per podcast")
        XCTAssertTrue(fakeDownloader.downloaded.allSatisfy { $0.guid == "b" })
    }

    /// #696 regression guard. `mergeBackgroundWrites` used to fetch the ENTIRE
    /// Episode table to re-fault held objects after a background save — measured
    /// on device at +580 MB (400 feeds) / ~+1.7 GB (1200 feeds), a memory-pressure
    /// jetsam kill on low-RAM devices that ran on every launch/resume/refresh/import.
    /// It now re-faults ONLY the episodes of the podcasts a refresh actually
    /// touched, passed as `affectedPodcastIDs` (flat +6.6 MB at 1184 feeds). This
    /// asserts that held main-context podcasts see their new rows before
    /// notification delivery, even when a checkpoint resolves an exact saved
    /// episode rather than re-reading the whole show.
    func testRefreshAllSurfacesNewEpisodesOnHeldPodcastsViaScopedRefault() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let one = try await repo.subscribe(feedURL: "https://x/one.xml")
        let two = try await repo.subscribe(feedURL: "https://x/two.xml")
        one.notificationEnabled = true
        two.notificationEnabled = true
        try ctx.save()
        XCTAssertEqual(one.episodes?.count, 1)
        XCTAssertEqual(two.episodes?.count, 1)

        // Both feeds gain a newer episode "b"; neither touches old episodes.
        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        var notifiedURLs: Set<String> = []
        _ = await repo.refreshAllReport(onDurableNotifications: { notifications in
            for notification in notifications {
                let held = notification.podcastFeedURL == one.feedURL ? one : two
                XCTAssertEqual(notification.episodeGUID, "b")
                XCTAssertEqual(held.episodes?.count, 2)
                XCTAssertEqual(held.lastSeenPubDate, self.d2)
                notifiedURLs.insert(notification.podcastFeedURL)
            }
        })
        XCTAssertEqual(notifiedURLs, [one.feedURL, two.feedURL])

        // The new episode is visible on the HELD Podcast objects — the scoped
        // per-podcast re-fault worked without materializing the whole Episode table.
        XCTAssertEqual(one.episodes?.count, 2)
        XCTAssertEqual(two.episodes?.count, 2)
        XCTAssertTrue(one.episodes?.contains { $0.guid == "b" } == true)
        XCTAssertTrue(two.episodes?.contains { $0.guid == "b" } == true)
        XCTAssertEqual(one.lastSeenPubDate, d2)
        XCTAssertEqual(two.lastSeenPubDate, d2)
    }

    /// `autoDownloadCount == 0` means auto-download is off. This must hold on the
    /// refresh path exactly as it already does on subscribe
    /// (`testSubscribeWithAutoDownloadCountZeroDoesNotDownload`) -- `refresh(_:)`
    /// still discovers "b" as genuinely new (and it still surfaces in the inbox),
    /// it just must not be downloaded.
    func testRefreshWithAutoDownloadCountZeroDoesNotDownload() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(0, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        fakeDownloader.reset()

        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        let outcome = try await repo.refresh(podcast)

        XCTAssertEqual(outcome.newEpisodeIDs.count, 1, "b is still discovered as genuinely new")
        XCTAssertTrue(fakeDownloader.downloaded.isEmpty, "autoDownloadCount == 0 must suppress refresh-triggered downloads")
    }

    /// Same off-switch, whole-library path: `refreshAll()` must also respect
    /// `autoDownloadCount == 0`.
    func testRefreshAllWithAutoDownloadCountZeroDoesNotDownload() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(0, for: SettingsKey.autoDownloadCount)
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)
        _ = try await repo.subscribe(feedURL: "https://x/one.xml")
        _ = try await repo.subscribe(feedURL: "https://x/two.xml")
        fakeDownloader.reset()

        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        _ = await repo.refreshAll()

        XCTAssertTrue(fakeDownloader.downloaded.isEmpty, "autoDownloadCount == 0 must suppress refreshAll-triggered downloads")
    }

    /// `refreshAll()` must download only for podcasts that genuinely discovered a
    /// new episode this pass -- a podcast with no change must not redownload its
    /// existing episodes, and must not prevent a sibling podcast's genuinely-new
    /// episode from downloading. Uses a per-URL fetcher (unlike `FakeFeedFetcher`,
    /// which returns the same feed for every URL) so the two podcasts can diverge:
    /// "unchanged.xml" never changes, "updated.xml" gains episode "b" before the
    /// refresh pass.
    func testRefreshAllOnlyDownloadsForPodcastsWithGenuinelyNewEpisodes() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(3, for: SettingsKey.autoDownloadCount)
        let fetcher = PerURLFeedFetcher()
        fetcher.setFeed(feed([episode("a", d1)]), for: "https://x/unchanged.xml")
        fetcher.setFeed(feed([episode("a", d1)]), for: "https://x/updated.xml")
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader)
        _ = try await repo.subscribe(feedURL: "https://x/unchanged.xml")
        _ = try await repo.subscribe(feedURL: "https://x/updated.xml")
        fakeDownloader.reset()

        // Only "updated.xml" gains a genuinely new episode this pass.
        fetcher.setFeed(feed([episode("a", d1), episode("b", d2)]), for: "https://x/updated.xml")
        _ = await repo.refreshAll()

        XCTAssertEqual(
            fakeDownloader.downloaded.map(\.guid), ["b"],
            "Only the podcast with a genuinely new episode should trigger a download"
        )
    }

    func testRefreshAllUnchangedCheckpointDoesNotSweepQueuedDownloads() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(
            context: ctx,
            feed: fetcher,
            downloader: fakeDownloader,
            queue: QueueRepository(context: ctx)
        )
        let podcast = try await repo.subscribe(feedURL: "https://x/unchanged.xml")
        podcast.autoQueue = true
        try ctx.save()
        fakeDownloader.reset()

        _ = await repo.refreshAllReport(trigger: .foreground)

        XCTAssertEqual(
            fakeDownloader.queuedDownloadSweeps,
            0,
            "An unchanged refresh must not scan the queue on the main actor"
        )
    }

    // MARK: RefreshOutcome.newEpisodeIDs (#639)

    /// The identifiers backing Bug 1's fix: `refresh(_:)` must report the
    /// `persistentModelID` of every genuinely-new episode so the caller can
    /// resolve and download them, and the IDs must actually resolve (proving
    /// they were captured AFTER the background save, not before -- a
    /// `persistentModelID` read before a SwiftData save is temporary).
    func testRefreshOutcomeNewEpisodeIDsPopulatedForGenuinelyNewEpisodes() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")

        fetcher.feed = feed([episode("a", d1), episode("b", d2), episode("c", d3)])
        let outcome = try await repo.refresh(podcast)

        XCTAssertEqual(outcome.newEpisodeIDs.count, 2, "Both b and c are genuinely new")
        let resolvedGUIDs = Set(outcome.newEpisodeIDs.compactMap { id in
            podcast.episodes?.first { $0.persistentModelID == id }?.guid
        })
        XCTAssertEqual(resolvedGUIDs, ["b", "c"], "Every ID must resolve to the correct main-context episode")
    }

    /// Backfilled episodes must never populate `newEpisodeIDs`, mirroring
    /// `wasBackfill` and `newestNewEpisodeGUID`.
    func testBackfillRefreshOutcomeNewEpisodeIDsIsEmpty() async throws {
        let ctx = TestStore.freshContext()
        let shell = Podcast(feedURL: "https://x/feed.xml", title: "Shell")
        ctx.insert(shell)
        try ctx.save()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        let outcome = try await repo.refresh(shell)

        XCTAssertTrue(outcome.newEpisodeIDs.isEmpty, "Backfill must never carry auto-download-eligible IDs")
    }

    // MARK: Auto-queue on refresh

    private func queueChangesDuringRefresh(
        _ repo: SubscriptionRepository, trigger: FeedRefreshTrigger
    ) async -> Int {
        let count = OSAllocatedUnfairLock(initialState: 0)
        let observer = NotificationCenter.default.addObserver(
            forName: .earshotQueueDidChange, object: nil, queue: nil
        ) { _ in count.withLock { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }
        _ = await repo.refreshAllReport(trigger: trigger)
        return count.withLock { $0 }
    }

    func testOnlyUnambiguousQueueAppendsSkipTheExtraInboxReload() async throws {
        for (hasCatalog, cap, arrivals, needsReload) in [
            (true, Int?.none, 1, false), (true, 1, 1, true), (true, nil, 2, true), (false, nil, 1, true)
        ] {
            let context = TestStore.freshContext()
            let show = Podcast(feedURL: "https://fixture.invalid/queue", title: "Queue",
                               autoQueue: true, lastSeenPubDate: d1)
            show.inboxMaxEpisodes = cap
            context.insert(show)
            if hasCatalog { insertDismissedHistory(for: show, in: context) }
            try context.save()
            let incoming = [episode("first", d2), episode("second", d3)]
            let downloader = FakeDownloader()
            let repo = makeManualLibraryRefreshRepository(
                context: context,
                feed: FakeFeedFetcher(feed(Array(incoming.prefix(arrivals)))),
                downloader: downloader
            )
            let reloads = OSAllocatedUnfairLock(initialState: [Bool]())
            let inbox = OSAllocatedUnfairLock(initialState: 0)
            let center = NotificationCenter.default
            let queueObserver = center.addObserver(forName: .earshotQueueDidChange, object: nil, queue: nil) { change in
                reloads.withLock { $0.append(change.requiresInboxReload) }
            }
            let inboxObserver = center.addObserver(forName: .earshotInboxDidChange, object: nil, queue: nil) { _ in
                inbox.withLock { $0 += 1 }
            }
            defer {
                center.removeObserver(queueObserver)
                center.removeObserver(inboxObserver)
            }

            let report = await repo.refreshAllReport(trigger: .manualToolbar)

            XCTAssertEqual(report.durableInsertions, arrivals)
            XCTAssertEqual(reloads.withLock { $0 }, [needsReload])
            XCTAssertEqual(inbox.withLock { $0 }, 2)
            XCTAssertEqual(downloader.queuedDownloadSweeps, 1)
            let queued = QueueRepository(context: context).queue()
            XCTAssertEqual(queued.count, arrivals)
            XCTAssertTrue(queued.allSatisfy { $0.inboxDismissed && $0.status == .inQueue })
        }
    }

    private func insertDismissedHistory(for show: Podcast, in context: ModelContext) {
        let history = Episode(guid: "older", title: "Old", audioURL: "https://fixture.invalid/old.mp3",
                              pubDate: d1, inboxDismissed: true)
        history.podcast = show
        context.insert(history)
    }

    func testMixedRefreshCheckpointStillReloadsInbox() async throws {
        let context = TestStore.freshContext()
        for i in 0..<4 {
            let show = Podcast(feedURL: "https://fixture.invalid/\(i)", title: "Show \(i)",
                               autoQueue: i.isMultiple(of: 2), lastSeenPubDate: d1)
            context.insert(show)
            insertDismissedHistory(for: show, in: context)
        }
        try context.save()
        let repo = makeManualLibraryRefreshRepository(
            context: context, feed: FakeFeedFetcher(feed([episode("new", d2)]))
        )
        let reloads = OSAllocatedUnfairLock(initialState: [Bool]())
        let center = NotificationCenter.default
        let observer = center.addObserver(forName: .earshotQueueDidChange, object: nil, queue: nil) { change in
            reloads.withLock { $0.append(change.requiresInboxReload) }
        }
        defer { center.removeObserver(observer) }
        let report = await repo.refreshAllReport(trigger: .manualToolbar)

        // After the first durable arrival the last batch must contain both
        // routes, irrespective of which show finished first.
        XCTAssertEqual(report.durableInsertions, 4)
        XCTAssertEqual(reloads.withLock { $0.last }, true)
        XCTAssertEqual(QueueRepository(context: context).queue().count, 2)
        XCTAssertEqual(InboxRepository(context: context).inboxEpisodes().count, 2)
    }

    func testQueueAppendHintPreservesSweepOwnershipAndDefaultsToReload() {
        let manager = DownloadManager()
        let append = Notification.autoQueueChange(sweepOwner: manager, appendsOutsideInbox: true)
        XCTAssertFalse(append.requiresInboxReload)
        XCTAssertTrue(append.hasScheduledSweep(for: manager))
        XCTAssertFalse(append.hasScheduledSweep(for: DownloadManager()))
        XCTAssertTrue(Notification.autoQueueChange(sweepOwner: manager).requiresInboxReload)
        XCTAssertTrue(Notification(name: .earshotQueueDidChange).requiresInboxReload)
        XCTAssertTrue(Notification(name: .earshotInboxDidChange, object: nil, userInfo: append.userInfo).requiresInboxReload)
    }

    func testManualLibraryRefreshTriggersAutoQueueNewEpisodes() async throws {
        for trigger in [FeedRefreshTrigger.manualToolbar, .manualPullToRefresh] {
            let ctx = TestStore.freshContext()
            let feedURL = "https://x/\(trigger.rawValue).xml"
            let podcast = Podcast(
                feedURL: feedURL,
                title: "Manual refresh",
                autoQueue: true,
                lastSeenPubDate: d1
            )
            ctx.insert(podcast)
            try ctx.save()
            let downloader = FakeDownloader()
            let repo = makeManualLibraryRefreshRepository(
                context: ctx,
                feed: FakeFeedFetcher(feed([episode("new", d2)])),
                downloader: downloader
            )

            let changes = await queueChangesDuringRefresh(repo, trigger: trigger)
            XCTAssertEqual(changes, 1)

            let refreshed = try XCTUnwrap(
                ctx.fetch(FetchDescriptor<Episode>()).first
            )
            XCTAssertEqual(refreshed.status, .inQueue, "\(trigger.rawValue) must auto-queue")
            XCTAssertTrue(refreshed.inboxDismissed)
            XCTAssertNotNil(refreshed.queueItem)
            XCTAssertEqual(downloader.queuedDownloadSweeps, 1)
        }
    }

    func testManualLibraryRefreshKeepsNonAutoQueueEpisodesInInbox() async throws {
        for trigger in [FeedRefreshTrigger.manualToolbar, .manualPullToRefresh] {
            let ctx = TestStore.freshContext()
            let feedURL = "https://x/inbox-\(trigger.rawValue).xml"
            let podcast = Podcast(
                feedURL: feedURL,
                title: "Manual refresh",
                autoQueue: false,
                lastSeenPubDate: d1
            )
            ctx.insert(podcast)
            try ctx.save()
            let downloader = FakeDownloader()
            let repo = makeManualLibraryRefreshRepository(
                context: ctx,
                feed: FakeFeedFetcher(feed([episode("new", d2)])),
                downloader: downloader
            )

            let changes = await queueChangesDuringRefresh(repo, trigger: trigger)
            XCTAssertEqual(changes, 0)

            let refreshed = try XCTUnwrap(
                ctx.fetch(FetchDescriptor<Episode>()).first
            )
            XCTAssertEqual(refreshed.status, .newEpisode)
            XCTAssertFalse(refreshed.inboxDismissed)
            XCTAssertNil(refreshed.queueItem)
            XCTAssertEqual(downloader.queuedDownloadSweeps, 0)
        }
    }

    func testRefreshWithAutoQueueEnabledNewEpisodesGoToQueue() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let queueRepo = QueueRepository(context: ctx)
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, queue: queueRepo)
        // Subscribe with autoQueue off so the initial episodes go to the normal path.
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        podcast.autoQueue = true
        try ctx.save()

        // Feed gains a new episode "b" at d2, which is after the mark (d1).
        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        try await repo.refresh(podcast)

        let b = try XCTUnwrap(podcast.episodes?.first { $0.guid == "b" })
        // Should be in queue, not inbox.
        XCTAssertEqual(b.status, .inQueue)
        XCTAssertTrue(b.inboxDismissed) // kept out of inbox
        XCTAssertNotNil(b.queueItem)
        // Verify it appears in the queue.
        XCTAssertTrue(queueRepo.queue().map(\.guid).contains("b"))
    }

    func testRefreshWithAutoQueueDisabledNewEpisodesGoToInbox() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let queueRepo = QueueRepository(context: ctx)
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, queue: queueRepo)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        // autoQueue defaults to false; leave it off.

        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        try await repo.refresh(podcast)

        let b = try XCTUnwrap(podcast.episodes?.first { $0.guid == "b" })
        // Should be in inbox, not queue.
        XCTAssertEqual(b.status, .newEpisode)
        XCTAssertFalse(b.inboxDismissed)
        XCTAssertNil(b.queueItem)
        XCTAssertFalse(queueRepo.queue().map(\.guid).contains("b"))
    }

    func testRefreshWithAutoQueueButNoQueueRepositoryNewEpisodesGoToInbox() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        // No queue injected -- should fall back to normal inbox path.
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        podcast.autoQueue = true
        try ctx.save()

        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        try await repo.refresh(podcast)

        let b = try XCTUnwrap(podcast.episodes?.first { $0.guid == "b" })
        // Falls back to inbox because queue was not provided.
        XCTAssertEqual(b.status, .newEpisode)
        XCTAssertFalse(b.inboxDismissed)
    }

    func testRefreshAutoQueueDoesNotEnqueueOldEpisodes() async throws {
        let ctx = TestStore.freshContext()
        let d0 = Date(timeIntervalSince1970: 1_699_900_000) // older than d1
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let queueRepo = QueueRepository(context: ctx)
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, queue: queueRepo)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml") // mark = d1
        podcast.autoQueue = true
        try ctx.save()

        // "old" has a pub date before the mark -- it is NOT a new episode.
        fetcher.feed = feed([episode("a", d1), episode("old", d0)])
        try await repo.refresh(podcast)

        // Automatic refresh no longer reconstructs historical catalog gaps.
        // The old row is neither inserted nor accidentally auto-queued.
        XCTAssertNil(podcast.episodes?.first { $0.guid == "old" })
        XCTAssertTrue(queueRepo.queue().isEmpty)
    }

    // MARK: refreshAll cancellation (#381)

    /// Subscribes `count` podcasts (each on a distinct URL) so the store holds
    /// real subscriptions with a high-water mark, then returns the fetcher's call
    /// count after setup so a later `refreshAll` delta can be measured.
    private func seedSubscriptions(
        _ count: Int, fetcher: CountingFeedFetcher, repo: SubscriptionRepository
    ) async throws {
        for i in 0..<count {
            _ = try await repo.subscribe(feedURL: "https://x/feed\(i).xml")
        }
    }

    func testRefreshAllProcessesAllWhenNotCancelled() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = CountingFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        try await seedSubscriptions(3, fetcher: fetcher, repo: repo)

        let before = fetcher.fetchCount
        var lastCompleted = 0
        await repo.refreshAll(isCancelled: { false }) { completed, _ in
            lastCompleted = completed
        }

        // One fetch per podcast during refreshAll.
        XCTAssertEqual(fetcher.fetchCount - before, 3)
        XCTAssertEqual(lastCompleted, 3) // progress reported through to the end
    }

    func testRefreshAllStopsEarlyWhenCancelled() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = CountingFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        try await seedSubscriptions(6, fetcher: fetcher, repo: repo)

        let before = fetcher.fetchCount
        // Cancel as soon as the first feed has been fetched. Depending on task
        // scheduling, one to three requests may enter the bounded window before
        // cancellation becomes visible. No later request may be scheduled.
        var progressCalls = 0
        await repo.refreshAll(isCancelled: { fetcher.fetchCount - before >= 1 }) { _, _ in
            progressCalls += 1
        }

        XCTAssertTrue((1...3).contains(fetcher.fetchCount - before))
        // Progress fired only for the one feed processed before cancellation.
        XCTAssertEqual(progressCalls, 1)
    }

    func testRefreshAllCancelledBeforeFirstFeedDoesNothing() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = CountingFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        try await seedSubscriptions(3, fetcher: fetcher, repo: repo)

        let before = fetcher.fetchCount
        var progressCalls = 0
        // Already cancelled at entry: no feed should be fetched at all.
        await repo.refreshAll(isCancelled: { true }) { _, _ in progressCalls += 1 }

        XCTAssertEqual(fetcher.fetchCount - before, 0)
        XCTAssertEqual(progressCalls, 0)
    }

    // MARK: New-episode notifications (#72)

    func testRefreshOutcomeReportsAddedAndNewestEpisode() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")

        fetcher.feed = feed([episode("a", d1), episode("b", d2), episode("c", d3)])
        let outcome = try await repo.refresh(podcast)

        XCTAssertEqual(outcome.added, 2)
        XCTAssertFalse(outcome.wasBackfill)
        XCTAssertEqual(outcome.newestNewEpisodeGUID, "c", "Newest new episode is the deep-link target")
    }

    func testBackfillRefreshOutcomeIsMarkedBackfill() async throws {
        let ctx = TestStore.freshContext()
        let shell = Podcast(feedURL: "https://x/feed.xml", title: "Shell")
        ctx.insert(shell)
        try ctx.save()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        let outcome = try await repo.refresh(shell)

        XCTAssertTrue(outcome.wasBackfill, "Migrated-shell backfill must be flagged so it never notifies")
        XCTAssertNil(outcome.newestNewEpisodeGUID)
    }

    func testRefreshAllSurfacesNotificationOnlyForEnabledPodcastsWithNewEpisodes() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        // Two enabled, one disabled. All subscribed (so backlog pre-dismissed).
        let enabled = try await repo.subscribe(feedURL: "https://x/enabled.xml")
        enabled.notificationEnabled = true
        let disabled = try await repo.subscribe(feedURL: "https://x/disabled.xml")
        disabled.notificationEnabled = false
        try ctx.save()

        // Feed now has a new episode "b" — applies to every feed via FakeFeedFetcher.
        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        let notifications = await repo.refreshAll()

        XCTAssertEqual(notifications.count, 1, "Only the enabled podcast notifies")
        let n = try XCTUnwrap(notifications.first)
        XCTAssertEqual(n.podcastFeedURL, "https://x/enabled.xml")
        XCTAssertEqual(n.episodeGUID, "b")
        XCTAssertEqual(n.newEpisodeCount, 1)
        XCTAssertEqual(n.podcastTitle, "Show")
    }

    func testRefreshAllSurfacesNoNotificationsWhenNoNewEpisodes() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        podcast.notificationEnabled = true
        try ctx.save()

        // No new episodes on refresh.
        let notifications = await repo.refreshAll()
        XCTAssertTrue(notifications.isEmpty)
    }

    // MARK: Foreground delivery + throttle decoupling (#421)

    /// The fix for #421: a FOREGROUND refresh (pull-to-refresh / launch restore)
    /// must DELIVER the notifications it finds, not discard them. This mirrors
    /// SubscriptionsView.refreshAll(): refreshAll() → NotificationService.deliver().
    func testForegroundRefreshDeliversNotifications() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        podcast.notificationEnabled = true
        try ctx.save()

        // A genuinely-new episode arrives.
        fetcher.feed = feed([episode("a", d1), episode("b", d2)])

        // Foreground path: find new episodes, then deliver via the service.
        let notifications = await repo.refreshAll()
        XCTAssertEqual(notifications.count, 1, "Foreground refresh found one new-episode notification")

        let mock = TestNotificationCenter(status: .authorized)
        await NotificationService(center: mock).deliver(notifications)

        let added = await mock.addedRequestSummaries()
        XCTAssertEqual(added.count, 1, "Foreground refresh delivered the notification (not discarded)")
        XCTAssertEqual(added.first, "Show")
    }

    /// A foreground pull stamps `lastFeedRefresh`, so the next background wake
    /// inside the 15-minute window is throttle-skipped (FeedRefreshPolicy). The
    /// notification must NOT be lost: the foreground path that found the new
    /// episode is the path that delivers it. This asserts the coherent design —
    /// throttle-skipped background, but the notification was already delivered.
    func testNotificationNotLostWhenBackgroundRunIsThrottleSkipped() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        podcast.notificationEnabled = true
        try ctx.save()

        // New episode appears; foreground pull finds and delivers it, then stamps
        // the throttle window (as SubscriptionsView.refreshAll does).
        fetcher.feed = feed([episode("a", d1), episode("b", d2)])
        let foregroundNotifications = await repo.refreshAll()
        let mock = TestNotificationCenter(status: .authorized)
        await NotificationService(center: mock).deliver(foregroundNotifications)
        let stampedAt = Date()

        // A background wake one minute later is within the 15-minute window, so
        // FeedRefreshPolicy skips it — it never even runs refreshAll.
        let backgroundShouldRun = FeedRefreshPolicy.shouldRefresh(
            lastRefresh: stampedAt,
            now: stampedAt.addingTimeInterval(60),
            force: false
        )
        XCTAssertFalse(backgroundShouldRun, "Background wake is throttle-skipped within the window")

        // The notification was already delivered by the foreground path, so it is
        // NOT lost despite the background skip. deliver() coalesces per podcast by
        // a stable identifier, so even if the background path had run it could not
        // double-deliver the same show.
        let addedCount = await mock.addedRequestCount()
        XCTAssertEqual(addedCount, 1, "Notification delivered once by the foreground path; never lost")
    }

    func testBackgroundUnfollowUsesBackgroundExecutorAndRemovesOnlyTarget() async throws {
        let ctx = TestStore.freshContext()
        let target = Podcast(feedURL: "https://example.test/target", title: "Target")
        let kept = Podcast(feedURL: "https://example.test/kept", title: "Kept")
        ctx.insert(target)
        ctx.insert(kept)
        for index in 0..<1_000 {
            let episode = Episode(guid: "target-\(index)", title: "Episode", audioURL: "https://example.test/audio")
            episode.podcast = target
            ctx.insert(episode)
        }
        let keptEpisode = Episode(guid: "kept", title: "Kept", audioURL: "https://example.test/kept.mp3")
        keptEpisode.podcast = kept
        ctx.insert(keptEpisode)
        try ctx.save()
        let targetID = target.persistentModelID
        let keptID = kept.persistentModelID
        let actor = await SubscriptionDeletionActor.makeBackground(container: ctx.container)
        let onMain = await actor.isExecutingOnMainThreadForTesting()
        XCTAssertFalse(onMain)
        let removed = await actor.unsubscribe(targetID)
        XCTAssertTrue(removed)
        let fresh = ModelContext(ctx.container)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<Podcast>()).map(\.persistentModelID), [keptID])
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Episode>()), 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).map(\.persistentModelID), [keptID], "UI context fetch must exclude the deleted row")
        XCTAssertTrue(try PendingCloudUnfollowIntent.feedURLs(in: fresh).contains("https://example.test/target"))
    }

    func testUnfollowFeedbackDistinguishesPendingFailureAndRetry() {
        let context = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://example.test/feedback", title: "Feedback")
        context.insert(podcast)
        var feedback = UnfollowFeedbackState()

        XCTAssertTrue(feedback.begin(podcast))
        XCTAssertTrue(feedback.isPending)
        XCTAssertFalse(feedback.begin(podcast), "A second confirmed activation must not start another delete")
        feedback.finish(succeeded: false)
        XCTAssertFalse(feedback.isPending)
        XCTAssertTrue(feedback.showsFailure)

        XCTAssertTrue(feedback.begin(podcast), "A failed save must permit a safe retry")
        XCTAssertFalse(feedback.showsFailure)
        feedback.finish(succeeded: true)
        XCTAssertFalse(feedback.isPending)
        XCTAssertFalse(feedback.showsFailure)
    }

    func testBackgroundUnfollowInvalidatesInboxAfterDurableRemoval() async throws {
        let ctx = TestStore.freshContext()
        let removedPodcast = Podcast(feedURL: "https://example.test/remove", title: "Remove")
        let keptPodcast = Podcast(feedURL: "https://example.test/keep", title: "Keep")
        ctx.insert(removedPodcast)
        ctx.insert(keptPodcast)
        for index in 0..<3 {
            let episode = Episode(guid: "remove-\(index)", title: "Remove", audioURL: "https://example.test/audio.mp3")
            episode.podcast = removedPodcast
            ctx.insert(episode)
        }
        let keptEpisode = Episode(guid: "keep", title: "Keep", audioURL: "https://example.test/keep.mp3")
        keptEpisode.podcast = keptPodcast
        ctx.insert(keptEpisode)
        try ctx.save()
        let container = ctx.container
        let keptID = keptEpisode.persistentModelID
        let before = try await InboxSnapshotLoader.all(modelContainer: container, optInOnly: false)
        XCTAssertEqual(before.ids.count, 4)
        let reloaded = expectation(description: "Inbox reload notification sees committed removal")
        reloaded.assertForOverFulfill = true
        let token = NotificationCenter.default.addObserver(
            forName: .earshotInboxDidChange, object: nil, queue: nil
        ) { _ in
            Task {
                do {
                    let after = try await InboxSnapshotLoader.all(modelContainer: container, optInOnly: false)
                    XCTAssertEqual(after.ids, [keptID])
                } catch {
                    XCTFail("Inbox reload failed: \(error)")
                }
                reloaded.fulfill()
            }
        }
        defer { NotificationCenter.default.removeObserver(token) }
        var preparedIDs: Set<PersistentIdentifier> = []
        let removed = await SubscriptionRepository(context: ctx).unsubscribeInBackground(
            removedPodcast, inboxCandidateIDs: Set(before.ids)
        ) { ids in
            XCTAssertTrue(Thread.isMainThread)
            preparedIDs = ids
            XCTAssertEqual(ids, Set(before.ids).subtracting([keptID]))
            XCTAssertEqual(try? ModelContext(container).fetchCount(FetchDescriptor<Episode>()), 4,
                           "UI removes rows while models are still valid, before the cascade")
        }
        XCTAssertTrue(removed)
        XCTAssertEqual(preparedIDs.count, 3)
        await fulfillment(of: [reloaded], timeout: 3)
    }

    func testBackgroundUnfollowFailureRollsBackPodcastAndIntent() async throws {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://example.test/failure", title: "Keep")
        ctx.insert(podcast)
        try ctx.save()
        let id = podcast.persistentModelID
        let actor = await SubscriptionDeletionActor.makeBackground(container: ctx.container)
        await actor.forceNextSaveFailureForTesting()
        let noReload = expectation(description: "Failed unfollow must not publish an Inbox removal")
        noReload.isInverted = true
        let token = NotificationCenter.default.addObserver(
            forName: .earshotInboxDidChange, object: nil, queue: nil
        ) { _ in noReload.fulfill() }
        defer { NotificationCenter.default.removeObserver(token) }
        let removed = await actor.unsubscribe(id)
        await fulfillment(of: [noReload], timeout: 0.1)
        XCTAssertFalse(removed)
        let fresh = ModelContext(ctx.container)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<Podcast>()).map(\.persistentModelID), [id])
        XCTAssertFalse(try PendingCloudUnfollowIntent.feedURLs(in: fresh).contains("https://example.test/failure"))
    }

    func testUIUnfollowYieldsAndPreventsPlaybackWhileDeletionIsPending() async throws {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://example.test/ui", title: "UI")
        ctx.insert(podcast)
        let episode = Episode(guid: "ui", title: "UI", audioURL: "https://example.test/audio.mp3")
        episode.podcast = podcast
        ctx.insert(episode)
        try ctx.save()
        let id = podcast.persistentModelID
        let repo = SubscriptionRepository(context: ctx)
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(episode)
        XCTAssertEqual(player.currentTitle, "UI")
        // Refresh cancellation and worker creation can outlast a fixed delay.
        // The player synchronously unloads during this main-actor notification,
        // before the repository yields for the UI transition and deletes the rows.
        let willDelete = expectation(description: "Unfollow posts the target podcast before deletion")
        let token = NotificationCenter.default.addObserver(
            forName: .earshotWillDeleteEpisodes, object: nil, queue: .main
        ) { note in
            guard note.userInfo?[PlayerService.willDeletePodcastIDKey] as? PersistentIdentifier == id else { return }
            willDelete.fulfill()
        }
        let operation = Task { await repo.unsubscribeInBackground(podcast) }
        await fulfillment(of: [willDelete], timeout: 3)
        // Stop observing before the deletion worker posts its own notification.
        NotificationCenter.default.removeObserver(token)
        guard SubscriptionRepository.isUnfollowing(id) else {
            _ = await operation.value
            return XCTFail("MainActor must respond while unfollow is pending")
        }
        XCTAssertNil(player.currentTitle, "Loaded target is released before deletion")
        player.load(episode)
        XCTAssertNil(player.currentTitle, "Target cannot be loaded again during deletion")
        let duplicate = await repo.unsubscribeInBackground(podcast)
        XCTAssertFalse(duplicate, "A second tap must not launch another deletion")
        let removed = await operation.value
        XCTAssertTrue(removed)
        XCTAssertFalse(SubscriptionRepository.isUnfollowing(id))
        XCTAssertEqual(try ModelContext(ctx.container).fetchCount(FetchDescriptor<Podcast>()), 0)
    }

    // MARK: Unsubscribe (#499/#500)

    /// Unsubscribing deletes the podcast and cascades its episodes, so the store is
    /// empty afterward and a fresh feed-URL lookup no longer finds it.
    func testUnsubscribeRemovesPodcastAndEpisodes() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")
        let feedURL = podcast.feedURL
        try PendingCloudRemoteActivationIntent.set(feedURL: feedURL, in: ctx)
        try ctx.save()
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Episode>()).count, 2)

        let ok = repo.unsubscribe(podcast)

        XCTAssertTrue(ok, "A clean delete saves and reports success")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 0)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Episode>()).count, 0, "Episodes cascade with the podcast")
        XCTAssertFalse(
            try PendingCloudRemoteActivationIntent.exists(feedURL: feedURL, in: ctx)
        )
        XCTAssertTrue(try PendingCloudUnfollowIntent.feedURLs(in: ctx).contains(feedURL))
    }

    func testUnsubscribeFinalSaveFailureRollsBackGraphAndIntentSupersession() async throws {
        enum Injected: Error { case save }
        let ctx = TestStore.freshContext()
        let podcast = try await SubscriptionRepository(
            context: ctx, feed: FakeFeedFetcher(feed([episode("a", d1)]))
        ).subscribe(feedURL: "https://x/feed.xml")
        let feedURL = podcast.feedURL
        let episode = try XCTUnwrap(podcast.episodes?.first)
        let folder = PodcastFolder(name: "Keep")
        ctx.insert(folder)
        ctx.insert(FolderMembership(folder: folder, podcast: podcast))
        ctx.insert(EpisodeFolderMembership(folder: folder, episode: episode))
        ctx.insert(ListeningSession(episode: episode, podcast: podcast, durationSeconds: 30))
        try ctx.save()
        try PendingCloudRemoteActivationIntent.set(feedURL: feedURL, in: ctx)
        try ctx.save()
        let followTokens = try PendingCloudFollowIntent.tokens(
            feedURL: feedURL, in: ctx
        )

        XCTAssertFalse(SubscriptionDeletionRepository(
            context: ctx, saveOperation: { _ in throw Injected.save }
        ).unsubscribe(podcast))

        let fresh = ModelContext(ctx.container)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Podcast>()), 1)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Episode>()), 1)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<FolderMembership>()), 1)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<EpisodeFolderMembership>()), 1)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<ListeningSession>()), 1)
        XCTAssertEqual(try PendingCloudFollowIntent.tokens(feedURL: feedURL, in: fresh), followTokens)
        XCTAssertTrue(try PendingCloudRemoteActivationIntent.exists(feedURL: feedURL, in: fresh))
        XCTAssertFalse(try PendingCloudUnfollowIntent.feedURLs(in: fresh).contains(feedURL))
    }

    /// Unsubscribing first removes folder memberships, so no dangling
    /// `FolderMembership` row survives the podcast delete (the F2 no-cascade case).
    func testUnsubscribeRemovesFolderMemberships() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let podcast = try await repo.subscribe(feedURL: "https://x/feed.xml")

        let folder = PodcastFolder(name: "News")
        ctx.insert(folder)
        FolderRepository(context: ctx).add(podcast, to: folder)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<FolderMembership>()).count, 1)

        XCTAssertTrue(repo.unsubscribe(podcast))

        XCTAssertEqual(
            try ctx.fetch(FetchDescriptor<FolderMembership>()).count, 0,
            "Membership rows are removed before the podcast delete so none dangles"
        )
        // The folder itself survives an unsubscribe — only its membership is gone.
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<PodcastFolder>()).count, 1)
    }

    /// A podcast's ``ListeningSession`` rows are dangling references (no cascade,
    /// the F2 decision), so unsubscribing must delete them or they survive as
    /// "Unknown Podcast" and corrupt stats (#377). Sessions belonging to other
    /// podcasts — and sessions reached only via `episode` (no `podcast` ref) —
    /// are handled correctly: the doomed show's are removed, the keeper's is not.
    func testUnsubscribeRemovesListeningSessionsButKeepsOthers() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let doomed = try await repo.subscribe(feedURL: "https://x/feed.xml")
        let doomedEpisodes = try ctx.fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(doomedEpisodes.count, 2)

        // A second podcast whose session must survive the unsubscribe untouched.
        let keeper = Podcast(feedURL: "https://y/feed.xml", title: "Keeper")
        ctx.insert(keeper)

        // Three sessions on the doomed show — including one reached ONLY through
        // its episode (no direct `podcast` ref) — plus one on the keeper.
        ctx.insert(ListeningSession(episode: doomedEpisodes[0], podcast: doomed, durationSeconds: 600, date: d1))
        ctx.insert(ListeningSession(episode: doomedEpisodes[1], podcast: doomed, durationSeconds: 300, date: d2))
        ctx.insert(ListeningSession(episode: doomedEpisodes[0], podcast: nil, durationSeconds: 120, date: d3))
        ctx.insert(ListeningSession(episode: nil, podcast: keeper, durationSeconds: 900, date: d1))
        try ctx.save()
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<ListeningSession>()).count, 4)

        XCTAssertTrue(repo.unsubscribe(doomed))

        let remaining = try ctx.fetch(FetchDescriptor<ListeningSession>())
        XCTAssertEqual(
            remaining.count, 1,
            "All three of the doomed show's sessions are gone, including the episode-only one"
        )
        XCTAssertEqual(remaining.first?.podcast?.title, "Keeper", "The other podcast's session survives")

        // Nothing dangles into "Unknown Podcast" in the aggregated stats.
        let stats = StatsRepository(context: ctx).stats(for: .allTime)
        XCTAssertFalse(
            stats.perPodcast.contains { $0.podcastTitle == "Unknown Podcast" },
            "No dangling sessions remain to pollute stats"
        )
    }

    /// After unsubscribe the same feed URL can be subscribed again from scratch,
    /// proving the unique-feedURL row was truly removed (the search re-follow path).
    func testResubscribeAfterUnsubscribeSucceeds() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)

        let first = try await repo.subscribe(feedURL: "https://x/feed.xml")
        XCTAssertTrue(repo.unsubscribe(first))
        let second = try await repo.subscribe(feedURL: "https://x/feed.xml")

        XCTAssertNotEqual(first.persistentModelID, second.persistentModelID)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 1)
    }

    /// The inbox-unfollow path (#500): an inbox row reaches its owning show via
    /// `episode.podcast` and hands THAT to the shared `unsubscribe(_:)`. Unfollowing
    /// from one episode must remove the whole podcast, cascade its episodes, and
    /// empty the inbox of every one of its episodes — not just the row swiped.
    func testUnfollowFromInboxEpisodeRemovesOwningPodcastAndClearsItsInboxEpisodes() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        _ = try await repo.subscribe(feedURL: "https://x/feed.xml")

        // Both seeded episodes are sitting in the inbox before the unfollow.
        let inboxBefore = InboxRepository(context: ctx).inboxEpisodes()
        XCTAssertEqual(inboxBefore.count, 2)

        // Take ONE inbox episode and resolve its owning show, exactly as the inbox
        // row's swipe action does (`episode.podcast`), then unfollow that show.
        let owningPodcast = try XCTUnwrap(inboxBefore.first?.podcast)
        let removed = repo.unsubscribe(owningPodcast)

        XCTAssertTrue(removed, "A clean delete saves and reports success")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 0)
        XCTAssertEqual(
            try ctx.fetch(FetchDescriptor<Episode>()).count, 0,
            "Every episode of the unfollowed show cascades away, not only the swiped row"
        )
        XCTAssertTrue(
            InboxRepository(context: ctx).inboxEpisodes().isEmpty,
            "The unfollowed show's episodes all leave the inbox"
        )
    }

    // MARK: Free-tier podcast cap (#635)

    /// Subscribing an 11th podcast throws `.podcastCapReached` for a non-entitled
    /// user, and the 11th podcast is never inserted.
    func testSubscribeThrowsCapReachedAtEleventhPodcastWhenNotEntitled() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, isEntitled: false)
        for i in 0..<10 {
            _ = try await repo.subscribe(feedURL: "https://x/feed\(i).xml")
        }

        do {
            _ = try await repo.subscribe(feedURL: "https://x/feed10.xml")
            XCTFail("Expected SubscriptionError.podcastCapReached")
        } catch SubscriptionError.podcastCapReached(let currentCount, let limit) {
            XCTAssertEqual(currentCount, 10)
            XCTAssertEqual(limit, 10)
        }
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 10, "The 11th podcast is never inserted")
    }

    /// An entitled (Plus) user can subscribe past 10 with no error.
    func testSubscribeSucceedsWhenEntitledRegardlessOfCount() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, isEntitled: true)
        for i in 0..<12 {
            _ = try await repo.subscribe(feedURL: "https://x/feed\(i).xml")
        }
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 12)
    }

    /// `isEntitled == nil` (the default) means the cap isn't enforced — every
    /// legacy/test call site that predates #635 keeps working unchanged.
    func testSubscribeSucceedsWhenIsEntitledNilRegardlessOfCount() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher) // isEntitled defaults to nil
        for i in 0..<12 {
            _ = try await repo.subscribe(feedURL: "https://x/feed\(i).xml")
        }
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 12)
    }

    /// A grandfathered tester who already had 15 podcasts before gating shipped
    /// cannot add ANY more while non-entitled — not just past 15 — because
    /// `effectiveFreeLimit(grandfatheredCount: 15) == max(10, 15) == 15`, and their
    /// current count (15) is already at that raised limit.
    func testSubscribeRespectsRaisedGrandfatheredCount() async throws {
        let ctx = TestStore.freshContext()
        for i in 0..<15 {
            ctx.insert(Podcast(feedURL: "https://x/existing\(i).xml", title: "Existing \(i)"))
        }
        try ctx.save()
        AppSettingsStore(context: ctx).setInt(15, for: SettingsKey.grandfatheredPodcastCount)

        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, isEntitled: false)

        do {
            _ = try await repo.subscribe(feedURL: "https://x/new.xml")
            XCTFail("A grandfathered-15, non-entitled user cannot add ANY more podcast")
        } catch SubscriptionError.podcastCapReached(let currentCount, let limit) {
            XCTAssertEqual(currentCount, 15)
            XCTAssertEqual(limit, 15, "effectiveFreeLimit = max(10, 15) = 15")
        }
    }

    /// Bulk/OPML path (#635): with 3 already subscribed, requesting 12 more feeds
    /// imports only however many free slots remain and reports the rest skipped.
    func testSubscribeAllRespectsCapAndReportsSkipped() async throws {
        let ctx = TestStore.freshContext()
        for i in 0..<3 {
            ctx.insert(Podcast(feedURL: "https://x/existing\(i).xml", title: "Existing \(i)"))
        }
        try ctx.save()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, isEntitled: false)

        let feeds = (0..<12).map { "https://x/new\($0).xml" }
        let result = await repo.subscribeAll(feedURLs: feeds)

        XCTAssertEqual(result.outcomes.count, 7, "10 - 3 already subscribed = 7 free slots remaining")
        XCTAssertEqual(result.skippedForCap, 5)
    }

    func testSubscribeAllRefillsLastSlotAfterEarlierFeedFetchFails() async throws {
        let ctx = TestStore.freshContext()
        for index in 0..<9 {
            ctx.insert(Podcast(
                feedURL: "https://x/existing\(index).xml", title: "Existing \(index)"
            ))
        }
        try ctx.save()
        let failedURL = "https://x/fails.xml"
        let succeedingURL = "https://x/refill.xml"
        let fetcher = PerURLFeedFetcher()
        fetcher.setFeed(feed([episode("refilled", d1)]), for: succeedingURL)
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, isEntitled: false)
        let result = await repo.subscribeAll(feedURLs: [failedURL, succeedingURL])
        XCTAssertEqual(result.outcomes.map(\.feedURL), [succeedingURL])
        XCTAssertEqual(result.failed, 1)
        XCTAssertEqual(result.skippedForCap, 0)
        XCTAssertEqual(try PodcastQuery.followedCount(in: ctx), 10)
    }
    func testSubscribeAllPromotesCatalogRowsAndKeepsAlreadyFollowedOutcome() async throws {
        let ctx = TestStore.freshContext()
        let followed = Podcast(feedURL: "https://x/followed.xml", title: "Followed")
        let catalog = Podcast(
            feedURL: "https://x/catalog.xml", title: "Catalog",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue
        )
        let queued = Episode(
            guid: "a", title: "Queued", audioURL: "https://x/a.mp3",
            status: .inQueue, positionSeconds: 42, inboxDismissed: true
        )
        queued.podcast = catalog
        ctx.insert(followed)
        ctx.insert(catalog)
        ctx.insert(queued)
        ctx.insert(QueueItem(episode: queued, position: 0))
        try ctx.save()
        let catalogID = catalog.persistentModelID
        let repo = SubscriptionRepository(
            context: ctx,
            feed: FakeFeedFetcher(feed([episode("a", d1), episode("b", d2)])),
            isEntitled: false
        )

        let result = await repo.subscribeAll(
            feedURLs: [followed.feedURL, catalog.feedURL]
        )

        XCTAssertEqual(result.outcomes.count, 2)
        XCTAssertTrue(result.outcomes[0].alreadySubscribed)
        XCTAssertFalse(result.outcomes[1].alreadySubscribed)
        XCTAssertEqual(result.outcomes[1].podcast.persistentModelID, catalogID)
        XCTAssertTrue(result.outcomes[1].podcast.isFollowed)
        XCTAssertEqual(try PodcastQuery.followedCount(in: ctx), 2)
        let retained = try XCTUnwrap(
            try ctx.fetch(FetchDescriptor<Episode>()).first { $0.guid == "a" }
        )
        XCTAssertEqual(retained.positionSeconds, 42)
        XCTAssertEqual(retained.queueItem?.position, 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Episode>()), 2)
    }

    func testSubscribeAllEntitledImportsAllRegardlessOfCap() async throws {
        let ctx = TestStore.freshContext()
        for i in 0..<3 {
            ctx.insert(Podcast(feedURL: "https://x/existing\(i).xml", title: "Existing \(i)"))
        }
        try ctx.save()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, isEntitled: true)

        let feeds = (0..<12).map { "https://x/new\($0).xml" }
        let result = await repo.subscribeAll(feedURLs: feeds)

        XCTAssertEqual(result.outcomes.count, 12)
        XCTAssertEqual(result.skippedForCap, 0)
    }

    func testSubscribeAllNilEntitlementDoesNotEnforceCap() async throws {
        let ctx = TestStore.freshContext()
        for i in 0..<3 {
            ctx.insert(Podcast(feedURL: "https://x/existing\(i).xml", title: "Existing \(i)"))
        }
        try ctx.save()
        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let repo = SubscriptionRepository(context: ctx, feed: fetcher) // isEntitled defaults to nil

        let feeds = (0..<12).map { "https://x/new\($0).xml" }
        let result = await repo.subscribeAll(feedURLs: feeds)

        XCTAssertEqual(result.outcomes.count, 12)
        XCTAssertEqual(result.skippedForCap, 0)
    }

    /// Auto-download (#635): with a non-entitled user and podcasts beyond the cap,
    /// episodes belonging to read-only podcasts are NOT downloaded, while episodes
    /// for in-cap podcasts still download normally. Podcasts are inserted directly
    /// with explicit, distinct `createdAt` values so rank is deterministic
    /// (podcast 0 is oldest/in-cap; podcast 11 is newest/beyond the 10-podcast limit).
    func testAutoDownloadRecentSkipsReadOnlyPodcastsWhenNotEntitled() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(3, for: SettingsKey.autoDownloadCount)

        var podcasts: [Podcast] = []
        for i in 0..<12 {
            let podcast = Podcast(
                feedURL: "https://x/feed\(i).xml", title: "Show \(i)",
                createdAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(i))
            )
            ctx.insert(podcast)
            let ep = Episode(guid: "g\(i)", title: "Ep \(i)", audioURL: "https://x/\(i).mp3", pubDate: d1)
            ep.podcast = podcast
            ctx.insert(ep)
            podcast.episodes = [ep]
            podcasts.append(podcast)
        }
        try ctx.save()

        let fetcher = FakeFeedFetcher(feed([episode("a", d1)]))
        let fakeDownloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher, downloader: fakeDownloader, isEntitled: false)

        let inCap = podcasts[0] // rank 0 — well within the 10-podcast limit
        let overCap = podcasts[11] // rank 11 — beyond the limit, read-only

        await repo.autoDownloadRecent(episodeIDsPerPodcast: [
            (inCap.episodes ?? []).map(\.persistentModelID),
            (overCap.episodes ?? []).map(\.persistentModelID),
        ])

        let downloadedGUIDs = Set(fakeDownloader.downloaded.map(\.guid))
        XCTAssertTrue(downloadedGUIDs.contains("g0"), "In-cap podcast's episode still downloads")
        XCTAssertFalse(downloadedGUIDs.contains("g11"), "Read-only (beyond cap) podcast's episode is skipped")
    }
}

/// Local actor-isolated mock of ``NotificationScheduling`` for the foreground
/// delivery tests (#421). Mirrors the one in NotificationServiceTests, scoped
/// here so the two test files stay independent.
private actor TestNotificationCenter: @preconcurrency NotificationScheduling {
    private let status: UNAuthorizationStatus
    private(set) var addedRequests: [UNNotificationRequest] = []

    init(status: UNAuthorizationStatus) { self.status = status }

    func authorizationStatus() async -> UNAuthorizationStatus { status }
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { true }
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) async {}
    func add(_ request: UNNotificationRequest) async throws { addedRequests.append(request) }
    func addedRequestCount() -> Int { addedRequests.count }
    func addedRequestSummaries() -> [String] { addedRequests.map(\.content.title) }
}

extension SubscriptionRepositoryTests {
    func testOnlyRefreshOwnerSkipsTheQueueObserverSweep() {
        let foreground = DownloadManager()
        let background = DownloadManager()
        let owned = Notification.autoQueueChange(sweepOwner: foreground)
        XCTAssertEqual(owned.name, .earshotQueueDidChange)
        XCTAssertNil(owned.object)
        XCTAssertTrue(owned.hasScheduledSweep(for: foreground))
        XCTAssertFalse(owned.hasScheduledSweep(for: background))
        XCTAssertFalse(Notification.autoQueueChange(sweepOwner: nil).hasScheduledSweep(for: foreground))
        XCTAssertFalse(Notification(name: .earshotQueueDidChange).hasScheduledSweep(for: foreground))
    }
}
