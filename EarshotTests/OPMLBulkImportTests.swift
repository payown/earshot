import XCTest
import SwiftData
import os
@testable import Earshot

/// Covers the bulk OPML import path (#440): importing a multi-feed OPML must
/// subscribe every feed, create folders + memberships, be idempotent, run
/// auto-download once, and — the core VoiceOver fix — reconcile the main context
/// (the full-table re-fetch in `mergeBackgroundWrites`) exactly ONCE for the whole
/// import rather than once per feed.
///
/// The fetcher returns a distinct feed per URL (title derived from the URL) so the
/// progress `currentTitle` and per-podcast episodes can be asserted. No network is
/// hit: `FeedRefreshActor` calls the fake fetcher.
@MainActor
final class OPMLBulkImportTests: XCTestCase {

    private let d1 = Date(timeIntervalSince1970: 1_700_000_000)
    private let d2 = Date(timeIntervalSince1970: 1_700_100_000)
    private let d3 = Date(timeIntervalSince1970: 1_700_200_000)

    /// Returns a feed whose title encodes the requested URL, with three episodes,
    /// so a multi-feed import yields distinguishable podcasts and episode sets.
    private final class PerURLFeedFetcher: FeedFetching, @unchecked Sendable {
        let d1: Date, d2: Date, d3: Date
        init(d1: Date, d2: Date, d3: Date) { self.d1 = d1; self.d2 = d2; self.d3 = d3 }
        func fetch(_ urlString: String) async throws -> ParsedFeed {
            func ep(_ guid: String, _ date: Date) -> ParsedEpisode {
                ParsedEpisode(
                    guid: "\(urlString)#\(guid)", title: "Ep \(guid)", audioURL: "\(urlString)/\(guid).mp3",
                    description: nil, pubDate: date, durationSeconds: nil, artworkURL: nil,
                    episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
                )
            }
            return ParsedFeed(
                title: "Show \(urlString)", artworkURL: nil, description: nil, author: "Host",
                websiteURL: nil, language: nil, category: nil,
                episodes: [ep("a", d1), ep("b", d2), ep("c", d3)]
            )
        }
    }

    /// Records every episode handed to `download(_:)`.
    private final class FakeDownloader: EpisodeDownloading {
        private(set) var downloaded: [Episode] = []
        func download(_ episode: Episode) async { downloaded.append(episode) }
    }

    private func fetcher() -> PerURLFeedFetcher { PerURLFeedFetcher(d1: d1, d2: d2, d3: d3) }

    private func opml(feeds: [String]) -> String {
        let outlines = feeds.map { "<outline type=\"rss\" text=\"\($0)\" xmlUrl=\"\($0)\"/>" }.joined(separator: "\n")
        return "<opml><body>\n\(outlines)\n</body></opml>"
    }

    // MARK: All feeds subscribed

    private actor RecordingFeed: FeedFetching {
        let fetcher: FeedFetching
        var calls: [String] = []
        init(_ fetcher: FeedFetching) { self.fetcher = fetcher }
        func fetch(_ urlString: String) async throws -> ParsedFeed {
            calls.append(urlString)
            return try await fetcher.fetch(urlString)
        }
    }

    func testFilePreviewImportsAndRetriesOnlySelectedPaths() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "example.opml")
        let document = """
        <opml><body>
          <outline text="West"><outline text="Daily">
            <outline text="River &amp; News" xmlUrl="https://RIVER.example:443/feed?a=1&amp;b=2"/>
            <outline text="Skip me" xmlUrl="https://skip.example/feed"/>
          </outline></outline>
          <outline text="East"><outline text="Daily">
            <outline title="City News" xmlUrl="https://city.example/"/>
          </outline></outline>
          <outline text="Excluded">
            <outline text="Duplicate" xmlUrl="https://city.example/"/>
            <outline text="Garden" xmlUrl="https://garden.example/"/>
          </outline>
        </body></opml>
        """
        try Data(document.utf8).write(to: file)
        let ctx = TestStore.freshContext()
        let store = PendingOPMLImportStore(rootURL: root.appending(path: "pending"))
        let coordinator = OPMLImportCoordinator(store: store)
        let feed = RecordingFeed(fetcher())
        let downloader = FakeDownloader()
        AppSettingsStore(context: ctx).setInt(2, for: SettingsKey.autoDownloadCount)
        let repo = SubscriptionRepository(context: ctx, feed: feed, downloader: downloader)
        let service = OPMLImportService(context: ctx, subscriptions: repo)
        await OPMLFileImporter.previewFile(at: file, coordinator: coordinator)
        let review = try XCTUnwrap(coordinator.preview)
        XCTAssertEqual(review.entries.count, 4)
        XCTAssertTrue(review.selected.isEmpty)
        XCTAssertFalse(review.confirm())
        review.select(true, matchingOnly: false)
        XCTAssertEqual(review.selected.count, 4)
        review.select(false, matchingOnly: false)
        review.query = "NEWS"
        XCTAssertEqual(review.matches.map(\.title), ["River & News", "City News"])
        review.select(true, matchingOnly: true)
        review.query = "garden"
        review.select(false, matchingOnly: true)
        review.query = "absent"
        XCTAssertTrue(review.matches.isEmpty)
        XCTAssertEqual(review.selected.count, 2)
        let pending = try await store.load()
        XCTAssertNil(pending)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<PodcastFolder>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Podcast>()), 0)
        let before = await feed.calls
        XCTAssertTrue(before.isEmpty && downloader.downloaded.isEmpty)
        XCTAssertTrue(review.confirm())
        XCTAssertFalse(review.confirm())
        await coordinator.finishPreview(review)
        let staged = try await coordinator.beginContinuation()
        let bytes = String(decoding: staged.data, as: UTF8.self)
        XCTAssertFalse(bytes.contains("skip.example") || bytes.contains("garden.example") || bytes.contains("Excluded"))
        let first = await service.importOPML(bytes)
        XCTAssertEqual(first.addedCount, 2)
        let calls = await feed.calls
        XCTAssertEqual(calls.sorted(), ["https://city.example/", "https://river.example/feed?a=1&b=2"])
        XCTAssertEqual(downloader.downloaded.count, 4)
        XCTAssertTrue(downloader.downloaded.allSatisfy { calls.contains($0.podcast?.feedURL ?? "") })
        try await coordinator.keepPending(result: .zero, reason: .cancelled)
        let restored = OPMLImportCoordinator(store: store)
        await restored.restorePendingImport()
        let retry = try await restored.beginContinuation()
        XCTAssertEqual(staged.data, retry.data)
        let second = await service.importOPML(String(decoding: retry.data, as: UTF8.self))
        XCTAssertEqual(second.alreadyPresentCount, 2)
        let retryCalls = await feed.calls
        XCTAssertEqual(retryCalls, calls)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<PodcastFolder>()), 4)
        let links = try ctx.fetch(FetchDescriptor<FolderMembership>())
        XCTAssertEqual(links.count, 2)
        XCTAssertEqual(links.compactMap { $0.folder?.parent?.name }.sorted(), ["East", "West"])
        XCTAssertTrue(links.allSatisfy { $0.folder?.name == "Daily" })
    }

    func testLargeNestedPreviewFiltersWithoutReselectingHiddenFeeds() throws {
        let feeds = (0..<3000).map { "<outline text=\"Show \($0)\" xmlUrl=\"https://test.example/\($0)\"/>" }
        let xml = "<opml><body><outline text=\"A\"><outline text=\"B\">" + feeds.joined() + "</outline></outline></body></opml>"
        let entries = try XCTUnwrap(OPMLDocument.validatedEntries(from: xml))
        XCTAssertEqual(entries.count, 3000)
        let review = OPMLImportPreview(displayName: "big.opml")
        review.load(.ready(entries))
        review.toggle(entries[0])
        review.query = "show 2999"
        review.select(true, matchingOnly: true)
        review.query = ""
        XCTAssertEqual(review.selected, [entries[0].id, entries[2999].id])
        let output = try XCTUnwrap(OPMLDocument.selectedDocument(entries, ids: review.selected))
        XCTAssertEqual(OPMLDocument.validatedEntries(from: String(decoding: output, as: UTF8.self)), [entries[0], entries[2999]])
    }

    func testBulkImportSubscribesEveryFeed() async throws {
        let ctx = TestStore.freshContext()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher())
        let service = OPMLImportService(context: ctx, subscriptions: repo)

        let feeds = (0..<5).map { "https://feed\($0).com/rss" }
        let imported = await service.importOPML(opml(feeds: feeds))

        XCTAssertEqual(imported.importedCount, 5)
        XCTAssertEqual(imported.skippedForCapCount, 0)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 5)
        // Each feed's three episodes were inserted. With the default inbox seed of
        // 3 and exactly 3 episodes per feed, all of them are seeded into the inbox
        // (`status == .newEpisode && !inboxDismissed`) — a bulk OPML import lands a
        // populated inbox, not an empty one (parity fix).
        let episodes = try ctx.fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(episodes.count, 15)
        XCTAssertTrue(
            episodes.allSatisfy { !$0.inboxDismissed && $0.status == .newEpisode },
            "Bulk import seeds the newest 3 (all here) per feed into the inbox"
        )
        XCTAssertEqual(InboxRepository(context: ctx).inboxEpisodes().count, 15)
    }

    func testImportIgnoresOutlinesOutsideTheBodyAndInsideExtensions() async throws {
        let ctx = TestStore.freshContext()
        let document = """
        <opml>
          <head><outline xmlUrl="https://head.example/feed"/></head>
          <extension><outline xmlUrl="https://outside.example/feed"/></extension>
          <body>
            <extension><outline xmlUrl="https://extension.example/feed"/></extension>
            <outline text="News"><outline xmlUrl="https://body.example/feed"/></outline>
          </body>
        </opml>
        """
        let service = OPMLImportService(context: ctx, subscriptions: SubscriptionRepository(context: ctx, feed: fetcher()))

        let outcome = await service.importOPML(document)

        XCTAssertFalse(outcome.invalidDocument)
        XCTAssertEqual(outcome.addedCount, 1)
        let podcasts = try ctx.fetch(FetchDescriptor<Podcast>())
        XCTAssertEqual(podcasts.map(\.feedURL), ["https://body.example/feed"])
        let membership = try XCTUnwrap(ctx.fetch(FetchDescriptor<FolderMembership>()).first)
        XCTAssertEqual(membership.folder?.name, "News")
        XCTAssertEqual(membership.podcast?.feedURL, "https://body.example/feed")
    }

    // MARK: Folders + memberships

    func testBulkImportCreatesFoldersAndMemberships() async throws {
        let ctx = TestStore.freshContext()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher())
        let service = OPMLImportService(context: ctx, subscriptions: repo)

        let opml = """
        <opml><body>
        <outline text="News">
            <outline type="rss" text="A" xmlUrl="https://a.com/feed"/>
            <outline type="rss" text="B" xmlUrl="https://b.com/feed"/>
        </outline>
        <outline type="rss" text="C" xmlUrl="https://c.com/feed"/>
        </body></opml>
        """
        let imported = await service.importOPML(opml)

        XCTAssertEqual(imported.importedCount, 3)
        let folders = try ctx.fetch(FetchDescriptor<PodcastFolder>())
        XCTAssertEqual(folders.map(\.name), ["News"])
        let memberships = try ctx.fetch(FetchDescriptor<FolderMembership>())
        XCTAssertEqual(memberships.count, 2, "A and B are in News; C is ungrouped")
        let memberFeedURLs = Set(memberships.compactMap { $0.podcast?.feedURL })
        XCTAssertEqual(memberFeedURLs, ["https://a.com/feed", "https://b.com/feed"])

        _ = await service.importOPML(opml)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<PodcastFolder>()).count, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<FolderMembership>()).count, 2,
                       "Rebuilding the cache after the new folder is saved must retain both memberships")
    }

    func testExistingPodcastWithEquivalentFeedURLIsAssignedToFolder() async throws {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://EXAMPLE.com:443/feed#fragment", title: "Existing")
        ctx.insert(podcast)
        try ctx.save()
        let document = """
        <opml><body><outline text="News">
          <outline xmlUrl="https://example.com/feed"/>
        </outline></body></opml>
        """
        let service = OPMLImportService(context: ctx, subscriptions: SubscriptionRepository(context: ctx, feed: fetcher()))

        let result = await service.importOPML(document)

        XCTAssertFalse(result.folderPersistenceFailed)
        XCTAssertEqual(result.alreadyPresentCount, 1)
        let membership = try XCTUnwrap(ctx.fetch(FetchDescriptor<FolderMembership>()).first)
        XCTAssertEqual(membership.folder?.name, "News")
        XCTAssertEqual(membership.podcast?.persistentModelID, podcast.persistentModelID)
    }

    func testMissingResolvedPodcastIsReportedAsFailed() async throws {
        let ctx = TestStore.freshContext()
        let first = Podcast(feedURL: "https://a.com/feed", title: "A")
        let second = Podcast(feedURL: "https://b.com/feed", title: "B")
        ctx.insert(first)
        ctx.insert(second)
        try ctx.save()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher(), onMerge: {
            ctx.delete(second)
            try? ctx.save()
        })

        let result = await repo.subscribeAll(feedURLs: [first.feedURL, second.feedURL])

        XCTAssertEqual(result.outcomes.count, 1)
        XCTAssertEqual(result.failed, 0)
        XCTAssertEqual(result.unresolved, 1)
    }

    // MARK: Idempotency

    func testDuplicateFolderNamesReuseTopLevelFolderAndKeepNestedMembership() async throws {
        let ctx = TestStore.freshContext()
        let parent = PodcastFolder(name: "Parent")
        let nested = PodcastFolder(name: "News", createdAt: Date(timeIntervalSince1970: 1))
        nested.parent = parent
        let root = PodcastFolder(name: "News", createdAt: Date(timeIntervalSince1970: 2))
        let duplicateRoot = PodcastFolder(name: "News", createdAt: Date(timeIntervalSince1970: 3))
        let show = Podcast(feedURL: "https://a.com/feed", title: "A")
        ctx.insert(parent)
        ctx.insert(nested)
        ctx.insert(root)
        ctx.insert(duplicateRoot)
        ctx.insert(show)
        ctx.insert(FolderMembership(folder: nested, podcast: show))
        try ctx.save()
        let document = """
        <opml><body><outline text="News">
            <outline type="rss" text="A" xmlUrl="https://a.com/feed"/>
        </outline></body></opml>
        """
        let service = OPMLImportService(
            context: ctx, subscriptions: SubscriptionRepository(context: ctx, feed: fetcher())
        )

        _ = await service.importOPML(document)
        _ = await service.importOPML(document)

        let folders = try ctx.fetch(FetchDescriptor<PodcastFolder>())
        XCTAssertEqual(folders.count, 4)
        let memberships = try ctx.fetch(FetchDescriptor<FolderMembership>())
        XCTAssertEqual(memberships.count, 2)
        XCTAssertEqual(Set(memberships.compactMap { $0.folder?.persistentModelID }),
                       Set([nested.persistentModelID, root.persistentModelID]))
    }

    func testFolderAndMembershipAddedDuringFetchAreReused() async throws {
        let ctx = TestStore.freshContext()
        let show = Podcast(feedURL: "https://a.com/feed", title: "A")
        ctx.insert(show)
        try ctx.save()
        let service = OPMLImportService(
            context: ctx, subscriptions: SubscriptionRepository(context: ctx, feed: fetcher())
        )
        let document = """
        <opml><body><outline text="News">
            <outline type="rss" text="A" xmlUrl="https://a.com/feed"/>
            <outline type="rss" text="B" xmlUrl="https://b.com/feed"/>
        </outline></body></opml>
        """

        _ = await service.importOPML(document, onProgress: { completed, _, _ in
            guard completed == 1 else { return }
            let folder = PodcastFolder(name: "News")
            ctx.insert(folder)
            ctx.insert(FolderMembership(folder: folder, podcast: show))
            try? ctx.save()
        })

        let folders = try ctx.fetch(FetchDescriptor<PodcastFolder>())
        let memberships = try ctx.fetch(FetchDescriptor<FolderMembership>())
        XCTAssertEqual(folders.count, 1)
        XCTAssertEqual(memberships.count, 2)
        XCTAssertEqual(Set(memberships.compactMap { $0.podcast?.feedURL }),
                       ["https://a.com/feed", "https://b.com/feed"])
        XCTAssertTrue(memberships.allSatisfy { $0.folder?.persistentModelID == folders.first?.persistentModelID })
    }

    func testFolderPersistenceFailureIsRetryableWithoutLosingSubscription() async throws {
        enum InjectedFailure: Error { case storage }
        let document = """
        <opml><body><outline text="News">
            <outline type="rss" text="A" xmlUrl="https://a.com/feed"/>
        </outline></body></opml>
        """
        for operation in OPMLImportService.FolderPersistenceOperation.allCases {
            let ctx = TestStore.freshContext()
            let repo = SubscriptionRepository(context: ctx, feed: fetcher())
            let failing = OPMLImportService(context: ctx, subscriptions: repo) { actual in
                if actual == operation { throw InjectedFailure.storage }
            }
            let outcome = await failing.importOPML(document)
            XCTAssertTrue(outcome.folderPersistenceFailed, "Failure at \(operation) must be reported")
            XCTAssertEqual(outcome.addedCount, 1)
            XCTAssertEqual(outcome.failedCount, 0, "The subscription was successfully imported")
            XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 1)
            XCTAssertEqual(try ctx.fetch(FetchDescriptor<PodcastFolder>()).count, 0)
            XCTAssertEqual(try ctx.fetch(FetchDescriptor<FolderMembership>()).count, 0)

            let retry = await OPMLImportService(context: ctx, subscriptions: repo).importOPML(document)
            XCTAssertFalse(retry.folderPersistenceFailed)
            XCTAssertEqual(retry.alreadyPresentCount, 1)
            XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 1)
            XCTAssertEqual(try ctx.fetch(FetchDescriptor<PodcastFolder>()).count, 1)
            XCTAssertEqual(try ctx.fetch(FetchDescriptor<FolderMembership>()).count, 1)
        }
    }

    func testBulkImportIsIdempotent() async throws {
        let ctx = TestStore.freshContext()
        let opml = """
        <opml><body>
        <outline text="News">
            <outline type="rss" text="A" xmlUrl="https://a.com/feed"/>
        </outline>
        <outline type="rss" text="B" xmlUrl="https://b.com/feed"/>
        </body></opml>
        """

        let first = await OPMLImportService(
            context: ctx, subscriptions: SubscriptionRepository(context: ctx, feed: fetcher())
        ).importOPML(opml)
        let second = await OPMLImportService(
            context: ctx, subscriptions: SubscriptionRepository(context: ctx, feed: fetcher())
        ).importOPML(opml)

        XCTAssertEqual(first.importedCount, 2)
        XCTAssertEqual(second.importedCount, 2, "Re-import still resolves all feeds (now already-subscribed)")
        XCTAssertEqual(first.addedCount, 2)
        XCTAssertEqual(first.alreadyPresentCount, 0)
        XCTAssertEqual(second.addedCount, 0)
        XCTAssertEqual(second.alreadyPresentCount, 2)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 2, "No duplicate podcasts")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<FolderMembership>()).count, 1, "No duplicate memberships")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<PodcastFolder>()).count, 1, "No duplicate folders")
    }

    // MARK: The core fix — merge ONCE per import, not per feed

    func testBulkImportReconcilesMainContextExactlyOnce() async throws {
        let ctx = TestStore.freshContext()
        let merges = OSAllocatedUnfairLock(initialState: 0)
        let repo = SubscriptionRepository(
            context: ctx, feed: fetcher(),
            onMerge: { merges.withLock { $0 += 1 } }
        )
        let service = OPMLImportService(context: ctx, subscriptions: repo)

        let feeds = (0..<8).map { "https://feed\($0).com/rss" }
        _ = await service.importOPML(opml(feeds: feeds))

        XCTAssertEqual(
            merges.withLock { $0 }, 1,
            "Main-context reconciliation (full-table re-fetch) runs ONCE for the whole import, not once per feed"
        )
    }

    // MARK: #296 future-date clamp preserved

    func testBulkImportPreservesFutureDateClamp() async throws {
        final class FutureFeed: FeedFetching, @unchecked Sendable {
            let d1: Date
            init(_ d1: Date) { self.d1 = d1 }
            func fetch(_ urlString: String) async throws -> ParsedFeed {
                let future = Date(timeIntervalSinceNow: 60 * 60 * 24 * 30)
                func ep(_ guid: String, _ date: Date) -> ParsedEpisode {
                    ParsedEpisode(
                        guid: guid, title: guid, audioURL: "x", description: nil, pubDate: date,
                        durationSeconds: nil, artworkURL: nil, episodeNumber: nil, seasonNumber: nil,
                        chapterURL: nil, transcriptURL: nil
                    )
                }
                return ParsedFeed(
                    title: "Show", artworkURL: nil, description: nil, author: nil, websiteURL: nil,
                    language: nil, category: nil, episodes: [ep("a", d1), ep("future", future)]
                )
            }
        }
        let ctx = TestStore.freshContext()
        let repo = SubscriptionRepository(context: ctx, feed: FutureFeed(d1))
        let service = OPMLImportService(context: ctx, subscriptions: repo)

        _ = await service.importOPML(opml(feeds: ["https://x.com/feed"]))

        let podcast = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Podcast>()).first)
        XCTAssertEqual(podcast.lastSeenPubDate, d1, "Mark is the newest NON-future date (#296)")
    }

    // MARK: Auto-download runs (once at the end) when a downloader is injected

    func testBulkImportAutoDownloadsRecentWhenDownloaderInjected() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(2, for: SettingsKey.autoDownloadCount)
        let downloader = FakeDownloader()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher(), downloader: downloader)
        let service = OPMLImportService(context: ctx, subscriptions: repo)

        let feeds = ["https://a.com/feed", "https://b.com/feed"]
        _ = await service.importOPML(opml(feeds: feeds))

        // 2 most recent (b@d2, c@d3) per podcast × 2 podcasts = 4 downloads.
        XCTAssertEqual(downloader.downloaded.count, 4)
        // None of the downloaded episodes is the oldest "a" (d1).
        XCTAssertTrue(downloader.downloaded.allSatisfy { !$0.guid.hasSuffix("#a") })
    }

    func testBulkImportNoDownloaderDoesNotDownload() async throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setInt(3, for: SettingsKey.autoDownloadCount)
        let repo = SubscriptionRepository(context: ctx, feed: fetcher()) // no downloader
        let service = OPMLImportService(context: ctx, subscriptions: repo)

        let imported = await service.importOPML(opml(feeds: ["https://a.com/feed"]))
        XCTAssertEqual(imported.importedCount, 1) // completes, no crash, no downloads
    }

    // MARK: Free-tier podcast cap (#635)

    /// With 3 podcasts already subscribed and a non-entitled user, requesting 12
    /// more feeds imports only however many free slots remain
    /// (`PodcastCapPolicy.freeTierLimit` 10 - 3 = 7) and reports the rest skipped.
    func testBulkImportRespectsCapAndReportsSkippedCount() async throws {
        let ctx = TestStore.freshContext()
        for i in 0..<3 {
            ctx.insert(Podcast(feedURL: "https://existing\(i).com/feed", title: "Existing \(i)"))
        }
        try ctx.save()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher(), isEntitled: false)
        let service = OPMLImportService(context: ctx, subscriptions: repo)

        let feeds = (0..<12).map { "https://feed\($0).com/rss" }
        let outcome = await service.importOPML(opml(feeds: feeds))

        XCTAssertEqual(outcome.importedCount, 7, "10 - 3 already subscribed = 7 free slots remaining")
        XCTAssertEqual(outcome.skippedForCapCount, 5)
        XCTAssertEqual(outcome.importedCount + outcome.skippedForCapCount, feeds.count, "Nothing is silently dropped")
    }

    /// An entitled (Plus) user imports every requested feed regardless of the cap.
    func testBulkImportEntitledImportsAllRegardlessOfCap() async throws {
        let ctx = TestStore.freshContext()
        for i in 0..<3 {
            ctx.insert(Podcast(feedURL: "https://existing\(i).com/feed", title: "Existing \(i)"))
        }
        try ctx.save()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher(), isEntitled: true)
        let service = OPMLImportService(context: ctx, subscriptions: repo)

        let feeds = (0..<12).map { "https://feed\($0).com/rss" }
        let outcome = await service.importOPML(opml(feeds: feeds))

        XCTAssertEqual(outcome.importedCount, 12)
        XCTAssertEqual(outcome.skippedForCapCount, 0)
    }

    func testReprocessingSameDocumentAfterEntitlementAddsOnlyRemainderAndKeepsFolders() async throws {
        let ctx = TestStore.freshContext()
        let feeds = (0..<12).map { "https://feed\($0).com/rss" }
        let outlines = feeds.map {
            "<outline type=\"rss\" text=\"\($0)\" xmlUrl=\"\($0)\"/>"
        }.joined(separator: "\n")
        let document = "<opml><body><outline text=\"News\">\(outlines)</outline></body></opml>"

        let capped = await OPMLImportService(
            context: ctx,
            subscriptions: SubscriptionRepository(context: ctx, feed: fetcher(), isEntitled: false)
        ).importOPML(document)
        let continued = await OPMLImportService(
            context: ctx,
            subscriptions: SubscriptionRepository(context: ctx, feed: fetcher(), isEntitled: true)
        ).importOPML(document)

        XCTAssertEqual(capped.addedCount, 10)
        XCTAssertEqual(capped.skippedForCapCount, 2)
        XCTAssertEqual(continued.addedCount, 2)
        XCTAssertEqual(continued.alreadyPresentCount, 10)
        XCTAssertEqual(continued.skippedForCapCount, 0)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Podcast>()).count, 12)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<PodcastFolder>()).count, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<FolderMembership>()).count, 12)
    }

    /// `isEntitled == nil` (the default) means the cap isn't enforced at this call
    /// site, matching every legacy/test call site that predates #635.
    func testBulkImportNilEntitlementDoesNotEnforceCap() async throws {
        let ctx = TestStore.freshContext()
        for i in 0..<3 {
            ctx.insert(Podcast(feedURL: "https://existing\(i).com/feed", title: "Existing \(i)"))
        }
        try ctx.save()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher()) // isEntitled defaults to nil
        let service = OPMLImportService(context: ctx, subscriptions: repo)

        let feeds = (0..<12).map { "https://feed\($0).com/rss" }
        let outcome = await service.importOPML(opml(feeds: feeds))

        XCTAssertEqual(outcome.importedCount, 12)
        XCTAssertEqual(outcome.skippedForCapCount, 0)
    }

    // MARK: Progress callback

    func testBulkImportProgressFiresWithIncreasingCompletedUpToTotal() async throws {
        let ctx = TestStore.freshContext()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher())
        let service = OPMLImportService(context: ctx, subscriptions: repo)

        let feeds = (0..<4).map { "https://feed\($0).com/rss" }
        let recorder = ProgressRecorder()
        _ = await service.importOPML(opml(feeds: feeds), onProgress: { completed, total, title in
            recorder.completes.append(completed)
            recorder.total = total
            if let title { recorder.titles.append(title) }
        })

        XCTAssertEqual(recorder.completes, [1, 2, 3, 4], "completed increments by one per feed up to total")
        XCTAssertEqual(recorder.total, 4)
        XCTAssertEqual(recorder.titles.count, 4, "Each completed feed reports a title")
    }

    /// Regression for the on-device 60-feed import that remained at 0 until all
    /// network work finished. One feed completes quickly while the other seven
    /// remain in flight. Progress must advance immediately, with bounded overlap,
    /// instead of retaining every parsed feed and waiting for the slowest one.
    func testBulkImportStreamsProgressWhileOtherFetchesRemainInFlight() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = StaggeredFeedFetcher()
        let repo = SubscriptionRepository(context: ctx, feed: fetcher)
        let service = OPMLImportService(context: ctx, subscriptions: repo)
        let feeds = (0..<8).map { "https://feed\($0).com/rss" }
        let recorder = ProgressRecorder()

        _ = await service.importOPML(opml(feeds: feeds), onProgress: { completed, _, _ in
            recorder.completes.append(completed)
            if completed == 1 {
                recorder.activeFetchesAtFirstProgress = fetcher.activeFetchCount
            }
        })

        XCTAssertGreaterThan(
            recorder.activeFetchesAtFirstProgress, 0,
            "Progress advances before every network fetch has completed"
        )
        XCTAssertEqual(fetcher.maximumFetchCount, 3, "Import keeps at most three network fetches in flight")
        XCTAssertEqual(recorder.completes, Array(1...8))
    }

    func testBulkImportKeepsDurableProgressInInputOrderWhenLaterFetchFinishesFirst() async throws {
        let ctx = TestStore.freshContext()
        let fetcher = StaggeredFeedFetcher(fastFeedIndex: 1)
        let service = OPMLImportService(
            context: ctx, subscriptions: SubscriptionRepository(context: ctx, feed: fetcher)
        )
        let feeds = (0..<3).map { "https://feed\($0).com/rss" }
        let recorder = ProgressRecorder()

        _ = await service.importOPML(opml(feeds: feeds), onProgress: { completed, _, title in
            recorder.completes.append(completed)
            if let title { recorder.titles.append(title) }
        })

        XCTAssertEqual(recorder.completes, [1, 2, 3])
        XCTAssertEqual(recorder.titles.count, 3)
        XCTAssertTrue(recorder.titles[0].contains("feed0"))
        XCTAssertTrue(recorder.titles[1].contains("feed1"))
        XCTAssertTrue(recorder.titles[2].contains("feed2"))
    }
}

/// Captures progress callback values on the main actor.
@MainActor
private final class ProgressRecorder {
    var completes: [Int] = []
    var total = 0
    var titles: [String] = []
    var activeFetchesAtFirstProgress = 0
}

/// Makes feed 0 finish first and keeps the others in flight long enough to prove
/// that the import reports and writes that result without waiting for the batch.
private final class StaggeredFeedFetcher: FeedFetching, @unchecked Sendable {
    private struct State {
        var active = 0
        var maximum = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let fastFeedIndex: Int

    init(fastFeedIndex: Int = 0) { self.fastFeedIndex = fastFeedIndex }

    var activeFetchCount: Int { state.withLock { $0.active } }
    var maximumFetchCount: Int { state.withLock { $0.maximum } }

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        state.withLock {
            $0.active += 1
            $0.maximum = max($0.maximum, $0.active)
        }
        defer { state.withLock { $0.active -= 1 } }

        if urlString.contains("feed\(fastFeedIndex)") {
            try await Task.sleep(for: .milliseconds(20))
        } else {
            try await Task.sleep(for: .milliseconds(250))
        }
        return ParsedFeed(
            title: "Show \(urlString)", artworkURL: nil, description: nil, author: nil,
            websiteURL: nil, language: nil, category: nil, episodes: []
        )
    }
}
