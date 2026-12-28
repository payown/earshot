import XCTest
import SwiftData
import AVFoundation
@testable import Earshot

@MainActor
final class KeepFinishedQueueTests: XCTestCase {
    func testMarkPlayedQuickActionFollowsRetentionWithoutChangingOtherQueueRows() throws {
        for keep in [false, true] {
            let (context, episodes) = fixture()
            AppSettingsStore(context: context).setBool(keep, for: SettingsKey.keepFinishedEpisodesInQueue)
            let target = episodes[1]
            target.positionSeconds = 47
            try context.save()
            let otherID = episodes[2].queueItem?.persistentModelID
            var focusSawQueuedUnplayedRow = false
            let actions = buildEpisodeActions(
                episode: target, order: [.markPlayed], player: PlayerService(),
                downloads: DownloadManager(), context: context,
                onShowNotes: {}, onShare: {}, onBookmarks: {},
                onMarkPlayed: { nowPlayed in
                    focusSawQueuedUnplayedRow = nowPlayed && !target.isPlayed
                        && QueueRepository(context: context).queue().contains {
                            $0.persistentModelID == target.persistentModelID
                        }
                }
            )
            XCTAssertEqual(actions.map(\.label), ["Mark as played"])
            actions[0].run()
            XCTAssertTrue(focusSawQueuedUnplayedRow)
            XCTAssertTrue(target.isPlayed)
            XCTAssertTrue(target.inboxDismissed)
            XCTAssertEqual(target.positionSeconds, 47)
            XCTAssertEqual(QueueRepository(context: context).queue().map(\.guid),
                           keep ? ["0", "1", "2"] : ["0", "2"])
            XCTAssertEqual(episodes[2].queueItem?.persistentModelID, otherID)
            XCTAssertFalse(episodes[0].isPlayed)
            XCTAssertFalse(context.hasChanges)
            if !keep {
                XCTAssertTrue(try PendingCloudQueueMutation.memberships(in: context)
                    .contains { $0.guid == "1" && !$0.isQueued })
            }
        }
    }

    func testInboxMarkPlayedFollowsRetentionForQueuedEpisode() {
        for keep in [false, true] {
            let (context, episodes) = fixture()
            AppSettingsStore(context: context).setBool(keep, for: SettingsKey.keepFinishedEpisodesInQueue)
            InboxRepository(context: context).markPlayed(episodes[1])
            XCTAssertTrue(episodes[1].isPlayed)
            XCTAssertEqual(QueueRepository(context: context).queue().map(\.guid),
                           keep ? ["0", "1", "2"] : ["0", "2"])
        }
    }

    func testSelectedAndWholePodcastMarkPlayedFollowRetention() async {
        for keep in [false, true] {
            let (context, episodes) = fixture()
            AppSettingsStore(context: context).setBool(keep, for: SettingsKey.keepFinishedEpisodesInQueue)
            guard let podcast = episodes[0].podcast else { XCTFail("missing podcast"); return }
            let repo = EpisodeRepository(context: context)
            let selectedCount = await repo.markSelectedPlayed(
                in: podcast, ids: [episodes[1].persistentModelID]
            )
            XCTAssertEqual(selectedCount, 1)
            XCTAssertEqual(QueueRepository(context: context).queue().map(\.guid),
                           keep ? ["0", "1", "2"] : ["0", "2"])
            let remainingCount = await repo.markAllPlayed(in: podcast)
            XCTAssertEqual(remainingCount, 2)
            XCTAssertTrue(episodes.allSatisfy(\.isPlayed))
            XCTAssertEqual(QueueRepository(context: context).queue().map(\.guid),
                           keep ? ["0", "1", "2"] : [])
            XCTAssertFalse(context.hasChanges)
        }
    }

    func testPreferenceDefaultsOffPersistsAndMirrors() {
        let context = TestStore.freshContext()
        let settings = SettingsStore()
        settings.configure(context: context)
        XCTAssertFalse(settings.keepFinishedEpisodesInQueue)
        settings.keepFinishedEpisodesInQueue = true
        let reopened = SettingsStore()
        reopened.configure(context: context)
        XCTAssertTrue(reopened.keepFinishedEpisodesInQueue)
        XCTAssertFalse(AppSettingScope.isLocal(SettingsKey.keepFinishedEpisodesInQueue))
    }

    func testDefaultCompletionRemovesButOptInKeepsIdentityOrderAndPlayedState() throws {
        let (context, episodes) = fixture()
        let repo = QueueRepository(context: context)
        XCTAssertTrue(repo.finishPlayback(episodes[0]))
        XCTAssertEqual(repo.queue().map(\.guid), ["1", "2"])
        AppSettingsStore(context: context).setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
        try LocalAppSettingIdentity.setValue(
            "synthetic-phone", for: SettingsKey.listeningPlacesDeviceID, in: context
        )
        try context.save()
        let itemID = episodes[1].queueItem?.persistentModelID
        episodes[1].positionSeconds = 42
        XCTAssertTrue(repo.finishPlayback(episodes[1]))
        XCTAssertEqual(repo.queue().map(\.guid), ["1", "2"])
        XCTAssertEqual(episodes[1].queueItem?.persistentModelID, itemID)
        XCTAssertTrue(episodes[1].isPlayed)
        XCTAssertNotNil(episodes[1].playedAt)
        XCTAssertTrue(episodes[1].inboxDismissed)
        XCTAssertEqual(episodes[1].positionSeconds, 0,
                       "natural completion saves Played and its reset together")
        XCTAssertFalse(context.hasChanges)
        guard case .event(let completed) = try ListeningPlacesEventJournal.read(
            for: episodes[1], in: context
        ) else { return XCTFail("completion needs one durable event") }
        XCTAssertTrue(completed.played)
        XCTAssertEqual(completed.positionMilliseconds, 0)
        XCTAssertTrue(try PendingCloudQueueMutation.memberships(in: context).allSatisfy { $0.guid != "1" || $0.isQueued })
    }

    func testUnqueuedCompletionNeverAddsMembershipAndManualMarkStillRemoves() {
        let (context, episodes) = fixture()
        let repo = QueueRepository(context: context)
        AppSettingsStore(context: context).setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
        XCTAssertTrue(repo.cancelFromQueue(episodes[0]))
        XCTAssertTrue(repo.finishPlayback(episodes[0]))
        XCTAssertNil(episodes[0].queueItem)
        XCTAssertTrue(repo.markPlayedAndRemove(episodes[1]))
        XCTAssertNil(episodes[1].queueItem)
    }

    func testManualRemovalAndClearKeepRetainedCompletionEvenAfterOptOut() {
        let (context, episodes) = fixture()
        let repo = QueueRepository(context: context)
        let settings = AppSettingsStore(context: context)
        settings.setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
        XCTAssertTrue(repo.finishPlayback(episodes[0]))
        XCTAssertTrue(repo.finishPlayback(episodes[1]))
        settings.setBool(false, for: SettingsKey.keepFinishedEpisodesInQueue)
        XCTAssertTrue(repo.cancelFromQueue(episodes[0]))
        XCTAssertTrue(episodes[0].isPlayed)
        XCTAssertTrue(repo.clear())
        XCTAssertTrue(episodes[1].isPlayed)
        XCTAssertFalse(episodes[2].isPlayed)
        XCTAssertTrue(repo.queue().isEmpty)
    }

    func testDownloadRetentionIsIndependent() throws {
        for delete in [false, true] {
            let (context, episodes) = fixture()
            let settings = AppSettingsStore(context: context)
            settings.setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
            settings.setBool(delete, for: SettingsKey.deleteDownloadAfterPlayed)
            let episode = episodes[0]
            episode.downloadPath = "retention-test.mp3"
            ActiveDownload.setDownloadStatus(.downloaded, on: episode, in: context)
            try context.save()
            XCTAssertTrue(QueueRepository(context: context).finishPlayback(episode))
            XCTAssertNotNil(episode.queueItem)
            XCTAssertEqual(episode.downloadPath == nil, delete)
            XCTAssertEqual(episode.downloadStatus, delete ? .none : .downloaded)
        }
    }

    func testNaturalCompletionSkipsFinishedWithoutWrapAndRetainsPositionInQueue() async {
        let (context, episodes) = fixture()
        AppSettingsStore(context: context).setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
        episodes[1].isPlayed = true
        try? context.save()
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.load(episodes[0])
        await finish(player, expecting: episodes[2].persistentModelID)
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes[2].persistentModelID)
        XCTAssertEqual(QueueRepository(context: context).queue().map(\.guid), ["0", "1", "2"])
        XCTAssertTrue(episodes[0].isPlayed)
        XCTAssertEqual(episodes[0].positionSeconds, 0)
    }

    func testNaturalQueueAdvanceStartsAtPrefetchedEligiblePeerPlace() async throws {
        let (context, episodes) = fixture()
        let audioURL = try silentAudioURL()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        episodes[0].audioURL = audioURL.absoluteString
        episodes[1].audioURL = audioURL.absoluteString
        episodes[1].positionSeconds = 12
        try ListeningPlacesPublicFeedApproval.stageSyntheticDirectoryFixture(
            for: try XCTUnwrap(episodes[1].podcast?.feedURL), in: context
        )
        try LocalAppSettingIdentity.setValue(
            "synthetic-phone", for: SettingsKey.listeningPlacesDeviceID, in: context
        )
        try ListeningPlacesEventJournal.stageLocalMutation(
            of: episodes[1], in: context, deviceID: "synthetic-phone",
            now: Date.now.addingTimeInterval(-120)
        )
        try context.save()
        let peerTime = Date.now.addingTimeInterval(-60)
        let peer = try ListeningPlacesFormat.encodedDeviceFile(
            deviceID: "desktop99", appVersion: "quill/test", writtenAt: peerTime,
            records: [.episode(
                guid: episodes[1].guid, enclosureURL: episodes[1].audioURL,
                positionSeconds: 19, durationSeconds: nil, played: false,
                updatedAt: peerTime
            )]
        )
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "next-queue-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = ListeningPlacesService(readOtherDeviceFiles: { _, _ in
            ListeningPlacesOtherDeviceRead(
                files: [.init(fileName: "desktop99.json", data: peer)], skipped: []
            )
        })
        service.configure(context: context)
        await service.chooseFolder(folder, enableSharing: false)
        service.setReceivePlaybackEnabled(true)
        // A launch read defers a position for the loaded episode. When it
        // becomes upcoming, Queue can use that cache without provider I/O.
        await service.receiveAtLaunch { episodes[1].persistentModelID }
        XCTAssertEqual(episodes[1].positionSeconds, 12, "never seek a loaded episode during launch")
        let player = PlayerService()
        player.configure(context: context)
        player.configureQueuePlaceService(service)
        defer { player.stopAndUnload(); service.releasePersistence() }
        player.play(episodes[0])
        for _ in 0..<100 where episodes[1].positionSeconds != 19 {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(episodes[1].positionSeconds, 19,
                       "the prefetched peer event is durable before advance")
        await finish(player, expecting: episodes[1].persistentModelID)
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes[1].persistentModelID)
        for _ in 0..<200 where player.currentPositionSeconds != 19 {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(player.currentPositionSeconds, 19)
        let persisted = ModelContext(context.container)
        let survivor = try XCTUnwrap(persisted.fetch(FetchDescriptor<Episode>())
            .first(where: { $0.guid == episodes[1].guid }))
        XCTAssertEqual(survivor.positionSeconds, 19,
                       "auto-advance must not save a spurious zero over the peer place")
        guard case .event(let event) = try ListeningPlacesEventJournal.read(
            for: survivor, in: persisted
        ) else { return XCTFail("the recovered place needs its peer event") }
        XCTAssertEqual(event.sourceDeviceID, "desktop99")
        XCTAssertEqual(event.positionMilliseconds, 19_000)
    }

    func testTurningRetentionOffStillSkipsPreviouslyRetainedFinishedRows() async {
        let (context, episodes) = fixture()
        let settings = AppSettingsStore(context: context)
        settings.setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
        XCTAssertTrue(QueueRepository(context: context).finishPlayback(episodes[1]))
        settings.setBool(false, for: SettingsKey.keepFinishedEpisodesInQueue)
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.load(episodes[0])
        await finish(player, expecting: episodes[2].persistentModelID)
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes[2].persistentModelID)
        XCTAssertEqual(QueueRepository(context: context).queue().map(\.guid), ["1", "2"])
        XCTAssertTrue(episodes[1].isPlayed)
    }

    func testPlayNextOverrideDoesNotAutomaticallyReplayHeardEpisode() async {
        let (context, episodes) = fixture()
        AppSettingsStore(context: context).setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
        episodes[1].isPlayed = true
        episodes[1].status = .inQueue // A prior requeue must not erase completion.
        try? context.save()
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.load(episodes[0])
        player.registerPlayNext(episodes[1])
        await finish(player, expecting: episodes[2].persistentModelID)
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes[2].persistentModelID)
    }

    func testSkippingFinishedStillRespectsPodcastBoundary() async {
        let (context, episodes) = fixture()
        let other = Podcast(feedURL: "https://example.com/other", title: "Other")
        context.insert(other)
        episodes[2].podcast = other
        episodes[1].isPlayed = true
        try? context.save()
        let settings = AppSettingsStore(context: context)
        settings.setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
        settings.setBool(false, for: SettingsKey.continueAfterGroupEnds)
        settings.setQueueGrouping(.podcast)
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.load(episodes[0])
        await finish(player, expecting: nil)
        XCTAssertNil(player.nowPlayingEpisodeID)
        XCTAssertFalse(episodes[2].isPlayed)
    }

    func testWrapSkipsRetainedHeardRowsAndFindsEarlierUnheard() async {
        let (context, episodes) = fixture()
        let settings = AppSettingsStore(context: context)
        settings.setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
        settings.setBool(true, for: SettingsKey.wrapQueue)
        episodes[0].isPlayed = true
        try? context.save()
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.load(episodes[2])
        await finish(player, expecting: episodes[1].persistentModelID)
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes[1].persistentModelID)
        XCTAssertEqual(QueueRepository(context: context).queue().count, 3)
    }

    func testAllFinishedStopsEvenWithWrapAndExplicitReplayRemainsAvailable() async {
        let (context, episodes) = fixture()
        let settings = AppSettingsStore(context: context)
        settings.setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
        settings.setBool(true, for: SettingsKey.wrapQueue)
        episodes[0].isPlayed = true
        episodes[1].isPlayed = true
        try? context.save()
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.load(episodes[2])
        await finish(player, expecting: nil)
        XCTAssertNil(player.nowPlayingEpisodeID)
        XCTAssertEqual(QueueRepository(context: context).queue().count, 3)
        XCTAssertTrue(episodes[2].isPlayed)
        player.play(episodes[0])
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes[0].persistentModelID)
    }

    func testStopAfterCurrentAndSleepTimerRetainFinishedEpisode() async {
        for timer in [false, true] {
            let (context, episodes) = fixture()
            AppSettingsStore(context: context).setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
            let player = PlayerService()
            player.configure(context: context)
            player.load(episodes[0])
            if timer { player.sleepTimer.set(.endOfEpisode) }
            else { player.toggleStopAfterEpisode() }
            await finish(player, expecting: nil)
            XCTAssertNil(player.nowPlayingEpisodeID)
            XCTAssertTrue(episodes[0].isPlayed)
            XCTAssertEqual(QueueRepository(context: context).queue().count, 3)
            player.stopAndUnload()
        }
    }

    func testFolderCompletionRetainsOnlyExistingMembershipAndManualCompletionRemoves() {
        let (context, episodes) = fixture()
        AppSettingsStore(context: context).setBool(true, for: SettingsKey.keepFinishedEpisodesInQueue)
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        XCTAssertTrue(player.finishFolderEpisode(episodes[0], naturalCompletion: true))
        XCTAssertNotNil(episodes[0].queueItem)
        XCTAssertTrue(episodes[0].isPlayed)
        XCTAssertTrue(player.finishFolderEpisode(episodes[1]))
        XCTAssertNil(episodes[1].queueItem)
    }

    func testUnloadingReleasesPendingRemovalWithoutDeletingTheNextDownload() throws {
        let (context, episodes) = fixture()
        let target = episodes[0]
        let files = try stageDownloads(Array(episodes.prefix(2)), in: context)
        let manager = DownloadManager()
        manager.configureForTesting(context: context, isOnWifi: true)
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.load(target)
        let action = try XCTUnwrap(buildQueueActions(
            episode: target, order: [.download], moveMode: .flat,
            player: player, downloads: manager, context: context,
            onShowNotes: {}, onFocus: { _ in }
        ).first)
        XCTAssertEqual(action.label, "Remove download")
        action.run()
        XCTAssertEqual(target.downloadStatus, .none)
        XCTAssertNil(target.downloadPath)
        XCTAssertFalse(target.isPlayed)
        XCTAssertEqual(QueueRepository(context: context).queue().map(\.guid), ["0", "1", "2"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: files[0].path), "The loaded item still needs its file")
        player.stopAndUnload()
        XCTAssertNil(player.currentMediaURLForTesting)
        XCTAssertTrue(DownloadCleanup.retryFileRemovals(in: context.container))
        XCTAssertFalse(FileManager.default.fileExists(atPath: files[0].path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: files[1].path))
    }

    func testOldUnloadAndDeletionCannotReleaseReplacementDownloadLease() throws {
        let (context, episodes) = fixture()
        let files = try stageDownloads(Array(episodes.prefix(2)), in: context)
        let manager = DownloadManager()
        manager.configureForTesting(context: context, isOnWifi: true)
        let old = PlayerService()
        let replacement = PlayerService()
        old.configure(context: context)
        replacement.configure(context: context)
        defer { old.stopAndUnload(); replacement.stopAndUnload() }
        old.load(episodes[0])
        replacement.load(episodes[0])
        XCTAssertTrue(manager.removeDownload(episodes[0]))
        old.stopAndUnload()
        XCTAssertTrue(DownloadCleanup.retryFileRemovals(in: context.container))
        XCTAssertTrue(FileManager.default.fileExists(atPath: files[0].path))

        replacement.load(episodes[1])
        XCTAssertTrue(manager.removeDownload(episodes[1]))
        let oldIDs: Set<PersistentIdentifier> = [episodes[0].persistentModelID]
        NotificationCenter.default.post(name: .earshotWillDeleteEpisodes, object: nil,
                                        userInfo: [PlayerService.willDeleteEpisodeIDsKey: oldIDs])
        XCTAssertEqual(replacement.nowPlayingEpisodeID, episodes[1].persistentModelID)
        XCTAssertTrue(DownloadCleanup.retryFileRemovals(in: context.container))
        XCTAssertFalse(FileManager.default.fileExists(atPath: files[0].path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: files[1].path))
        replacement.stopAndUnload()
        XCTAssertTrue(DownloadCleanup.retryFileRemovals(in: context.container))
        XCTAssertFalse(FileManager.default.fileExists(atPath: files[1].path))
    }

    func testSkipForwardToEndWhilePlayingRespectsQueueRetention() async throws {
        for keep in [false, true] {
            let (context, episodes) = fixture()
            let target = episodes[0]
            let settings = AppSettingsStore(context: context)
            settings.setBool(keep, for: SettingsKey.keepFinishedEpisodesInQueue)
            settings.setBool(true, for: SettingsKey.deleteDownloadAfterPlayed)
            settings.setBool(false, for: SettingsKey.continueAfterEpisode)
            settings.setInt(10, for: SettingsKey.skipForwardSeconds)
            let files = try stageDownloads(Array(episodes.prefix(2)), in: context)
            let player = PlayerService()
            player.configure(context: context)
            defer { player.stopAndUnload() }
            let ended = expectation(description: "Target download reached its real end")
            let token = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
            ) { note in
                guard let item = note.object as? AVPlayerItem, let asset = item.asset as? AVURLAsset,
                      asset.url.lastPathComponent == files[0].lastPathComponent else { return }
                XCTAssertEqual(item.currentTime().seconds, 30, accuracy: 0.1)
                ended.fulfill()
            }
            defer { NotificationCenter.default.removeObserver(token) }
            player.play(target)
            for _ in 0..<200 where !player.isActuallyPlaying { try await Task.sleep(for: .milliseconds(25)) }
            guard player.isActuallyPlaying else { return XCTFail("Downloaded audio did not start") }
            player.seek(to: 23)
            for _ in 0..<100 where player.currentWatchSnapshotPosition < 22.9 {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(player.currentWatchSnapshotPosition, 23, accuracy: 0.6)
            player.skipForward()
            await fulfillment(of: [ended], timeout: 3)
            for _ in 0..<100 where !target.isPlayed { try await Task.sleep(for: .milliseconds(10)) }
            let fresh = ModelContext(context.container)
            let saved = try XCTUnwrap(fresh.fetch(FetchDescriptor<Episode>()).first { $0.guid == "0" })
            XCTAssertTrue(saved.isPlayed)
            XCTAssertEqual(QueueRepository(context: fresh).queue().map(\.guid), keep ? ["0", "1", "2"] : ["1", "2"])
            XCTAssertNil(player.nowPlayingEpisodeID)
            XCTAssertEqual(target.downloadStatus, .none)
            player.stopAndUnload()
            XCTAssertTrue(DownloadCleanup.retryFileRemovals(in: context.container))
            XCTAssertFalse(FileManager.default.fileExists(atPath: files[0].path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: files[1].path))
        }
    }

    func testDownloadedNearEndSkipAndNaturalEndPreserveUnrelatedQueueRows() async throws {
        enum Route: CaseIterable { case natural, playingSkip, pausedSkip }
        for route in Route.allCases {
            let (context, episodes) = fixture()
            let target = episodes[0]
            episodes[2].isPlayed = true
            let settings = AppSettingsStore(context: context)
            settings.setBool(false, for: SettingsKey.keepFinishedEpisodesInQueue)
            settings.setBool(true, for: SettingsKey.deleteDownloadAfterPlayed)
            settings.setBool(true, for: SettingsKey.continueAfterEpisode)
            settings.setInt(10, for: SettingsKey.skipForwardSeconds)
            let files = try stageDownloads(Array(episodes.prefix(2)), in: context)
            let player = PlayerService()
            player.configure(context: context)
            defer { player.stopAndUnload() }
            player.play(target)
            for _ in 0..<200 where !player.isActuallyPlaying { try await Task.sleep(for: .milliseconds(25)) }
            guard player.isActuallyPlaying else { return XCTFail("Local audio did not start") }
            if route == .pausedSkip { player.pause() }
            player.seek(to: 28)
            for _ in 0..<100 where player.currentWatchSnapshotPosition < 27.9 {
                try await Task.sleep(for: .milliseconds(10))
            }
            if route != .natural { player.skipForward() }
            if route == .pausedSkip {
                try await Task.sleep(for: .milliseconds(500))
                XCTAssertFalse(player.isPlaying)
                XCTAssertFalse(target.isPlayed)
                XCTAssertEqual(player.currentWatchSnapshotPosition, 30, accuracy: 0.1)
            } else {
                for _ in 0..<250 where player.nowPlayingEpisodeID != episodes[1].persistentModelID {
                    try await Task.sleep(for: .milliseconds(25))
                }
                XCTAssertEqual(player.nowPlayingEpisodeID, episodes[1].persistentModelID)
                XCTAssertTrue(target.isPlayed)
                XCTAssertEqual(target.downloadStatus, .none)
            }
            let fresh = ModelContext(context.container)
            let rows = QueueRepository(context: fresh).queue()
            XCTAssertEqual(rows.map(\.guid), route == .pausedSkip ? ["0", "1", "2"] : ["1", "2"])
            XCTAssertEqual(rows.last?.isPlayed, true)
            XCTAssertTrue(FileManager.default.fileExists(atPath: files[1].path))
        }
    }

    private func stageDownloads(_ episodes: [Episode], in context: ModelContext) throws -> [URL] {
        let directory = try DownloadPaths.downloadsDirectory()
        let files = try episodes.map { episode in
            let source = try silentAudioURL()
            defer { try? FileManager.default.removeItem(at: source) }
            let url = directory.appendingPathComponent(source.lastPathComponent)
            try FileManager.default.copyItem(at: source, to: url)
            addTeardownBlock { try? FileManager.default.removeItem(at: url) }
            episode.durationSeconds = 30
            episode.downloadPath = url.lastPathComponent
            ActiveDownload.setDownloadStatus(.downloaded, on: episode, in: context)
            return url
        }
        try context.save()
        return files
    }

    private func finish(_ player: PlayerService, expecting id: PersistentIdentifier?) async {
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
        for _ in 0..<200 {
            if player.nowPlayingEpisodeID == id { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private func fixture() -> (ModelContext, [Episode]) {
        let context = TestStore.freshContext()
        let show = Podcast(feedURL: "https://example.com/feed", title: "Show")
        context.insert(show)
        let episodes = (0..<3).map { index in
            let episode = Episode(guid: String(index), title: "Episode \(index)", audioURL: "https://example.com/\(index).mp3")
            context.insert(episode)
            episode.podcast = show
            QueueRepository(context: context).add(episode)
            return episode
        }
        return (context, episodes)
    }

    private func silentAudioURL() throws -> URL {
        let sampleRate: UInt32 = 8_000
        let bytesPerSecond: UInt32 = 16_000
        let sampleBytes = bytesPerSecond * 30
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(UInt32(36) + sampleBytes)
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(sampleRate)
        append(bytesPerSecond)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(sampleBytes)
        data.append(Data(count: Int(sampleBytes)))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("next-queue-\(UUID().uuidString).wav")
        try data.write(to: url, options: .atomic)
        return url
    }
}
