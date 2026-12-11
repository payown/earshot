import XCTest
import SwiftData
import Synchronization
@testable import Earshot

@MainActor
final class AppSettingsStoreTests: XCTestCase {
    func testPodcastDownloadPolicyChangeNotifiesExactShowForOtherWindow() throws {
        let context = TestStore.freshContext()
        let store = AppSettingsStore(context: context)
        let drama = "https://example.com/drama.xml"
        let news = "https://example.com/news.xml"
        store.setPodcastDownloadPolicy(.useGlobal, forFeedURL: drama)
        let otherWindow = AppSettingsStore(context: ModelContext(context.container))
        XCTAssertEqual(otherWindow.podcastDownloadPolicy(forFeedURL: drama), .useGlobal)
        let observedKeys = Mutex<[String]>([])
        let token = NotificationCenter.default.addObserver(
            forName: .earshotPodcastDownloadPolicyDidChange,
            object: nil,
            queue: nil
        ) { notification in
            if let key = notification.object as? String {
                observedKeys.withLock { $0.append(key) }
            }
        }
        defer { NotificationCenter.default.removeObserver(token) }

        store.setPodcastDownloadPolicy(.streamOnDemand, forFeedURL: drama)
        store.setPodcastDownloadPolicy(.useGlobal, forFeedURL: news)

        XCTAssertEqual(observedKeys.withLock { $0 }, [
            SettingsKey.podcastDownloadPolicy(feedURL: drama),
            SettingsKey.podcastDownloadPolicy(feedURL: news),
        ])
        XCTAssertEqual(otherWindow.podcastDownloadPolicy(forFeedURL: drama), .streamOnDemand)
        XCTAssertEqual(otherWindow.podcastDownloadPolicy(forFeedURL: news), .useGlobal)
    }

    func testCountControlOffPreservesPreferredCountForGlobalPolicy() throws {
        let context = TestStore.freshContext()
        let settings = SettingsStore()
        settings.configure(context: context)
        settings.autoDownloadCount = 5
        settings.autoDownloadCount = 0

        let reloaded = AppSettingsStore(context: ModelContext(context.container))
        XCTAssertEqual(reloaded.int(SettingsKey.autoDownloadCount, default: -1), 0)
        XCTAssertEqual(reloaded.int(SettingsKey.preferredAutoDownloadCount, default: -1), 5)

        let reopened = SettingsStore()
        reopened.configure(context: context)
        reopened.autoDownloadCount = max(1, reloaded.int(
            SettingsKey.preferredAutoDownloadCount, default: 3
        ))
        XCTAssertEqual(reopened.autoDownloadCount, 5)
    }

    func testPodcastSortChoicesAreIndependentAndPersistAcrossContexts() throws {
        let context = TestStore.freshContext()
        let store = AppSettingsStore(context: context)
        let drama = "https://example.com/drama.xml"
        let news = "https://example.com/news.xml"
        store.setEpisodeSortOrder(.latestFirst)
        store.setEpisodeSortOrder(.latestLast, forFeedURL: drama)
        XCTAssertEqual(store.episodeSortOrder(forFeedURL: news), .latestFirst)
        store.setEpisodeSortOrder(.latestFirst, forFeedURL: news)
        try context.save()

        let reloaded = AppSettingsStore(context: ModelContext(context.container))
        XCTAssertEqual(reloaded.episodeSortOrder(forFeedURL: drama), .latestLast)
        XCTAssertEqual(reloaded.episodeSortOrder(forFeedURL: news), .latestFirst)
        XCTAssertEqual(reloaded.episodeSortOrder(), .latestFirst)
        reloaded.setEpisodeSortOrder(.latestLast, forFeedURL: news)
        reloaded.setEpisodeSortOrder(.latestFirst, forFeedURL: drama)
        XCTAssertEqual(reloaded.episodeSortOrder(forFeedURL: news), .latestLast)
        XCTAssertEqual(reloaded.episodeSortOrder(), .latestFirst)
    }

    func testPodcastSortFallbackCanonicalIdentityAndLocalScope() {
        let context = TestStore.freshContext()
        let store = AppSettingsStore(context: context)
        let feed = "https://example.com/drama.xml"
        XCTAssertEqual(store.episodeSortOrder(forFeedURL: feed), .latestFirst)
        store.setEpisodeSortOrder(.latestLast)
        XCTAssertEqual(store.episodeSortOrder(forFeedURL: feed), .latestLast)
        store.setEpisodeSortOrder(.latestFirst, forFeedURL: " HTTPS://Example.COM:443/drama.xml#fragment ")
        XCTAssertEqual(store.episodeSortOrder(forFeedURL: feed), .latestFirst)
        let key = SettingsKey.podcastEpisodeSortOrder(feedURL: feed)
        XCTAssertTrue(AppSettingScope.isLocal(key))
        store.setRawValue("invalid", for: key)
        XCTAssertEqual(store.episodeSortOrder(forFeedURL: feed), .latestLast)
        XCTAssertEqual(store.episodeSortOrder(), .latestLast)
    }

    func testPendingCloudFollowIntentIsCanonicalAndDeviceLocal() throws {
        let context = TestStore.freshContext()
        try PendingCloudFollowIntent.set(
            feedURL: " HTTPS://Example.COM:443/feed.xml#fragment ", in: context
        )
        try PendingCloudUnfollowIntent.set(feedURL: "https://example.com/feed.xml", in: context)
        try PendingCloudRemoteActivationIntent.set(
            feedURL: "https://example.com/feed.xml", in: context
        )
        let rows = try context.fetch(FetchDescriptor<AppSetting>())
        XCTAssertEqual(Set(rows.map(\.value)), ["https://example.com/feed.xml"])
        XCTAssertTrue(rows.allSatisfy { AppSettingScope.isLocal($0.key) })
        XCTAssertTrue(rows.contains { $0.key.hasPrefix(SettingsKey.pendingCloudFollowPrefix) })
        XCTAssertTrue(rows.contains { $0.key.hasPrefix(SettingsKey.pendingCloudUnfollowPrefix) })
        XCTAssertTrue(rows.contains {
            $0.key.hasPrefix(SettingsKey.pendingCloudRemoteActivationPrefix)
        })
    }

    func testRemoteActivationGenerationClearCannotDeleteReplacement() throws {
        let first = TestStore.freshContext()
        let container = first.container
        let feed = "https://example.com/remote"
        try PendingCloudRemoteActivationIntent.set(feedURL: feed, in: first)
        try first.save()
        let oldToken = try XCTUnwrap(
            PendingCloudRemoteActivationIntent.tokens(feedURL: feed, in: first).first
        )

        let replacement = ModelContext(container)
        try PendingCloudRemoteActivationIntent.set(feedURL: feed, in: replacement)
        try replacement.save()
        try PendingCloudRemoteActivationIntent.clear(
            feedURL: feed, matching: oldToken, in: first
        )
        try first.save()

        let fresh = ModelContext(container)
        let remaining = try PendingCloudRemoteActivationIntent.tokens(
            feedURL: feed, in: fresh
        )
        XCTAssertEqual(remaining.count, 1)
        XCTAssertNotEqual(remaining.first, oldToken)
        XCTAssertTrue(try PendingCloudRemoteActivationIntent.exists(feedURL: feed, in: fresh))
        XCTAssertTrue(
            try fresh.fetch(FetchDescriptor<AppSetting>()).allSatisfy {
                AppSettingScope.isLocal($0.key)
            }
        )
    }

    func testIntentGenerationsPreserveNewerFollowAndUnfollowMarkers() throws {
        let first = TestStore.freshContext()
        let container = first.container
        let feed = "https://example.com/feed"
        try PendingCloudFollowIntent.set(feedURL: feed, in: first)
        try first.save()
        let oldFollow = try XCTUnwrap(PendingCloudFollowIntent.token(feedURL: feed, in: first))
        let replacement = ModelContext(container)
        try PendingCloudFollowIntent.set(feedURL: feed, in: replacement)
        try replacement.save()
        try PendingCloudFollowIntent.clear(feedURL: feed, matching: oldFollow, in: first)
        try first.save()
        XCTAssertTrue(try PendingCloudFollowIntent.exists(feedURL: feed, in: ModelContext(container)))

        let unfollow = ModelContext(container)
        try PendingCloudFollowIntent.clear(feedURL: feed, in: unfollow)
        try PendingCloudUnfollowIntent.set(feedURL: feed, in: unfollow)
        try unfollow.save()
        let oldUnfollow = try XCTUnwrap(PendingCloudUnfollowIntent.intents(in: unfollow).first?.token)
        let newest = ModelContext(container)
        try PendingCloudUnfollowIntent.set(feedURL: feed, in: newest)
        try newest.save()
        try PendingCloudUnfollowIntent.clear(feedURL: feed, matching: oldUnfollow, in: unfollow)
        try unfollow.save()
        XCTAssertTrue(try PendingCloudUnfollowIntent.feedURLs(in: ModelContext(container)).contains(feed))

        let duplicate = ModelContext(container)
        let key = SettingsKey.pendingCloudUnfollowPrefix + UUID().uuidString
        duplicate.insert(AppSetting(key: key, value: feed))
        duplicate.insert(AppSetting(key: key, value: feed))
        try duplicate.save()
        XCTAssertGreaterThanOrEqual(try PendingCloudUnfollowIntent.intents(in: duplicate).count, 3)
    }

    private func makeStore() throws -> AppSettingsStore {
        AppSettingsStore(context: TestStore.freshContext())
    }

    func testReturnsDefaultsWhenUnset() throws {
        let store = try makeStore()
        XCTAssertEqual(store.int(SettingsKey.autoDownloadCount, default: SettingsDefault.autoDownloadCount), 0)
        XCTAssertEqual(store.bool(SettingsKey.wifiOnlyDownloads, default: SettingsDefault.wifiOnlyDownloads), true)
        XCTAssertFalse(
            store.bool(
                SettingsKey.downloadCompletionNotifications,
                default: SettingsDefault.downloadCompletionNotifications
            )
        )
        XCTAssertEqual(store.double(SettingsKey.globalSpeed, default: SettingsDefault.globalSpeed), 1.0)
        XCTAssertEqual(store.volumeBoost(), .off)
        XCTAssertEqual(store.launchScreen(), .inbox)
        XCTAssertFalse(
            store.bool(
                SettingsKey.dismissPlayerWhenPlaybackEnds,
                default: SettingsDefault.dismissPlayerWhenPlaybackEnds
            )
        )
    }

    func testDismissPlayerWhenPlaybackEndsPersistsAndMirrors() throws {
        let context = TestStore.freshContext()
        let settings = SettingsStore()
        settings.configure(context: context)

        XCTAssertFalse(settings.dismissPlayerWhenPlaybackEnds)
        settings.dismissPlayerWhenPlaybackEnds = true

        let reloaded = SettingsStore()
        reloaded.configure(context: context)
        XCTAssertTrue(reloaded.dismissPlayerWhenPlaybackEnds)
        XCTAssertFalse(AppSettingScope.isLocal(SettingsKey.dismissPlayerWhenPlaybackEnds))
    }

    func testRoundTripsTypedValues() throws {
        let store = try makeStore()
        store.setInt(5, for: SettingsKey.autoDownloadCount)
        store.setBool(false, for: SettingsKey.wifiOnlyDownloads)
        store.setDouble(1.5, for: SettingsKey.globalSpeed)
        store.setLaunchScreen(.queue)

        XCTAssertEqual(store.int(SettingsKey.autoDownloadCount, default: 3), 5)
        XCTAssertEqual(store.bool(SettingsKey.wifiOnlyDownloads, default: true), false)
        XCTAssertEqual(store.double(SettingsKey.globalSpeed, default: 1.0), 1.5)
        XCTAssertEqual(store.launchScreen(), .queue)
    }

    func testOverwritingKeyKeepsSingleRow() throws {
        let context = TestStore.freshContext()
        let store = AppSettingsStore(context: context)
        store.setInt(1, for: SettingsKey.autoDownloadCount)
        store.setInt(2, for: SettingsKey.autoDownloadCount)
        store.setInt(3, for: SettingsKey.autoDownloadCount)

        let rows = try context.fetch(FetchDescriptor<LocalAppSetting>())
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(store.int(SettingsKey.autoDownloadCount, default: 0), 3)
    }

    func testDeviceLocalWriteOverridesLegacyMirroredValue() throws {
        let context = TestStore.freshContext()
        context.insert(AppSetting(key: SettingsKey.autoDownloadCount, value: "1"))
        context.insert(AppSetting(key: SettingsKey.autoDownloadCount, value: "2"))

        AppSettingsStore(context: context).setRawValue("7", for: SettingsKey.autoDownloadCount)

        let rows = try context.fetch(FetchDescriptor<LocalAppSetting>())
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.value, "7")
        XCTAssertEqual(
            AppSettingsStore(context: context).int(SettingsKey.autoDownloadCount, default: 0),
            7
        )
    }

    func testDownloadPreferencesAreDeviceLocalWhilePlaybackSpeedMirrors() {
        for key in [
            SettingsKey.autoDownloadCount,
            SettingsKey.downloadRetentionDays,
            SettingsKey.wifiOnlyDownloads,
            SettingsKey.downloadCompletionNotifications,
            SettingsKey.deleteDownloadAfterPlayed,
            SettingsKey.autoDownloadQueued,
            SettingsKey.downloadsPlayedFilter,
        ] {
            XCTAssertTrue(AppSettingScope.isLocal(key), key)
        }
        XCTAssertFalse(AppSettingScope.isLocal(SettingsKey.globalSpeed))
        XCTAssertTrue(AppSettingScope.isLocal(SettingsKey.volumeBoost))
    }

    func testVolumeBoostRoundTripsThroughSettingsStore() throws {
        let context = TestStore.freshContext()
        let settings = SettingsStore()
        settings.configure(context: context)
        settings.volumeBoost = .medium

        let reloaded = SettingsStore()
        reloaded.configure(context: context)
        XCTAssertEqual(reloaded.volumeBoost, .medium)
    }

    func testCompressionAndEqualizerPersistLocally() throws {
        let context = TestStore.freshContext()
        let settings = SettingsStore()
        settings.configure(context: context)
        XCTAssertEqual(settings.compressionLevel, .off)
        XCTAssertFalse(settings.equalizerEnabled)
        XCTAssertEqual(settings.equalizerBass, .neutral)

        settings.compressionLevel = .balanced
        settings.equalizerEnabled = true
        settings.equalizerBass = .boost6
        settings.equalizerSpeech = .boost3
        settings.equalizerTreble = .cut3

        let reloaded = SettingsStore()
        reloaded.configure(context: context)
        XCTAssertEqual(reloaded.compressionLevel, .balanced)
        XCTAssertTrue(reloaded.equalizerEnabled)
        XCTAssertEqual(reloaded.equalizerBass, .boost6)
        XCTAssertEqual(reloaded.equalizerSpeech, .boost3)
        XCTAssertEqual(reloaded.equalizerTreble, .cut3)
        for key in [
            SettingsKey.compressionLevel, SettingsKey.equalizerEnabled,
            SettingsKey.equalizerBass, SettingsKey.equalizerSpeech, SettingsKey.equalizerTreble,
        ] {
            XCTAssertTrue(AppSettingScope.isLocal(key), key)
        }
    }

    func testAccessibilitySpeechPreferencesAreDeviceLocal() {
        for key in [
            SettingsKey.spokenEpisodePodcastName,
            SettingsKey.spokenEpisodePublishedDate,
            SettingsKey.spokenEpisodeDownloadStatus,
            SettingsKey.spokenEpisodeDuration,
            SettingsKey.spokenEpisodeDescriptionMode,
            SettingsKey.spokenPodcastDescriptionMode,
            SettingsKey.transcriptExportMetadata,
            SettingsKey.hapticFeedbackEnabled,
        ] {
            XCTAssertTrue(AppSettingScope.isLocal(key), key)
        }
    }

    func testTranscriptExportMetadataTypedAccessAndInvalidValueRepair() throws {
        let store = try makeStore()
        for metadata in TranscriptExportMetadata.allCases {
            store.setTranscriptExportMetadata(metadata)
            XCTAssertEqual(store.transcriptExportMetadata(default: .speakersOnly), metadata)
        }

        store.setRawValue("invalid", for: SettingsKey.transcriptExportMetadata)
        XCTAssertEqual(
            store.initializeTranscriptExportMetadataIfNeeded(default: .speakersAndTimestamps),
            .speakersAndTimestamps
        )
        XCTAssertEqual(
            store.rawValue(SettingsKey.transcriptExportMetadata),
            TranscriptExportMetadata.speakersAndTimestamps.rawValue
        )
    }

    func testPerPodcastWriteMergesLegacyURLKeyVariants() throws {
        let context = TestStore.freshContext()
        context.insert(
            AppSetting(
                key: SettingsKey.podcastFilterPrefix + "HTTPS://Example.COM:443/feed.xml#old",
                value: EpisodeListFilter.all.rawValue
            )
        )
        context.insert(
            AppSetting(
                key: SettingsKey.podcastFilterPrefix + "https://example.com/feed.xml",
                value: EpisodeListFilter.unheard.rawValue
            )
        )

        AppSettingsStore(context: context).setEpisodeListFilter(
            .all,
            forFeedURL: "https://example.com/feed.xml"
        )

        let rows = try context.fetch(FetchDescriptor<AppSetting>())
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(
            rows.first?.key,
            SettingsKey.podcastFilterPrefix + "https://example.com/feed.xml"
        )
        XCTAssertEqual(rows.first?.value, EpisodeListFilter.all.rawValue)
    }

    func testOptionalIntNullSentinel() throws {
        let store = try makeStore()
        store.setOptionalInt(nil, for: SettingsKey.historyRetentionDays)
        XCTAssertNil(store.optionalInt(SettingsKey.historyRetentionDays))
        store.setOptionalInt(90, for: SettingsKey.historyRetentionDays)
        XCTAssertEqual(store.optionalInt(SettingsKey.historyRetentionDays), 90)
    }

    func testDateIsNilWhenUnset() throws {
        let store = try makeStore()
        XCTAssertNil(store.date(SettingsKey.lastFeedRefresh))
    }

    func testDateRoundTrips() throws {
        let store = try makeStore()
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        store.setDate(when, for: SettingsKey.lastFeedRefresh)
        let read = store.date(SettingsKey.lastFeedRefresh)
        XCTAssertNotNil(read)
        // Stored as epoch seconds; sub-second precision is intentionally dropped.
        XCTAssertEqual(read!.timeIntervalSince1970, when.timeIntervalSince1970, accuracy: 0.001)
    }

    // MARK: Inbox seed-on-subscribe count

    func testInboxDefaultCountDefaultsToThree() throws {
        let store = try makeStore()
        XCTAssertEqual(store.inboxDefaultCount(), 3)
        XCTAssertEqual(SettingsDefault.inboxDefaultCount, 3)
    }

    func testInboxDefaultCountRoundTrips() throws {
        let store = try makeStore()
        store.setInboxDefaultCount(5)
        XCTAssertEqual(store.inboxDefaultCount(), 5)
        // The "All" sentinel persists distinctly from 0 (none).
        store.setInboxDefaultCount(SettingsDefault.inboxDefaultCountAll)
        XCTAssertEqual(store.inboxDefaultCount(), -1)
        store.setInboxDefaultCount(0)
        XCTAssertEqual(store.inboxDefaultCount(), 0)
    }

    // MARK: Queue grouping (#444, #762)

    func testQueueGroupingDefaultsToNone() throws {
        let store = try makeStore()
        XCTAssertEqual(store.queueGrouping(), .none)
        XCTAssertEqual(SettingsDefault.queueGrouping, .none)
    }

    func testQueueGroupingRoundTripsAllModes() throws {
        let store = try makeStore()
        for mode in QueueGrouping.allCases {
            store.setQueueGrouping(mode)
            XCTAssertEqual(store.queueGrouping(), mode)
        }
    }

    func testQueueGroupingMigratesLegacyBooleanValues() throws {
        let store = try makeStore()
        store.setBool(true, for: SettingsKey.groupQueueEpisodes)
        XCTAssertEqual(store.queueGrouping(), .podcast)
        store.setBool(false, for: SettingsKey.groupQueueEpisodes)
        XCTAssertEqual(store.queueGrouping(), .none)
    }

    /// The Queue menu and Playback settings both flow through
    /// SettingsStore.queueGrouping, which must persist and reload from the
    /// shared key so the choice survives navigation and relaunch.
    func testSettingsStorePersistsQueueGrouping() throws {
        let context = TestStore.freshContext()

        let settings = SettingsStore()
        settings.configure(context: context)
        XCTAssertEqual(settings.queueGrouping, .none)

        settings.queueGrouping = .folder

        // A fresh store over the same context (simulating relaunch) reads it back.
        let reloaded = SettingsStore()
        reloaded.configure(context: context)
        XCTAssertEqual(reloaded.queueGrouping, .folder)

        // And the raw key matches what the Queue and Settings Pickers write.
        let raw = AppSettingsStore(context: context)
        XCTAssertEqual(raw.rawValue(SettingsKey.groupQueueEpisodes), QueueGrouping.folder.rawValue)
    }

    // MARK: Chapter navigation buttons (#515)

    func testChapterNavButtonsDefaultToVisible() throws {
        let store = try makeStore()
        XCTAssertEqual(store.bool(SettingsKey.chapterNavButtonsVisible, default: SettingsDefault.chapterNavButtonsVisible), true)
        XCTAssertEqual(SettingsDefault.chapterNavButtonsVisible, true)
    }

    func testChapterNavButtonsRoundTrips() throws {
        let store = try makeStore()
        store.setBool(false, for: SettingsKey.chapterNavButtonsVisible)
        XCTAssertEqual(store.bool(SettingsKey.chapterNavButtonsVisible, default: true), false)
        store.setBool(true, for: SettingsKey.chapterNavButtonsVisible)
        XCTAssertEqual(store.bool(SettingsKey.chapterNavButtonsVisible, default: false), true)
    }

    /// The Settings toggle flows through SettingsStore.chapterNavButtonsVisible,
    /// which must default visible and persist/reload so the player honors it
    /// across relaunch (#515).
    func testSettingsStorePersistsChapterNavButtonsVisible() throws {
        let context = TestStore.freshContext()

        let settings = SettingsStore()
        settings.configure(context: context)
        XCTAssertEqual(settings.chapterNavButtonsVisible, true)

        settings.chapterNavButtonsVisible = false

        let reloaded = SettingsStore()
        reloaded.configure(context: context)
        XCTAssertEqual(reloaded.chapterNavButtonsVisible, false)

        let raw = AppSettingsStore(context: context)
        XCTAssertEqual(raw.bool(SettingsKey.chapterNavButtonsVisible, default: true), false)
    }

    // MARK: Podcast cap grandfathering (#635)

    func testPodcastCapGatingDefaultsWhenUnset() throws {
        let store = try makeStore()
        XCTAssertFalse(store.podcastCapGatingIntroduced())
        XCTAssertEqual(store.grandfatheredPodcastCount(), 0)
    }

    func testIntroducePodcastCapGatingIfNeededSetsBothKeysOnFirstCall() throws {
        let store = try makeStore()
        store.introducePodcastCapGatingIfNeeded(currentPodcastCount: 17)

        XCTAssertTrue(store.podcastCapGatingIntroduced())
        XCTAssertEqual(store.grandfatheredPodcastCount(), 17)
    }

    /// A second call is a true no-op — the grandfathered count is a one-time
    /// snapshot and must never be overwritten by a later podcast count.
    func testIntroducePodcastCapGatingIfNeededIsNoOpOnSecondCall() throws {
        let store = try makeStore()
        store.introducePodcastCapGatingIfNeeded(currentPodcastCount: 17)
        store.introducePodcastCapGatingIfNeeded(currentPodcastCount: 42)

        XCTAssertTrue(store.podcastCapGatingIntroduced())
        XCTAssertEqual(store.grandfatheredPodcastCount(), 17, "The second call's argument (42) must never overwrite the first snapshot")
    }

    func testIntroducePodcastCapGatingIfNeededOnFreshInstallSnapshotsZero() throws {
        let store = try makeStore()
        store.introducePodcastCapGatingIfNeeded(currentPodcastCount: 0)

        XCTAssertTrue(store.podcastCapGatingIntroduced())
        XCTAssertEqual(store.grandfatheredPodcastCount(), 0)
    }

}
