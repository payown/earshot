import XCTest
import SwiftData
@testable import EarshotWatch

@MainActor
final class WatchCloudSyncTests: XCTestCase {
    private let queueSettingDefaults = [
        "watchKeepFinishedEpisodesInQueue",
        "watchKeepFinishedQueueSettingDate",
        "watchKeepFinishedQueueSettingSource"
    ]

    private func withCleanQueueSetting(_ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let previous = queueSettingDefaults.map { defaults.object(forKey: $0) }
        queueSettingDefaults.forEach(defaults.removeObject(forKey:))
        defer {
            for (key, value) in zip(queueSettingDefaults, previous) {
                if let value { defaults.set(value, forKey: key) }
                else { defaults.removeObject(forKey: key) }
            }
        }
        try body()
    }

    func testKeepFinishedQueueBooleanImportsAndKeepsNewestOfflineValue() throws {
        try withCleanQueueSetting {
            let library = try WatchLibrary(inMemory: true)
            XCTAssertFalse(library.keepFinishedEpisodesInQueue)
            let cloud = try WatchCloudSync(library: library, inMemory: true)
            let enabled = CloudSettingProjection()
            enabled.key = "keep_finished_episodes_in_queue"
            enabled.value = "true"
            enabled.sourceDeviceID = "phone-A"
            enabled.modifiedAt = Date(timeIntervalSince1970: 200)
            try cloud.insertForTesting(enabled)
            cloud.reconcile()
            XCTAssertTrue(library.keepFinishedEpisodesInQueue)
            XCTAssertTrue(try WatchLibrary(inMemory: true).keepFinishedEpisodesInQueue,
                          "The last synced phone value must survive offline relaunch")

            let delayed = CloudSettingProjection()
            delayed.key = enabled.key
            delayed.value = "false"
            delayed.sourceDeviceID = "phone-B"
            delayed.modifiedAt = Date(timeIntervalSince1970: 100)
            try cloud.insertForTesting(delayed)
            cloud.reconcile()
            XCTAssertTrue(library.keepFinishedEpisodesInQueue)

            enabled.value = "false"
            enabled.modifiedAt = Date(timeIntervalSince1970: 300)
            cloud.reconcile()
            XCTAssertFalse(library.keepFinishedEpisodesInQueue)
            XCTAssertFalse(try WatchLibrary(inMemory: true).keepFinishedEpisodesInQueue)
        }
    }

    func testBooleanParserRejectsUnknownSettingsWithoutChangingOtherPreferences() {
        XCTAssertEqual(WatchSettingResolution.boolean("true"), true)
        XCTAssertEqual(WatchSettingResolution.boolean("false"), false)
        XCTAssertEqual(WatchSettingResolution.boolean("1"), true)
        XCTAssertEqual(WatchSettingResolution.boolean("0"), false)
        XCTAssertNil(WatchSettingResolution.boolean("maybe"))
    }

    func testManualPlayedQueueRetentionStagesPlayedAndMembershipTogether() throws {
        try withCleanQueueSetting {
            let library = try WatchLibrary(inMemory: true)
            let episode = makeEpisode()
            library.context.insert(episode)
            library.persist()
            library.enqueue(episode, next: false)
            library.markPlayed(episode, played: true)
            XCTAssertTrue(episode.isPlayed)
            XCTAssertNil(episode.queuePosition)
            let events = try library.context.fetch(FetchDescriptor<WatchPendingSyncEvent>())
            XCTAssertTrue(events.contains { $0.kind == "episode" })
            let removal = try XCTUnwrap(events.first { $0.kind == "queue" })
            XCTAssertFalse(try JSONDecoder().decode(WatchSyncPayload.self, from: removal.payload).isQueued)

            library.markPlayed(episode, played: false)
            XCTAssertFalse(episode.isPlayed)
            XCTAssertNil(episode.queuePosition, "Mark Unplayed must not silently requeue")

            library.applyKeepFinishedQueueSetting(true, modifiedAt: .now, sourceDeviceID: "phone")
            library.enqueue(episode, next: false)
            library.markPlayed(episode, played: true)
            XCTAssertTrue(episode.isPlayed)
            XCTAssertEqual(episode.queuePosition, 0)
            let retained = try library.context.fetch(FetchDescriptor<WatchPendingSyncEvent>())
            XCTAssertTrue(try JSONDecoder().decode(WatchSyncPayload.self,
                from: XCTUnwrap(retained.first { $0.kind == "queue" }).payload).isQueued)
        }
    }

    func testNaturalCompletionUsesLastKnownPreferenceAndKeepsFinalPosition() throws {
        try withCleanQueueSetting {
            let library = try WatchLibrary(inMemory: true)
            let episode = makeEpisode()
            library.context.insert(episode)
            library.persist()
            library.enqueue(episode, next: false)
            library.finishPlayback(episode, at: 125)
            XCTAssertTrue(episode.isPlayed)
            XCTAssertEqual(episode.positionSeconds, 125)
            XCTAssertNil(episode.queuePosition)

            library.markPlayed(episode, played: false)
            library.applyKeepFinishedQueueSetting(true, modifiedAt: .now, sourceDeviceID: "phone")
            library.enqueue(episode, next: false)
            library.finishPlayback(episode, at: 180)
            XCTAssertTrue(episode.isPlayed)
            XCTAssertEqual(episode.positionSeconds, 180)
            XCTAssertEqual(episode.queuePosition, 0)
        }
    }

    func testOfflinePlayedRemovalCannotOutvoteLaterPhoneRequeueOrRemoval() throws {
        try withCleanQueueSetting {
            let library = try WatchLibrary(inMemory: true)
            let episode = makeEpisode()
            library.context.insert(episode)
            library.persist()
            library.enqueue(episode, next: false)
            library.markPlayed(episode, played: true)
            XCTAssertNil(episode.queuePosition)

            let cloud = try WatchCloudSync(library: library, inMemory: true)
            cloud.reconcile() // flush the durable offline removal first
            XCTAssertNil(episode.queuePosition)

            let newerPhone = CloudQueueItemProjection()
            newerPhone.feedURL = episode.feedURL
            newerPhone.episodeGUID = episode.guid
            newerPhone.sourceDeviceID = "phone"
            newerPhone.isQueued = true
            newerPhone.position = 0
            newerPhone.membershipUpdatedAt = Date.now.addingTimeInterval(60)
            newerPhone.modifiedAt = newerPhone.membershipUpdatedAt
            try cloud.insertForTesting(newerPhone)
            cloud.reconcile()
            XCTAssertEqual(library.queue.map(\.identity), [episode.identity],
                           "A later explicit phone requeue must win without clearing Played")
            XCTAssertTrue(episode.isPlayed)
            cloud.reconcile()
            XCTAssertEqual(library.queue.count, 1, "Repeated import must not duplicate the entry")

            newerPhone.isQueued = false
            newerPhone.membershipUpdatedAt = newerPhone.membershipUpdatedAt.addingTimeInterval(60)
            newerPhone.modifiedAt = newerPhone.membershipUpdatedAt
            cloud.reconcile()
            XCTAssertTrue(library.queue.isEmpty, "A still newer phone removal must win")
            XCTAssertTrue(episode.isPlayed)
        }
    }

    func testOfflinePlayedRemovalAndOutboxSurviveWatchRelaunch() throws {
        try withCleanQueueSetting {
            let directory = FileManager.default.temporaryDirectory
                .appending(path: "watch-played-queue-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = directory.appending(path: "WatchLocal.store")
            do {
                let library = try WatchLibrary(storeURL: store)
                let episode = makeEpisode()
                library.context.insert(episode)
                library.persist()
                library.enqueue(episode, next: false)
                library.markPlayed(episode, played: true)
                XCTAssertTrue(library.queue.isEmpty)
            }
            let reopened = try WatchLibrary(storeURL: store)
            let episode = try XCTUnwrap(reopened.episodes.first)
            XCTAssertTrue(episode.isPlayed)
            XCTAssertNil(episode.queuePosition)
            let events = try reopened.context.fetch(FetchDescriptor<WatchPendingSyncEvent>())
            XCTAssertEqual(Set(events.map(\.kind)), ["episode", "queue"])
        }
    }

    func testDelayedResetDiscardsCachedPreResetMaximum() {
        let old = CloudEpisodeStateProjection()
        old.positionSeconds = 100
        old.positionUpdatedAt = Date(timeIntervalSince1970: 10)
        let newer = CloudEpisodeStateProjection()
        newer.positionSeconds = 10
        newer.positionUpdatedAt = Date(timeIntervalSince1970: 30)
        let cached = WatchProgressResolution.resolve([old, newer], localPosition: 100,
                                                      localUpdatedAt: newer.positionUpdatedAt)
        XCTAssertEqual(cached.position, 100)
        newer.positionResetAt = Date(timeIntervalSince1970: 20)
        let repaired = WatchProgressResolution.resolve([old, newer], localPosition: cached.position,
                                                        localUpdatedAt: cached.updatedAt)
        XCTAssertEqual(repaired.position, 10)
    }

    func testMarkPlayedThenUnplayedRetainsExplicitResetInOutbox() throws {
        let library = try WatchLibrary(inMemory: true)
        let episode = makeEpisode()
        library.context.insert(episode)
        library.persist()
        library.markPlayed(episode, played: true)
        library.markPlayed(episode, played: false)
        let events = try library.context.fetch(FetchDescriptor<WatchPendingSyncEvent>())
        let event = try XCTUnwrap(events.first { $0.kind == "episode" })
        let payload = try JSONDecoder().decode(WatchSyncPayload.self, from: event.payload)
        XCTAssertEqual(payload.position, 0)
        XCTAssertNotNil(payload.positionResetAt)
    }

    func testBackwardPositionStagePublishesResetClock() throws {
        let library = try WatchLibrary(inMemory: true)
        let episode = makeEpisode()
        episode.positionSeconds = 40
        library.context.insert(episode)
        library.persist()
        episode.positionSeconds = 5
        library.stageListeningPosition(episode, previousPosition: 40)
        library.persist()
        let events = try library.context.fetch(FetchDescriptor<WatchPendingSyncEvent>())
        let payload = try JSONDecoder().decode(WatchSyncPayload.self,
                                                from: XCTUnwrap(events.first { $0.kind == "episode" }).payload)
        XCTAssertEqual(payload.position, 5)
        XCTAssertNotNil(payload.positionResetAt)
    }

    func testLegacyEpisodeRepairPreservesDownloadProgressAndBookmarks() throws {
        let library = try WatchLibrary(inMemory: true)
        let podcast = WatchPodcast(feedURL: "https://EXAMPLE.com/Feed", title: "Show")
        let legacy = WatchEpisode(feedURL: podcast.feedURL, guid: "one", title: "One",
                                  podcastTitle: "Show", audioURL: "https://example.com/one.mp3")
        legacy.identity = "https://example.com/feed\u{001f}one"
        legacy.positionSeconds = 123
        legacy.downloadFilename = "saved.mp3"
        let canonical = WatchEpisode(feedURL: podcast.feedURL, guid: "one", title: "One",
                                     podcastTitle: "Show", audioURL: "https://example.com/one.mp3")
        let bookmark = WatchBookmark(episode: legacy)
        library.context.insert(podcast)
        library.context.insert(legacy)
        library.context.insert(canonical)
        library.context.insert(bookmark)
        try library.context.save()

        try library.repairLegacyIdentities()
        library.reload()
        XCTAssertEqual(library.episodes.count, 1)
        XCTAssertEqual(library.episodes.first?.identity, "https://example.com/Feed\u{001f}one")
        XCTAssertEqual(library.episodes.first?.positionSeconds, 123)
        XCTAssertEqual(library.episodes.first?.downloadFilename, "saved.mp3")
        XCTAssertEqual(library.bookmarks.first?.episodeIdentity, library.episodes.first?.identity)
        XCTAssertEqual(library.podcasts.first?.feedURL, "https://example.com/Feed")
    }

    func testLegacyQueueBootstrapDoesNotOutvoteNewerRemoteRemoval() throws {
        let library = try WatchLibrary(inMemory: true)
        let episode = makeEpisode()
        episode.queuePosition = 0
        library.context.insert(episode)
        try library.context.save()
        try library.repairLegacyIdentities()
        let events = try library.context.fetch(FetchDescriptor<WatchPendingSyncEvent>())
        let event = try XCTUnwrap(events.first { $0.kind == "queue" })
        let payload = try JSONDecoder().decode(WatchSyncPayload.self, from: event.payload)
        XCTAssertTrue(payload.isQueued)
        XCTAssertEqual(payload.membershipUpdatedAt, WatchQueueResolution.legacyMembershipDate)
        let local = CloudQueueItemProjection()
        local.isQueued = true
        local.membershipUpdatedAt = payload.membershipUpdatedAt
        let remote = CloudQueueItemProjection()
        remote.isQueued = false
        remote.membershipUpdatedAt = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(try XCTUnwrap(WatchQueueResolution.membership([local, remote])).isQueued)
    }

    func testQueueShellReceivesSyncedPositionOnFirstReconcile() throws {
        let library = try WatchLibrary(inMemory: true)
        let cloud = try WatchCloudSync(library: library, inMemory: true)
        let queue = CloudQueueItemProjection()
        queue.feedURL = "https://example.com/feed"
        queue.episodeGUID = "one"
        queue.episodeTitle = "One"
        queue.episodeAudioURL = "https://example.com/one.mp3"
        queue.isQueued = true
        queue.membershipUpdatedAt = Date(timeIntervalSince1970: 100)
        let progress = CloudEpisodeStateProjection()
        progress.feedURL = queue.feedURL
        progress.episodeGUID = queue.episodeGUID
        progress.positionSeconds = 75
        progress.positionUpdatedAt = Date(timeIntervalSince1970: 110)
        try cloud.insertForTesting(queue)
        try cloud.insertForTesting(progress)
        cloud.reconcile()
        XCTAssertEqual(library.episodes.first?.positionSeconds, 75)
    }

    func testFolderTombstoneSuppressesOlderLiveRecord() {
        let live = CloudFolderProjection()
        live.folderID = "folder"
        live.modifiedAt = Date(timeIntervalSince1970: 10)
        let deleted = CloudFolderProjection()
        deleted.folderID = "folder"
        deleted.modifiedAt = Date(timeIntervalSince1970: 20)
        deleted.deletedAt = deleted.modifiedAt
        XCTAssertTrue(WatchFolderResolution.liveLatest([live, deleted]).isEmpty)
    }

    private func makeEpisode() -> WatchEpisode {
        WatchEpisode(feedURL: "https://example.com/feed", guid: "one", title: "One",
                     podcastTitle: "Show", audioURL: "https://example.com/one.mp3")
    }
}

extension WatchCloudSyncTests {
    func testWatchLibraryScale() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EARSHOT_AUDIT"] == "1")
        let library = try WatchLibrary(inMemory: true)
        let cloud = try WatchCloudSync(library: library, inMemory: true, deviceID: "watch")
        for i in 0..<100 {
            let feed = "https://example.test/Feed/\(i)"
            let row = CloudPodcastProjection()
            row.feedURL = "https://EXAMPLE.test:443/Feed/\(i)#ignored"
            row.title = "Show \(i)"
            row.modifiedAt = Date(timeIntervalSince1970: 100)
            try cloud.insertForTesting(row)
            library.context.insert(WatchPodcast(feedURL: feed, title: row.title))
            for j in 0..<10 {
                let episode = WatchEpisode(feedURL: feed, guid: "\(i)-\(j)", title: "Episode \(j)",
                           podcastTitle: row.title, audioURL: "https://example.test/audio.mp3")
                episode.inboxDismissed = false
                library.context.insert(episode)
            }
        }
        try library.context.save()
        library.reload()
        for _ in 0..<5 {
            let start = ProcessInfo.processInfo.systemUptime
            cloud.reconcile()
            let middle = ProcessInfo.processInfo.systemUptime
            let count = library.inbox.count
            let end = ProcessInfo.processInfo.systemUptime
            print("WATCH_AUDIT sync=\((middle-start)*1000) inbox=\((end-middle)*1000)")
            XCTAssertNil(cloud.lastError)
            XCTAssertEqual(count, 1_000)
            XCTAssertEqual(library.podcasts.count, 100)
        }
    }

    func testOldMembershipWithNewerOrderDoesNotRestoreRemovedEpisode() throws {
        let library = try WatchLibrary(inMemory: true)
        let episode = makeEpisode()
        episode.queueMembershipUpdatedAt = Date(timeIntervalSince1970: 200)
        episode.queueOrderUpdatedAt = Date(timeIntervalSince1970: 100)
        library.context.insert(episode)
        try library.context.save()
        library.reload()
        let cloud = try WatchCloudSync(library: library, inMemory: true, deviceID: "watch")
        let row = CloudQueueItemProjection()
        row.feedURL = episode.feedURL
        row.episodeGUID = episode.guid
        row.sourceDeviceID = "phone"
        row.isQueued = true
        row.position = 3
        row.membershipUpdatedAt = Date(timeIntervalSince1970: 50)
        row.modifiedAt = Date(timeIntervalSince1970: 300)
        try cloud.insertForTesting(row)
        cloud.reconcile()
        XCTAssertNil(cloud.lastError)
        XCTAssertNil(episode.queuePosition)
    }
}

extension WatchCloudSyncTests {
    func testRepairUsesMembershipForPresenceAndQueuedRowsForOrder() throws {
        for removed in [true, false] {
            let library = try WatchLibrary(inMemory: true)
            let keeper = makeEpisode()
            keeper.queuePosition = removed ? nil : 4
            keeper.queueMembershipUpdatedAt = Date(timeIntervalSince1970: 200)
            keeper.queueOrderUpdatedAt = Date(timeIntervalSince1970: 200)
            let old = makeEpisode()
            old.identity = "legacy"
            old.queuePosition = 3
            old.queueMembershipUpdatedAt = Date(timeIntervalSince1970: 50)
            old.queueOrderUpdatedAt = Date(timeIntervalSince1970: 300)
            library.context.insert(keeper)
            library.context.insert(old)
            try library.context.save()
            try library.repairLegacyIdentities()
            let reader = ModelContext(library.context.container)
            let rows = try reader.fetch(FetchDescriptor<WatchEpisode>())
            XCTAssertEqual(rows.count, 1)
            XCTAssertEqual(rows.first?.queuePosition, removed ? nil : 3)
            XCTAssertEqual(rows.first?.queueMembershipUpdatedAt, Date(timeIntervalSince1970: 200))
        }
    }
}

extension WatchCloudSyncTests {
    func testSubscriptionTitlesRespectAliasesAndNewerLocalEdits() throws {
        let library = try WatchLibrary(inMemory: true)
        let cloud = try WatchCloudSync(library: library, inMemory: true, deviceID: "watch")
        let episode = makeEpisode()
        episode.inboxDismissed = false
        let local = WatchPodcast(feedURL: episode.feedURL, title: "Local")
        local.modifiedAt = Date(timeIntervalSince1970: 150)
        let other = WatchEpisode(feedURL: "https://example.com/Feed", guid: episode.guid,
                                 title: "Other", podcastTitle: "Orphan", audioURL: episode.audioURL)
        other.inboxDismissed = false
        library.context.insert(local)
        library.context.insert(episode)
        library.context.insert(other)
        try library.context.save()
        library.reload()
        let row = CloudPodcastProjection()
        row.feedURL = "https://EXAMPLE.COM:443/feed#fragment"
        row.title = "Remote"
        row.modifiedAt = Date(timeIntervalSince1970: 100)
        try cloud.insertForTesting(row)
        cloud.reconcile()
        XCTAssertNil(cloud.lastError)
        XCTAssertEqual(episode.podcastTitle, "Local")
        XCTAssertEqual(other.podcastTitle, "Orphan")
        XCTAssertEqual(library.inbox.map(\.identity), [episode.identity])
        row.modifiedAt = Date(timeIntervalSince1970: 200)
        try row.modelContext?.save()
        cloud.reconcile()
        XCTAssertNil(cloud.lastError)
        XCTAssertEqual(episode.podcastTitle, "Remote")
        XCTAssertEqual(other.podcastTitle, "Orphan")
        XCTAssertEqual(library.podcasts.count, 1)
    }
}

extension WatchCloudSyncTests {
    func testUndatedQueuedDuplicateSurvivesOnlyWithoutDatedRemoval() throws {
        for removed in [false, true] {
            let library = try WatchLibrary(inMemory: true)
            let keeper = makeEpisode()
            if removed { keeper.queueMembershipUpdatedAt = Date(timeIntervalSince1970: 100) }
            let legacy = makeEpisode()
            legacy.identity = "legacy"
            legacy.queuePosition = 2
            legacy.queueOrderUpdatedAt = Date(timeIntervalSince1970: 300)
            library.context.insert(keeper)
            library.context.insert(legacy)
            try library.context.save()
            try library.repairLegacyIdentities()
            let reader = ModelContext(library.context.container)
            let rows = try reader.fetch(FetchDescriptor<WatchEpisode>())
            XCTAssertEqual(rows.count, 1)
            XCTAssertEqual(rows.first?.queuePosition, removed ? nil : 2)
            let events = try reader.fetch(FetchDescriptor<WatchPendingSyncEvent>()).filter { $0.kind == "queue" }
            XCTAssertEqual(events.count, removed ? 0 : 1)
        }
    }
}

extension WatchCloudSyncTests {
    func testPositionOnlySavesAvoidReloadAndStillPublish() async throws {
        let library = try WatchLibrary(inMemory: true)
        let item = makeEpisode()
        library.context.insert(item)
        try library.context.save()
        library.reload()
        var updates = 0
        library.onLocalChange = { updates += 1 }
        let player = WatchPlayer(library: library)
        player.simulatedSeek = { _ in }
        await player.play(item, announce: false)
        let count = library.reloadCount
        for value in [15, 30, 45, 60] {
            await player.seek(to: Double(value))
        }
        XCTAssertEqual(library.reloadCount, count)
        XCTAssertEqual(updates, 4)
        let reader = ModelContext(library.context.container)
        XCTAssertEqual(try reader.fetch(FetchDescriptor<WatchEpisode>()).first?.positionSeconds, 60)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<WatchPendingSyncEvent>()), 1)
        library.context.insert(WatchPodcast(feedURL: item.feedURL, title: "Extra"))
        await player.seek(to: 75)
        XCTAssertEqual(library.reloadCount, count + 1)
        XCTAssertEqual(library.podcasts.first?.title, "Extra")
    }

    func testFailedPlayedDoesNotResetNextListeningPositionEvent() async throws {
        let library = try WatchLibrary(inMemory: true)
        let item = makeEpisode()
        item.positionSeconds = 600
        item.inboxDismissed = false
        library.context.insert(item)
        try library.context.save()
        library.reload()
        let player = WatchPlayer(library: library)
        player.simulatedSeek = { _ in }
        await player.play(item, announce: false)
        library.beforePersist = { throw CocoaError(.fileWriteUnknown) }
        library.markPlayed(item, played: true)
        XCTAssertFalse(item.isPlayed)
        XCTAssertFalse(item.inboxDismissed)
        XCTAssertEqual(item.positionSeconds, 600)
        XCTAssertNil(item.positionResetAt)
        XCTAssertEqual(item.playedUpdatedAt, .distantPast)
        XCTAssertFalse(library.context.hasChanges)
        library.beforePersist = nil
        await player.seek(to: 615)
        let reader = ModelContext(library.container)
        let events = try reader.fetch(FetchDescriptor<WatchPendingSyncEvent>())
        XCTAssertEqual(events.count, 1)
        let payload = try JSONDecoder().decode(WatchSyncPayload.self, from: XCTUnwrap(events.first).payload)
        XCTAssertEqual(payload.position, 615)
        XCTAssertNil(payload.positionResetAt)
        XCTAssertFalse(payload.isPlayed)
        XCTAssertFalse(payload.inboxDismissed)
        XCTAssertEqual(payload.playedUpdatedAt, .distantPast)
    }

    func testAuditFailedEnqueueDoesNotSignalPeerSuccess() throws {
        let library = try WatchLibrary(inMemory: true)
        let item = makeEpisode()
        library.context.insert(item)
        try library.context.save()
        library.reload()
        var callbacks = 0
        library.onQueueChange = { callbacks += 1 }
        var spoken: [String] = []
        library.onActionAnnouncement = { spoken.append($0) }
        library.beforePersist = { throw CocoaError(.fileWriteUnknown) }
        library.enqueue(item, next: true)
        let reader = ModelContext(library.context.container)
        XCTAssertNil(try reader.fetch(FetchDescriptor<WatchEpisode>()).first?.queuePosition)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<WatchPendingSyncEvent>()), 0)
        XCTAssertEqual(callbacks, 0)
        let failure = "Could not save this change. Please try again."
        XCTAssertEqual(spoken, [failure])
        XCTAssertNil(item.queuePosition)
        XCTAssertFalse(library.context.hasChanges)
        library.markPlayed(item, played: true)
        library.addBookmark(item)
        XCTAssertFalse(item.isPlayed)
        XCTAssertTrue(library.bookmarks.isEmpty)
        library.finishPlayback(item, at: 77)
        XCTAssertEqual(spoken, [failure, failure, failure])
        let pending = WatchPodcast(feedURL: "https://example.test/pending", title: "Unrelated")
        library.context.insert(pending)
        library.enqueue(item, next: true)
        XCTAssertTrue(library.context.hasChanges)
        XCTAssertNil(item.queuePosition)
        XCTAssertEqual(callbacks, 0)
        library.beforePersist = nil
        try library.context.save()
        let check = ModelContext(library.container)
        XCTAssertEqual(try check.fetchCount(FetchDescriptor<WatchPodcast>()), 1)
        XCTAssertEqual(try check.fetchCount(FetchDescriptor<WatchPendingSyncEvent>()), 0)
        XCTAssertEqual(try check.fetchCount(FetchDescriptor<WatchBookmark>()), 0)
        library.enqueue(item, next: true)
        XCTAssertEqual(callbacks, 1)
        XCTAssertEqual(spoken, [failure, failure, failure, failure, "Added One to Play Next"])
        XCTAssertEqual(try ModelContext(library.container).fetchCount(FetchDescriptor<WatchPendingSyncEvent>()), 1)
        let event = try XCTUnwrap(library.context.fetch(FetchDescriptor<WatchPendingSyncEvent>()).first)
        let payload = event.payload
        let date = event.createdAt
        let clock = item.queueMembershipUpdatedAt
        library.beforePersist = { throw CocoaError(.fileWriteUnknown) }
        library.removeFromQueue(item, announce: false)
        XCTAssertEqual(item.queuePosition, 0)
        XCTAssertEqual(item.queueMembershipUpdatedAt, clock)
        XCTAssertEqual(event.payload, payload)
        XCTAssertEqual(event.createdAt, date)
        XCTAssertFalse(library.context.hasChanges)
        XCTAssertEqual(callbacks, 1)
        XCTAssertEqual(spoken.last, "Added One to Play Next")
    }
}

extension WatchCloudSyncTests {
    func testQueueRowValuesMatchOrderedSnapshot() throws {
        let library = try WatchLibrary(inMemory: true)
        let audit = ProcessInfo.processInfo.environment["EARSHOT_AUDIT"] == "1"
        let size = audit ? 100 : 4
        for i in 0..<size {
            let row = WatchEpisode(feedURL: "https://example.test/feed", guid: "\(i)", title: "Episode",
                                   podcastTitle: "Show", audioURL: "https://example.test/audio")
            row.queuePosition = size - i
            row.positionSeconds = i == 0 ? 15 : 0
            library.context.insert(row)
        }
        try library.context.save()
        library.reload()
        for _ in 0..<(audit ? 3 : 1) {
            var control: [String] = []
            if audit {
                // The original Queue row evaluated the sorted collection
                // separately for the position and the number of episodes.
                let start = ProcessInfo.processInfo.systemUptime
                control = library.queue.map { episode in
                    let state = episode.isPlayed ? "Played" : episode.positionSeconds > 0 ? "Partly played" : "Unplayed"
                    guard let index = library.queue.firstIndex(where: { $0.identity == episode.identity }) else {
                        return state
                    }
                    return "\(state), position \(index + 1) of \(library.queue.count)"
                }
                print("QUEUE_CONTROL_MS", (ProcessInfo.processInfo.systemUptime - start) * 1000)
            }
            let start = ProcessInfo.processInfo.systemUptime
            let queue = library.queue
            let values = queue.map { WatchPlayableEpisodeRow.spokenValue(for: $0, in: queue) }
            if audit { print("QUEUE_ROWS_MS", (ProcessInfo.processInfo.systemUptime - start) * 1000) }
            if audit { XCTAssertEqual(values, control) }
            XCTAssertEqual(values.first, "Unplayed, position 1 of \(size)")
            XCTAssertEqual(values.last, "Partly played, position \(size) of \(size)")
        }
        let last = try XCTUnwrap(library.queue.last)
        library.moveQueue(last, offset: -1)
        XCTAssertEqual(WatchPlayableEpisodeRow.spokenValue(for: last, in: library.queue),
                       "Partly played, position \(size - 1) of \(size)")
        XCTAssertEqual(WatchPlayableEpisodeRow.spokenValue(for: last, in: []), "Partly played")
    }
}
