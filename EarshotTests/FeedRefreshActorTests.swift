import XCTest
import SwiftData
import os
@testable import Earshot

@Model
private final class SaveFailureProbe {
    var key: String
    var payload: String

    init(key: String, payload: String) {
        self.key = key
        self.payload = payload
    }
}

/// Proves the whole-library refresh writes happen on ``FeedRefreshActor``'s own
/// background context (not the caller's main context) while still producing the
/// same inserted/deduped episodes — the threading fix for VoiceOver sluggishness
/// during a large refresh (#382). Drives the `@ModelActor` directly via its
/// container, then asserts by reading the store through a *fresh, independent*
/// `ModelContext`.
@MainActor
final class FeedRefreshActorTests: XCTestCase {
    func testRealRefreshEnforcesInboxCountAcrossPagesWithoutDeletingDownloads() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let context = ModelContext(container)
        let now = Date.now
        let url = "https://example.com/hourly"
        let podcast = Podcast(feedURL: url, title: "Hourly", lastSeenPubDate: now.addingTimeInterval(-60))
        podcast.inboxMaxEpisodes = 1
        podcast.inboxAgeLimitHours = nil
        context.insert(podcast)
        for index in 0..<205 {
            let episode = Episode(guid: "hour-\(index)", title: "Hour", audioURL: "https://example.com/\(index).mp3",
                                  pubDate: now.addingTimeInterval(-Double(206 - index) * 3_600))
            episode.podcast = podcast
            context.insert(episode)
            context.insert(LocalEpisodeState(podcastFeedURL: url, episodeGUID: episode.guid,
                                             downloadStatus: .downloaded, downloadPath: "retained-\(index).mp3"))
        }
        try context.save()
        let feed = FakeFeed(ParsedFeed(title: "Hourly", episodes: [
            ParsedEpisode(guid: "latest", title: "Latest", audioURL: "https://example.com/latest.mp3",
                          description: nil, pubDate: now.addingTimeInterval(-30), durationSeconds: nil)
        ]))
        let outcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
            feedURL: url, feed: feed, autoQueueEnabled: false)
        let rows = try ModelContext(container).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(rows.count, 206)
        XCTAssertEqual(rows.filter { !$0.inboxDismissed }.map(\.guid), ["latest"])
        let downloads = try ModelContext(container).fetch(FetchDescriptor<LocalEpisodeState>())
        XCTAssertEqual(downloads.filter { $0.downloadPath != nil }.count, 205)
        XCTAssertTrue(rows.allSatisfy { !$0.isPlayed })
        XCTAssertEqual(outcome?.inboxDismissedEpisodeIDs.count, 205)
        XCTAssertEqual(outcome?.added, 1)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<QueueItem>()), 0)
    }

    func testUnchangedRefreshAppliesCountAndAgeButRespectsUnlimitedAndExcludedShows() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let context = ModelContext(container)
        let now = Date.now
        for name in ["count", "age", "unlimited", "excluded"] {
            let podcast = Podcast(feedURL: "https://example.com/\(name)", title: name, lastSeenPubDate: now)
            podcast.inboxMaxEpisodes = (name == "count" || name == "excluded") ? 1 : nil
            podcast.inboxAgeLimitHours = name == "age" ? 24 : nil
            podcast.inboxExcluded = name == "excluded"
            context.insert(podcast)
            for index in 0..<6 {
                let episode = Episode(guid: "\(name)-\(index)", title: name, audioURL: "https://example.com/audio.mp3",
                                      pubDate: now.addingTimeInterval(-Double(48 + index) * 3_600))
                episode.podcast = podcast
                if name == "age", index == 0 { episode.positionSeconds = 30 }
                context.insert(episode)
            }
        }
        try context.save()
        let report = await FeedRefreshActor(modelContainer: container).refreshAllReport(
            feed: NotModifiedFeed(validators: FeedHTTPValidators(etag: nil, lastModified: nil, representationURL: nil)),
            autoQueueEnabled: false, isCancelled: { false }, onProgress: { _, _ in })
        XCTAssertEqual(report.failed, 0)
        XCTAssertEqual(report.results.count, 4)
        XCTAssertTrue(report.results.allSatisfy(\.wasNotModified))
        let saved = try context.fetch(FetchDescriptor<Podcast>())
        for result in report.results {
            let show = try XCTUnwrap(saved.first { $0.feedURL == result.feedURL })
            XCTAssertEqual(result.podcastID, show.persistentModelID)
        }
        let rows = try ModelContext(container).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(rows.filter { $0.guid.hasPrefix("count-") && !$0.inboxDismissed }.count, 1)
        XCTAssertEqual(rows.filter { $0.guid.hasPrefix("age-") && !$0.inboxDismissed }.map(\.guid), ["age-0"])
        XCTAssertEqual(rows.filter { $0.guid.hasPrefix("unlimited-") && !$0.inboxDismissed }.count, 6)
        XCTAssertEqual(rows.filter { $0.guid.hasPrefix("excluded-") && !$0.inboxDismissed }.count, 6)
        XCTAssertEqual(report.results.reduce(0) { $0 + $1.outcome.inboxDismissedEpisodeIDs.count }, 10)
    }

    func testUnchangedRefreshCountCapKeepsStartedEpisodeAndNewestUntouched() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let context = ModelContext(container)
        let now = Date.now
        let podcast = Podcast(feedURL: "https://example.com/started-cap", title: "Started cap",
                              lastSeenPubDate: now)
        podcast.inboxMaxEpisodes = 1
        context.insert(podcast)
        for (guid, hours, position) in [("started", 72, 120), ("older", 48, 0), ("newer", 24, 0)] {
            let episode = Episode(guid: guid, title: guid,
                                  audioURL: "https://example.com/\(guid).mp3",
                                  pubDate: now.addingTimeInterval(-Double(hours) * 3_600))
            episode.podcast = podcast
            episode.positionSeconds = position
            context.insert(episode)
        }
        try context.save()

        let report = await FeedRefreshActor(modelContainer: container).refreshAllReport(
            feed: NotModifiedFeed(validators: FeedHTTPValidators(etag: nil, lastModified: nil,
                                                                 representationURL: nil)),
            autoQueueEnabled: false, isCancelled: { false }, onProgress: { _, _ in })

        XCTAssertEqual(report.failed, 0)
        let rows = try ModelContext(container).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(Set(rows.filter { !$0.inboxDismissed }.map(\.guid)), Set(["started", "newer"]))
        XCTAssertEqual(rows.first { $0.guid == "started" }?.positionSeconds, 120)
    }

    func testCountCapKeepsStartedEpisodeOnLaterGUIDPage() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let context = ModelContext(container)
        let now = Date.now
        let podcast = Podcast(feedURL: "https://example.com/paged-started-cap", title: "Paged cap",
                              lastSeenPubDate: now)
        podcast.inboxMaxEpisodes = 1
        context.insert(podcast)
        for index in 0..<105 {
            let guid = String(format: "e-%03d", index)
            let episode = Episode(guid: guid, title: guid,
                                  audioURL: "https://example.com/\(guid).mp3",
                                  pubDate: now.addingTimeInterval(-Double(24 + index) * 3_600))
            episode.podcast = podcast
            context.insert(episode)
        }
        let started = Episode(guid: "z-started", title: "Started",
                              audioURL: "https://example.com/started.mp3",
                              pubDate: now.addingTimeInterval(-200 * 3_600))
        started.podcast = podcast
        started.positionSeconds = 90
        context.insert(started)
        try context.save()

        let report = await FeedRefreshActor(modelContainer: container).refreshAllReport(
            feed: NotModifiedFeed(validators: FeedHTTPValidators(etag: nil, lastModified: nil,
                                                                 representationURL: nil)),
            autoQueueEnabled: false, isCancelled: { false }, onProgress: { _, _ in })

        XCTAssertEqual(report.failed, 0)
        let rows = try ModelContext(container).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(Set(rows.filter { !$0.inboxDismissed }.map(\.guid)), Set(["e-000", "z-started"]))
        XCTAssertEqual(rows.first { $0.guid == "z-started" }?.positionSeconds, 90)
    }


    func testRefreshDiagnosticErrorDetailsNeverIncludeDomainsDescriptionsOrTokens() {
        let secret = "subscriber-secret-token"
        let sensitiveURL = "https://private.example/feed?token=\(secret)"
        let nested = NSError(domain: NSURLErrorDomain, code: -1001,
                             userInfo: [NSLocalizedDescriptionKey: sensitiveURL])
        let error = NSError(domain: "custom-\(secret)", code: 17, userInfo: [
            NSLocalizedDescriptionKey: "failure \(secret) at \(sensitiveURL)",
            NSUnderlyingErrorKey: nested,
            "NSDetailedErrors": [NSError(domain: "detail-\(secret)", code: 42,
                                           userInfo: [NSLocalizedDescriptionKey: sensitiveURL])]
        ])
        let message = FeedRefreshActor.diagnosticErrorDetailForTesting(error)
        XCTAssertEqual(message, "other(17) | underlying=url(-1001) | detail=other(42)")
        XCTAssertFalse(message.contains(secret))
        XCTAssertFalse(message.contains(sensitiveURL))
        XCTAssertEqual(FeedRefreshActor.diagnosticErrorDetailForTesting(FeedError.network(secret)), "feed-network")
        XCTAssertEqual(FeedRefreshActor.diagnosticErrorDetailForTesting(HTTPError.transport(secret)), "http-transport")
    }

    func testProcessingFailureDiscardsEveryPendingFeedBeforeLaterCheckpoint() async throws {
        let container = cleanContainer()
        let context = ModelContext(container)
        let names = ["a-unchanged", "b-modified", "c-fails", "d-later"]
        for name in names {
            let podcast = Podcast(feedURL: "https://example.com/\(name)", title: name, lastSeenPubDate: d1)
            let old = Episode(guid: "old", title: "Old", audioURL: "https://example.com/old.mp3", pubDate: d1)
            old.podcast = podcast
            context.insert(podcast)
            context.insert(old)
        }
        try context.save()
        let actor = FeedRefreshActor(modelContainer: container)
        await actor.forceFeedProcessingFailureForTesting(feedURL: "https://example.com/c-fails")
        let checkpoints = FeedCheckpointBox()
        let report = await actor.refreshAllReport(
            feed: MixedNotModifiedFeed(modified: parsedFeed([parsedEpisode("old", d1)])),
            autoQueueEnabled: false, trigger: .foreground, isCancelled: { false },
            onProgress: { _, _ in }, onCheckpoint: { values in checkpoints.values.append(contentsOf: values) }
        )

        XCTAssertEqual(report.failed, 3)
        XCTAssertEqual(Set(report.failures.map(\.podcastTitle)), Set(names.prefix(3)))
        XCTAssertEqual(report.results.map(\.podcastTitle), ["d-later"])
        XCTAssertEqual(checkpoints.values.map(\.podcastTitle), ["d-later"])
        let localRows = try ModelContext(container).fetch(FetchDescriptor<LocalPodcastState>())
        XCTAssertEqual(localRows.map(\.feedURL), ["https://example.com/d-later"])
        let hasPendingChanges = await actor.hasPendingChangesForTesting()
        XCTAssertFalse(hasPendingChanges)
    }

    func testIdentityRepairCheckpointsEarlierPendingFeedsBeforeLaterRollback() async throws {
        let container = cleanContainer()
        let context = ModelContext(container)
        for name in ["a-unchanged", "b-modified", "c-fails"] {
            let podcast = Podcast(feedURL: "https://example.com/\(name)", title: name, lastSeenPubDate: d1)
            context.insert(podcast)
            if name == "b-modified" {
                for _ in 0..<2 {
                    let duplicate = Episode(guid: "new", title: "Duplicate", audioURL: "https://example.com/audio", pubDate: d2)
                    duplicate.podcast = podcast
                    context.insert(duplicate)
                }
            }
        }
        try context.save()
        let actor = FeedRefreshActor(modelContainer: container)
        await actor.forceFeedProcessingFailureForTesting(feedURL: "https://example.com/c-fails")
        let checkpoints = FeedCheckpointBox()
        let report = await actor.refreshAllReport(
            feed: MixedNotModifiedFeed(modified: parsedFeed([parsedEpisode("new", d2)])),
            autoQueueEnabled: false, trigger: .foreground, isCancelled: { false },
            onProgress: { _, _ in }, onCheckpoint: { values in checkpoints.values.append(contentsOf: values) }
        )
        XCTAssertEqual(report.results.map(\.podcastTitle), ["a-unchanged"])
        XCTAssertEqual(checkpoints.values.map(\.podcastTitle), ["a-unchanged"])
        XCTAssertEqual(Set(report.failures.map(\.podcastTitle)), ["b-modified", "c-fails"])
        let localRows = try ModelContext(container).fetch(FetchDescriptor<LocalPodcastState>())
        XCTAssertEqual(localRows.map(\.feedURL), ["https://example.com/a-unchanged"])
        let episodes = try ModelContext(container).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(episodes.filter { $0.guid == "new" }.count, 1)
    }

    func testFailedIdentityRepairCheckpointDoesNotPublishOrCommitAndCanRetry() async throws {
        let container = cleanContainer()
        let context = ModelContext(container)
        for name in ["a-unchanged", "b-modified"] {
            let podcast = Podcast(feedURL: "https://example.com/\(name)", title: name, lastSeenPubDate: d1)
            context.insert(podcast)
            if name == "b-modified" {
                for _ in 0..<2 {
                    let duplicate = Episode(guid: "new", title: "Duplicate", audioURL: "https://example.com/audio", pubDate: d2)
                    duplicate.podcast = podcast
                    context.insert(duplicate)
                }
            }
        }
        try context.save()
        let actor = FeedRefreshActor(modelContainer: container)
        await actor.forceNextSaveFailureForTesting()
        let feed = MixedNotModifiedFeed(modified: parsedFeed([parsedEpisode("new", d2)]))
        let checkpoints = FeedCheckpointBox()
        let failed = await actor.refreshAllReport(
            feed: feed, autoQueueEnabled: false, trigger: .foreground, isCancelled: { false },
            onProgress: { _, _ in }, onCheckpoint: { values in checkpoints.values.append(contentsOf: values) }
        )
        XCTAssertTrue(failed.results.isEmpty)
        XCTAssertEqual(failed.failed, 2)
        XCTAssertEqual(failed.failures.count, 2)
        XCTAssertEqual(Set(failed.failures.map(\.podcastTitle)), ["a-unchanged", "b-modified"])
        XCTAssertTrue(checkpoints.values.isEmpty)
        let afterFailure = ModelContext(container)
        XCTAssertTrue(try afterFailure.fetch(FetchDescriptor<LocalPodcastState>()).isEmpty)
        XCTAssertEqual(try afterFailure.fetch(FetchDescriptor<Episode>()).filter { $0.guid == "new" }.count, 2)
        let hasPendingChanges = await actor.hasPendingChangesForTesting()
        XCTAssertFalse(hasPendingChanges)

        let retried = await actor.refreshAllReport(
            feed: feed, autoQueueEnabled: false, trigger: .foreground, isCancelled: { false },
            onProgress: { _, _ in }, onCheckpoint: { values in checkpoints.values.append(contentsOf: values) }
        )
        XCTAssertEqual(retried.failed, 0)
        XCTAssertEqual(retried.results.count, 2)
        XCTAssertEqual(checkpoints.values.count, 2)
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<Episode>()).filter { $0.guid == "new" }.count, 1)
    }

    func testUnchangedFeedsAreAllReportedWhenBatchSaveFails() async throws {
        let container = cleanContainer()
        let context = ModelContext(container)
        for name in ["first", "second", "third"] {
            context.insert(Podcast(feedURL: "https://example.com/\(name)", title: name, lastSeenPubDate: d1))
        }
        try context.save()
        let actor = FeedRefreshActor(modelContainer: container)
        await actor.forceNextSaveFailureForTesting()
        let report = await actor.refreshAllReport(
            feed: NotModifiedFeed(validators: FeedHTTPValidators(etag: nil, lastModified: nil, representationURL: nil)),
            autoQueueEnabled: false, trigger: .foreground, isCancelled: { false }, onProgress: { _, _ in }
        )
        XCTAssertEqual(report.failed, 3)
        XCTAssertTrue(report.results.isEmpty)
        XCTAssertEqual(Set(report.failures.map(\.podcastTitle)), ["first", "second", "third"])
        XCTAssertTrue(report.failures.allSatisfy { $0.reason == "Could not save refresh changes." })
        XCTAssertTrue(try ModelContext(container).fetch(FetchDescriptor<LocalPodcastState>()).isEmpty)
    }

    func testSwiftDataContextStateAfterRealSaveDisabledFailure() throws {
        let schema = Schema([SaveFailureProbe.self])
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "swiftdata-save-failure-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appending(path: "probe.store")
        var seedContainer: ModelContainer? = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(
                schema: schema, url: storeURL, cloudKitDatabase: .none
            )
        )
        _ = seedContainer?.mainContext
        seedContainer = nil
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(
                schema: schema, url: storeURL, allowsSave: false, cloudKitDatabase: .none
            )
        )
        let context = ModelContext(container)
        context.insert(SaveFailureProbe(key: "valid", payload: "valid"))

        let firstError: Error
        do {
            try context.save()
            return XCTFail("Expected save to fail")
        } catch {
            firstError = error
        }
        XCTAssertTrue(context.hasChanges)
        XCTAssertEqual(context.insertedModelsArray.count, 1)
        XCTAssertEqual(context.changedModelsArray.count, 0)
        XCTAssertEqual(
            try ModelContext(container).fetchCount(FetchDescriptor<SaveFailureProbe>()), 0
        )

        let secondError: Error
        do {
            try context.save()
            return XCTFail("Expected retry to fail")
        } catch {
            secondError = error
        }
        context.insert(SaveFailureProbe(key: "later-valid", payload: "later-valid"))
        let thirdError: Error
        do {
            try context.save()
            return XCTFail("Expected later save to fail")
        } catch {
            thirdError = error
        }

        XCTAssertEqual((firstError as NSError).domain, (secondError as NSError).domain)
        XCTAssertEqual((firstError as NSError).code, (secondError as NSError).code)
        XCTAssertEqual((firstError as NSError).domain, (thirdError as NSError).domain)
        XCTAssertEqual((firstError as NSError).code, (thirdError as NSError).code)
        XCTAssertEqual(context.insertedModelsArray.count, 2)
        XCTAssertEqual(context.changedModelsArray.count, 0)
        XCTAssertEqual(
            try ModelContext(container).fetchCount(FetchDescriptor<SaveFailureProbe>()), 0
        )
    }

    func testRefreshAllReportsFailedFeedsWhenEveryBatchSaveFails() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "refresh-all-save-failure-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appending(path: "earshot.store")
        let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
        let newDate = Date(timeIntervalSince1970: 1_780_000_000)
        var feeds: [String: ParsedFeed] = [:]

        do {
            let writable = try makeOnDiskEarshotContainer(at: storeURL, allowsSave: true)
            let context = ModelContext(writable)
            for index in 0..<15 {
                let feedURL = "https://example.com/feed-\(index).xml"
                let podcast = Podcast(
                    feedURL: feedURL, title: "Show \(index)", lastSeenPubDate: oldDate
                )
                let old = Episode(
                    guid: "old-\(index)", title: "Old \(index)",
                    audioURL: "https://example.com/old-\(index).mp3", pubDate: oldDate
                )
                old.podcast = podcast
                context.insert(podcast)
                context.insert(old)
                feeds[feedURL] = parsedFeed([
                    parsedEpisode("old-\(index)", oldDate),
                    parsedEpisode("new-\(index)", newDate),
                ])
            }
            try context.save()
        }

        let readOnly = try makeOnDiskEarshotContainer(at: storeURL, allowsSave: false)
        let actor = FeedRefreshActor(modelContainer: readOnly)
        let report = await actor.refreshAllReport(
            feed: OutOfOrderDistinctFeed(feeds: feeds),
            autoQueueEnabled: false,
            trigger: .manualToolbar,
            isCancelled: { false },
            onProgress: { _, _ in }
        )
        let durable = try ModelContext(readOnly).fetch(FetchDescriptor<Episode>())

        XCTAssertEqual(report.results.count, 0)
        XCTAssertEqual(report.failed, 15)
        XCTAssertEqual(report.intendedInsertions, 15)
        XCTAssertEqual(report.durableInsertions, 0)
        XCTAssertEqual(durable.filter { $0.guid.hasPrefix("old-") }.count, 15)
        XCTAssertEqual(durable.filter { $0.guid.hasPrefix("new-") }.count, 0)
        let hasPendingChanges = await actor.hasPendingChangesForTesting()
        XCTAssertFalse(hasPendingChanges)
    }

    func testDuplicateIdentityGraphDoesNotPoisonUnrelatedRefreshes() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "identity-repair-probe-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appending(path: "earshot.store")
        let container = try makeOnDiskEarshotContainer(at: storeURL, allowsSave: true)
        let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
        let newDate = Date(timeIntervalSince1970: 1_780_000_000)
        let duplicateFeedURL = "https://example.com/duplicate.xml"
        var feeds: [String: ParsedFeed] = [:]

        do {
            let context = ModelContext(container)
            let winner = Podcast(
                feedURL: duplicateFeedURL, title: "Winner",
                createdAt: Date(timeIntervalSince1970: 1), lastSeenPubDate: oldDate
            )
            let loser = Podcast(
                feedURL: duplicateFeedURL, title: "Loser",
                createdAt: Date(timeIntervalSince1970: 2), lastSeenPubDate: oldDate
            )
            context.insert(winner)
            context.insert(loser)
            for index in 0..<2 {
                let episode = Episode(
                    guid: "duplicate-guid", title: "Duplicate \(index)",
                    audioURL: "https://example.com/duplicate-\(index).mp3", pubDate: oldDate
                )
                episode.podcast = winner
                context.insert(episode)
            }
            let crossPodcast = Episode(
                guid: "duplicate-guid", title: "Cross podcast",
                audioURL: "https://example.com/cross.mp3", pubDate: oldDate
            )
            crossPodcast.podcast = loser
            context.insert(crossPodcast)
            feeds[duplicateFeedURL] = parsedFeed([parsedEpisode("duplicate-guid", newDate)])

            for index in 0..<4 {
                let feedURL = "https://example.com/healthy-\(index).xml"
                context.insert(Podcast(
                    feedURL: feedURL, title: "Healthy \(index)", lastSeenPubDate: oldDate
                ))
                feeds[feedURL] = parsedFeed([parsedEpisode("healthy-new-\(index)", newDate)])
            }
            try context.save()
        }

        let results = await FeedRefreshActor(modelContainer: container).refreshAll(
            feed: OutOfOrderDistinctFeed(feeds: feeds),
            autoQueueEnabled: false,
            isCancelled: { false },
            onProgress: { _, _ in }
        )
        let durable = try ModelContext(container).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(results.count, 6)
        XCTAssertEqual(durable.filter { $0.guid.hasPrefix("healthy-new-") }.count, 4)
        XCTAssertEqual(durable.filter { $0.guid == "duplicate-guid" }.count, 2)
    }

    private func makeOnDiskEarshotContainer(
        at storeURL: URL, allowsSave: Bool
    ) throws -> ModelContainer {
        let schema = Schema(versionedSchema: EarshotSchemaV14.self)
        return try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(
                schema: schema, url: storeURL, allowsSave: allowsSave,
                cloudKitDatabase: .none
            )
        )
    }

    private func cleanContainer() -> ModelContainer {
        _ = TestStore.freshContext() // wipe the shared in-memory store first
        return TestStore.container
    }

    func testRefreshAllExcludesCatalogOnlyPodcastFromWorkAndProgressTotal() async throws {
        let container = cleanContainer()
        let context = ModelContext(container)
        context.insert(Podcast(
            feedURL: "https://refresh-boundary.example/followed",
            title: "Followed",
            lastSeenPubDate: d1
        ))
        context.insert(Podcast(
            feedURL: "https://refresh-boundary.example/catalog",
            title: "Catalog",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue,
            lastSeenPubDate: d1
        ))
        try context.save()
        let progress = ProgressBox()

        let report = await FeedRefreshActor(modelContainer: container).refreshAllReport(
            feed: FakeFeed(parsedFeed([parsedEpisode("new", d2)])),
            autoQueueEnabled: false,
            trigger: .manualToolbar,
            isCancelled: { false },
            onProgress: { completed, total in
                progress.lastCompleted = completed
                progress.lastTotal = total
            }
        )

        XCTAssertEqual(report.total, 1)
        XCTAssertEqual(report.attempted, 1)
        XCTAssertEqual(progress.lastCompleted, 1)
        XCTAssertEqual(progress.lastTotal, 1)
        let episodes = try ModelContext(container).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(episodes.count, 1)
        XCTAssertEqual(episodes.first?.podcast?.title, "Followed")
    }

    private let d1 = Date(timeIntervalSince1970: 1_700_000_000)
    private let d2 = Date(timeIntervalSince1970: 1_700_100_000)
    private let d3 = Date(timeIntervalSince1970: 1_700_200_000)

    private func parsedEpisode(
        _ guid: String, _ date: Date, audioURL: String? = nil
    ) -> ParsedEpisode {
        ParsedEpisode(
            guid: guid, title: "Ep \(guid)", audioURL: audioURL ?? "https://x/\(guid).mp3",
            description: nil, pubDate: date, durationSeconds: nil, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
    }

    private func parsedEpisode(_ guid: String, _ date: Date, audioURL: String) -> ParsedEpisode {
        ParsedEpisode(
            guid: guid, title: "Ep \(guid)", audioURL: audioURL,
            description: nil, pubDate: date, durationSeconds: nil, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
    }

    private func undatedEpisode(_ guid: String) -> ParsedEpisode {
        ParsedEpisode(
            guid: guid, title: "Ep \(guid)", audioURL: "https://x/\(guid).mp3",
            description: nil, pubDate: nil, durationSeconds: nil, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
    }

    private func parsedFeed(_ episodes: [ParsedEpisode]) -> ParsedFeed {
        ParsedFeed(
            title: "Show", artworkURL: nil, description: nil, author: "Host",
            websiteURL: nil, language: nil, category: nil, episodes: episodes
        )
    }

    /// Reads the store through a brand-new context, so the assertion can only
    /// pass if the actor persisted to the store (not to some caller's cached
    /// object graph).
    private func episodes(_ container: ModelContainer) throws -> [Episode] {
        try ModelContext(container).fetch(FetchDescriptor<Episode>())
    }

    /// Regression for the build-177 device trace: constructing a `@ModelActor`
    /// from this `@MainActor` test must not pin its ModelContext work to the main
    /// thread. The production repository uses this same factory at every call
    /// site.
    func testBackgroundFactoryDoesNotExecuteOnMainThread() async {
        let actor = await FeedRefreshActor.makeBackground(modelContainer: cleanContainer())
        let isOnMainThread = await actor.isExecutingOnMainThreadForTesting()

        XCTAssertFalse(isOnMainThread)
    }

    /// A new subscription has its backlog pre-dismissed (so refresh of an existing
    /// podcast must add only genuinely-new episodes). Seed one directly with a
    /// mark already set, then refresh on the actor and read from a fresh context.
    func testActorRefreshInsertsNewEpisodesOffTheCallerContext() async throws {
        let container = cleanContainer()
        // Seed a subscribed podcast (mark = d1) with episode "a" via a context we
        // then DISCARD, so the actor can't be reusing our object graph.
        do {
            let seedCtx = ModelContext(container)
            let podcast = Podcast(feedURL: "https://x/feed.xml", title: "Show", lastSeenPubDate: d1)
            let a = Episode(guid: "a", title: "a", audioURL: "https://x/a.mp3", pubDate: d1)
            a.podcast = podcast
            a.inboxDismissed = true
            seedCtx.insert(podcast)
            seedCtx.insert(a)
            try seedCtx.save()
        }

        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1), parsedEpisode("b", d2), parsedEpisode("c", d3)]))
        let outcome = try await actor.refreshOne(
            feedURL: "https://x/feed.xml", feed: fetcher, autoQueueEnabled: false
        )

        XCTAssertEqual(outcome?.added, 2, "b and c are new; a is deduped by guid")
        XCTAssertEqual(outcome?.newestNewEpisodeGUID, "c")
        // The store now holds all three, read through an independent context.
        let stored = try episodes(container)
        XCTAssertEqual(Set(stored.map(\.guid)), ["a", "b", "c"])
    }

    /// Deduplication: refreshing with the same feed twice never double-inserts.
    func testActorRefreshIsIdempotentByGUID() async throws {
        let container = cleanContainer()
        do {
            let seedCtx = ModelContext(container)
            seedCtx.insert(Podcast(feedURL: "https://x/feed.xml", title: "Show", lastSeenPubDate: d1))
            try seedCtx.save()
        }
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1), parsedEpisode("b", d2)]))

        _ = try await actor.refreshOne(feedURL: "https://x/feed.xml", feed: fetcher, autoQueueEnabled: false)
        let second = try await actor.refreshOne(feedURL: "https://x/feed.xml", feed: fetcher, autoQueueEnabled: false)

        XCTAssertEqual(second?.added, 0, "Second pass finds nothing new")
        XCTAssertEqual(try episodes(container).count, 2, "No duplicate rows")
    }

    func testSameGUIDAndDateReconcilesCorrectedMetadataWithoutBecomingNew() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/corrected.xml"
        do {
            let context = ModelContext(container)
            let podcast = Podcast(feedURL: feedURL, title: "Show", lastSeenPubDate: d2)
            let episode = Episode(
                guid: "same", title: "Original", audioURL: "https://x/broken.mp3",
                episodeDescription: "Old notes", durationSeconds: 10, pubDate: d2
            )
            episode.podcast = podcast
            episode.inboxDismissed = true
            episode.isPlayed = true
            episode.positionSeconds = 321
            context.insert(podcast)
            context.insert(episode)
            try context.save()
        }
        var repaired = parsedEpisode("same", d2, audioURL: "https://x/repaired.mp3")
        repaired.title = "Corrected"
        repaired.description = "New notes"
        repaired.durationSeconds = 600

        let outcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed([repaired])),
            autoQueueEnabled: false
        )
        let stored = try XCTUnwrap(try episodes(container).first)

        XCTAssertEqual(outcome?.added, 0)
        XCTAssertEqual(outcome?.filteredCount, 0)
        XCTAssertEqual(outcome?.metadataUpdatedCount, 1)
        XCTAssertEqual(stored.audioURL, "https://x/repaired.mp3")
        XCTAssertEqual(stored.title, "Corrected")
        XCTAssertEqual(stored.episodeDescription, "New notes")
        XCTAssertEqual(stored.durationSeconds, 600)
        XCTAssertTrue(stored.inboxDismissed)
        XCTAssertTrue(stored.isPlayed)
        XCTAssertEqual(stored.positionSeconds, 321)
    }

    func testAutomaticRefreshDefersExistingMetadataReconciliationUntilManualRefresh() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/deferred-correction.xml"
        do {
            let context = ModelContext(container)
            let podcast = Podcast(feedURL: feedURL, title: "Show", lastSeenPubDate: d2)
            let episode = Episode(
                guid: "same", title: "Original", audioURL: "https://x/broken.mp3",
                pubDate: d2
            )
            episode.podcast = podcast
            context.insert(podcast)
            context.insert(episode)
            try context.save()
        }
        var repaired = parsedEpisode("same", d2, audioURL: "https://x/repaired.mp3")
        repaired.title = "Corrected"
        let fetcher = FakeFeed(parsedFeed([repaired]))
        let actor = FeedRefreshActor(modelContainer: container)

        let automatic = await actor.refreshAllReport(
            feed: fetcher,
            autoQueueEnabled: false,
            trigger: .coldLaunch,
            isCancelled: { false },
            onProgress: { _, _ in }
        )
        var stored = try XCTUnwrap(try episodes(container).first)
        XCTAssertEqual(automatic.results.first?.outcome.metadataUpdatedCount, 0)
        XCTAssertEqual(stored.title, "Original")
        XCTAssertEqual(stored.audioURL, "https://x/broken.mp3")

        let manual = await actor.refreshAllReport(
            feed: fetcher,
            autoQueueEnabled: false,
            trigger: .manualToolbar,
            isCancelled: { false },
            onProgress: { _, _ in }
        )
        stored = try XCTUnwrap(try episodes(container).first)
        XCTAssertEqual(manual.results.first?.outcome.metadataUpdatedCount, 1)
        XCTAssertEqual(stored.title, "Corrected")
        XCTAssertEqual(stored.audioURL, "https://x/repaired.mp3")
    }

    func testFailedMediaCorrectionKeepsLiveTransferOwner() async throws {
        let store = cleanContainer()
        let context = ModelContext(store)
        let show = Podcast(feedURL: "https://example.test/feed", title: "Show", lastSeenPubDate: d2)
        let item = Episode(guid: "same", title: "Episode", audioURL: "https://example.test/old", pubDate: d2)
        item.podcast = show
        context.insert(show)
        context.insert(item)
        try context.save()
        item.downloadAttemptID = "original"
        LocalStateStore.setDownloadStatus(.downloading, on: item, in: context)
        try context.save()
        let actor = FeedRefreshActor(modelContainer: store)
        await actor.forceNextSaveFailureForTesting()
        do {
            _ = try await actor.refreshOne(feedURL: show.feedURL, feed: FakeFeed(parsedFeed([
                parsedEpisode("same", d2, audioURL: "https://example.test/new")
            ])), autoQueueEnabled: false)
            XCTFail("Expected save failure")
        } catch { XCTAssertEqual((error as NSError).domain, "FeedRefreshActor.ForcedSaveFailure") }
        let reader = ModelContext(store)
        let row = try XCTUnwrap(reader.fetch(FetchDescriptor<LocalEpisodeState>()).first)
        XCTAssertEqual(row.downloadAttemptID, "original")
        XCTAssertEqual(row.downloadStatus, .downloading)
        XCTAssertEqual(item.downloadAttemptID, "original")
        XCTAssertEqual(item.downloadStatus, .downloading)
    }

    func testCorrectedDownloadedMediaRequestsReplacementWithoutNewEpisodeEffects() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/downloaded-correction.xml"
        let staleName = "stale-episode-\(UUID().uuidString).mp3"
        let staleFile = try DownloadPaths.downloadsDirectory()
            .appending(path: staleName)
        try Data("broken".utf8).write(to: staleFile)
        defer { try? FileManager.default.removeItem(at: staleFile) }
        do {
            let context = ModelContext(container)
            let podcast = Podcast(feedURL: feedURL, title: "Show", lastSeenPubDate: d2)
            let episode = Episode(
                guid: "same", title: "Episode", audioURL: "https://x/broken.mp3",
                pubDate: d2
            )
            episode.podcast = podcast
            context.insert(podcast)
            context.insert(episode)
            LocalStateStore.setDownloadStatus(.downloaded, on: episode, in: context)
            LocalStateStore.setDownloadPath(staleName, on: episode, in: context)
            try context.save()
        }

        let outcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed([
                parsedEpisode("same", d2, audioURL: "https://x/repaired.mp3")
            ])),
            autoQueueEnabled: false
        )

        XCTAssertEqual(outcome?.added, 0)
        XCTAssertEqual(outcome?.correctedMedia.count, 1)
        XCTAssertEqual(outcome?.correctedMedia.first?.restoreDownloadIntent, true)
        XCTAssertEqual(outcome?.correctedMedia.first?.staleDownloadPath, staleName)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: staleFile.path),
            "The actor must leave the old file intact until its metadata save commits"
        )
        let stored = try XCTUnwrap(try episodes(container).first)
        XCTAssertEqual(stored.downloadStatus, .none)
        XCTAssertEqual(stored.audioURL, "https://x/repaired.mp3")
    }

    func testFilterUsesSeparateTenKeptAndTenFilteredInsertionBudgets() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/split-budget.xml"
        do {
            let context = ModelContext(container)
            let podcast = Podcast(feedURL: feedURL, title: "Segments", lastSeenPubDate: d1)
            let old = Episode(guid: "old", title: "Old", audioURL: "https://x/old.mp3", pubDate: d1)
            old.podcast = podcast
            context.insert(podcast)
            context.insert(old)
            let configuration = EpisodeFilterConfiguration(
                isEnabled: true,
                mode: .filterMatching,
                rules: [EpisodeFilterRule(name: "Segments", titlePattern: "Segment*")]
            )
            try AppSettingIdentity.setValue(
                EpisodeFilterCodec.encode(configuration),
                for: SettingsKey.episodeFilterConfiguration(feedURL: feedURL),
                in: context
            )
            try context.save()
        }
        let items = (1...15).flatMap { index -> [ParsedEpisode] in
            let date = d1.addingTimeInterval(Double(index * 100))
            var kept = parsedEpisode("kept-\(index)", date)
            kept.title = "Full show \(index)"
            var filtered = parsedEpisode("filtered-\(index)", date.addingTimeInterval(1))
            filtered.title = "Segment \(index)"
            return [kept, filtered]
        }

        let outcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed(items)),
            autoQueueEnabled: false
        )
        let stored = try episodes(container)

        XCTAssertEqual(outcome?.added, 10)
        XCTAssertEqual(outcome?.filteredCount, 10)
        XCTAssertEqual(outcome?.keptOverflowCount, 5)
        XCTAssertEqual(outcome?.filteredOverflowCount, 5)
        XCTAssertEqual(stored.filter { $0.guid.hasPrefix("kept-") }.count, 10)
        XCTAssertEqual(stored.filter { $0.guid.hasPrefix("filtered-") }.count, 10)
        XCTAssertTrue(
            stored.filter { $0.guid.hasPrefix("filtered-") }.allSatisfy(\.inboxDismissed)
        )
        XCTAssertTrue(
            stored.filter { $0.guid.hasPrefix("kept-") }.allSatisfy { !$0.inboxDismissed }
        )
    }

    func testTwentyFiveMixedCandidatesSelectsKeptBeforeApplyingBudgets() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/twenty-five-filtered.xml"
        do {
            let context = ModelContext(container)
            let podcast = Podcast(feedURL: feedURL, title: "Twenty five", lastSeenPubDate: d1)
            let old = Episode(
                guid: "old", title: "Old", audioURL: "https://x/old.mp3", pubDate: d1
            )
            old.podcast = podcast
            context.insert(podcast)
            context.insert(old)
            let configuration = EpisodeFilterConfiguration(
                isEnabled: true,
                mode: .filterMatching,
                rules: [EpisodeFilterRule(name: "Segments", titlePattern: "Segment*")]
            )
            try AppSettingIdentity.setValue(
                EpisodeFilterCodec.encode(configuration),
                for: SettingsKey.episodeFilterConfiguration(feedURL: feedURL),
                in: context
            )
            try context.save()
        }
        let catalog = (1...25).map { index -> ParsedEpisode in
            var item = parsedEpisode("candidate-\(index)", d1.addingTimeInterval(Double(index)))
            // The five wanted episodes are oldest and would all fall outside the
            // old newest-ten window if matching happened after prefixing.
            item.title = index <= 5 ? "Full show \(index)" : "Segment \(index)"
            return item
        }

        let optionalOutcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed(catalog)),
            autoQueueEnabled: false
        )
        let outcome = try XCTUnwrap(optionalOutcome)
        let stored = try episodes(container)

        XCTAssertEqual(outcome.added, 5)
        XCTAssertEqual(outcome.filteredCount, 10)
        XCTAssertEqual(outcome.keptOverflowCount, 0)
        XCTAssertEqual(outcome.filteredOverflowCount, 10)
        XCTAssertEqual(
            Set(stored.filter { !$0.inboxDismissed && $0.guid.hasPrefix("candidate-") }.map(\.guid)),
            Set((1...5).map { "candidate-\($0)" })
        )
        XCTAssertEqual(stored.filter { $0.guid.hasPrefix("candidate-") }.count, 15)
    }

    func testKeepMatchingAllFilteredRecordsRuntimeSafetyWarning() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/runtime-guard.xml"
        do {
            let context = ModelContext(container)
            let podcast = Podcast(feedURL: feedURL, title: "Host migrated", lastSeenPubDate: d1)
            let old = Episode(guid: "old", title: "Old", audioURL: "https://x/old.mp3", pubDate: d1)
            old.podcast = podcast
            context.insert(podcast)
            context.insert(old)
            let configuration = EpisodeFilterConfiguration(
                isEnabled: true,
                mode: .keepMatching,
                rules: [EpisodeFilterRule(name: "Long shows", minimumDurationMinutes: 45)]
            )
            try AppSettingIdentity.setValue(
                EpisodeFilterCodec.encode(configuration),
                for: SettingsKey.episodeFilterConfiguration(feedURL: feedURL),
                in: context
            )
            try context.save()
        }
        let candidates = (1...3).map { parsedEpisode("missing-duration-\($0)", d1.addingTimeInterval(Double($0))) }

        let outcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed(candidates)),
            autoQueueEnabled: false
        )
        let context = ModelContext(container)
        let stored = try context.fetch(FetchDescriptor<Episode>())

        XCTAssertEqual(outcome?.added, 0)
        XCTAssertEqual(outcome?.filteredCount, 3)
        XCTAssertTrue(outcome?.rejectedAllNewCandidates == true)
        XCTAssertTrue(stored.filter { $0.guid.hasPrefix("missing-duration-") }.allSatisfy(\.inboxDismissed))
        XCTAssertNotNil(
            LocalAppSettingIdentity.value(
                for: SettingsKey.episodeFilterSafetyWarning(feedURL: feedURL),
                in: context
            )
        )
    }

    func testBackgroundRefreshPersistsSafetyWarningReachableFromPodcastSettings() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/background-runtime-guard.xml"
        do {
            let context = ModelContext(container)
            let podcast = Podcast(feedURL: feedURL, title: "Background show", lastSeenPubDate: d1)
            let old = Episode(
                guid: "old", title: "Old", audioURL: "https://x/old.mp3", pubDate: d1
            )
            old.podcast = podcast
            context.insert(podcast)
            context.insert(old)
            let configuration = EpisodeFilterConfiguration(
                isEnabled: true,
                mode: .keepMatching,
                rules: [EpisodeFilterRule(name: "Full", titlePattern: "Full*")]
            )
            try AppSettingIdentity.setValue(
                EpisodeFilterCodec.encode(configuration),
                for: SettingsKey.episodeFilterConfiguration(feedURL: feedURL),
                in: context
            )
            try context.save()
        }
        var segment = parsedEpisode("segment", d2)
        segment.title = "Segment"

        let report = await FeedRefreshActor(modelContainer: container).refreshAllReport(
            feed: FakeFeed(parsedFeed([segment])),
            autoQueueEnabled: false,
            trigger: .backgroundTask,
            isCancelled: { false },
            onProgress: { _, _ in }
        )
        let settings = AppSettingsStore(context: ModelContext(container))

        XCTAssertTrue(report.results.first?.outcome.rejectedAllNewCandidates == true)
        XCTAssertTrue(settings.episodeFilterNeedsReview(forFeedURL: feedURL))
        XCTAssertNotNil(settings.episodeFilterSafetyWarning(forFeedURL: feedURL))
    }

    func testSyncedShellAlsoProtectsTenKeptSlotsFromFilteredSegments() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/synced-shell-filter.xml"
        do {
            let context = ModelContext(container)
            context.insert(Podcast(
                feedURL: feedURL,
                title: "Synced segments",
                lastSeenPubDate: d1
            ))
            let configuration = EpisodeFilterConfiguration(
                isEnabled: true,
                mode: .filterMatching,
                rules: [EpisodeFilterRule(name: "Segments", titlePattern: "Segment*")]
            )
            try AppSettingIdentity.setValue(
                EpisodeFilterCodec.encode(configuration),
                for: SettingsKey.episodeFilterConfiguration(feedURL: feedURL),
                in: context
            )
            try context.save()
        }
        let items = (1...12).flatMap { index -> [ParsedEpisode] in
            let date = d1.addingTimeInterval(Double(index * 100))
            var kept = parsedEpisode("shell-kept-\(index)", date)
            kept.title = "Full show \(index)"
            var filtered = parsedEpisode("shell-filtered-\(index)", date.addingTimeInterval(1))
            filtered.title = "Segment \(index)"
            return [kept, filtered]
        }

        let outcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed(items)),
            autoQueueEnabled: false
        )
        let stored = try episodes(container)

        XCTAssertEqual(outcome?.added, 10)
        XCTAssertEqual(outcome?.filteredCount, 10)
        XCTAssertEqual(stored.filter { $0.guid.hasPrefix("shell-kept-") }.count, 10)
        XCTAssertEqual(stored.filter { $0.guid.hasPrefix("shell-filtered-") }.count, 10)
    }

    func testFilteredEpisodeNeverAutoQueuesWhileKeptEpisodeStillDoes() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/filtered-auto-queue.xml"
        do {
            let context = ModelContext(container)
            let podcast = Podcast(
                feedURL: feedURL,
                title: "Auto queue segments",
                autoQueue: true,
                lastSeenPubDate: d1
            )
            let old = Episode(guid: "old", title: "Old", audioURL: "https://x/old.mp3", pubDate: d1)
            old.podcast = podcast
            context.insert(podcast)
            context.insert(old)
            let configuration = EpisodeFilterConfiguration(
                isEnabled: true,
                mode: .filterMatching,
                rules: [EpisodeFilterRule(name: "Segments", titlePattern: "Segment*")]
            )
            try AppSettingIdentity.setValue(
                EpisodeFilterCodec.encode(configuration),
                for: SettingsKey.episodeFilterConfiguration(feedURL: feedURL),
                in: context
            )
            try context.save()
        }
        var kept = parsedEpisode("kept", d2)
        kept.title = "Full show"
        var filtered = parsedEpisode("filtered", d3)
        filtered.title = "Segment one"

        let outcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed([kept, filtered])),
            autoQueueEnabled: true
        )
        let stored = try episodes(container)
        let keptEpisode = try XCTUnwrap(stored.first { $0.guid == "kept" })
        let filteredEpisode = try XCTUnwrap(stored.first { $0.guid == "filtered" })

        XCTAssertEqual(outcome?.newEpisodeIDs.count, 1)
        XCTAssertEqual(keptEpisode.status, .inQueue)
        XCTAssertNotNil(keptEpisode.queueItem)
        XCTAssertTrue(keptEpisode.inboxDismissed)
        XCTAssertEqual(filteredEpisode.status, .newEpisode)
        XCTAssertNil(filteredEpisode.queueItem)
        XCTAssertTrue(filteredEpisode.inboxDismissed)
    }

    /// Regression for #778: two entries with the same GUID in one response must
    /// be collapsed before either unsaved row is inserted. Reversing their feed
    /// order selects the same canonical payload.
    func testActorRefreshDeduplicatesGUIDWithinSingleResponse() async throws {
        func refresh(with items: [ParsedEpisode]) async throws -> (Int, String) {
            let container = cleanContainer()
            let seedContext = ModelContext(container)
            seedContext.insert(Podcast(
                feedURL: "https://x/feed.xml", title: "Show", lastSeenPubDate: d1
            ))
            try seedContext.save()

            let outcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
                feedURL: "https://x/feed.xml", feed: FakeFeed(parsedFeed(items)),
                autoQueueEnabled: false
            )
            let stored = try episodes(container)
            return (try XCTUnwrap(outcome).added, try XCTUnwrap(stored.first).audioURL)
        }

        let a = parsedEpisode("duplicate", d2, audioURL: "https://x/z.mp3")
        let b = parsedEpisode("duplicate", d2, audioURL: "https://x/a.mp3")
        let forward = try await refresh(with: [a, b])
        let reversed = try await refresh(with: [b, a])

        XCTAssertEqual(forward.0, 1)
        XCTAssertEqual(reversed.0, 1)
        XCTAssertEqual(forward.1, "https://x/a.mp3")
        XCTAssertEqual(reversed.1, forward.1, "Winner must not depend on feed item order")
    }

    /// A freshly-migrated shell (no episodes, no mark) backfills its whole catalog
    /// pre-dismissed and is flagged as a backfill (never notifies).
    func testActorBackfillsMigratedShellPreDismissed() async throws {
        let container = cleanContainer()
        do {
            let seedCtx = ModelContext(container)
            seedCtx.insert(Podcast(feedURL: "https://x/feed.xml", title: "Shell"))
            try seedCtx.save()
        }
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1), parsedEpisode("b", d2)]))

        let outcome = try await actor.refreshOne(feedURL: "https://x/feed.xml", feed: fetcher, autoQueueEnabled: false)

        XCTAssertTrue(outcome?.wasBackfill == true)
        let stored = try episodes(container)
        XCTAssertEqual(stored.count, 2)
        XCTAssertTrue(stored.allSatisfy { $0.inboxDismissed }, "Backlog pre-dismissed")
    }

    /// #778 covers migrated shells as well: their first full-catalog backfill
    /// must not persist duplicate GUIDs from one malformed feed response.
    func testActorBackfillDeduplicatesGUIDWithinSingleResponse() async throws {
        let container = cleanContainer()
        let seedContext = ModelContext(container)
        seedContext.insert(Podcast(feedURL: "https://x/feed.xml", title: "Shell"))
        try seedContext.save()

        let first = parsedEpisode("duplicate", d1, audioURL: "https://x/old.mp3")
        let newer = parsedEpisode("duplicate", d2, audioURL: "https://x/newer.mp3")
        let outcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
            feedURL: "https://x/feed.xml", feed: FakeFeed(parsedFeed([first, newer])),
            autoQueueEnabled: false
        )

        let stored = try episodes(container)
        XCTAssertTrue(outcome?.wasBackfill == true)
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.guid, "duplicate")
        XCTAssertEqual(stored.first?.audioURL, "https://x/newer.mp3")
    }

    /// A compact CloudKit subscription carries a feed high-water mark but no
    /// episode relationships. Its first local refresh must create a bounded,
    /// useful catalog without treating pre-mark history as newly published.
    func testActorSeedsSyncedShellWithTenRecentEpisodes() async throws {
        let container = cleanContainer()
        let mark = Date(timeIntervalSince1970: 1_700_020_000)
        do {
            let seedContext = ModelContext(container)
            seedContext.insert(Podcast(
                feedURL: "https://x/feed.xml", title: "Cloud shell",
                lastSeenPubDate: mark
            ))
            try seedContext.save()
        }
        let items = (1...25).map { index in
            parsedEpisode(
                "episode-\(index)",
                Date(timeIntervalSince1970: 1_700_000_000 + Double(index * 1_000))
            )
        }

        let outcome = try await FeedRefreshActor(modelContainer: container).refreshOne(
            feedURL: "https://x/feed.xml",
            feed: FakeFeed(parsedFeed(items)),
            autoQueueEnabled: false
        )

        let stored = try episodes(container)
        XCTAssertEqual(stored.count, 10, "A synced shell seeds a bounded recent catalog")
        XCTAssertEqual(
            Set(stored.map(\.guid)),
            Set((16...25).map { "episode-\($0)" })
        )
        XCTAssertEqual(outcome?.added, 5, "Only episodes newer than the transferred mark are new")
        XCTAssertEqual(
            Set(stored.filter { !$0.inboxDismissed }.map(\.guid)),
            Set((21...25).map { "episode-\($0)" })
        )
        XCTAssertEqual(
            try ModelContext(container).fetch(FetchDescriptor<Podcast>()).first?.lastSeenPubDate,
            Date(timeIntervalSince1970: 1_700_025_000)
        )
    }

    // MARK: subscribe (off the caller's context)

    /// Subscribing inserts the podcast + every episode on the actor's OWN
    /// background context (read back via a fresh independent context), with the
    /// backlog dismissed when the seed count is 0 and the high-water mark seeded to
    /// the newest non-future pub date (#296).
    func testActorSubscribeInsertsPodcastAndBacklogOffTheCallerContext() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1), parsedEpisode("b", d2)]))

        // seed 0 = dismiss the whole backlog (the legacy behavior this asserts).
        let result = try await actor.subscribe(feedURL: "https://x/feed.xml", feed: fetcher, inboxSeedCount: 0)

        XCTAssertFalse(result.alreadySubscribed)
        XCTAssertEqual(result.episodeIDs.count, 2)

        // Read back through an independent context: the actor persisted to the store.
        let freshCtx = ModelContext(container)
        let podcasts = try freshCtx.fetch(FetchDescriptor<Podcast>())
        XCTAssertEqual(podcasts.count, 1)
        let podcast = try XCTUnwrap(podcasts.first)
        XCTAssertEqual(podcast.title, "Show")
        XCTAssertEqual(podcast.author, "Host")
        XCTAssertEqual(podcast.episodes?.count, 2)
        XCTAssertTrue((podcast.episodes ?? []).allSatisfy { $0.inboxDismissed }, "Seed 0 dismisses the whole backlog")
        XCTAssertEqual(podcast.lastSeenPubDate, d2, "Mark seeded to newest pub date")
        XCTAssertNotNil(podcast.refreshedAt)
    }

    /// #778 also covers the fresh-subscription path that produced the historical
    /// Glenn Beck duplicates: one response GUID persists exactly one row.
    func testActorSubscribeDeduplicatesGUIDWithinSingleResponse() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let first = parsedEpisode("duplicate", d1, audioURL: "https://x/z.mp3")
        let newer = parsedEpisode("duplicate", d2, audioURL: "https://x/newer.mp3")

        let result = try await actor.subscribe(
            feedURL: "https://x/feed.xml",
            feed: FakeFeed(parsedFeed([first, newer])),
            inboxSeedCount: 0
        )

        let stored = try episodes(container)
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.guid, "duplicate")
        XCTAssertEqual(stored.first?.audioURL, "https://x/newer.mp3")
        XCTAssertEqual(result.episodeIDs.count, 1)
    }

    /// Subscribing with a seed count of N keeps the newest N non-future episodes in
    /// the inbox (`status == .newEpisode && !inboxDismissed`) and dismisses the
    /// older backlog — the core fix for the empty-inbox-on-subscribe parity gap.
    func testActorSubscribeSeedsNewestNIntoInbox() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        // Five episodes a<b<c<d<e by pub date; seed 2 keeps d and e.
        let d4 = d3.addingTimeInterval(100_000)
        let d5 = d4.addingTimeInterval(100_000)
        let fetcher = FakeFeed(parsedFeed([
            parsedEpisode("a", d1), parsedEpisode("b", d2), parsedEpisode("c", d3),
            parsedEpisode("d", d4), parsedEpisode("e", d5),
        ]))

        _ = try await actor.subscribe(feedURL: "https://x/feed.xml", feed: fetcher, inboxSeedCount: 2)

        let stored = try episodes(container)
        let seeded = stored.filter { !$0.inboxDismissed }
        XCTAssertEqual(Set(seeded.map(\.guid)), ["d", "e"], "Newest 2 seeded into inbox")
        XCTAssertTrue(seeded.allSatisfy { $0.status == .newEpisode }, "Seeded episodes are newEpisode")
        let dismissed = stored.filter { $0.inboxDismissed }
        XCTAssertEqual(Set(dismissed.map(\.guid)), ["a", "b", "c"], "Older backlog dismissed")
    }

    /// A seed count of -1 ("All") seeds the entire non-future backlog into the inbox.
    func testActorSubscribeSeedAllSeedsWholeBacklog() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1), parsedEpisode("b", d2), parsedEpisode("c", d3)]))

        _ = try await actor.subscribe(feedURL: "https://x/feed.xml", feed: fetcher, inboxSeedCount: -1)

        let stored = try episodes(container)
        XCTAssertTrue(stored.allSatisfy { !$0.inboxDismissed && $0.status == .newEpisode }, "Whole backlog seeded")
    }

    /// Future-dated episodes are never seeded into the inbox even when the seed
    /// count would otherwise include them (#296). With seed 3 and a feed of one
    /// real + one future episode, only the real one surfaces.
    func testActorSubscribeNeverSeedsFutureDatedEpisode() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let future = Date(timeIntervalSinceNow: 60 * 60 * 24 * 30) // 30 days ahead
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1), parsedEpisode("future", future)]))

        _ = try await actor.subscribe(feedURL: "https://x/feed.xml", feed: fetcher, inboxSeedCount: 3)

        let stored = try episodes(container)
        let seeded = stored.filter { !$0.inboxDismissed }
        XCTAssertEqual(Set(seeded.map(\.guid)), ["a"], "Only the non-future episode is seeded")
        let futureEp = try XCTUnwrap(stored.first { $0.guid == "future" })
        XCTAssertTrue(futureEp.inboxDismissed, "Future-dated episode stays dismissed")
    }

    /// Subscribing to an already-subscribed feed URL is idempotent: no fetch, no
    /// new rows, `alreadySubscribed == true`, and the existing podcast ID returned.
    func testActorSubscribeIsIdempotentByFeedURL() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1)]))

        let first = try await actor.subscribe(feedURL: "https://x/feed.xml", feed: fetcher, inboxSeedCount: 3)
        let second = try await actor.subscribe(feedURL: "https://x/feed.xml", feed: fetcher, inboxSeedCount: 3)

        XCTAssertFalse(first.alreadySubscribed)
        XCTAssertTrue(second.alreadySubscribed)
        XCTAssertEqual(first.podcastID, second.podcastID)
        XCTAssertTrue(second.episodeIDs.isEmpty, "Idempotent return inserts nothing")
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<Podcast>()).count, 1)
        XCTAssertEqual(try episodes(container).count, 1, "No duplicate episode rows")
    }

    /// A future-dated episode must not advance the high-water mark past real
    /// non-future episodes on subscribe (#296).
    func testActorSubscribeFutureDatedEpisodeDoesNotAdvanceMark() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let future = Date(timeIntervalSinceNow: 60 * 60 * 24 * 30) // 30 days ahead
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1), parsedEpisode("future", future)]))

        _ = try await actor.subscribe(feedURL: "https://x/feed.xml", feed: fetcher, inboxSeedCount: 3)

        let podcast = try XCTUnwrap(try ModelContext(container).fetch(FetchDescriptor<Podcast>()).first)
        XCTAssertEqual(podcast.lastSeenPubDate, d1, "Mark is newest NON-future date, not the future one")
    }

    // MARK: republished same-guid episodes (#397)
    func testRepublishAcrossLargeHistoryKeepsAutomaticRefreshBounded() async throws {
        let container = cleanContainer()
        let context = ModelContext(container)
        let url = "https://example.test/restamped"
        let show = Podcast(feedURL: url, title: "Show", lastSeenPubDate: d2)
        context.insert(show)
        var items: [ParsedEpisode] = []
        for i in 0..<5_000 {
            let id = String(i)
            let row = Episode(guid: id, title: id, audioURL: "https://x/\(id).mp3", pubDate: d1)
            row.podcast = show
            row.status = .played
            row.inboxDismissed = true
            context.insert(row)
            items.append(parsedEpisode(id, d3.addingTimeInterval(-Double(i))))
        }
        try context.save()
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed(items))
        for trigger in [FeedRefreshTrigger.foreground, .manualToolbar, .manualToolbar] {
            let start = ContinuousClock.now
            let report = await actor.refreshAllReport(
                feed: fetcher, autoQueueEnabled: true, trigger: trigger,
                isCancelled: { false }, onProgress: { _, _ in }
            )
            let result = try XCTUnwrap(report.results.first?.outcome)
            print("REPUBLISH5000", trigger, start.duration(to: .now), result.metadataUpdatedCount)
            XCTAssertEqual(result.added, 0)
            XCTAssertTrue(result.inboxReentryEpisodeIDs.isEmpty)
            XCTAssertNil(result.newestNewEpisodeGUID)
            XCTAssertFalse(result.didAutoQueue)
            XCTAssertTrue(result.correctedMedia.isEmpty)
        }
        let rows = try episodes(container)
        XCTAssertEqual(rows.count, items.count)
        XCTAssertEqual(rows.filter { $0.pubDate != d1 }.count, 50)
        XCTAssertTrue(rows.allSatisfy { $0.isPlayed && $0.inboxDismissed })
    }

    func testStartedRepublishDoesNotDisturbPlaybackOrDownloadedFile() async throws {
        let container = cleanContainer()
        let context = ModelContext(container)
        let url = "https://example.test/started"
        let show = Podcast(feedURL: url, title: "Show", lastSeenPubDate: d2)
        context.insert(show)
        let row = Episode(guid: "a", title: "Original", audioURL: "https://x/a.mp3", pubDate: d1)
        row.podcast = show
        row.positionSeconds = 42
        row.inboxDismissed = true
        context.insert(row)
        // Project download state under the permanent Episode identifier.
        try context.save()
        let name = "republished-\(UUID().uuidString).mp3"
        let file = try DownloadPaths.downloadsDirectory().appending(path: name)
        try Data("fixture".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        LocalStateStore.setDownloadStatus(.downloaded, on: row, in: context)
        LocalStateStore.setDownloadPath(name, on: row, in: context)
        try context.save()
        let actor = FeedRefreshActor(modelContainer: container)
        let before = try XCTUnwrap(try episodes(container).first)
        XCTAssertEqual(before.downloadStatus, .downloaded)
        XCTAssertEqual(before.downloadPath, name)
        let report = await actor.refreshAllReport(
            feed: FakeFeed(parsedFeed([parsedEpisode("a", d3)])), autoQueueEnabled: true,
            trigger: .foreground, isCancelled: { false }, onProgress: { _, _ in }
        )
        let result = try XCTUnwrap(report.results.first?.outcome)
        XCTAssertTrue(result.inboxReentryEpisodeIDs.isEmpty)
        XCTAssertTrue(result.correctedMedia.isEmpty)
        XCTAssertNil(result.newestNewEpisodeGUID)
        XCTAssertEqual(result.added, 0)
        let refreshed = try XCTUnwrap(try episodes(container).first)
        XCTAssertEqual(refreshed.title, "Ep a")
        XCTAssertEqual(refreshed.pubDate, d3)
        for date in [d3, d1, Date.now.addingTimeInterval(86_400)] {
            let item = date == d3 ? parsedEpisode("a", date)
                : parsedEpisode("a", date, audioURL: "https://x/obsolete.mp3")
            let outcome = try await actor.refreshOne(
                feedURL: url, feed: FakeFeed(parsedFeed([item])), autoQueueEnabled: true
            )
            XCTAssertEqual(outcome?.correctedMedia.count, 0)
            XCTAssertEqual(outcome?.metadataUpdatedCount, 0)
            XCTAssertEqual(outcome?.inboxReentryEpisodeIDs.count, 0)
            let read = ModelContext(container)
            let saved = try XCTUnwrap(read.fetch(FetchDescriptor<Episode>()).first)
            XCTAssertEqual(saved.pubDate, d3)
            XCTAssertEqual(saved.podcast?.lastSeenPubDate, d3)
            XCTAssertEqual(saved.positionSeconds, 42)
            XCTAssertTrue(saved.inboxDismissed)
            let local = try XCTUnwrap(ActiveDownload.rows(for: saved, in: read).first)
            XCTAssertEqual(local.downloadStatus, .downloaded)
            XCTAssertEqual(local.downloadPath, name)
            XCTAssertEqual(saved.downloadStatus, .downloaded)
            XCTAssertEqual(saved.downloadPath, name)
            XCTAssertEqual(saved.audioURL, "https://x/a.mp3")
            XCTAssertEqual(try Data(contentsOf: file), Data("fixture".utf8))
        }
    }

    func testLinkedRepublishRepairsLibraryAfterMarkAdvanced() async throws {
        for alreadyCorrected in [false, true] {
            let container = cleanContainer()
            let url = "https://example.test/feed"
            let guid = "https://example.test/?p=22207"
            let audio = "https://example.test/nt-1.mp3"
            var item = parsedEpisode(guid, d3, audioURL: audio)
            item.title = "Matthew 1; Luke 1"
            let seed = ModelContext(container)
            let show = Podcast(feedURL: url, title: "Show", lastSeenPubDate: d3)
            show.autoQueue = true
            seed.insert(show)
            let older = Episode(guid: "other", title: "Malachi", audioURL: "https://example.test/m.mp3", pubDate: d2)
            older.podcast = show
            seed.insert(older)
            let row = Episode(guid: guid, title: alreadyCorrected ? item.title : "Episode 184",
                              audioURL: alreadyCorrected ? audio : "https://example.test/184.mp3", pubDate: d1)
            row.podcast = show
            row.status = .played
            row.playedAt = d2
            row.positionSeconds = 321
            row.inboxDismissed = true
            seed.insert(row)
            seed.insert(Bookmark(episode: row, positionSeconds: 37))
            try ListeningPlacesEventJournal.stageLocalMutation(of: row, in: seed, deviceID: "fixture", now: d2)
            try seed.save()
            let place = try ListeningPlacesEventJournal.read(for: row, in: seed)
            guard case .event = place else { return XCTFail("Missing playback clock") }
            let actor = FeedRefreshActor(modelContainer: container)
            for pass in 0..<2 {
                let result = try await actor.refreshOne(
                    feedURL: url, feed: FakeFeed(parsedFeed([item, item])), autoQueueEnabled: true
                )
                XCTAssertEqual(result?.added, 0)
                XCTAssertEqual(result?.metadataUpdatedCount, pass == 0 ? 1 : 0)
                XCTAssertNil(result?.newestNewEpisodeGUID)
                XCTAssertEqual(result?.didAutoQueue, false)
                let read = ModelContext(container)
                let list = EpisodeListDataSource(context: read, podcastID: show.persistentModelID, podcastTitle: show.title)
                list.resetAndLoad(filter: .unheard, sort: .latestFirst, searchText: "")
                XCTAssertEqual(list.episodes.map(\.guid), ["other"])
                list.resetAndLoad(filter: .all, sort: .latestFirst, searchText: "")
                let rows = list.episodes
                XCTAssertEqual(rows.count, 2)
                XCTAssertEqual(rows.first?.guid, guid)
                let saved = try XCTUnwrap(rows.first { $0.guid == guid })
                XCTAssertEqual(saved.persistentModelID, row.persistentModelID)
                XCTAssertEqual(saved.pubDate, d3)
                XCTAssertEqual(saved.audioURL, audio)
                XCTAssertEqual(saved.positionSeconds, 321)
                XCTAssertEqual(saved.bookmarks?.first?.positionSeconds, 37)
                XCTAssertEqual(saved.playedAt, d2)
                XCTAssertEqual(try ListeningPlacesEventJournal.read(for: saved, in: read), place)
                XCTAssertTrue(saved.inboxDismissed)
                XCTAssertNil(saved.queueItem)
                let label = EpisodeRowLabel.label(episodeTitle: saved.title, podcastName: nil,
                                                  isPlayed: saved.isPlayed, pubDate: saved.pubDate)
                XCTAssertEqual(label, "Matthew 1; Luke 1, Played, " + d3.formatted(date: .abbreviated, time: .omitted))
            }
        }
    }


    /// A republished episode (same guid, newer pubDate) that is unplayed and not
    /// queued is re-surfaced: status flips back to `.newEpisode`, `inboxDismissed`
    /// clears, and the stored `pubDate` advances to the new value.
    func testActorRefreshResurfacesRepublishedUnplayedEpisode() async throws {
        let container = cleanContainer()
        do {
            let seedCtx = ModelContext(container)
            let podcast = Podcast(feedURL: "https://x/feed.xml", title: "Show", lastSeenPubDate: d2)
            let a = Episode(guid: "a", title: "a", audioURL: "https://x/a.mp3", pubDate: d1)
            a.podcast = podcast
            a.status = .newEpisode
            a.inboxDismissed = true // previously read/dismissed
            seedCtx.insert(podcast)
            seedCtx.insert(a)
            try seedCtx.save()
        }

        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d3)])) // republished, newer pubDate
        let outcome = try await actor.refreshOne(
            feedURL: "https://x/feed.xml", feed: fetcher, autoQueueEnabled: false
        )

        let stored = try episodes(container)
        let a = try XCTUnwrap(stored.first { $0.guid == "a" })
        XCTAssertEqual(a.pubDate, d3, "pubDate advances to the republished value")
        XCTAssertEqual(a.status, .newEpisode)
        XCTAssertFalse(a.inboxDismissed, "Re-surfaced into the inbox")
        XCTAssertEqual(outcome?.added, 0, "Republish is not counted as a new episode")
        XCTAssertNil(outcome?.newestNewEpisodeGUID, "Republish never triggers the notification path")
    }

    /// A played episode is never re-surfaced by a republish, even with a newer
    /// pubDate — only its Library metadata advances.
    func testActorRefreshDoesNotResurfacePlayedEpisode() async throws {
        let container = cleanContainer()
        do {
            let seedCtx = ModelContext(container)
            let podcast = Podcast(feedURL: "https://x/feed.xml", title: "Show", lastSeenPubDate: d2)
            let a = Episode(guid: "a", title: "a", audioURL: "https://x/a.mp3", pubDate: d1)
            a.podcast = podcast
            a.status = .played
            a.inboxDismissed = true
            seedCtx.insert(podcast)
            seedCtx.insert(a)
            try seedCtx.save()
        }

        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d3)]))
        _ = try await actor.refreshOne(feedURL: "https://x/feed.xml", feed: fetcher, autoQueueEnabled: false)

        let stored = try episodes(container)
        let a = try XCTUnwrap(stored.first { $0.guid == "a" })
        XCTAssertEqual(a.pubDate, d3, "Played episode advances in the Library")
        XCTAssertEqual(a.status, .played, "Played status is untouched")
        XCTAssertTrue(a.inboxDismissed, "Not re-surfaced")
    }

    /// A queued episode is never re-surfaced by a republish, even with a newer
    /// pubDate and unplayed status.
    func testActorRefreshDoesNotResurfaceQueuedEpisode() async throws {
        let container = cleanContainer()
        do {
            let seedCtx = ModelContext(container)
            let podcast = Podcast(feedURL: "https://x/feed.xml", title: "Show", lastSeenPubDate: d2)
            let a = Episode(guid: "a", title: "a", audioURL: "https://x/a.mp3", pubDate: d1)
            a.podcast = podcast
            a.status = .inQueue
            a.inboxDismissed = true
            let queueItem = QueueItem(episode: a, position: 0)
            seedCtx.insert(podcast)
            seedCtx.insert(a)
            seedCtx.insert(queueItem)
            try seedCtx.save()
        }

        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d3)]))
        _ = try await actor.refreshOne(feedURL: "https://x/feed.xml", feed: fetcher, autoQueueEnabled: false)

        let stored = try episodes(container)
        let a = try XCTUnwrap(stored.first { $0.guid == "a" })
        XCTAssertEqual(a.pubDate, d3, "Queued episode advances in the Library")
        XCTAssertNotNil(a.queueItem, "Still queued")
        XCTAssertTrue(a.inboxDismissed, "Not re-surfaced")
    }

    func testForegroundRefreshSkipsUnchangedPublicationMarkButPersistsAdvance() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let context = ModelContext(container)
        let url = "https://example.test/stable.xml"
        let podcast = Podcast(feedURL: url, title: "Stable", lastSeenPubDate: d2)
        context.insert(podcast)
        let episode = Episode(guid: "known", title: "Known", audioURL: "https://example.test/audio", pubDate: d2)
        episode.podcast = podcast
        context.insert(episode)
        try context.save()

        let id = podcast.persistentModelID
        let wrotePodcast = OSAllocatedUnfairLock(initialState: false)
        let token = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: nil, queue: nil
        ) { note in
            let key = ModelContext.NotificationKey.updatedIdentifiers
            let value = note.userInfo?[key] ?? note.userInfo?[key.rawValue]
            let updates = (value as? [PersistentIdentifier]) ?? Array(value as? Set<PersistentIdentifier> ?? [])
            if updates.contains(id) {
                wrotePodcast.withLock { $0 = true }
            }
        }
        defer { NotificationCenter.default.removeObserver(token) }

        let actor = await FeedRefreshActor.makeBackground(modelContainer: container)
        let report = await actor.refreshAllReport(
            feed: FakeFeed(parsedFeed([parsedEpisode("known", d2)])),
            autoQueueEnabled: false, trigger: .foreground,
            isCancelled: { false }, onProgress: { _, _ in }
        )
        XCTAssertEqual(report.results.count, 1)
        XCTAssertEqual(report.results.first?.outcome.added, 0)
        let fresh = ModelContext(container)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<Podcast>()).first?.lastSeenPubDate, d2)
        XCTAssertNotNil(try fresh.fetch(FetchDescriptor<LocalPodcastState>()).first?.refreshedAt)
        XCTAssertFalse(wrotePodcast.withLock { $0 })

        // A genuinely newer episode must still advance the mark and notify observers.
        let advanced = await actor.refreshAllReport(
            feed: FakeFeed(parsedFeed([parsedEpisode("new", d3), parsedEpisode("known", d2)])),
            autoQueueEnabled: false, trigger: .foreground,
            isCancelled: { false }, onProgress: { _, _ in }
        )
        XCTAssertEqual(advanced.results.first?.outcome.added, 1)
        let updated = try ModelContext(container).fetch(FetchDescriptor<Podcast>())
        XCTAssertEqual(updated.first?.lastSeenPubDate, d3)
        XCTAssertTrue(wrotePodcast.withLock { $0 })
    }

    /// A same-guid item whose pubDate is NOT newer than the stored value (or is
    /// future-dated) leaves the existing episode untouched.
    func testActorRefreshIgnoresNonNewerOrFutureDatedRepublish() async throws {
        let container = cleanContainer()
        do {
            let seedCtx = ModelContext(container)
            let podcast = Podcast(feedURL: "https://x/feed.xml", title: "Show", lastSeenPubDate: d2)
            let a = Episode(guid: "a", title: "a", audioURL: "https://x/a.mp3", pubDate: d2)
            a.podcast = podcast
            a.status = .newEpisode
            a.inboxDismissed = true
            seedCtx.insert(podcast)
            seedCtx.insert(a)
            try seedCtx.save()
        }

        let actor = FeedRefreshActor(modelContainer: container)
        let future = Date(timeIntervalSinceNow: 60 * 60 * 24 * 30) // 30 days ahead
        // Same guid with an OLDER pubDate (d1 < d2) — not newer, so no change.
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1)]))
        _ = try await actor.refreshOne(feedURL: "https://x/feed.xml", feed: fetcher, autoQueueEnabled: false)
        var stored = try episodes(container)
        var a = try XCTUnwrap(stored.first { $0.guid == "a" })
        XCTAssertEqual(a.pubDate, d2, "Older pubDate does not overwrite the stored value")
        XCTAssertTrue(a.inboxDismissed, "Not re-surfaced")

        // Same guid with a FUTURE pubDate — never re-surfaced (#296 guard).
        let futureFetcher = FakeFeed(parsedFeed([parsedEpisode("a", future)]))
        _ = try await actor.refreshOne(feedURL: "https://x/feed.xml", feed: futureFetcher, autoQueueEnabled: false)
        stored = try episodes(container)
        a = try XCTUnwrap(stored.first { $0.guid == "a" })
        XCTAssertEqual(a.pubDate, d2, "Future-dated republish does not overwrite the stored value")
        XCTAssertTrue(a.inboxDismissed, "Not re-surfaced")
    }

    /// `refreshAll` walks every subscription and reports progress, persisting to
    /// the store readable from a fresh context.
    func testActorRefreshAllProcessesEveryFeedAndPersists() async throws {
        let container = cleanContainer()
        do {
            let seedCtx = ModelContext(container)
            for i in 0..<3 {
                seedCtx.insert(Podcast(feedURL: "https://x/feed\(i).xml", title: "Show \(i)", lastSeenPubDate: d1))
            }
            try seedCtx.save()
        }
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1), parsedEpisode("b", d2)]))
        let recorder = ProgressBox()

        let results = await actor.refreshAll(
            feed: fetcher,
            autoQueueEnabled: false,
            isCancelled: { false },
            onProgress: { completed, total in
                recorder.calls += 1
                recorder.lastCompleted = completed
                recorder.lastTotal = total
            }
        )

        XCTAssertEqual(results.count, 3, "One result per subscription")
        XCTAssertEqual(recorder.calls, 3)
        XCTAssertEqual(recorder.lastCompleted, 3)
        XCTAssertEqual(recorder.lastTotal, 3)
        // Each of the three feeds gained episode "b"; read via a fresh context.
        XCTAssertEqual(try episodes(container).filter { $0.guid == "b" }.count, 3)
    }

    /// A failed first-content checkpoint must be discarded before later feeds
    /// are applied. SwiftData otherwise leaves the failed graph dirty and every
    /// later save retries it.
    func testActorRefreshAllRollsBackFailedBatchAndLaterBatchPersists() async throws {
        let container = cleanContainer()
        do {
            let seedContext = ModelContext(container)
            for index in 0..<15 {
                let podcast = Podcast(
                    feedURL: "https://x/rollback-\(index).xml",
                    title: "Show \(index)",
                    lastSeenPubDate: d1
                )
                let oldEpisode = Episode(
                    guid: "old", title: "Old", audioURL: "https://x/old.mp3", pubDate: d1
                )
                oldEpisode.podcast = podcast
                seedContext.insert(podcast)
                seedContext.insert(oldEpisode)
            }
            try seedContext.save()
        }
        let actor = FeedRefreshActor(modelContainer: container)
        await actor.forceNextSaveFailureForTesting()

        let report = await actor.refreshAllReport(
            feed: FakeFeed(parsedFeed([parsedEpisode("new", d2)])),
            autoQueueEnabled: false,
            isCancelled: { false },
            onProgress: { _, _ in }
        )

        let durableNewEpisodes = try episodes(container).filter { $0.guid == "new" }
        let hasPendingChanges = await actor.hasPendingChangesForTesting()
        XCTAssertEqual(durableNewEpisodes.count, 14, "Only later successful checkpoints persist")
        XCTAssertFalse(hasPendingChanges)
        XCTAssertEqual(report.results.count, 14, "Unsaved feeds must not be reported as successful")
        XCTAssertEqual(report.failed, 1)
        XCTAssertEqual(report.failures.count, 1)
        XCTAssertEqual(report.failures.first?.reason, "Could not save refresh changes.")
        XCTAssertEqual(report.intendedInsertions, 15)
        XCTAssertEqual(report.durableInsertions, 14)
    }

    /// Whole-library refresh opens its three-request window immediately and never
    /// exceeds it.
    func testActorRefreshAllBoundsNetworkConcurrencyAtThree() async throws {
        let container = cleanContainer()
        do {
            let seedContext = ModelContext(container)
            for index in 0..<7 {
                seedContext.insert(Podcast(
                    feedURL: "https://x/feed\(index).xml",
                    title: "Show \(index)",
                    lastSeenPubDate: d1
                ))
            }
            try seedContext.save()
        }
        let fetcher = RefreshConcurrencyFeed(parsedFeed([parsedEpisode("a", d1)]))

        let results = await FeedRefreshActor(modelContainer: container).refreshAll(
            feed: fetcher,
            autoQueueEnabled: false,
            isCancelled: { false },
            onProgress: { _, _ in }
        )

        let maximumActiveFetches = await fetcher.maximumActiveFetches()
        XCTAssertEqual(results.count, 7)
        XCTAssertEqual(maximumActiveFetches, 3)
    }

    func testForegroundRefreshUsesOneFetchToProtectInteraction() async throws {
        let container = cleanContainer()
        do {
            let seedContext = ModelContext(container)
            for index in 0..<4 {
                seedContext.insert(Podcast(
                    feedURL: "https://x/foreground-\(index).xml",
                    title: "Show \(index)",
                    lastSeenPubDate: d1
                ))
            }
            try seedContext.save()
        }
        let fetcher = RefreshConcurrencyFeed(
            parsedFeed([parsedEpisode("a", d1)]),
            rendezvousCount: 1
        )

        let results = await FeedRefreshActor(modelContainer: container).refreshAll(
            feed: fetcher,
            autoQueueEnabled: false,
            trigger: .foreground,
            isCancelled: { false },
            onProgress: { _, _ in }
        )

        let maximumActiveFetches = await fetcher.maximumActiveFetches()
        XCTAssertEqual(results.count, 4)
        XCTAssertEqual(maximumActiveFetches, 1)
    }

    func testActorRefreshFailureReportsPodcastTitleAndReason() async throws {
        final class FailingFeed: FeedFetching, @unchecked Sendable {
            func fetch(_ urlString: String) async throws -> ParsedFeed {
                throw URLError(.timedOut)
            }
        }
        let container = cleanContainer()
        let context = ModelContext(container)
        context.insert(Podcast(
            feedURL: "https://example.com/failing.xml",
            title: "The Failing Show",
            lastSeenPubDate: d1
        ))
        try context.save()

        let report = await FeedRefreshActor(modelContainer: container).refreshAllReport(
            feed: FailingFeed(),
            autoQueueEnabled: false,
            isCancelled: { false },
            onProgress: { _, _ in }
        )

        XCTAssertEqual(report.failed, 1)
        XCTAssertEqual(report.failures, [FeedRefreshFailure(
            feedURL: "https://example.com/failing.xml",
            podcastTitle: "The Failing Show",
            reason: FeedCheckFailure.reason(for: URLError(.timedOut))
        )])
    }

    func testRollingWindowStartsNextFetchWithoutWaitingForSlowSiblings() async throws {
        let container = cleanContainer()
        do {
            let context = ModelContext(container)
            for index in 0..<6 {
                context.insert(Podcast(
                    feedURL: "https://x/rolling-\(index).xml",
                    title: "Rolling \(index)",
                    lastSeenPubDate: d1
                ))
            }
            try context.save()
        }
        let fetcher = RollingWindowProbeFeed(parsedFeed([parsedEpisode("existing", d1)]))
        let refresh = Task { @concurrent in
            await FeedRefreshActor(modelContainer: container).refreshAll(
                feed: fetcher,
                autoQueueEnabled: false,
                isCancelled: { false },
                onProgress: { _, _ in }
            )
        }

        var startedFifth = false
        for _ in 0..<100 {
            if await fetcher.fetchCount() >= 5 {
                startedFifth = true
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        await fetcher.releaseBlockedFetches()
        let results = await refresh.value

        XCTAssertTrue(
            startedFifth,
            "A completed slot should start feed five while feeds two and three remain slow"
        )
        XCTAssertEqual(results.count, 6)
    }

    func testNotModifiedMarksRefreshedWithoutEpisodeMutation() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/not-modified.xml"
        do {
            let context = ModelContext(container)
            let podcast = Podcast(
                feedURL: feedURL,
                title: "Unchanged",
                lastSeenPubDate: d1
            )
            let episode = Episode(
                guid: "existing",
                title: "Existing",
                audioURL: "https://x/existing.mp3",
                pubDate: d1
            )
            episode.podcast = podcast
            context.insert(podcast)
            context.insert(episode)
            try FeedRefreshValidatorStore.set(
                FeedHTTPValidators(etag: "\"old\"", lastModified: nil, representationURL: nil),
                feedURL: feedURL,
                in: context
            )
            try context.save()
        }
        let replacement = FeedHTTPValidators(
            etag: "\"confirmed\"",
            lastModified: "today",
            representationURL: feedURL
        )

        let report = await FeedRefreshActor(modelContainer: container).refreshAllReport(
            feed: NotModifiedFeed(validators: replacement),
            autoQueueEnabled: false,
            trigger: .backgroundTask,
            isCancelled: { false },
            onProgress: { _, _ in }
        )
        let context = ModelContext(container)
        let localState = try context.fetch(FetchDescriptor<LocalPodcastState>())

        XCTAssertEqual(report.results.count, 1)
        XCTAssertTrue(report.results[0].wasNotModified)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Episode>()), 1)
        XCTAssertNotNil(localState.first?.refreshedAt)
        XCTAssertEqual(
            FeedRefreshValidatorStore.validators(feedURL: feedURL, in: context),
            replacement
        )
    }

    func testActorRefreshAllSurfacesFirstDurableBatchBeforeCompletion() async throws {
        let container = cleanContainer()
        let urls = (0..<12).map { "https://x/feed\($0).xml" }
        do {
            let seedContext = ModelContext(container)
            for (index, url) in urls.enumerated() {
                seedContext.insert(Podcast(
                    feedURL: url,
                    title: "Show \(index)",
                    lastSeenPubDate: d1
                ))
            }
            try seedContext.save()
        }
        let feeds = Dictionary(uniqueKeysWithValues: urls.enumerated().map { index, url in
            (url, parsedFeed([parsedEpisode("new-\(index)", d2)]))
        })
        var completed = 0
        var inboxChangeProgress: [Int] = []

        let report = await FeedRefreshActor(modelContainer: container).refreshAllReport(
            feed: OutOfOrderDistinctFeed(feeds: feeds),
            autoQueueEnabled: false,
            isCancelled: { false },
            onProgress: { current, _ in completed = current },
            onInboxChange: { inboxChangeProgress.append(completed) }
        )

        let saved = try ModelContext(container).fetch(FetchDescriptor<Podcast>())
        XCTAssertEqual(report.results.count, urls.count)
        for result in report.results {
            let show = try XCTUnwrap(saved.first { $0.feedURL == result.feedURL })
            XCTAssertEqual(result.podcastID, show.persistentModelID)
        }
        XCTAssertEqual(report.durableInsertions, urls.count)
        XCTAssertEqual(inboxChangeProgress.count, 2)
        XCTAssertLessThan(inboxChangeProgress[0], urls.count)
        XCTAssertEqual(inboxChangeProgress[1], urls.count)
        XCTAssertEqual(try episodes(container).count, urls.count)
    }

    /// Each concurrent response is applied to the podcast identified by the
    /// URL captured in that request, even when later requests finish first.
    func testActorRefreshAllCorrelatesOutOfOrderResultsByRequestedFeedURL() async throws {
        let container = cleanContainer()
        let urls = (0..<4).map { "https://x/feed\($0).xml" }
        do {
            let seedContext = ModelContext(container)
            for (index, url) in urls.enumerated() {
                let podcast = Podcast(feedURL: url, title: "Show \(index)", lastSeenPubDate: d1)
                let existing = parsedEpisode("old-\(index)", d1)
                let episode = Episode(
                    guid: existing.guid,
                    title: existing.title,
                    audioURL: existing.audioURL,
                    pubDate: existing.pubDate
                )
                episode.podcast = podcast
                seedContext.insert(podcast)
                seedContext.insert(episode)
            }
            try seedContext.save()
        }
        let feeds = Dictionary(uniqueKeysWithValues: urls.enumerated().map { index, url in
            (url, parsedFeed([parsedEpisode("new-\(index)", d2)]))
        })

        _ = await FeedRefreshActor(modelContainer: container).refreshAll(
            feed: OutOfOrderDistinctFeed(feeds: feeds),
            autoQueueEnabled: false,
            isCancelled: { false },
            onProgress: { _, _ in }
        )

        let stored = try episodes(container)
        for (index, url) in urls.enumerated() {
            XCTAssertEqual(
                stored.filter { $0.podcast?.feedURL == url }.map(\.guid).sorted(),
                ["new-\(index)", "old-\(index)"]
            )
        }
    }

    // MARK: subscribeAll (bulk OPML path)

    func testCatalogPromotionSaveFailureRollsBackAndRetryPreservesIdentity() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/catalog-promotion.xml"
        let seed = ModelContext(container)
        let podcast = Podcast(
            feedURL: feedURL, title: "Catalog",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue
        )
        let episode = Episode(
            guid: "a", title: "Catalog episode", audioURL: "https://x/a.mp3",
            pubDate: d1, status: .inQueue, positionSeconds: 75,
            inboxDismissed: true
        )
        episode.podcast = podcast
        seed.insert(podcast)
        seed.insert(episode)
        seed.insert(QueueItem(episode: episode, position: 2))
        try PendingCloudRemoteActivationIntent.set(feedURL: feedURL, in: seed)
        try seed.save()
        let podcastID = podcast.persistentModelID
        let actor = FeedRefreshActor(modelContainer: container)
        await actor.forceNextSaveFailureForTesting()

        do {
            _ = try await actor.subscribe(
                feedURL: feedURL,
                feed: FakeFeed(parsedFeed([
                    parsedEpisode("a", d2), parsedEpisode("b", d3),
                ])),
                inboxSeedCount: 3
            )
            XCTFail("Expected the injected mirrored save to fail")
        } catch { }

        var assertion = ModelContext(container)
        var stored = try XCTUnwrap(assertion.fetch(FetchDescriptor<Podcast>()).first)
        XCTAssertEqual(stored.persistentModelID, podcastID)
        XCTAssertFalse(stored.isFollowed)
        XCTAssertEqual(try assertion.fetchCount(FetchDescriptor<Episode>()), 1)
        XCTAssertEqual(stored.episodes?.first?.positionSeconds, 75)
        XCTAssertEqual(stored.episodes?.first?.queueItem?.position, 2)
        XCTAssertFalse(try PendingCloudFollowIntent.exists(feedURL: feedURL, in: assertion))
        XCTAssertTrue(try PendingCloudRemoteActivationIntent.exists(feedURL: feedURL, in: assertion))
        let hasPendingChanges = await actor.hasPendingChangesForTesting()
        XCTAssertFalse(hasPendingChanges)

        _ = try await actor.subscribe(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed([
                parsedEpisode("a", d2), parsedEpisode("b", d3),
            ])),
            inboxSeedCount: 3
        )
        assertion = ModelContext(container)
        stored = try XCTUnwrap(assertion.fetch(FetchDescriptor<Podcast>()).first)
        XCTAssertEqual(stored.persistentModelID, podcastID)
        XCTAssertTrue(stored.isFollowed)
        XCTAssertEqual(try assertion.fetchCount(FetchDescriptor<Episode>()), 2)
        XCTAssertEqual(stored.episodes?.first { $0.guid == "a" }?.positionSeconds, 75)
        XCTAssertEqual(stored.episodes?.first { $0.guid == "a" }?.queueItem?.position, 2)
        XCTAssertFalse(try PendingCloudRemoteActivationIntent.exists(feedURL: feedURL, in: assertion))
    }

    func testBulkSaveFailureRetainsConcurrentAlreadyFollowedResult() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        await actor.forceNextSaveFailureForTesting()
        let followedURL = "https://x/concurrent-followed.xml"
        let failedURL = "https://x/rolled-back.xml"
        let fetcher = BlockingBulkFeed(
            blockedURL: followedURL,
            feed: parsedFeed([parsedEpisode("episode", d1)])
        )
        let task = Task {
            await actor.subscribeAllReport(
                feedURLs: [followedURL, failedURL],
                feed: fetcher,
                inboxSeedCount: 3,
                maximumFollowedCount: nil
            )
        }
        await fetcher.waitUntilBlockedFetchStarts()
        let concurrentContext = ModelContext(container)
        concurrentContext.insert(Podcast(feedURL: followedURL, title: "Peer Follow"))
        try concurrentContext.save()
        await fetcher.releaseBlockedFetch()
        let report = await task.value
        XCTAssertEqual(report.results.count, 1)
        XCTAssertEqual(report.results.first?.feedURL, followedURL)
        XCTAssertTrue(report.results.first?.alreadySubscribed == true)
        XCTAssertEqual(report.failed, 1)
        XCTAssertEqual(report.skippedForCap, 0)
        let stored = try ModelContext(container).fetch(FetchDescriptor<Podcast>())
        XCTAssertEqual(stored.map(\.feedURL), [followedURL])
    }
    func testBulkZeroSlotDecisionRetainsConcurrentFollowWithoutFetchingIt() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let followedURL = "https://x/peer-filled-slot.xml"
        let skippedURL = "https://x/still-new.xml"
        let fetcher = RecordingFeed(parsedFeed([parsedEpisode("never", d1)]))

        await SubscriptionCapacityWriteGate.shared.acquire()
        let task = Task {
            await actor.subscribeAllReport(
                feedURLs: [followedURL, skippedURL],
                feed: fetcher,
                inboxSeedCount: 3,
                maximumFollowedCount: 1
            )
        }
        await Task.yield()
        let peerContext = ModelContext(container)
        peerContext.insert(Podcast(feedURL: followedURL, title: "Peer Follow"))
        try peerContext.save()
        await SubscriptionCapacityWriteGate.shared.release()
        let report = await task.value
        XCTAssertEqual(report.results.map(\.feedURL), [followedURL])
        XCTAssertTrue(report.results.first?.alreadySubscribed == true)
        XCTAssertEqual(report.skippedForCap, 1)
        XCTAssertEqual(report.failed, 0)
        let fetchedURLs = await fetcher.allURLs()
        XCTAssertTrue(fetchedURLs.isEmpty)
    }
    /// Bulk subscribe inserts every feed's podcast + backlog on the actor's own
    /// background context, returns one result per feed in input order, and reports
    /// progress with increasing completed counts up to total.
    func testActorSubscribeAllInsertsEveryFeedAndReportsProgress() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1), parsedEpisode("b", d2)]))
        let urls = (0..<12).map { "https://x/feed\($0).xml" } // > saveBatchSize (10) to exercise batching
        let recorder = ProgressBox()

        let results = await actor.subscribeAll(
            feedURLs: urls,
            feed: fetcher,
            inboxSeedCount: 3,
            onProgress: { completed, total, _ in
                recorder.calls += 1
                recorder.lastCompleted = completed
                recorder.lastTotal = total
            }
        )

        XCTAssertEqual(results.count, 12)
        XCTAssertTrue(results.allSatisfy { !$0.alreadySubscribed })
        XCTAssertEqual(recorder.calls, 12)
        XCTAssertEqual(recorder.lastCompleted, 12)
        XCTAssertEqual(recorder.lastTotal, 12)
        // Read back through a fresh context: all 12 podcasts persisted (batched saves).
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<Podcast>()).count, 12)
        XCTAssertEqual(try episodes(container).count, 24)
    }

    /// OPML bulk import persists only the newest ten rows immediately. Automatic
    /// refresh must not rebuild the older history and recreate the large inverse-
    /// relationship stall measured on the build-178 device.
    func testActorSubscribeAllAndRefreshKeepHistoricalBacklogBounded() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let catalog = (0..<25).map { index in
            parsedEpisode("episode-\(index)", d1.addingTimeInterval(Double(index)))
        }
        let fetcher = FakeFeed(parsedFeed(catalog))

        _ = await actor.subscribeAll(
            feedURLs: ["https://x/large.xml"], feed: fetcher, inboxSeedCount: 3
        )

        var stored = try episodes(container)
        XCTAssertEqual(stored.count, 10, "OPML import stores only the newest ten episodes")
        XCTAssertEqual(Set(stored.map(\.guid)), Set((15..<25).map { "episode-\($0)" }))

        _ = try await actor.refreshOne(
            feedURL: "https://x/large.xml", feed: fetcher, autoQueueEnabled: false
        )

        stored = try episodes(container)
        XCTAssertEqual(stored.count, 10, "Automatic refresh does not rebuild historical gaps")
        XCTAssertEqual(Set(stored.map(\.guid)), Set((15..<25).map { "episode-\($0)" }))
    }

    /// A device that has been offline can encounter more than ten genuinely-new
    /// publications in one response. Persist the newest ten only, but advance the
    /// durable high-water mark to the newest publication so the same backlog is
    /// not reconsidered on every subsequent automatic refresh.
    func testNoFilterGoldenStoresNewestTenOfTwentyFiveAndAdvancesMark() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/established-large.xml"
        let seedContext = ModelContext(container)
        let podcast = Podcast(feedURL: feedURL, title: "Established", lastSeenPubDate: d1)
        let existing = Episode(
            guid: "existing",
            title: "Existing",
            audioURL: "https://x/existing.mp3",
            pubDate: d1
        )
        existing.podcast = podcast
        seedContext.insert(podcast)
        seedContext.insert(existing)
        try seedContext.save()

        let catalog = (1...25).map { index in
            parsedEpisode("new-\(index)", d1.addingTimeInterval(Double(index)))
        }
        let actor = FeedRefreshActor(modelContainer: container)
        let optionalOutcome = try await actor.refreshOne(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed(catalog)),
            autoQueueEnabled: false
        )
        let outcome = try XCTUnwrap(optionalOutcome)

        let stored = try episodes(container)
        XCTAssertEqual(outcome.added, 10)
        XCTAssertEqual(outcome.filteredCount, 0)
        XCTAssertEqual(outcome.keptOverflowCount, 15)
        XCTAssertFalse(outcome.rejectedAllNewCandidates)
        XCTAssertEqual(stored.count, 11)
        XCTAssertEqual(
            Set(stored.map(\.guid)),
            Set(["existing"] + (16...25).map { "new-\($0)" })
        )
        let refreshedPodcast = try XCTUnwrap(
            ModelContext(container).fetch(FetchDescriptor<Podcast>()).first
        )
        XCTAssertEqual(refreshedPodcast.lastSeenPubDate, d1.addingTimeInterval(25))
        XCTAssertTrue(stored.filter { $0.guid.hasPrefix("new-") }.allSatisfy { !$0.inboxDismissed })
    }

    func testLoadOlderEpisodesPagesTenThenTenThenEndAndDismissesHistory() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/history.xml"
        let seed = ModelContext(container)
        let podcast = Podcast(
            feedURL: feedURL,
            title: "History",
            lastSeenPubDate: d1.addingTimeInterval(25)
        )
        for index in 16...25 {
            let episode = Episode(
                guid: "episode-\(index)",
                title: "Episode \(index)",
                audioURL: "https://x/\(index).mp3",
                pubDate: d1.addingTimeInterval(Double(index))
            )
            episode.podcast = podcast
            seed.insert(episode)
        }
        seed.insert(podcast)
        try seed.save()

        let catalog = (1...25).map { index in
            parsedEpisode("episode-\(index)", d1.addingTimeInterval(Double(index)))
        }
        let actor = FeedRefreshActor(modelContainer: container)

        let firstOptional = try await actor.loadOlderEpisodes(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed(catalog)),
            pageSize: 10
        )
        let first = try XCTUnwrap(firstOptional)
        XCTAssertEqual(first, OlderEpisodePageOutcome(inserted: 10, hasMore: true))

        let secondOptional = try await actor.loadOlderEpisodes(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed(catalog)),
            pageSize: 10
        )
        let second = try XCTUnwrap(secondOptional)
        XCTAssertEqual(second, OlderEpisodePageOutcome(inserted: 5, hasMore: false))

        let endOptional = try await actor.loadOlderEpisodes(
            feedURL: feedURL,
            feed: FakeFeed(parsedFeed(catalog)),
            pageSize: 10
        )
        let end = try XCTUnwrap(endOptional)
        XCTAssertEqual(end, OlderEpisodePageOutcome(inserted: 0, hasMore: false))
        let stored = try episodes(container)
        XCTAssertEqual(stored.count, 25)
        XCTAssertTrue(stored.filter { (1...15).contains(Int($0.guid.dropFirst(8)) ?? 0) }
            .allSatisfy(\.inboxDismissed))
    }

    func testLoadOlderEpisodesDeduplicatesGUIDAndHandlesMissingDates() async throws {
        let container = cleanContainer()
        let feedURL = "https://x/undated-history.xml"
        let seed = ModelContext(container)
        let podcast = Podcast(feedURL: feedURL, title: "Undated")
        let newest = Episode(
            guid: "newest",
            title: "Newest",
            audioURL: "https://x/newest.mp3",
            pubDate: d1
        )
        newest.podcast = podcast
        seed.insert(podcast)
        seed.insert(newest)
        try seed.save()

        var duplicate = undatedEpisode("old-a")
        duplicate.title = "Duplicate payload"
        let catalog = [
            parsedEpisode("newest", d1),
            undatedEpisode("old-a"),
            duplicate,
            undatedEpisode("old-b"),
        ]
        let outcomeOptional = try await FeedRefreshActor(modelContainer: container)
            .loadOlderEpisodes(
                feedURL: feedURL,
                feed: FakeFeed(parsedFeed(catalog)),
                pageSize: 10
            )
        let outcome = try XCTUnwrap(outcomeOptional)

        XCTAssertEqual(outcome, OlderEpisodePageOutcome(inserted: 2, hasMore: false))
        XCTAssertEqual(Set(try episodes(container).map(\.guid)), ["newest", "old-a", "old-b"])
    }

    func testLoadOlderEpisodesFailureCanRetryWithoutDuplicates() async throws {
        final class FailOnceFeed: FeedFetching, @unchecked Sendable {
            private let calls = OSAllocatedUnfairLock(initialState: 0)
            let parsed: ParsedFeed
            init(_ parsed: ParsedFeed) { self.parsed = parsed }
            func fetch(_ urlString: String) async throws -> ParsedFeed {
                let call = calls.withLock { value in
                    value += 1
                    return value
                }
                if call == 1 { throw URLError(.timedOut) }
                return parsed
            }
        }
        let container = cleanContainer()
        let feedURL = "https://x/retry-history.xml"
        let seed = ModelContext(container)
        seed.insert(Podcast(feedURL: feedURL, title: "Retry"))
        try seed.save()
        let feed = FailOnceFeed(parsedFeed([undatedEpisode("old")]))
        let actor = FeedRefreshActor(modelContainer: container)

        do {
            _ = try await actor.loadOlderEpisodes(feedURL: feedURL, feed: feed)
            XCTFail("Expected the first request to fail")
        } catch {
            XCTAssertEqual(try episodes(container).count, 0)
        }
        let retryOptional = try await actor.loadOlderEpisodes(
            feedURL: feedURL,
            feed: feed
        )
        let retry = try XCTUnwrap(retryOptional)
        XCTAssertEqual(retry, OlderEpisodePageOutcome(inserted: 1, hasMore: false))
        XCTAssertEqual(try episodes(container).map(\.guid), ["old"])
    }

    /// A feed that throws is logged and skipped — the rest of the batch still
    /// subscribes and the result array omits the failed feed.
    func testActorSubscribeAllSkipsFailingFeedAndContinues() async throws {
        final class FlakyFeed: FeedFetching, @unchecked Sendable {
            let good: ParsedFeed
            init(_ good: ParsedFeed) { self.good = good }
            func fetch(_ urlString: String) async throws -> ParsedFeed {
                if urlString.contains("bad") { throw URLError(.badServerResponse) }
                return good
            }
        }
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FlakyFeed(parsedFeed([parsedEpisode("a", d1)]))

        let results = await actor.subscribeAll(
            feedURLs: ["https://x/good1.xml", "https://x/bad.xml", "https://x/good2.xml"],
            feed: fetcher,
            inboxSeedCount: 3
        )

        XCTAssertEqual(results.count, 2, "Only the two good feeds resolved")
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<Podcast>()).count, 2)
    }

    /// Idempotency: a URL already subscribed returns `alreadySubscribed` and never
    /// double-inserts.
    func testActorSubscribeAllIsIdempotentByFeedURL() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1)]))

        _ = await actor.subscribeAll(feedURLs: ["https://x/feed.xml"], feed: fetcher, inboxSeedCount: 3)
        let second = await actor.subscribeAll(
            feedURLs: ["https://x/feed.xml", "https://x/feed2.xml"], feed: fetcher, inboxSeedCount: 3
        )

        let already = second.filter { $0.alreadySubscribed }
        XCTAssertEqual(already.count, 1, "The re-imported URL is already subscribed")
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<Podcast>()).count, 2)
        XCTAssertEqual(try episodes(container).count, 2, "No duplicate episode rows")
    }

    func testUnlimitedPreflightVisitsEachCandidateOnceAcrossWindows() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let urls = (0..<50).map { "https://example.test/\($0)" }
            + ["HTTPS://EXAMPLE.TEST:443/0#duplicate"]
        let feed = RecordingFeed(parsedFeed([parsedEpisode("one", d1)]))
        let results = await actor.subscribeAll(feedURLs: urls, feed: feed, inboxSeedCount: 3)
        let requests = await feed.allURLs()
        XCTAssertEqual(requests.sorted(), urls.dropLast().sorted())
        XCTAssertEqual(results.map(\.feedURL), urls.map(FeedURLIdentity.canonical))
        let visits = await actor.preflightVisits
        XCTAssertEqual(visits, urls.count)
        XCTAssertEqual(results.count, urls.count)
        XCTAssertEqual(results.last?.alreadySubscribed, true)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Podcast>()), 50)
    }

    /// Canonical variants resolve through the bulk identity map without another
    /// network request or a duplicate podcast row.
    func testActorSubscribeAllBulkIdentityMatchesCanonicalVariants() async throws {
        final class CountingFeed: FeedFetching, @unchecked Sendable {
            let calls = OSAllocatedUnfairLock(initialState: 0)
            let parsed: ParsedFeed
            init(_ parsed: ParsedFeed) { self.parsed = parsed }
            func fetch(_ urlString: String) async throws -> ParsedFeed {
                calls.withLock { $0 += 1 }
                return parsed
            }
        }
        let container = cleanContainer()
        let seed = ModelContext(container)
        seed.insert(Podcast(feedURL: "https://example.com/feed.xml", title: "Existing"))
        try seed.save()
        let fetcher = CountingFeed(parsedFeed([parsedEpisode("a", d1)]))
        let actor = FeedRefreshActor(modelContainer: container)

        let results = await actor.subscribeAll(
            feedURLs: [" HTTPS://EXAMPLE.COM:443/feed.xml#fragment "],
            feed: fetcher,
            inboxSeedCount: 3
        )

        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(results[0].alreadySubscribed)
        XCTAssertEqual(fetcher.calls.withLock { $0 }, 0)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Podcast>()), 1)
    }

    /// Cancellation preserves completed save batches; retrying the same input is
    /// idempotent and completes the remaining feeds without duplicate rows.
    func testActorSubscribeAllCancellationThenRetryIsIdempotent() async throws {
        let container = cleanContainer()
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("a", d1)]))
        let urls = (0..<24).map { "https://cancel\($0).example/feed" }
        let state = OSAllocatedUnfairLock(initialState: (progress: 0, cancelled: false))

        let partial = await actor.subscribeAll(
            feedURLs: urls,
            feed: fetcher,
            inboxSeedCount: 3,
            isCancelled: { state.withLock { $0.cancelled } },
            onProgress: { _, _, _ in
                state.withLock {
                    $0.progress += 1
                    if $0.progress == 11 { $0.cancelled = true }
                }
            }
        )

        XCTAssertGreaterThanOrEqual(partial.count, 10, "The first completed batch remains durable")
        XCTAssertLessThan(partial.count, urls.count)

        let retried = await actor.subscribeAll(feedURLs: urls, feed: fetcher, inboxSeedCount: 3)
        XCTAssertEqual(retried.count, urls.count)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Podcast>()), urls.count)
        XCTAssertEqual(try episodes(container).count, urls.count, "Retry creates no duplicate episodes")
    }

    /// A cancelled rolling refresh opens with the three least recently checked
    /// feeds, so its next run resumes fairly without a serial warm-up request.
    func testActorRefreshAllResumesWithLeastRecentlyRefreshedFeed() async throws {
        let container = cleanContainer()
        let neverURL = "https://x/never.xml"
        let oldestURL = "https://x/oldest.xml"
        let middleURL = "https://x/middle.xml"
        let newestURL = "https://x/newest.xml"
        do {
            let context = ModelContext(container)
            for url in [newestURL, neverURL, oldestURL, middleURL] {
                context.insert(Podcast(feedURL: url, title: url, lastSeenPubDate: d1))
            }
            context.insert(LocalPodcastState(feedURL: oldestURL, refreshedAt: d2))
            context.insert(LocalPodcastState(feedURL: middleURL, refreshedAt: d3))
            context.insert(LocalPodcastState(feedURL: newestURL, refreshedAt: d3.addingTimeInterval(60)))
            try context.save()
        }
        let fetcher = RecordingFeed(parsedFeed([parsedEpisode("a", d1)]))
        let actor = FeedRefreshActor(modelContainer: container)

        let cancelled = OSAllocatedUnfairLock(initialState: false)
        let report = await actor.refreshAllReport(
            feed: fetcher,
            autoQueueEnabled: false,
            isCancelled: { cancelled.withLock { $0 } },
            onProgress: { _, _ in cancelled.withLock { $0 = true } }
        )
        let fetchedURLs = await fetcher.allURLs()

        XCTAssertEqual(report.attempted, 1, "Cancellation stops processing after the first completed fetch")
        XCTAssertEqual(Set(fetchedURLs), Set([neverURL, oldestURL, middleURL]))
        XCTAssertFalse(fetchedURLs.contains(newestURL))
    }

    func testActorRefreshAllCancelledImmediatelyDoesNothing() async throws {
        let container = cleanContainer()
        do {
            let seedCtx = ModelContext(container)
            seedCtx.insert(Podcast(feedURL: "https://x/feed.xml", title: "Show", lastSeenPubDate: d1))
            try seedCtx.save()
        }
        let actor = FeedRefreshActor(modelContainer: container)
        let fetcher = FakeFeed(parsedFeed([parsedEpisode("b", d2)]))
        let calls = OSAllocatedUnfairLock(initialState: 0)

        let results = await actor.refreshAll(
            feed: fetcher,
            autoQueueEnabled: false,
            isCancelled: { true },
            onProgress: { _, _ in calls.withLock { $0 += 1 } }
        )

        XCTAssertTrue(results.isEmpty)
        XCTAssertEqual(calls.withLock { $0 }, 0)
    }
}

/// Sendable feed double for the actor tests.
private final class FakeFeed: FeedFetching, @unchecked Sendable {
    let feed: ParsedFeed
    init(_ feed: ParsedFeed) { self.feed = feed }
    func fetch(_ urlString: String) async throws -> ParsedFeed { feed }
}

private actor RecordingFeed: FeedFetching {
    let feed: ParsedFeed
    private var urls: [String] = []

    init(_ feed: ParsedFeed) { self.feed = feed }

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        urls.append(urlString)
        return feed
    }

    func lastURL() -> String? { urls.last }
    func allURLs() -> [String] { urls }
}

private actor BlockingBulkFeed: FeedFetching {
    private let blockedURL: String
    private let feed: ParsedFeed
    private var startedWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiter: CheckedContinuation<Void, Never>?
    private var didStart = false

    init(blockedURL: String, feed: ParsedFeed) {
        self.blockedURL = blockedURL
        self.feed = feed
    }

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        if urlString == blockedURL {
            didStart = true
            let waiters = startedWaiters
            startedWaiters.removeAll()
            waiters.forEach { $0.resume() }
            await withCheckedContinuation { releaseWaiter = $0 }
        }
        return feed
    }

    func waitUntilBlockedFetchStarts() async {
        guard !didStart else { return }
        await withCheckedContinuation { startedWaiters.append($0) }
    }

    func releaseBlockedFetch() {
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}

/// Holds the first three requests until all are active. Later requests finish
/// immediately; the high-water mark proves the scheduler opens its window at
/// launch and never exceeds the bound.
private actor RefreshConcurrencyFeed: FeedFetching {
    private let feed: ParsedFeed
    private let rendezvousCount: Int
    private var callCount = 0
    private var active = 0
    private var maximumActive = 0
    private var rendezvous: [CheckedContinuation<Void, Never>] = []

    init(_ feed: ParsedFeed, rendezvousCount: Int = 3) {
        self.feed = feed
        self.rendezvousCount = rendezvousCount
    }

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        callCount += 1
        active += 1
        maximumActive = max(maximumActive, active)

        if callCount <= rendezvousCount {
            await withCheckedContinuation { continuation in
                rendezvous.append(continuation)
                if rendezvous.count == rendezvousCount {
                    let waiting = rendezvous
                    rendezvous.removeAll()
                    waiting.forEach { $0.resume() }
                }
            }
        }

        active -= 1
        return feed
    }

    func maximumActiveFetches() -> Int { maximumActive }
}

private actor RollingWindowProbeFeed: FeedFetching {
    private let feed: ParsedFeed
    private var calls = 0
    private var blocked: [CheckedContinuation<Void, Never>] = []

    init(_ feed: ParsedFeed) { self.feed = feed }

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        calls += 1
        let call = calls
        if call == 2 || call == 3 {
            await withCheckedContinuation { continuation in
                blocked.append(continuation)
            }
        }
        return feed
    }

    func fetchCount() -> Int { calls }

    func releaseBlockedFetches() {
        let continuations = blocked
        blocked.removeAll()
        continuations.forEach { $0.resume() }
    }
}

@MainActor
private final class FeedCheckpointBox {
    var values: [FeedRefreshActor.RefreshProgress] = []
}

private struct MixedNotModifiedFeed: FeedFetching {
    let modified: ParsedFeed
    func fetch(_ urlString: String) async throws -> ParsedFeed { modified }
    func refresh(_ request: FeedRefreshRequest) async throws -> FeedRefreshFetchResult {
        if request.urlString.contains("b-modified") { return .modified(modified, validators: nil) }
        return .notModified(validators: nil)
    }
}

private struct NotModifiedFeed: FeedFetching {
    let validators: FeedHTTPValidators

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        XCTFail("A conditional refresh should use refresh(_:)")
        return ParsedFeed(
            title: "Unexpected", artworkURL: nil, description: nil, author: nil,
            websiteURL: nil, language: nil, category: nil, episodes: []
        )
    }

    func refresh(_ request: FeedRefreshRequest) async throws -> FeedRefreshFetchResult {
        .notModified(validators: validators)
    }
}

private actor OutOfOrderDistinctFeed: FeedFetching {
    let feeds: [String: ParsedFeed]

    init(feeds: [String: ParsedFeed]) {
        self.feeds = feeds
    }

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        let index = feeds.keys.sorted().firstIndex(of: urlString) ?? 0
        if index > 0 {
            try await Task.sleep(for: .milliseconds((4 - index) * 10))
        }
        return feeds[urlString] ?? ParsedFeed(
            title: "Missing",
            artworkURL: nil,
            description: nil,
            author: nil,
            websiteURL: nil,
            language: nil,
            category: nil,
            episodes: []
        )
    }
}

/// Captures progress callback values across the actor boundary.
private final class ProgressBox: @unchecked Sendable {
    var calls = 0
    var lastCompleted = 0
    var lastTotal = 0
}

extension FeedRefreshActorTests {
    func testManualRefreshKeepsSpeedChangedWhileFetching() async throws {
        let store = try ModelContainerFactory.makeInMemory()
        let context = store.mainContext
        let url = "https://example.invalid/refresh.xml"
        let show = Podcast(feedURL: url, title: "Speed", lastSeenPubDate: .now.addingTimeInterval(-1000))
        let original = Episode(guid: "current", title: "Current", audioURL: "https://example.invalid/current.mp3")
        context.insert(show)
        original.podcast = show
        original.positionSeconds = 42
        context.insert(original)
        try context.save()
        let player = PlayerService()
        player.configure(context: context)
        player.load(original)
        defer { player.stopAndUnload() }
        let position = player.currentPositionSeconds
        let feed = BlockingBulkFeed(blockedURL: url, feed: ParsedFeed(title: "Speed", episodes: [
            ParsedEpisode(guid: "new", title: "New", audioURL: "https://example.invalid/new.mp3",
                          pubDate: .now.addingTimeInterval(-30))
        ]))
        let repo = SubscriptionRepository(context: context, feed: feed)
        let task = Task { await repo.refreshAllReport(trigger: .manualToolbar) }
        await feed.waitUntilBlockedFetchStarts()
        player.setPodcastSpeedOverride(1.5, announce: false)
        await feed.releaseBlockedFetch()
        let report = await task.value
        XCTAssertEqual(report.completion, .full)
        XCTAssertEqual(report.succeeded, 1)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentPositionSeconds, position)
        XCTAssertEqual(player.effectiveRate, 1.5)
        let rows = try ModelContext(store).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(Set(rows.map(\.guid)), ["current", "new"])
        XCTAssertEqual(rows.first { $0.guid == "new" }?.podcast?.speedOverride, 1.5)
    }

    func testSingleRefreshRejectsStaleSubscription() async throws {
        enum Change: CaseIterable { case none, repair, address, unfollow, refollow }
        for change in Change.allCases {
            let store = try ModelContainerFactory.makeInMemory()
            let context = store.mainContext
            let url = "https://audit.test/feed.xml"
            let show = Podcast(feedURL: url, title: "Original", lastSeenPubDate: .now.addingTimeInterval(-1000))
            context.insert(show)
            try context.save()
            let feed = BlockingBulkFeed(blockedURL: url, feed: ParsedFeed(title: "Updated", episodes: [
                ParsedEpisode(guid: "one", title: "New", audioURL: "https://audit.test/audio.mp3",
                              description: nil, pubDate: .now.addingTimeInterval(-30), durationSeconds: 60)
            ]))
            let repo = SubscriptionRepository(context: context, feed: feed)
            let task = Task { try await repo.refresh(show) }
            await feed.waitUntilBlockedFetchStarts()
            switch change {
            case .none: break
            case .repair:
                var record = FeedRepair()
                record.failed(410, new: true)
                try record.stage(url, in: context)
            case .address:
                show.feedURL = "https://audit.test/moved.xml"
            case .unfollow, .refollow:
                let removed = await repo.unsubscribeInBackground(show)
                XCTAssertTrue(removed)
                if change == .refollow {
                    context.insert(Podcast(feedURL: url, title: "Replacement"))
                }
            }
            try context.save()
            await feed.releaseBlockedFetch()
            do {
                let result = try await task.value
                XCTAssertEqual(change, .none)
                XCTAssertEqual(result.added, 1)
            } catch FeedError.notFollowed {
                XCTAssertTrue([.address, .unfollow, .refollow].contains(change))
            } catch FeedRepair.Problem.changed {
                XCTAssertEqual(change, .repair)
            }
            let fresh = ModelContext(store)
            let rows = try fresh.fetch(FetchDescriptor<Episode>())
            XCTAssertEqual(rows.count, change == .none ? 1 : 0)
            XCTAssertTrue(rows.allSatisfy { $0.podcast != nil })
            XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Podcast>()), change == .unfollow ? 0 : 1)
            XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<QueueItem>()), 0)
        }
    }
}
