import AVFoundation
import CloudKit
import SwiftData
import XCTest
@testable import Earshot

actor FakePlaybackHandoffClient: PlaybackHandoffClient {
    nonisolated let isEnabled = true
    var fetched: PlaybackHandoffSnapshot?
    var fetchDelayNanoseconds: UInt64 = 0
    private(set) var fetchedIdentities: [PlaybackHandoffIdentity] = []
    private(set) var published: [PlaybackHandoffSnapshot] = []

    init(fetched: PlaybackHandoffSnapshot? = nil) {
        self.fetched = fetched
    }

    func setFetchDelay(_ nanoseconds: UInt64) {
        fetchDelayNanoseconds = nanoseconds
    }

    func fetchLatest(
        for identity: PlaybackHandoffIdentity
    ) async throws -> PlaybackHandoffSnapshot? {
        fetchedIdentities.append(identity)
        if fetchDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: fetchDelayNanoseconds)
        }
        guard fetched?.identity == identity else { return nil }
        return fetched
    }

    func publish(_ snapshot: PlaybackHandoffSnapshot) async throws {
        published.append(snapshot)
    }
}

@MainActor
final class PlaybackHandoffTests: XCTestCase {
    private func makeEpisode(
        _ context: ModelContext,
        position: Int = 0,
        followed: Bool = true
    ) -> Episode {
        let podcast = Podcast(
            feedURL: "HTTPS://Example.com/feed/",
            title: "Show",
            subscriptionStateRaw: followed
                ? nil : PodcastSubscriptionState.catalogOnly.rawValue
        )
        context.insert(podcast)
        let episode = Episode(
            guid: "episode-1",
            title: "Episode",
            audioURL: "https://example.com/episode.mp3"
        )
        episode.podcast = podcast
        episode.positionSeconds = position
        context.insert(episode)
        try? context.save()
        return episode
    }

    private func identity() throws -> PlaybackHandoffIdentity {
        try XCTUnwrap(
            PlaybackHandoffIdentity(
                feedURL: "https://example.com/feed/",
                guid: "episode-1"
            )
        )
    }

    /// Handoff assertions need media long enough for the remote 180-second
    /// position. An unreachable example.com enclosure can now fail terminally
    /// before those assertions run, as intended by the 331 playback fix.
    private func playableAudioFile() throws -> URL {
        let audio = FileManager.default.temporaryDirectory
            .appending(path: "Handoff-\(UUID().uuidString).wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000 * 240))
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData?[0].initialize(repeating: 0, count: Int(buffer.frameLength))
        try AVAudioFile(forWriting: audio, settings: format.settings).write(from: buffer)
        return audio
    }

    func testListeningPlacesRewindArbitratesDirectHandoff() async throws {
        for scenario in ["local", "olderHandoff", "newerHandoff", "pausedResume", "unknownJournal"] {
            let context = TestStore.freshContext()
            let audio = try playableAudioFile()
            defer { try? FileManager.default.removeItem(at: audio) }
            let directory = FileManager.default.temporaryDirectory
                .appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let episode = makeEpisode(context, position: 171)
            episode.audioURL = audio.absoluteString
            let feed = try XCTUnwrap(episode.podcast?.feedURL)
            let older = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 120)
            let newer = older.addingTimeInterval(60)
            try ListeningPlacesPublicFeedApproval.stageSyntheticDirectoryFixture(for: feed, in: context)
            if scenario != "unknownJournal" {
                try ListeningPlacesEventJournal.stageLocalMutation(
                    of: episode, in: context, deviceID: "phone123", now: older)
            }
            try context.save()
            let service = ListeningPlacesService()
            service.configure(context: context)
            defer { service.releasePersistence() }
            await service.chooseFolder(directory, enableSharing: false)
            service.setReceivePlaybackEnabled(true)
            let recordID = ListeningPlacesFormat.episodeID(guid: episode.guid, enclosureURL: episode.audioURL)
            let peer = try ListeningPlacesFormat.encodedDeviceFile(
                deviceID: "desktop99", appVersion: "quill/test", writtenAt: newer,
                records: [ListeningPlaceRecord(id: recordID, kind: "episode",
                    positionMilliseconds: 33_080, durationMilliseconds: nil,
                    played: false, updatedAt: newer, label: nil, feed: nil, deleted: nil)])
            try peer.write(to: directory.appending(path: "Listening Places/devices/desktop99.json"))
            await service.syncPlaybackNow(loadedEpisodeID: { nil })
            let journal = try ListeningPlacesEventJournal.read(for: episode, in: context)
            if scenario == "unknownJournal" {
                XCTAssertTrue(service.receivePlaybackStatus.contains("Applied 0 places"))
                XCTAssertEqual(episode.positionSeconds, 171)
                XCTAssertEqual(journal, .unknownLegacy)
                continue
            }
            XCTAssertTrue(service.receivePlaybackStatus.contains("Applied 1 places"), service.receivePlaybackStatus)
            XCTAssertEqual(episode.positionSeconds, 33)
            guard case .event(let event) = journal else {
                XCTFail("No persisted peer event"); continue
            }
            XCTAssertEqual(event.positionMilliseconds, 33_080)
            XCTAssertEqual(event.updatedAt, newer)
            XCTAssertEqual(event.sourceDeviceID, "desktop99")

            let remote = scenario == "local" ? nil : PlaybackHandoffSnapshot(
                identity: try identity(),
                positionSeconds: scenario == "newerHandoff" ? 12 : 142,
                playbackRate: 1.5,
                eventDate: scenario == "newerHandoff" ? newer.addingTimeInterval(5) : older,
                sourceDeviceID: "synthetic-handoff"
            )
            let client = FakePlaybackHandoffClient(fetched: remote)
            let player = PlayerService(playbackHandoff: client)
            player.configure(context: context)
            defer { player.stopAndUnload(); player.releasePersistence() }
            if scenario == "pausedResume" {
                player.load(episode)
                XCTAssertEqual(Int(player.currentPositionSeconds), 33)
                player.resume()
            } else {
                player.playFromEpisodeList(episode)
            }
            for _ in 0..<100 where !player.isPlaying {
                try await Task.sleep(for: .milliseconds(20))
            }
            let fetches = await client.fetchedIdentities
            XCTAssertEqual(fetches.count, 1)
            XCTAssertEqual(player.nowPlayingEpisode?.guid, episode.guid)
            XCTAssertTrue(player.isPlaying, scenario)
            let expectsHandoff = scenario == "newerHandoff"
            let expected = expectsHandoff ? 12 : 33
            XCTAssertEqual(Int(player.currentPositionSeconds), expected, scenario)
            XCTAssertEqual(episode.positionSeconds, expected, scenario)
            XCTAssertEqual(player.effectiveRate, expectsHandoff ? 1.5 : 1)
            if expectsHandoff {
                guard case .event(let accepted) = try ListeningPlacesEventJournal.read(
                    for: episode, in: context
                ) else { return XCTFail("Accepted handoff lost its source clock") }
                XCTAssertEqual(accepted.updatedAt, newer.addingTimeInterval(5))
                XCTAssertEqual(accepted.sourceDeviceID, "synthetic-handoff")
            }
            if !expectsHandoff {
                XCTAssertEqual(try ListeningPlacesEventJournal.read(for: episode, in: context), journal,
                               "Stale or absent handoff must preserve the imported journal")
            }
        }
    }

    func testExplicitBookmarkDuringResumeLeadInSavesItsNewPosition() throws {
        let context = TestStore.freshContext()
        let audio = try playableAudioFile()
        defer { try? FileManager.default.removeItem(at: audio) }
        let episode = makeEpisode(context, position: 120)
        episode.audioURL = audio.absoluteString
        try context.save()
        AppSettingsStore(context: context).setInt(15, for: SettingsKey.resumeRewindSeconds)
        let player = PlayerService(playbackHandoff: DisabledPlaybackHandoffClient())
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.playFromEpisodeList(episode)
        player.play(episode, at: 30)
        player.pause()
        XCTAssertEqual(try ModelContext(context.container).fetch(FetchDescriptor<Episode>()).first?.positionSeconds, 30)
    }

    func testCrashRecoveryBaselineSurvivesResumeLeadInAndUnload() throws {
        let context = TestStore.freshContext()
        let audio = try playableAudioFile()
        defer { try? FileManager.default.removeItem(at: audio) }
        let episode = makeEpisode(context, position: 20)
        episode.audioURL = audio.absoluteString
        try context.save()
        let key = DownloadTaskKey.key(feedURL: episode.podcast?.feedURL, guid: episode.guid)
        let defaults = UserDefaults.standard
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(100, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(Date.now, forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        AppSettingsStore(context: context).setInt(15, for: SettingsKey.resumeRewindSeconds)
        let player = PlayerService(playbackHandoff: DisabledPlaybackHandoffClient())
        player.configure(context: context)
        player.load(episode)
        XCTAssertEqual(Int(player.currentPositionSeconds), 100)
        player.resume()
        XCTAssertEqual(try ModelContext(context.container).fetch(FetchDescriptor<Episode>()).first?.positionSeconds, 100)
        player.stopAndUnload()
    }

    func testHandoffRetainsEpisodeFetchedOnlyForPlayback() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let audio = FileManager.default.temporaryDirectory.appending(path: "Handoff-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: audio) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000 * 120))
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData?[0].initialize(repeating: 0, count: Int(buffer.frameLength))
        try AVAudioFile(forWriting: audio, settings: format.settings).write(from: buffer)
        // The library screen does not retain this episode on a Shortcuts launch.
        try autoreleasepool {
            let seed = ModelContext(container)
            let episode = makeEpisode(seed)
            episode.audioURL = audio.absoluteString
            try seed.save()
        }
        let client = FakePlaybackHandoffClient()
        await client.setFetchDelay(100_000_000)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: container.mainContext)
        defer { player.stopAndUnload(); player.releasePersistence() }
        try autoreleasepool {
            let episode = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<Episode>()).first)
            player.playWithHandoff(episode)
        }
        for _ in 0..<100 where player.nowPlayingEpisode == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(player.nowPlayingEpisode?.guid, "episode-1")
    }

    func testSavedDeletionDuringHandoffDoesNotStartPlayback() async throws {
        let context = TestStore.freshContext()
        let client = FakePlaybackHandoffClient()
        await client.setFetchDelay(100_000_000)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload(); player.releasePersistence() }
        let episode = makeEpisode(context)
        player.playWithHandoff(episode)
        context.delete(episode)
        try context.save()
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertNil(player.nowPlayingEpisode)
        XCTAssertFalse(player.hasActivePlaybackRequest)
    }

    func testPauseAndPersistenceReleaseCancelPendingEpisodeStart() async throws {
        for releasePersistence in [false, true] {
            let context = TestStore.freshContext()
            let client = FakePlaybackHandoffClient()
            await client.setFetchDelay(100_000_000)
            let player = PlayerService(playbackHandoff: client)
            player.configure(context: context)
            let episode = makeEpisode(context)
            player.playWithHandoff(episode)
            await Task.yield()
            if releasePersistence { player.releasePersistence() }
            else { player.pause() }
            try await Task.sleep(for: .milliseconds(250))
            XCTAssertNil(player.nowPlayingEpisode)
            XCTAssertFalse(player.hasActivePlaybackRequest)
            player.stopAndUnload()
            player.releasePersistence()
        }
    }

    func testRemovingLoadedEpisodeDuringPendingResumeHonorsContinuationBoundary() async throws {
        for continueAfter in [false, true] {
            let context = TestStore.freshContext()
            AppSettingsStore(context: context).setBool(
                continueAfter, for: SettingsKey.continueAfterEpisode
            )
            let audio = try playableAudioFile()
            defer { try? FileManager.default.removeItem(at: audio) }
            let loaded = makeEpisode(context)
            loaded.audioURL = audio.absoluteString
            let survivor = Episode(guid: "survivor", title: "Survivor", audioURL: audio.absoluteString)
            survivor.podcast = loaded.podcast
            context.insert(survivor)
            try context.save()
            let queue = QueueRepository(context: context)
            queue.add([loaded, survivor])
            let handoff = FakePlaybackHandoffClient()
            await handoff.setFetchDelay(300_000_000)
            let player = PlayerService(playbackHandoff: handoff)
            player.configure(context: context)
            player.load(loaded)
            XCTAssertFalse(player.isPlaying)

            player.resume()
            try await Task.sleep(for: .milliseconds(20))
            XCTAssertTrue(player.hasActivePlaybackRequest)
            XCTAssertFalse(player.isPlaying, "Resume is waiting for its handoff fetch")
            player.removeFromQueue(loaded, context: context, keepDownload: true)

            if continueAfter {
                XCTAssertEqual(player.nowPlayingEpisodeID, survivor.persistentModelID)
                XCTAssertTrue(player.isPlaying)
            } else {
                XCTAssertNil(player.nowPlayingEpisodeID)
                XCTAssertFalse(player.isPlaying)
            }
            XCTAssertEqual(queue.queue().map(\.persistentModelID), [survivor.persistentModelID])
            try await Task.sleep(for: .milliseconds(350))
            XCTAssertNotEqual(player.nowPlayingEpisodeID, loaded.persistentModelID,
                              "The canceled handoff must not restart the removed episode")
            player.stopAndUnload()
            player.releasePersistence()
        }
    }

    func testRecordIdentityIsCanonicalAndDeterministic() throws {
        let first = try XCTUnwrap(
            PlaybackHandoffIdentity(
                feedURL: "HTTPS://Example.com/feed/",
                guid: "episode-1"
            )
        )
        let second = try identity()

        XCTAssertEqual(first, second)
        XCTAssertEqual(first.recordName, second.recordName)
        XCTAssertEqual(first.recordName.count, 75)
        XCTAssertTrue(first.recordName.hasPrefix("handoff-v1-"))
    }

    func testCloudRecordRoundTripPreservesRewindAndRate() throws {
        let snapshot = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 80,
            playbackRate: 1.5,
            eventID: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!,
            eventDate: Date(timeIntervalSince1970: 1_800_000_000),
            sourceDeviceID: "phone"
        )
        let record = CKRecord(
            recordType: CloudKitPlaybackHandoffClient.Schema.recordType,
            recordID: CKRecord.ID(recordName: snapshot.identity.recordName)
        )

        CloudKitPlaybackHandoffClient.apply(snapshot, to: record)

        XCTAssertEqual(CloudKitPlaybackHandoffClient.snapshot(from: record), snapshot)
        XCTAssertEqual(
            (record[CloudKitPlaybackHandoffClient.Schema.positionSeconds] as? NSNumber)?.intValue,
            80,
            "A rewind must remain 80 rather than being merged with a prior larger position"
        )
    }

    func testDelayedOlderBoundaryCannotOverwriteNewerBoundary() throws {
        let old = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 300,
            playbackRate: 2,
            eventID: UUID(),
            eventDate: Date(timeIntervalSince1970: 100),
            sourceDeviceID: "mac"
        )
        let newerRewind = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 80,
            playbackRate: 1.5,
            eventID: UUID(),
            eventDate: Date(timeIntervalSince1970: 200),
            sourceDeviceID: "phone"
        )

        XCTAssertTrue(PlaybackHandoffOrdering.shouldAccept(incoming: newerRewind, over: old))
        XCTAssertFalse(PlaybackHandoffOrdering.shouldAccept(incoming: old, over: newerRewind))
        XCTAssertFalse(
            PlaybackHandoffOrdering.shouldAccept(incoming: newerRewind, over: newerRewind),
            "Retrying the same event must be idempotent"
        )
    }

    func testResumeAppliesExplicitFetchPositionAndRateBeforePlaying() async throws {
        let context = TestStore.freshContext()
        let audio = try playableAudioFile()
        defer { try? FileManager.default.removeItem(at: audio) }
        let remote = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 180,
            playbackRate: 1.5,
            sourceDeviceID: "phone"
        )
        let client = FakePlaybackHandoffClient(fetched: remote)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 20)
        episode.audioURL = audio.absoluteString
        try context.save()
        player.load(episode)

        player.resume()
        try await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(Int(player.currentPositionSeconds), 180)
        XCTAssertEqual(player.effectiveRate, 1.5)
        XCTAssertEqual(episode.positionSeconds, 180)
        XCTAssertNil(
            episode.podcast?.speedOverride,
            "A handoff rate is session state and must not rewrite the podcast preference"
        )
    }

    func testWatchTransferUsesSessionRateWithoutChangingPhonePreference() {
        let context = TestStore.freshContext()
        let settings = AppSettingsStore(context: context)
        settings.setDouble(1.25, for: SettingsKey.globalSpeed)
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 20)

        player.play(episode, at: 90, handoffRate: 1.75)

        XCTAssertEqual(Int(player.currentPositionSeconds), 90)
        XCTAssertEqual(player.effectiveRate, 1.75)
        XCTAssertEqual(AppSettingsStore(context: context).double(SettingsKey.globalSpeed, default: 1), 1.25)
        XCTAssertNil(episode.podcast?.speedOverride)
    }

    func testResumeFallsBackToLocalStateAtDeadline() async throws {
        let context = TestStore.freshContext()
        let remote = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 999,
            playbackRate: 2,
            sourceDeviceID: "phone"
        )
        let client = FakePlaybackHandoffClient(fetched: remote)
        await client.setFetchDelay(10_000_000_000)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 42)
        player.load(episode)

        let start = ContinuousClock.now
        player.resume()
        try await Task.sleep(nanoseconds: 1_700_000_000)

        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(Int(player.currentPositionSeconds), 42)
        XCTAssertEqual(player.effectiveRate, 1)
        XCTAssertLessThan(start.duration(to: .now), .seconds(3))
    }

    func testSeekPublishesOneExactBoundaryWithoutWaitingForCloudKit() async throws {
        let context = TestStore.freshContext()
        let client = FakePlaybackHandoffClient()
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context)
        player.load(episode)

        player.seek(to: 73)
        try await Task.sleep(nanoseconds: 100_000_000)

        let published = await client.published
        XCTAssertEqual(published.last?.identity, try identity())
        XCTAssertEqual(published.last?.positionSeconds, 73)
        XCTAssertEqual(published.last?.playbackRate, 1)
    }

    func testCatalogTransitionBeforeScheduledPublishPreventsUpload() async throws {
        let context = TestStore.freshContext()
        let client = FakePlaybackHandoffClient()
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context)
        player.load(episode)

        // `seek` forms the value snapshot and schedules its MainActor publish
        // task. This test remains on MainActor long enough to supersede Follow
        // before that task can begin, deterministically exercising the narrow
        // scheduling window rather than relying on a transport delay.
        player.seek(to: 73)
        episode.podcast?.subscriptionStateRaw = PodcastSubscriptionState.catalogOnly.rawValue
        try context.save()
        await Task.yield()
        try await Task.sleep(nanoseconds: 50_000_000)

        let published = await client.published
        XCTAssertTrue(published.isEmpty)
        XCTAssertEqual(Int(player.currentPositionSeconds), 73)
    }

    func testCatalogPlaybackNeverFetchesOrPublishesDirectHandoff() async throws {
        let context = TestStore.freshContext()
        let remote = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 180,
            playbackRate: 1.5,
            sourceDeviceID: "phone"
        )
        let client = FakePlaybackHandoffClient(fetched: remote)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 20, followed: false)

        player.playWithHandoff(episode)
        player.seek(to: 73)
        player.pause()
        player.setGlobalSpeed(1.25, announce: false)
        player.persistForBackground()
        try await Task.sleep(nanoseconds: 100_000_000)

        let fetched = await client.fetchedIdentities
        let published = await client.published
        XCTAssertTrue(fetched.isEmpty)
        XCTAssertTrue(published.isEmpty)
        XCTAssertEqual(Int(player.currentPositionSeconds), 73)
    }

    func testCatalogLoadedResumeNeverFetchesDirectHandoff() async throws {
        let context = TestStore.freshContext()
        let audio = try playableAudioFile()
        defer { try? FileManager.default.removeItem(at: audio) }
        let remote = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 180,
            playbackRate: 1.5,
            sourceDeviceID: "phone"
        )
        let client = FakePlaybackHandoffClient(fetched: remote)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 20, followed: false)
        episode.audioURL = audio.absoluteString
        try context.save()
        player.load(episode)

        player.resume()
        try await Task.sleep(nanoseconds: 100_000_000)

        let fetched = await client.fetchedIdentities
        XCTAssertTrue(fetched.isEmpty)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(Int(player.currentPositionSeconds), 20)
    }

    func testCatalogPromotionEnablesOrdinaryDirectHandoff() async throws {
        let context = TestStore.freshContext()
        let remote = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 180,
            playbackRate: 1.5,
            sourceDeviceID: "phone"
        )
        let client = FakePlaybackHandoffClient(fetched: remote)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 20, followed: false)

        player.playWithHandoff(episode)
        try await Task.sleep(nanoseconds: 100_000_000)
        let catalogFetches = await client.fetchedIdentities
        XCTAssertTrue(catalogFetches.isEmpty)

        episode.podcast?.subscriptionStateRaw = nil
        try context.save()
        player.playWithHandoff(episode)
        try await Task.sleep(nanoseconds: 100_000_000)

        let promotedFetches = await client.fetchedIdentities
        XCTAssertEqual(promotedFetches, [try identity()])
        XCTAssertEqual(Int(player.currentPositionSeconds), 180)
        XCTAssertEqual(player.effectiveRate, 1.5)
    }

    func testCatalogTransitionDuringStartFetchDoesNotApplyRemoteHandoff() async throws {
        let context = TestStore.freshContext()
        let audio = try playableAudioFile()
        defer { try? FileManager.default.removeItem(at: audio) }
        let remote = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 180,
            playbackRate: 1.5,
            sourceDeviceID: "phone"
        )
        let client = FakePlaybackHandoffClient(fetched: remote)
        await client.setFetchDelay(250_000_000)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 20)
        episode.audioURL = audio.absoluteString
        try context.save()

        player.playWithHandoff(episode)
        episode.podcast?.subscriptionStateRaw = PodcastSubscriptionState.catalogOnly.rawValue
        try context.save()
        try await Task.sleep(nanoseconds: 400_000_000)

        let fetched = await client.fetchedIdentities
        XCTAssertEqual(fetched, [try identity()])
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(Int(player.currentPositionSeconds), 20)
        XCTAssertEqual(player.effectiveRate, 1)
    }

    func testCatalogTransitionDuringResumeFetchDoesNotApplyRemoteHandoff() async throws {
        let context = TestStore.freshContext()
        let remote = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 180,
            playbackRate: 1.5,
            sourceDeviceID: "phone"
        )
        let client = FakePlaybackHandoffClient(fetched: remote)
        await client.setFetchDelay(250_000_000)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 20)
        player.load(episode)

        player.resume()
        episode.podcast?.subscriptionStateRaw = PodcastSubscriptionState.catalogOnly.rawValue
        try context.save()
        try await Task.sleep(nanoseconds: 400_000_000)

        let fetched = await client.fetchedIdentities
        XCTAssertEqual(fetched, [try identity()])
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(Int(player.currentPositionSeconds), 20)
        XCTAssertEqual(player.effectiveRate, 1)
    }

    func testSeekCancelsPendingResumeHandoffSoLateFetchCannotBounceBack() async throws {
        let context = TestStore.freshContext()
        let remote = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 25,
            playbackRate: 1,
            sourceDeviceID: "phone"
        )
        let client = FakePlaybackHandoffClient(fetched: remote)
        await client.setFetchDelay(500_000_000)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 25)
        episode.durationSeconds = 300
        player.load(episode)

        player.resume()
        player.skipForward()
        XCTAssertEqual(Int(player.currentPositionSeconds), 55)

        try await Task.sleep(nanoseconds: 700_000_000)

        XCTAssertEqual(
            Int(player.currentPositionSeconds),
            55,
            "A delayed handoff fetched before the skip must not restore the old position"
        )
    }

    func testRepeatedForwardSkipsAccumulateFromPendingTarget() {
        let context = TestStore.freshContext()
        let player = PlayerService(playbackHandoff: DisabledPlaybackHandoffClient())
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 20)
        episode.durationSeconds = 300
        player.load(episode)

        player.skipForward()
        player.skipForward()
        player.skipForward()

        XCTAssertEqual(
            Int(player.currentPositionSeconds),
            110,
            "Three rapid 30-second skips must accumulate to 90 seconds"
        )
    }

    func testPauseCancelsLateFetchWithoutSeekingOrRestarting() async throws {
        let context = TestStore.freshContext()
        let remote = PlaybackHandoffSnapshot(
            identity: try identity(),
            positionSeconds: 500,
            playbackRate: 2,
            sourceDeviceID: "phone"
        )
        let client = FakePlaybackHandoffClient(fetched: remote)
        await client.setFetchDelay(500_000_000)
        let player = PlayerService(playbackHandoff: client)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context, position: 25)
        player.load(episode)

        player.resume()
        player.pause()
        try await Task.sleep(nanoseconds: 700_000_000)

        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(Int(player.currentPositionSeconds), 25)
        XCTAssertEqual(player.effectiveRate, 1)
    }

    func testPendingOutboxKeepsNewerRewindAndSurvivesRecreation() throws {
        let suite = "PlaybackHandoffTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let identity = try identity()
        let newerRewind = PlaybackHandoffSnapshot(
            identity: identity,
            positionSeconds: 80,
            playbackRate: 1.5,
            eventID: UUID(),
            eventDate: Date(timeIntervalSince1970: 200),
            sourceDeviceID: "phone"
        )
        let delayedOld = PlaybackHandoffSnapshot(
            identity: identity,
            positionSeconds: 300,
            playbackRate: 2,
            eventID: UUID(),
            eventDate: Date(timeIntervalSince1970: 100),
            sourceDeviceID: "mac"
        )
        var store = PlaybackHandoffPendingStore(defaults: defaults)

        store.save(newerRewind)
        store.save(delayedOld)

        let restored = PlaybackHandoffPendingStore(defaults: defaults)
        XCTAssertEqual(restored.snapshot(for: identity), newerRewind)
    }
}
