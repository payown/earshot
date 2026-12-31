import XCTest
import SwiftData
import AVFoundation
import Synchronization
@testable import Earshot

private struct CorrectedMediaFeedStub: FeedFetching {
    let feed: ParsedFeed
    func fetch(_ urlString: String) async throws -> ParsedFeed { feed }
}

private struct FailedMediaFeedStub: FeedFetching {
    let error: FeedError
    func fetch(_ urlString: String) async throws -> ParsedFeed { throw error }
}

private enum QueueSaveFailureForTest: Error { case injected }
private enum ReplaySaveFailureForTest: Error { case injected }

/// Tests for the #373 advanced-playback engine state on ``PlayerService``:
/// hold-to-fast-forward rate swap and chapter auto-skip toggling / guarding.
///
/// These exercise the observable engine state and the in-memory skipped-chapter
/// map directly. The actual AVPlayer seek/rate side effects need a device, so the
/// pure decision math is covered separately in ``ChapterSkipLogicTests``.
@MainActor
final class AdvancedPlaybackTests: XCTestCase {

    private func showRunAudioFixture(seconds: UInt32 = 4) throws -> URL {
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("show-run-\(UUID().uuidString).wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000 * seconds))
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData?[0].initialize(repeating: 0, count: Int(buffer.frameLength))
        try AVAudioFile(forWriting: audio, settings: format.settings).write(from: buffer)
        return audio
    }

    func testPodcastSettingsUpdatesLoadedRateWithoutRestarting() throws {
        let context = TestStore.freshContext()
        AppSettingsStore(context: context).setDouble(1.25, for: SettingsKey.globalSpeed)
        let player = PlayerService()
        player.configure(context: context)
        let audio = try showRunAudioFixture()
        defer {
            player.stopAndUnload()
            try? FileManager.default.removeItem(at: audio)
        }
        let episode = makeEpisode(context)
        episode.audioURL = audio.absoluteString
        let podcast = try XCTUnwrap(episode.podcast)
        let other = Podcast(feedURL: "https://other.invalid/feed", title: "Other")
        context.insert(other)
        try context.save()
        func edit(_ show: Podcast, _ speed: Double?) throws {
            try PodcastSettingsPersistence.setSpeed(speed, for: show, in: context, player: player)
        }
        player.play(episode, at: 1)
        let position = player.currentPositionSeconds
        try edit(podcast, 1.5)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.currentPositionSeconds, position)
        XCTAssertEqual(player.debugDefaultRate, 1.5)
        XCTAssertEqual(player.debugNowPlayingRate, 1.5)
        try edit(other, 2)
        XCTAssertEqual(player.debugDefaultRate, 1.5)
        player.pause()
        let paused = player.currentPositionSeconds
        try edit(podcast, 1.75)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentPositionSeconds, paused)
        XCTAssertEqual(player.debugDefaultRate, 1.75)
        XCTAssertEqual(player.debugNowPlayingDefaultRate, 1.75)
        XCTAssertEqual(player.debugNowPlayingRate, 0)
        player.resume()
        XCTAssertEqual(player.debugNowPlayingRate, 1.75)
        let next = makeEpisode(context, guid: "second", podcast: podcast)
        next.audioURL = audio.absoluteString
        player.play(next)
        XCTAssertEqual(player.debugDefaultRate, 1.75)
        try edit(podcast, nil)
        XCTAssertEqual(player.debugDefaultRate, 1.25)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(other.speedOverride, 2)
    }

    func testEditingDifferentPodcastLeavesHandoffRateAlone() throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: context)
        let audio = try showRunAudioFixture()
        defer {
            player.stopAndUnload()
            try? FileManager.default.removeItem(at: audio)
        }
        let episode = makeEpisode(context)
        episode.audioURL = audio.absoluteString
        let podcast = try XCTUnwrap(episode.podcast)
        podcast.speedOverride = 1.25
        let other = Podcast(feedURL: "https://other.invalid/feed", title: "Other")
        context.insert(other)
        try context.save()
        player.play(episode, at: 1, handoffRate: 1.75)
        try PodcastSettingsPersistence.setSpeed(2, for: other, in: context, player: player)
        XCTAssertEqual(player.effectiveRate, 1.75)
        XCTAssertEqual(podcast.speedOverride, 1.25)
        try PodcastSettingsPersistence.setSpeed(1.5, for: podcast, in: context, player: player)
        XCTAssertEqual(player.effectiveRate, 1.5)
        XCTAssertEqual(player.debugDefaultRate, 1.5)
    }

    func testNowPlayingSpeedSurvivesReloadAndResetsWithoutRestarting() throws {
        let context = TestStore.freshContext()
        AppSettingsStore(context: context).setDouble(1.25, for: SettingsKey.globalSpeed)
        let audio = try showRunAudioFixture()
        defer { try? FileManager.default.removeItem(at: audio) }
        let episode = makeEpisode(context)
        let next = makeEpisode(context, guid: "next", podcast: try XCTUnwrap(episode.podcast))
        episode.audioURL = audio.absoluteString
        next.audioURL = audio.absoluteString
        try context.save()
        let player = PlayerService()
        player.configure(context: context)
        player.play(episode, at: 1)
        let position = player.currentPositionSeconds
        player.setPodcastSpeedOverride(1.5, announce: false)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.currentPositionSeconds, position)
        XCTAssertEqual(player.debugNowPlayingRate, 1.5)
        player.pause()
        let paused = player.currentPositionSeconds
        player.setPodcastSpeedOverride(1.75, announce: false)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentPositionSeconds, paused)
        XCTAssertEqual(player.debugDefaultRate, 1.75)
        XCTAssertEqual(player.debugNowPlayingDefaultRate, 1.75)
        XCTAssertEqual(player.debugNowPlayingRate, 0)
        player.resume()
        XCTAssertEqual(player.debugNowPlayingRate, 1.75)
        player.play(next)
        XCTAssertEqual(player.debugDefaultRate, 1.75)
        player.stopAndUnload()

        let fresh = ModelContext(context.container)
        let restored = PlayerService()
        restored.configure(context: fresh)
        defer { restored.stopAndUnload() }
        let saved = try XCTUnwrap(fresh.fetch(FetchDescriptor<Episode>()).first { $0.guid == "ep1" })
        restored.play(saved, at: 1)
        XCTAssertEqual(restored.debugNowPlayingRate, 1.75)
        restored.pause()
        let beforeReset = restored.currentPositionSeconds
        restored.clearPodcastSpeedOverride()
        XCTAssertFalse(restored.isPlaying)
        XCTAssertEqual(restored.currentPositionSeconds, beforeReset)
        XCTAssertEqual(restored.debugNowPlayingDefaultRate, 1.25)
        restored.resume()
        XCTAssertEqual(restored.debugNowPlayingRate, 1.25)
        let reloaded = try ModelContext(context.container).fetch(FetchDescriptor<Podcast>())
        XCTAssertNil(try XCTUnwrap(reloaded.first).speedOverride)
    }

    func testCustomSpeedsPersistForPodcastAndGlobalScopes() throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(context)
        player.load(episode)
        player.setPodcastSpeedOverride(0.98, announce: false)
        XCTAssertEqual(episode.podcast?.speedOverride, 0.98)
        XCTAssertEqual(player.effectiveRate, 0.98)
        try context.save()
        player.setGlobalSpeed(1.01, announce: false)
        XCTAssertNil(episode.podcast?.speedOverride)
        XCTAssertEqual(player.effectiveRate, 1.01)
        XCTAssertEqual(AppSettingsStore(context: context).double(SettingsKey.globalSpeed, default: 1), 1.01)
    }

    func testSleepTimerInteractionPreferenceIsRestored() {
        let context = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        XCTAssertFalse(player.sleepTimer.resetsOnInteraction)
        player.setSleepTimerResetsOnInteraction(true)
        let restored = PlayerService()
        restored.configure(context: context)
        defer { restored.stopAndUnload() }
        XCTAssertTrue(restored.sleepTimer.resetsOnInteraction)
        XCTAssertFalse(restored.sleepTimer.isActive)
        XCTAssertTrue(AppSettingScope.isLocal(SettingsKey.sleepTimerResetsOnInteraction))
    }

    func testManualAudioRefreshMissingGUIDPreservesQueuedDownloadAndPlayback() async throws {
        let context = TestStore.freshContext()
        let audio = try showRunAudioFixture(seconds: 60)
        defer { try? FileManager.default.removeItem(at: audio) }
        let podcast = Podcast(feedURL: "https://x/feed", title: "Show")
        let episode = Episode(guid: "original", title: "Same title", audioURL: audio.absoluteString,
                              durationSeconds: 60, positionSeconds: 30)
        episode.podcast = podcast
        context.insert(podcast)
        context.insert(episode)
        let row = QueueItem(episode: episode, position: 0)
        context.insert(row)
        try context.save()
        let other = ParsedEpisode(
            guid: "different", title: episode.title, audioURL: "https://x/other.mp3",
            description: nil, pubDate: nil, durationSeconds: 600,
            artworkURL: nil, episodeNumber: nil, seasonNumber: nil,
            chapterURL: nil, transcriptURL: nil
        )
        let feed = ParsedFeed(title: "Show", artworkURL: nil, description: nil, author: nil,
                              websiteURL: nil, language: nil, category: nil, episodes: [other])
        let player = PlayerService(playbackHandoff: DisabledPlaybackHandoffClient(),
                                   mediaRecoveryFeed: CorrectedMediaFeedStub(feed: feed))
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.playFromEpisodeList(episode)
        episode.downloadPath = audio.path
        LocalStateStore.setDownloadStatus(.downloaded, on: episode, in: context)
        try context.save()
        let position = episode.positionSeconds
        let manager = DownloadManager { _, _ in XCTFail("Unexpected replacement download") }
        manager.configureForTesting(context: context, isOnWifi: true)
        var messages: [String] = []
        await player.refreshEpisodeAudio(episode, using: manager) { messages.append($0) }
        XCTAssertEqual(messages, [
            "Refreshing episode audio",
            "This episode is no longer listed in the podcast’s current feed. The publisher may make it available again later."
        ])
        XCTAssertTrue(player.nowPlayingEpisode === episode)
        XCTAssertEqual(player.currentMediaURLForTesting, audio)
        XCTAssertEqual(episode.positionSeconds, position)
        XCTAssertEqual(episode.audioURL, audio.absoluteString)
        XCTAssertEqual(episode.downloadStatus, .downloaded)
        XCTAssertEqual(episode.downloadPath, audio.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: audio.path))
        let rows = try context.fetch(FetchDescriptor<QueueItem>())
        XCTAssertEqual(rows.map(\.persistentModelID), [row.persistentModelID])
        XCTAssertTrue(rows.first?.episode === episode)
    }

    func testManualAudioRefreshFetchFailuresDoNotClaimEpisodeMissing() async {
        let podcast = Podcast(feedURL: "https://x/feed", title: "Show")
        let episode = Episode(guid: "original", title: "Episode", audioURL: "https://x/audio.mp3")
        episode.podcast = podcast
        for error in [FeedError.network("Offline"), .parse] {
            let player = PlayerService(mediaRecoveryFeed: FailedMediaFeedStub(error: error))
            var messages: [String] = []
            await player.refreshEpisodeAudio(episode) { messages.append($0) }
            XCTAssertEqual(messages, ["Refreshing episode audio", "Could not refresh this episode’s audio"])
        }
    }

    func testManualEpisodeAudioRefreshUpdatesSameGUIDAndPreservesUserState() async throws {
        let context = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://x/feed", title: "Show")
        let episode = Episode(
            guid: "same", title: "Original", audioURL: "https://x/broken.mp3",
            episodeDescription: "Old", durationSeconds: 10
        )
        episode.podcast = podcast
        episode.isPlayed = true
        episode.inboxDismissed = true
        episode.positionSeconds = 99
        context.insert(podcast)
        context.insert(episode)
        try context.save()
        let corrected = ParsedEpisode(
            guid: "same", title: "Corrected", audioURL: "https://x/repaired.mp3",
            description: "New", pubDate: nil, durationSeconds: 600,
            artworkURL: nil, episodeNumber: nil, seasonNumber: nil,
            chapterURL: nil, transcriptURL: nil
        )
        let feed = ParsedFeed(
            title: "Show", artworkURL: nil, description: nil, author: nil,
            websiteURL: nil, language: nil, category: nil, episodes: [corrected]
        )
        let player = PlayerService(mediaRecoveryFeed: CorrectedMediaFeedStub(feed: feed))
        player.configure(context: context)

        episode.downloadAttemptID = UUID().uuidString
        LocalStateStore.setDownloadStatus(.downloaded, on: episode, in: context)
        try context.save()
        var requests: [URL] = []
        let manager = DownloadManager { url, _ in requests.append(url) }
        manager.configureForTesting(context: context, isOnWifi: true)
        var messages: [String] = []
        await player.refreshEpisodeAudio(episode, using: manager) { messages.append($0) }
        XCTAssertEqual(messages, ["Refreshing episode audio", "Episode audio refreshed"])
        XCTAssertEqual(requests.map(\.absoluteString), ["https://x/repaired.mp3"])

        XCTAssertEqual(episode.audioURL, "https://x/repaired.mp3")
        XCTAssertEqual(episode.title, "Corrected")
        XCTAssertEqual(episode.episodeDescription, "New")
        XCTAssertEqual(episode.durationSeconds, 600)
        XCTAssertTrue(episode.isPlayed)
        XCTAssertTrue(episode.inboxDismissed)
        XCTAssertEqual(episode.positionSeconds, 99)
    }

    func testMediaRefreshDuringResumeLeadInKeepsSavedPlaceGuard() async throws {
        let context = TestStore.freshContext()
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("recovery-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: audio) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000 * 180))
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData?[0].initialize(repeating: 0, count: Int(buffer.frameLength))
        try AVAudioFile(forWriting: audio, settings: format.settings).write(from: buffer)
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let episode = Episode(guid: "recovery", title: "Episode", audioURL: audio.absoluteString,
                              durationSeconds: 180, positionSeconds: 120)
        episode.podcast = podcast
        context.insert(podcast)
        context.insert(episode)
        try context.save()
        AppSettingsStore(context: context).setInt(15, for: SettingsKey.resumeRewindSeconds)
        let corrected = ParsedEpisode(
            guid: episode.guid, title: episode.title, audioURL: audio.absoluteString,
            description: nil, pubDate: nil, durationSeconds: 180, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
        let feed = ParsedFeed(
            title: "Show", artworkURL: nil, description: nil, author: nil,
            websiteURL: nil, language: nil, category: nil, episodes: [corrected]
        )
        let player = PlayerService(
            playbackHandoff: DisabledPlaybackHandoffClient(),
            mediaRecoveryFeed: CorrectedMediaFeedStub(feed: feed)
        )
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.playFromEpisodeList(episode)
        XCTAssertEqual(Int(player.currentPositionSeconds), 105)
        await player.refreshEpisodeAudio(episode)
        player.pause()
        XCTAssertEqual(try ModelContext(context.container).fetch(FetchDescriptor<Episode>()).first?.positionSeconds, 120)
    }

    private func makeContext() -> ModelContext {
        TestStore.freshContext()
    }

    private func makePlayer() -> PlayerService {
        let player = PlayerService()
        player.configure(context: makeContext())
        return player
    }

    private func makeEpisode(_ ctx: ModelContext, guid: String = "ep1") -> Episode {
        let podcast = Podcast(feedURL: "https://x/feed", title: "Show")
        ctx.insert(podcast)
        return makeEpisode(ctx, guid: guid, podcast: podcast)
    }

    private func makeEpisode(
        _ ctx: ModelContext,
        guid: String,
        podcast: Podcast
    ) -> Episode {
        let episode = Episode(guid: guid, title: "Episode", audioURL: "https://x/\(guid).mp3")
        episode.podcast = podcast
        ctx.insert(episode)
        try? ctx.save()
        return episode
    }

    func test_setPodcastSpeedOverridePublishesTargetedSubscriptionChange() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episode = makeEpisode(ctx)
        player.load(episode)
        defer { player.stopAndUnload() }
        let changes = Mutex<[String]>([])
        let observer = NotificationCenter.default.addObserver(
            forName: .earshotSubscriptionsDidChange,
            object: nil,
            queue: .main
        ) { notification in
            XCTAssertEqual(notification.userInfo?[PodcastSettingsPersistence.settingsOnlyKey] as? Bool, true)
            changes.withLock { $0.append(notification.object as? String ?? "") }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        player.setPodcastSpeedOverride(1.5, announce: false)

        XCTAssertEqual(episode.podcast?.speedOverride, 1.5)
        player.clearPodcastSpeedOverride()
        player.setPodcastSpeedOverride(1.75, announce: false)
        player.setGlobalSpeed(1.25, announce: false)
        player.setGlobalSpeed(1.5, announce: false) // No override left to clear.
        XCTAssertEqual(changes.withLock { $0 }, Array(repeating: "https://x/feed", count: 4))
    }

    // MARK: Fast-forward

    func test_beginFastForward_noEpisode_isNoOp() {
        let player = makePlayer()
        player.beginFastForward()
        XCTAssertFalse(player.isFastForwarding, "Without a loaded episode, fast-forward must not engage")
    }

    func test_beginAndEndFastForward_togglesState() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episode = makeEpisode(ctx)
        player.load(episode)

        player.beginFastForward()
        XCTAssertTrue(player.isFastForwarding)

        player.endFastForward()
        XCTAssertFalse(player.isFastForwarding)
    }

    func test_beginFastForward_whenAlreadyScanning_isNoOp() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(makeEpisode(ctx))

        player.beginFastForward()
        player.beginFastForward() // second call must not crash or double-engage
        XCTAssertTrue(player.isFastForwarding)
        player.endFastForward()
        XCTAssertFalse(player.isFastForwarding)
    }

    func test_endFastForward_whenNotScanning_isNoOp() {
        let player = makePlayer()
        player.endFastForward()
        XCTAssertFalse(player.isFastForwarding)
    }

    /// #610: the fast-forward rotor action is no longer gated behind any setting
    /// -- it must always be available so VoiceOver users can reach the 4x scan
    /// without first finding and enabling an unrelated toggle.
    func test_fastForwardRotorAvailable_isAlwaysTrue() {
        XCTAssertTrue(makePlayer().fastForwardRotorAvailable)
    }

    func test_switchingEpisode_clearsActiveFastForward() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(makeEpisode(ctx, guid: "a"))
        player.beginFastForward()
        XCTAssertTrue(player.isFastForwarding)

        // Loading a different episode must drop the scan.
        player.load(makeEpisode(ctx, guid: "b"))
        XCTAssertFalse(player.isFastForwarding)
    }

    // MARK: Chapter skip toggle

    func test_toggleChapterSkipped_flipsState() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(makeEpisode(ctx))
        let chapter = Chapter(index: 1, startTime: 60, title: "Ads")

        XCTAssertFalse(player.isChapterSkipped(chapter))

        let nowSkipped = player.toggleChapterSkipped(chapter)
        XCTAssertTrue(nowSkipped)
        XCTAssertTrue(player.isChapterSkipped(chapter))

        let nowUnskipped = player.toggleChapterSkipped(chapter)
        XCTAssertFalse(nowUnskipped)
        XCTAssertFalse(player.isChapterSkipped(chapter))
    }

    func test_toggleChapterSkipped_noEpisode_isNoOp() {
        let player = makePlayer()
        let chapter = Chapter(index: 0, startTime: 0, title: "Intro")
        XCTAssertFalse(player.toggleChapterSkipped(chapter))
        XCTAssertFalse(player.isChapterSkipped(chapter))
    }

    func test_skippedState_isPerEpisode() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let chapter = Chapter(index: 2, startTime: 120, title: "Sponsor")

        let epA = makeEpisode(ctx, guid: "a")
        player.load(epA)
        player.toggleChapterSkipped(chapter)
        XCTAssertTrue(player.isChapterSkipped(chapter))

        // A different episode does not inherit episode A's skipped set.
        let epB = makeEpisode(ctx, guid: "b")
        player.load(epB)
        XCTAssertFalse(player.isChapterSkipped(chapter))

        // Returning to episode A restores its in-memory skipped set.
        player.load(epA)
        XCTAssertTrue(player.isChapterSkipped(chapter))
    }

    func test_setChapters_doesNotCrashWithEmptyList() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(makeEpisode(ctx))
        player.setChapters([])
        // No assertion beyond "did not crash"; auto-skip is a no-op with no list.
        XCTAssertNotNil(player.nowPlayingEpisode)
    }

    // MARK: Chapter nav as VoiceOver transport actions (#560)

    /// Acceptance criterion: activating the rotor action on an episode with no
    /// chapters must NOT seek — it announces instead of silently no-oping. Here
    /// we assert the "no seek" half (Announcer is a no-op with VoiceOver off).
    func test_nextChapterOrAnnounce_noChapters_doesNotChangePosition() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(makeEpisode(ctx))
        player.setChapters([])
        player.currentPositionSeconds = 42

        player.nextChapterOrAnnounceNoChapters()

        XCTAssertEqual(player.chapterCount, 0)
        XCTAssertEqual(player.currentPositionSeconds, 42, "no-chapters next must not seek")
    }

    /// Acceptance criterion: previous-chapter rotor action with no chapters must
    /// not seek either.
    func test_previousChapterOrAnnounce_noChapters_doesNotChangePosition() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(makeEpisode(ctx))
        player.setChapters([])
        player.currentPositionSeconds = 42

        player.previousChapterOrAnnounceNoChapters()

        XCTAssertEqual(player.chapterCount, 0)
        XCTAssertEqual(player.currentPositionSeconds, 42, "no-chapters previous must not seek")
    }

    /// Acceptance criterion: with chapters present, the wrapper defers to the
    /// existing next-chapter navigation and seeks to the following chapter start.
    func test_nextChapterOrAnnounce_withChapters_defersToNextChapter() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(makeEpisode(ctx))
        player.setChapters([
            Chapter(index: 0, startTime: 0, title: "Intro"),
            Chapter(index: 1, startTime: 60, title: "Main"),
            Chapter(index: 2, startTime: 120, title: "Outro"),
        ])
        player.currentPositionSeconds = 10 // active chapter 0

        player.nextChapterOrAnnounceNoChapters()

        XCTAssertEqual(player.currentPositionSeconds, 60, "should seek to chapter 1 start")
    }

    /// Acceptance criterion: with chapters present, previous-chapter wrapper
    /// defers to the existing previous-chapter navigation and seeks backward.
    func test_previousChapterOrAnnounce_withChapters_defersToPreviousChapter() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(makeEpisode(ctx))
        player.setChapters([
            Chapter(index: 0, startTime: 0, title: "Intro"),
            Chapter(index: 1, startTime: 60, title: "Main"),
            Chapter(index: 2, startTime: 120, title: "Outro"),
        ])
        // 1s into chapter 1 (below the restart threshold) steps back to chapter 0.
        player.currentPositionSeconds = 61

        player.previousChapterOrAnnounceNoChapters()

        XCTAssertEqual(player.currentPositionSeconds, 0, "should seek back to chapter 0 start")
    }

    // MARK: Stream-only Search preview (#517)

    private func storeCounts(_ ctx: ModelContext) -> (episodes: Int, sessions: Int, queue: Int) {
        let episodes = (try? ctx.fetch(FetchDescriptor<Episode>()))?.count ?? -1
        let sessions = (try? ctx.fetch(FetchDescriptor<ListeningSession>()))?.count ?? -1
        let queue = (try? ctx.fetch(FetchDescriptor<QueueItem>()))?.count ?? -1
        return (episodes, sessions, queue)
    }

    func test_playPreview_setsNowPlayingAndInsertsNothing() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        let before = storeCounts(ctx)

        player.playPreview(
            guid: "preview-guid",
            title: "Preview Episode",
            audioURL: "https://example.com/audio.mp3",
            showTitle: "Some Show",
            episodeDescription: "Notes",
            artworkURL: "https://example.com/art.jpg",
            chapterURL: nil,
            durationSeconds: 1800
        )

        // Now-playing surfaces reflect the streamed episode and the show name.
        XCTAssertEqual(player.currentTitle, "Preview Episode")
        XCTAssertEqual(player.currentArtist, "Some Show")
        XCTAssertNotNil(player.nowPlayingEpisode)

        // No store rows were created by the preview stream.
        let after = storeCounts(ctx)
        XCTAssertEqual(after.episodes, before.episodes, "Preview must not insert an Episode")
        XCTAssertEqual(after.sessions, before.sessions, "Preview must not insert a ListeningSession")
        XCTAssertEqual(after.queue, before.queue, "Preview must not insert a QueueItem")
    }

    func test_playPreview_emptyAudioURL_isNoOp() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        player.playPreview(
            guid: "g", title: "T", audioURL: "", showTitle: "Show"
        )
        XCTAssertNil(player.nowPlayingEpisode, "An empty audio URL must not load anything")
    }

    func test_playPreview_playbackEnds_stopsCleanlyWithoutInserting() async {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        player.playPreview(
            guid: "preview", title: "Preview", audioURL: "https://x/p.mp3", showTitle: "Show"
        )
        XCTAssertNotNil(player.nowPlayingEpisode)
        let before = storeCounts(ctx)

        // Drive natural end-of-track. The observer registered in configure()
        // listens for this notification (object: nil) and routes to the private
        // completion handler on the main actor.
        NotificationCenter.default.post(
            name: AVPlayerItem.didPlayToEndTimeNotification, object: nil
        )

        // The handler runs in a hopped main-actor Task; poll until it clears the
        // transient episode (network is irrelevant — completion is synchronous).
        var cleared = false
        for _ in 0..<200 {
            if player.nowPlayingEpisode == nil { cleared = true; break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }

        XCTAssertTrue(cleared, "Preview completion must stop cleanly (currentEpisode == nil)")
        XCTAssertFalse(player.isPlaying)

        // The empty queue has no next item, so a finished preview must leave the
        // store exactly as it was — no Episode, ListeningSession, or QueueItem.
        let after = storeCounts(ctx)
        XCTAssertEqual(after.episodes, before.episodes, "Completion must not insert an Episode")
        XCTAssertEqual(after.sessions, before.sessions, "Completion must not insert a ListeningSession")
        XCTAssertEqual(after.queue, before.queue, "Completion must not insert a QueueItem")
    }

    func test_persistentEpisode_actualEndMarksPlayedAndClearsPosition() async {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }

        let episode = makeEpisode(ctx)
        episode.durationSeconds = 100
        episode.positionSeconds = 99
        QueueRepository(context: ctx).add(episode)
        player.load(episode)

        NotificationCenter.default.post(
            name: AVPlayerItem.didPlayToEndTimeNotification, object: nil
        )

        for _ in 0..<200 {
            if episode.isPlayed { break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }

        XCTAssertTrue(episode.isPlayed, "Actual end-of-item must still complete the episode")
        XCTAssertTrue(
            episode.inboxDismissed,
            "Natural completion must durably dismiss the episode from Inbox (#729)"
        )
        XCTAssertEqual(episode.positionSeconds, 0)
        XCTAssertNil(player.nowPlayingEpisode, "A completed final queue item should unload")
    }

    // MARK: Now-playing identity mirror (Item 2)

    func test_play_setsNowPlayingEpisodeID() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        XCTAssertNil(player.nowPlayingEpisodeID, "precondition: nothing loaded")

        let episode = makeEpisode(ctx)
        player.play(episode)

        XCTAssertEqual(player.nowPlayingEpisodeID, episode.persistentModelID,
                       "play mirrors the loaded episode's identity")
    }

    func test_load_setsNowPlayingEpisodeID() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        let episode = makeEpisode(ctx)
        player.load(episode)

        XCTAssertEqual(player.nowPlayingEpisodeID, episode.persistentModelID,
                       "load (paused restore) mirrors the loaded episode's identity")
    }

    func test_switchingEpisodes_updatesNowPlayingEpisodeID() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let first = makeEpisode(ctx, guid: "e1")
        let second = makeEpisode(ctx, guid: "e2")

        player.play(first)
        XCTAssertEqual(player.nowPlayingEpisodeID, first.persistentModelID)

        player.play(second)
        XCTAssertEqual(player.nowPlayingEpisodeID, second.persistentModelID,
                       "the mirror follows the newly loaded episode")
    }

    func testLatePeriodicTickCannotRepublishAnUnloadedPosition() {
        let context = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: context)
        let episode = makeEpisode(context)
        player.load(episode)
        player.stopAndUnload()
        player.deliverPlaybackTickForTesting(675)
        XCTAssertNil(player.nowPlayingEpisodeID)
        XCTAssertEqual(player.currentPositionSeconds, 0)
    }

    func test_stopAndUnload_clearsNowPlayingEpisodeID() {
        // stopAndUnload backs the #574 pre-delete release path; clearing the
        // mirror here means no row shows "Now Playing" for a released episode.
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.play(makeEpisode(ctx))

        player.stopAndUnload()

        XCTAssertNil(player.nowPlayingEpisodeID, "stopAndUnload clears the now-playing mirror")
    }

    func test_markCurrentPlayedAndAdvance_nothingQueued_clearsNowPlayingEpisodeID() {
        // The "advance with nothing queued" clear path (PlayerService line ~852)
        // routes through setCurrentEpisode(nil), so the mirror clears too.
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episode = makeEpisode(ctx)
        player.play(episode)
        XCTAssertEqual(player.nowPlayingEpisodeID, episode.persistentModelID)

        player.markCurrentPlayedAndAdvance()

        XCTAssertNil(player.nowPlayingEpisodeID,
                     "advancing with an empty queue clears the now-playing mirror")
    }

    func test_markCurrentPlayedAndAdvance_restoredNonQueuedEpisodeUpdatesEveryPresentation() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episode = makeEpisode(ctx)
        player.load(episode)
        XCTAssertNil(episode.queueItem, "restored playback is deliberately not queued")

        player.markCurrentPlayedAndAdvance()

        XCTAssertTrue(episode.isPlayed)
        XCTAssertTrue(episode.inboxDismissed)
        XCTAssertTrue(EpisodeListFilter.unheard.apply(to: [episode]).isEmpty)
        XCTAssertEqual(EpisodeAction.markPlayed.label(for: episode), "Mark as unplayed")
    }

    func test_markCurrentPlayedAndAdvance_queuedEpisodeMarksAndRemovesAtomically() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episode = makeEpisode(ctx)
        let queue = QueueRepository(context: ctx)
        queue.add(episode)
        player.load(episode)

        player.markCurrentPlayedAndAdvance()

        XCTAssertTrue(episode.isPlayed)
        XCTAssertTrue(episode.inboxDismissed)
        XCTAssertTrue(queue.queue().isEmpty)
        XCTAssertEqual(EpisodeAction.markPlayed.label(for: episode), "Mark as unplayed")
    }

    func test_replayCompletedEpisode_ignoresStaleLivePosition() throws {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episode = makeEpisode(ctx)
        episode.isPlayed = true
        episode.positionSeconds = 0
        try ctx.save()

        let defaults = UserDefaults.standard
        let liveKey = DownloadTaskKey.key(feedURL: episode.podcast?.feedURL, guid: episode.guid)
        defaults.set(liveKey, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(598, forKey: PlayerService.LivePositionKey.seconds)
        AppSettingsStore(context: ctx).setRawValue("a-different-episode", for: SettingsKey.lastPlayingEpisodeID)
        defer {
            player.stopAndUnload()
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
        }

        player.load(episode)

        XCTAssertEqual(player.currentPositionSeconds, 0,
                       "A completed episode must replay from its saved zero, not stale crash-recovery seconds")

        player.stopAndUnload()
        // The reporter also tried marking the finished episode unplayed. That
        // changes its played state, not its saved zero or the old tick's owner.
        episode.isPlayed = false
        try ctx.save()
        defaults.set(liveKey, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(598, forKey: PlayerService.LivePositionKey.seconds)
        player.load(episode)
        XCTAssertEqual(player.currentPositionSeconds, 0,
                       "Marking a completed episode unplayed must not resurrect another session's tick")
    }

    func test_newerPeerBackwardSeekWinsOverOlderCrashRecoveryTick() throws {
        let context = TestStore.freshContext()
        let episode = makeEpisode(context, guid: "peer-rewind")
        let key = DownloadTaskKey.key(
            feedURL: episode.podcast?.feedURL, guid: episode.guid
        )
        let defaults = UserDefaults.standard
        let peerTime = Date.now.addingTimeInterval(-30)
        episode.positionSeconds = 100
        try ListeningPlacesEventJournal.stagePeerEvent(
            ListeningPlacesStateEvent(
                id: ListeningPlacesFormat.episodeID(
                    guid: episode.guid, enclosureURL: episode.audioURL
                ), positionMilliseconds: 100_421, played: false,
                updatedAt: peerTime, sourceDeviceID: "synthetic-peer", isReset: false
            ), for: episode, in: context
        )
        try context.save()
        AppSettingsStore(context: context).setRawValue(
            key, for: SettingsKey.lastPlayingEpisodeID
        )
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(500, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(peerTime.addingTimeInterval(-30),
                     forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }
        let player = PlayerService()
        player.configure(context: context)
        player.load(episode)
        XCTAssertEqual(player.currentPositionSeconds, 100)
        XCTAssertEqual(episode.positionSeconds, 100)
        player.stopAndUnload()
    }

    func test_replayAfterRemoteCompletionThenMarkUnplayed_ignoresOlderLiveTick() async throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: context)
        let episode = makeEpisode(context)
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.positionSeconds = 0
        let completionTime = try XCTUnwrap(episode.playedAt)
        try context.save()

        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(598, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(completionTime.addingTimeInterval(-60),
                     forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        // The phone still thinks this is the last loaded episode when another
        // device's completion arrives. The user then tries Mark as unplayed.
        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertFalse(episode.isPlayed)
        XCTAssertEqual(episode.positionSeconds, 0)

        player.load(episode)
        XCTAssertEqual(player.currentPositionSeconds, 0,
                       "An older live tick must not restart a completed episode near its end")
    }

    func test_markUnplayedKeepsNewerSameEpisodeRecoveryTick() async throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: context)
        let episode = makeEpisode(context)
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.positionSeconds = 0
        let completionTime = try XCTUnwrap(episode.playedAt)
        try context.save()

        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(125, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(completionTime.addingTimeInterval(60),
                     forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertEqual(defaults.integer(forKey: PlayerService.LivePositionKey.seconds), 125)
        player.load(episode)
        XCTAssertEqual(player.currentPositionSeconds, 125,
                       "A replay tick newer than the completion remains valid crash recovery")
    }

    func test_markUnplayedDoesNotPersistPreviouslyLoadedEndCheckpointOnReplay() async throws {
        let context = TestStore.freshContext()
        try LocalAppSettingIdentity.setValue(
            "synthetic-phone", for: SettingsKey.listeningPlacesDeviceID, in: context
        )
        let player = PlayerService()
        player.configure(context: context)
        let episode = makeEpisode(context, guid: "loaded-end-checkpoint")
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.positionSeconds = 0
        episode.playedAt = Date.now.addingTimeInterval(-120)
        let completionTime = try XCTUnwrap(episode.playedAt)
        try context.save()

        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(18, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(completionTime.addingTimeInterval(60),
                     forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        player.load(episode)
        XCTAssertEqual(player.currentPositionSeconds, 18)
        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertEqual(episode.positionSeconds, 0)
        let place = try ListeningPlacesEventJournal.read(for: episode, in: context)
        guard case .event(let event) = place else {
            return XCTFail("The explicit zero needs a durable event")
        }
        XCTAssertGreaterThan(event.updatedAt, completionTime.addingTimeInterval(60))
        player.play(episode)
        XCTAssertEqual(episode.positionSeconds, 0)
        XCTAssertEqual(player.currentPositionSeconds, 0)
        XCTAssertEqual(try ListeningPlacesEventJournal.read(for: episode, in: context), place)
    }

    func test_pendingMarkUnplayedSeekSuppressesOldTickThroughReplay() async throws {
        let context = TestStore.freshContext()
        try LocalAppSettingIdentity.setValue(
            "synthetic-phone", for: SettingsKey.listeningPlacesDeviceID, in: context
        )
        let player = PlayerService()
        var delayedCompletion: ((Bool) -> Void)?
        player.markUnplayedResetSeekForTesting = { delayedCompletion = $0 }
        player.configure(context: context)
        let episode = makeEpisode(context, guid: "delayed-zero-seek")
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.positionSeconds = 0
        episode.playedAt = Date.now.addingTimeInterval(-120)
        try context.save()
        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(18, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(Date.now.addingTimeInterval(-60),
                     forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        player.load(episode)
        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertNotNil(delayedCompletion)
        let place = try ListeningPlacesEventJournal.read(for: episode, in: context)
        let projectionCount = Atomic<Int>(0)
        let token = NotificationCenter.default.addObserver(
            forName: .earshotEpisodeUserStateDidChange, object: nil, queue: nil
        ) { _ in projectionCount.wrappingAdd(1, ordering: .relaxed) }
        defer { NotificationCenter.default.removeObserver(token) }

        player.deliverPlaybackTickForTesting(18)
        XCTAssertEqual(player.currentPositionSeconds, 0)
        XCTAssertEqual(episode.positionSeconds, 0)
        XCTAssertEqual(defaults.integer(forKey: PlayerService.LivePositionKey.seconds), 0)
        XCTAssertEqual(try ListeningPlacesEventJournal.read(for: episode, in: context), place)
        XCTAssertEqual(projectionCount.load(ordering: .relaxed), 0)

        // Play replaces this very episode's item before the old seek callback.
        player.play(episode)
        XCTAssertEqual(player.currentPositionSeconds, 0)
        XCTAssertEqual(episode.positionSeconds, 0)
        delayedCompletion?(true)
        await Task.yield()
        XCTAssertEqual(player.currentPositionSeconds, 0)
        XCTAssertEqual(episode.positionSeconds, 0)
    }

    func test_pendingMarkUnplayedResetIsInvalidatedWhenResolvedItemReplacesIt() async throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        var oldCompletion: ((Bool) -> Void)?
        player.markUnplayedResetSeekForTesting = { oldCompletion = $0 }
        player.configure(context: context)
        let episode = makeEpisode(context, guid: "resolved-replacement")
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.playedAt = Date.now.addingTimeInterval(-120)
        try context.save()
        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(18, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(Date.now.addingTimeInterval(-60), forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        player.load(episode)
        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertNotNil(oldCompletion)
        player.installResolvedURLForLoadedEpisodeForTesting(
            URL(string: "https://example.com/resolved.mp3")!
        )
        oldCompletion?(true)
        await Task.yield()
        player.deliverPlaybackTickForTesting(3)
        XCTAssertEqual(player.currentPositionSeconds, 3,
                       "The replacement item must not inherit the old seek's tick suppression")
    }

    func test_interruptedMarkUnplayedResetRetriesBeforeRemoteResume() async throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        var completions: [(Bool) -> Void] = []
        player.markUnplayedResetSeekForTesting = { completions.append($0) }
        player.markUnplayedResetSeekActualForTesting = 0
        player.configure(context: context)
        let episode = makeEpisode(context, guid: "retry-zero")
        let audio = try showRunAudioFixture()
        episode.audioURL = audio.absoluteString
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.playedAt = Date.now.addingTimeInterval(-120)
        try context.save()
        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(3, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(Date.now.addingTimeInterval(-60), forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            try? FileManager.default.removeItem(at: audio)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        player.load(episode)
        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertEqual(completions.count, 1)
        let journal = try ListeningPlacesEventJournal.read(for: episode, in: context)
        player.resume()
        XCTAssertEqual(completions.count, 2)
        XCTAssertFalse(player.isPlaying)
        completions[0](true) // Stale acknowledgement cannot clear the retry.
        completions[1](false)
        await Task.yield()
        player.deliverPlaybackTickForTesting(3)
        XCTAssertEqual(player.currentPositionSeconds, 0)
        XCTAssertEqual(episode.positionSeconds, 0)
        XCTAssertEqual(try ListeningPlacesEventJournal.read(for: episode, in: context), journal)

        player.resume()
        XCTAssertEqual(completions.count, 3)
        completions[2](true)
        await Task.yield()
        XCTAssertEqual(player.currentPositionSeconds, 0)
        XCTAssertEqual(try ListeningPlacesEventJournal.read(for: episode, in: context), journal)
        // A fresh tick proves the confirmed retry released suppression while
        // the transport resumes against locally available audio.
        player.deliverPlaybackTickForTesting(2)
        XCTAssertEqual(player.currentPositionSeconds, 2)
    }

    func test_pauseWinsOverDelayedMarkUnplayedZeroRetry() async throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        var completions: [(Bool) -> Void] = []
        player.markUnplayedResetSeekForTesting = { completions.append($0) }
        player.markUnplayedResetSeekActualForTesting = 0
        player.configure(context: context)
        let episode = makeEpisode(context, guid: "pause-during-zero-retry")
        let audio = try showRunAudioFixture()
        episode.audioURL = audio.absoluteString
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.playedAt = Date.now.addingTimeInterval(-120)
        try context.save()
        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(3, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(Date.now.addingTimeInterval(-60), forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            try? FileManager.default.removeItem(at: audio)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        player.load(episode)
        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertEqual(completions.count, 1)
        player.resume()
        XCTAssertEqual(completions.count, 2)
        player.pause()
        let journalAfterPause = try ListeningPlacesEventJournal.read(for: episode, in: context)
        completions[1](true)
        await Task.yield()
        XCTAssertFalse(player.isPlaying, "Pause must win over a delayed reset acknowledgement")
        XCTAssertEqual(player.currentPositionSeconds, 0)
        XCTAssertEqual(try ListeningPlacesEventJournal.read(for: episode, in: context), journalAfterPause)

        player.resume()
        XCTAssertEqual(completions.count, 3, "A later deliberate Play retries the pending zero")
        guard completions.count == 3 else { return }
        completions[2](true)
        await Task.yield()
        XCTAssertTrue(player.isPlaying)
        player.deliverPlaybackTickForTesting(2)
        XCTAssertEqual(player.currentPositionSeconds, 2)
    }

    func test_newerHandoffSupersedesPendingMarkUnplayedZeroSeek() async throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        var staleCompletion: ((Bool) -> Void)?
        player.markUnplayedResetSeekForTesting = { staleCompletion = $0 }
        player.configure(context: context)
        let episode = makeEpisode(context, guid: "newer-peer")
        let audio = try showRunAudioFixture()
        episode.audioURL = audio.absoluteString
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.playedAt = Date.now.addingTimeInterval(-120)
        try context.save()
        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(3, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(Date.now.addingTimeInterval(-60), forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            try? FileManager.default.removeItem(at: audio)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        player.load(episode)
        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertNotNil(staleCompletion)
        let remote = PlaybackHandoffSnapshot(
            identity: try XCTUnwrap(PlaybackHandoffIdentity(
                feedURL: podcast.feedURL, guid: episode.guid
            )), positionSeconds: 2, playbackRate: 1,
            eventDate: Date.now.addingTimeInterval(60), sourceDeviceID: "other-device"
        )
        player.applyFetchedHandoffForTesting(remote, to: episode)
        XCTAssertEqual(player.currentPositionSeconds, 2)
        XCTAssertEqual(episode.positionSeconds, 2)
        staleCompletion?(true)
        await Task.yield()
        player.deliverPlaybackTickForTesting(2.5)
        XCTAssertEqual(player.currentPositionSeconds, 2.5,
                       "The older zero acknowledgement must not suppress newer peer playback")
    }

    func test_markUnplayedZeroAcknowledgementRequiresFinishedNearZeroSeek() {
        XCTAssertFalse(PlayerService.markUnplayedZeroSeekSettled(finished: false, actual: 0))
        XCTAssertFalse(PlayerService.markUnplayedZeroSeekSettled(finished: true, actual: 1))
        XCTAssertFalse(PlayerService.markUnplayedZeroSeekSettled(finished: true, actual: .nan))
        XCTAssertTrue(PlayerService.markUnplayedZeroSeekSettled(finished: true, actual: 0.2))
    }

    func test_newerSeekSupersedesPendingMarkUnplayedReset() async throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        var delayedCompletion: ((Bool) -> Void)?
        player.markUnplayedResetSeekForTesting = { delayedCompletion = $0 }
        player.configure(context: context)
        let episode = makeEpisode(context, guid: "newer-seek-after-zero")
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.positionSeconds = 0
        episode.playedAt = Date.now.addingTimeInterval(-120)
        try context.save()
        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(18, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(Date.now.addingTimeInterval(-60),
                     forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        player.load(episode)
        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertNotNil(delayedCompletion)
        player.seek(to: 7)
        XCTAssertEqual(episode.positionSeconds, 7)
        delayedCompletion?(true)
        await Task.yield()
        XCTAssertEqual(player.currentPositionSeconds, 7)
        XCTAssertEqual(episode.positionSeconds, 7)
        XCTAssertEqual(defaults.integer(forKey: PlayerService.LivePositionKey.seconds), 7)
    }

    func test_markUnplayedDoesNotRewindDifferentLoadedEpisode() async throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: context)
        let loaded = makeEpisode(context, guid: "loaded-other")
        let podcast = try XCTUnwrap(loaded.podcast)
        loaded.positionSeconds = 18
        let target = makeEpisode(context, guid: "mark-target", podcast: podcast)
        target.isPlayed = true
        target.positionSeconds = 0
        try context.save()
        defer { player.stopAndUnload() }

        player.load(loaded)
        XCTAssertEqual(player.currentPositionSeconds, 18)
        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [target.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertEqual(player.currentPositionSeconds, 18)
        XCTAssertEqual(loaded.positionSeconds, 18)
        XCTAssertEqual(target.positionSeconds, 0)
    }

    func test_markUnplayedThenDeliberateSeekKeepsNewerPosition() async throws {
        let context = TestStore.freshContext()
        try LocalAppSettingIdentity.setValue(
            "synthetic-phone", for: SettingsKey.listeningPlacesDeviceID, in: context
        )
        let player = PlayerService()
        player.configure(context: context)
        let episode = makeEpisode(context, guid: "seek-after-unplayed")
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.positionSeconds = 0
        episode.playedAt = Date.now.addingTimeInterval(-120)
        try context.save()
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        let defaults = UserDefaults.standard
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(18, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(Date.now.addingTimeInterval(-60),
                     forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        player.load(episode)
        let changed = await EpisodeRepository(context: context).markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 1)
        XCTAssertEqual(player.currentPositionSeconds, 0)
        player.seek(to: 7)
        XCTAssertEqual(episode.positionSeconds, 7)
        XCTAssertEqual(defaults.integer(forKey: PlayerService.LivePositionKey.seconds), 7)
        player.play(episode)
        XCTAssertEqual(player.currentPositionSeconds, 7)
        XCTAssertEqual(episode.positionSeconds, 7)
        guard case .event(let event) = try ListeningPlacesEventJournal.read(
            for: episode, in: context
        ) else { return XCTFail("The genuine seek must have provenance") }
        XCTAssertEqual(event.positionMilliseconds, 7_000)
    }

    func test_failedBatchMarkUnplayedDoesNotResetLoadedPosition() async throws {
        let context = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: context)
        let episode = makeEpisode(context, guid: "failed-unplayed-save")
        let podcast = try XCTUnwrap(episode.podcast)
        episode.isPlayed = true
        episode.positionSeconds = 0
        episode.playedAt = Date.now.addingTimeInterval(-120)
        try context.save()
        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: podcast.feedURL, guid: episode.guid)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(18, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(Date.now.addingTimeInterval(-60),
                     forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            player.stopAndUnload()
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        player.load(episode)
        let repository = EpisodeRepository(
            context: context, saveOperation: { _ in throw ReplaySaveFailureForTest.injected }
        )
        let changed = await repository.markSelectedUnplayed(
            in: podcast, ids: [episode.persistentModelID]
        )
        XCTAssertEqual(changed, 0)
        let persisted = try XCTUnwrap(ModelContext(context.container).fetch(
            FetchDescriptor<Episode>()
        ).first(where: { $0.guid == episode.guid }))
        XCTAssertTrue(persisted.isPlayed)
        XCTAssertEqual(persisted.positionSeconds, 0)
        XCTAssertEqual(player.currentPositionSeconds, 18)
        XCTAssertEqual(defaults.integer(forKey: PlayerService.LivePositionKey.seconds), 18)
    }

    func test_replayAfterQueueAdvance_doesNotReuseFinishedEpisodesLiveTick() throws {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let finished = makeEpisode(ctx, guid: "finished")
        let next = makeEpisode(ctx, guid: "next")
        let queue = QueueRepository(context: ctx)
        queue.add(finished)
        queue.add(next)
        player.load(finished)

        let defaults = UserDefaults.standard
        let finishedKey = DownloadTaskKey.key(feedURL: finished.podcast?.feedURL, guid: finished.guid)
        defaults.set(finishedKey, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(598, forKey: PlayerService.LivePositionKey.seconds)
        defer {
            player.stopAndUnload()
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
        }

        player.markCurrentPlayedAndAdvance()
        XCTAssertEqual(player.nowPlayingEpisodeID, next.persistentModelID)
        XCTAssertEqual(finished.positionSeconds, 0)
        XCTAssertTrue(finished.isPlayed)

        player.load(finished)
        XCTAssertEqual(player.currentPositionSeconds, 0)
    }

    func test_markCurrentPlayedAndAdvance_transientPreviewDoesNotPersistEpisode() throws {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.playPreview(
            guid: "preview", title: "Preview", audioURL: "https://x/preview.mp3", showTitle: "Show"
        )

        player.markCurrentPlayedAndAdvance()

        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Episode>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<QueueItem>()), 0)
    }

    // MARK: Open full player on play (#562)

    /// Acceptance criterion: with the openPlayerOnPlay setting ON (the default),
    /// the deliberate "Play now" row path raises the full player by setting
    /// pendingFullPlayerPresentation.
    func test_playFromEpisodeList_settingOn_setsPendingFullPlayerPresentation() {
        let ctx = TestStore.freshContext()
        // Default is ON; set it explicitly so the test states its precondition.
        let store = AppSettingsStore(context: ctx)
        store.setBool(true, for: SettingsKey.openPlayerOnPlay)
        let player = PlayerService()
        player.configure(context: ctx)
        XCTAssertFalse(player.pendingFullPlayerPresentation, "precondition: flag starts clear")

        player.playFromEpisodeList(makeEpisode(ctx))

        XCTAssertTrue(player.pendingFullPlayerPresentation,
                      "Play now with setting ON must raise the full player")
    }

    /// Acceptance criterion: with openPlayerOnPlay OFF, the same row path plays in
    /// the background and never raises the full player.
    func test_playFromEpisodeList_settingOff_doesNotSetPendingFullPlayerPresentation() {
        let ctx = TestStore.freshContext()
        let store = AppSettingsStore(context: ctx)
        store.setBool(false, for: SettingsKey.openPlayerOnPlay)
        let player = PlayerService()
        player.configure(context: ctx)

        player.playFromEpisodeList(makeEpisode(ctx))

        XCTAssertFalse(player.pendingFullPlayerPresentation,
                       "Play now with setting OFF must not raise the full player")
    }

    /// Acceptance criterion: the plain play(_:) path — used by queue auto-advance,
    /// resume, and jump-to-bookmark — must never raise the full player, even when
    /// the setting is ON.
    func test_play_settingOn_neverSetsPendingFullPlayerPresentation() {
        let ctx = TestStore.freshContext()
        let store = AppSettingsStore(context: ctx)
        store.setBool(true, for: SettingsKey.openPlayerOnPlay)
        let player = PlayerService()
        player.configure(context: ctx)

        player.play(makeEpisode(ctx))

        XCTAssertFalse(player.pendingFullPlayerPresentation,
                       "Non-deliberate play(_:) must never raise the full player")
    }

    /// The default (no explicit write to the setting) is ON, so a fresh store's
    /// Play now still raises the player — guards the SettingsDefault fallback.
    func test_playFromEpisodeList_defaultSetting_setsPendingFullPlayerPresentation() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        player.playFromEpisodeList(makeEpisode(ctx))

        XCTAssertTrue(player.pendingFullPlayerPresentation,
                      "Default (unset) openPlayerOnPlay is true, so Play now raises the player")
    }

    func test_playPreview_realPlayAfterPreview_restoresPersistence() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        player.playPreview(
            guid: "preview", title: "Preview", audioURL: "https://x/p.mp3", showTitle: "Show"
        )
        // A real episode played after a preview must persist again: its position
        // writes prove the transient flag was cleared by the normal play path.
        let real = makeEpisode(ctx, guid: "real")
        player.play(real)
        player.seek(to: 42)

        XCTAssertEqual(real.positionSeconds, 42, "Real play after preview must persist position")
    }

    // MARK: playFromEpisodeList queues the episode (#612)

    func test_playFromEpisodeList_notAlreadyQueued_addsToQueue() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episode = makeEpisode(ctx)
        XCTAssertNil(episode.queueItem, "Precondition: episode starts un-queued")

        player.playFromEpisodeList(episode)

        XCTAssertNotNil(episode.queueItem, "Play now from a list must queue the episode")
        XCTAssertEqual(episode.status, .inQueue)
    }

    func test_playFromEpisodeList_alreadyQueued_isNoOp() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episode = makeEpisode(ctx)
        let repo = QueueRepository(context: ctx)
        repo.add(episode)
        let originalItem = episode.queueItem

        player.playFromEpisodeList(episode)

        XCTAssertEqual(episode.queueItem?.persistentModelID, originalItem?.persistentModelID,
                       "Playing an already-queued episode must not create a duplicate QueueItem")
        XCTAssertEqual(repo.queue().count, 1)
    }

    // MARK: Folder playback origin

    func test_playFromEpisodeList_folderOrigin_setsAndOrdinaryPlayClearsOrigin() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let folderRepo = FolderRepository(context: ctx)
        let folder = folderRepo.createFolder(name: "Technology")
        let folderEpisode = makeEpisode(ctx, guid: "folder")
        folderRepo.add(folderEpisode.podcast!, to: folder)

        player.playFromEpisodeList(folderEpisode, origin: .folder(folder.persistentModelID))

        XCTAssertEqual(player.playbackOrigin, .folder(folder.persistentModelID))

        let ordinaryEpisode = makeEpisode(ctx, guid: "ordinary")
        player.play(ordinaryEpisode)

        XCTAssertNil(player.playbackOrigin, "An ordinary deliberate start replaces folder origin")
    }

    func test_folderOrigin_survivesQueueAdvanceWithinFolderSubtree() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let podcast = Podcast(feedURL: "https://x/inside", title: "Inside")
        ctx.insert(podcast)
        let first = makeEpisode(ctx, guid: "inside-1", podcast: podcast)
        let second = makeEpisode(ctx, guid: "inside-2", podcast: podcast)
        let folderRepo = FolderRepository(context: ctx)
        let folder = folderRepo.createFolder(name: "Technology")
        folderRepo.add(podcast, to: folder)
        QueueRepository(context: ctx).add([first, second])

        player.playFromEpisodeList(first, origin: .folder(folder.persistentModelID))
        player.markCurrentPlayedAndAdvance()

        XCTAssertEqual(player.nowPlayingEpisodeID, second.persistentModelID)
        XCTAssertEqual(
            player.playbackOrigin,
            .folder(folder.persistentModelID),
            "Advancing within the origin subtree keeps its Now Playing route"
        )
    }

    func test_folderOrigin_survivesAdvanceBetweenExplicitlyFiledEpisodes() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let podcast = Podcast(feedURL: "https://x/daily", title: "Daily")
        ctx.insert(podcast)
        let first = makeEpisode(ctx, guid: "saturday-1", podcast: podcast)
        let second = makeEpisode(ctx, guid: "saturday-2", podcast: podcast)
        let folders = FolderRepository(context: ctx)
        let morning = folders.createFolder(name: "Morning")
        let saturday = folders.createFolder(name: "Saturday")
        folders.add(podcast, to: morning)
        folders.addEpisodes([first, second], to: saturday)
        QueueRepository(context: ctx).add([first, second])

        player.playFromEpisodeList(first, origin: .folder(saturday.persistentModelID))
        player.markCurrentPlayedAndAdvance()

        XCTAssertEqual(player.nowPlayingEpisodeID, second.persistentModelID)
        XCTAssertEqual(
            player.playbackOrigin,
            .folder(saturday.persistentModelID),
            "Explicit episode membership must keep the matching Playing-from route"
        )
    }

    func test_folderOrigin_clearsWhenQueueAdvanceLeavesFolderSubtree() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let insidePodcast = Podcast(feedURL: "https://x/inside", title: "Inside")
        let outsidePodcast = Podcast(feedURL: "https://x/outside", title: "Outside")
        ctx.insert(insidePodcast)
        ctx.insert(outsidePodcast)
        let first = makeEpisode(ctx, guid: "inside", podcast: insidePodcast)
        let second = makeEpisode(ctx, guid: "outside", podcast: outsidePodcast)
        let folderRepo = FolderRepository(context: ctx)
        let folder = folderRepo.createFolder(name: "Technology")
        folderRepo.add(insidePodcast, to: folder)
        QueueRepository(context: ctx).add([first, second])

        player.playFromEpisodeList(first, origin: .folder(folder.persistentModelID))
        player.markCurrentPlayedAndAdvance()

        XCTAssertEqual(player.nowPlayingEpisodeID, second.persistentModelID)
        XCTAssertNil(player.playbackOrigin, "The route must not point at a folder the new show is outside")
    }

    func test_deletingActiveOriginFolder_clearsPlayerOrigin() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let folderRepo = FolderRepository(context: ctx)
        let folder = folderRepo.createFolder(name: "Technology")
        let episode = makeEpisode(ctx, guid: "folder")
        folderRepo.add(episode.podcast!, to: folder)
        player.playFromEpisodeList(episode, origin: .folder(folder.persistentModelID))
        XCTAssertNotNil(player.playbackOrigin)

        folderRepo.delete(folder)

        XCTAssertNil(player.playbackOrigin, "Deleting the active origin removes the stale Now Playing route")
    }

    // MARK: canOverridePerPodcast (#606)

    func test_canOverridePerPodcast_noEpisodeLoaded_isFalse() {
        let player = makePlayer()
        XCTAssertFalse(player.canOverridePerPodcast)
    }

    func test_canOverridePerPodcast_episodeWithPodcast_isTrue() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(makeEpisode(ctx))

        XCTAssertTrue(player.canOverridePerPodcast,
                      "A normally-loaded episode always has a podcast, so scope can default to per-show")
    }

    func test_canOverridePerPodcast_streamPreview_isFalse() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        player.playPreview(
            guid: "preview", title: "Preview", audioURL: "https://x/p.mp3", showTitle: "Show"
        )

        XCTAssertFalse(player.canOverridePerPodcast,
                       "A detached stream preview has no podcast, so it must fall back to global speed")
    }

    // MARK: defaultRate stays in sync across auto-advance (#609)

    func test_applyRate_defaultRateNeverStaleAcrossConsecutivePlays() {
        let ctx = TestStore.freshContext()
        let settings = AppSettingsStore(context: ctx)
        settings.setDouble(1.5, for: SettingsKey.globalSpeed)
        let player = PlayerService()
        player.configure(context: ctx)

        let podcastA = Podcast(feedURL: "https://x/a", title: "Show A")
        podcastA.speedOverride = 1.0
        ctx.insert(podcastA)
        let episodeA = Episode(guid: "a1", title: "A1", audioURL: "https://x/a1.mp3")
        episodeA.podcast = podcastA
        ctx.insert(episodeA)

        let podcastB = Podcast(feedURL: "https://x/b", title: "Show B")
        // No override -- falls back to the 1.5x global default.
        ctx.insert(podcastB)
        let episodeB = Episode(guid: "b1", title: "B1", audioURL: "https://x/b1.mp3")
        episodeB.podcast = podcastB
        ctx.insert(episodeB)
        try? ctx.save()

        // Play A: effective rate 1.0, defaultRate must match immediately.
        player.play(episodeA)
        XCTAssertEqual(player.effectiveRate, 1.0)
        XCTAssertEqual(player.debugDefaultRate, 1.0, accuracy: 0.001,
                       "defaultRate must match the effective rate right after play()")

        // Simulate auto-advance to B exactly as handlePlaybackEnded() does: play()
        // is called directly with no intervening pause, so isPlaying stays true the
        // whole time. Before the #609 fix, applyRate() never touched defaultRate in
        // that branch, so it stayed stuck at A's 1.0 here.
        player.play(episodeB)
        XCTAssertEqual(player.effectiveRate, 1.5)
        XCTAssertEqual(player.debugDefaultRate, 1.5, accuracy: 0.001,
                       "defaultRate must track B's global rate, not stay stuck at A's override")

        // And back to A again -- defaultRate must not remain stuck at B's rate.
        player.play(episodeA)
        XCTAssertEqual(player.effectiveRate, 1.0)
        XCTAssertEqual(player.debugDefaultRate, 1.0, accuracy: 0.001,
                       "defaultRate must track A's override again, not stay stuck at B's global rate")
    }

    // MARK: Bluetooth play/pause metadata above 1x

    func test_nowPlayingRates_whilePlayingAboveOneX_publishSelectedRate() {
        let ctx = TestStore.freshContext()
        let settings = AppSettingsStore(context: ctx)
        settings.setDouble(1.5, for: SettingsKey.globalSpeed)
        let player = PlayerService()
        player.configure(context: ctx)

        player.play(makeEpisode(ctx))

        XCTAssertEqual(player.debugNowPlayingRate ?? -1, 1.5, accuracy: 0.001)
        XCTAssertEqual(player.debugNowPlayingDefaultRate ?? -1, 1.5, accuracy: 0.001)
    }

    func test_nowPlayingRates_whilePausedAboveOneX_publishZeroCurrentAndSelectedDefault() {
        let ctx = TestStore.freshContext()
        let settings = AppSettingsStore(context: ctx)
        settings.setDouble(1.5, for: SettingsKey.globalSpeed)
        let player = PlayerService()
        player.configure(context: ctx)
        player.play(makeEpisode(ctx))

        player.pause()

        XCTAssertEqual(player.debugNowPlayingRate ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(player.debugNowPlayingDefaultRate ?? -1, 1.5, accuracy: 0.001)
    }

    func test_nowPlayingRates_afterResumeAboveOneX_restoreSelectedCurrentRate() {
        let ctx = TestStore.freshContext()
        let settings = AppSettingsStore(context: ctx)
        settings.setDouble(1.5, for: SettingsKey.globalSpeed)
        let player = PlayerService()
        player.configure(context: ctx)
        player.play(makeEpisode(ctx))
        player.pause()

        player.resume()

        XCTAssertEqual(player.debugNowPlayingRate ?? -1, 1.5, accuracy: 0.001)
        XCTAssertEqual(player.debugNowPlayingDefaultRate ?? -1, 1.5, accuracy: 0.001)
    }

    // MARK: removeFromQueue stops/advances the current episode (#619)

    func testSelectedQueueRemovalRespectsPausedStateAndContinuation() throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "PersonalAudioChapters", withExtension: "m4a"
        ))
        for (label, initiallyPlaying, continueAfter, includesLoaded) in [
            ("paused-selected-continue", false, true, true),
            ("restored-paused-selected-continue", false, true, true),
            ("playing-selected-continue", true, true, true),
            ("paused-selected-stop", false, false, true),
            ("playing-selected-stop", true, false, true),
            ("playing-inactive-only", true, true, false),
        ] {
            let ctx = TestStore.freshContext()
            AppSettingsStore(context: ctx).setBool(continueAfter, for: SettingsKey.continueAfterEpisode)
            AppSettingsStore(context: ctx).setBool(true, for: SettingsKey.deleteDownloadAfterPlayed)
            let show = Podcast(feedURL: "https://example.invalid/\(label)", title: "Disposable")
            ctx.insert(show)
            let fileName = "earshot-diagnostic-\(UUID().uuidString).m4a"
            let fileURL = try DownloadPaths.downloadsDirectory().appendingPathComponent(fileName)
            try FileManager.default.copyItem(at: source, to: fileURL)
            addTeardownBlock { try? FileManager.default.removeItem(at: fileURL) }
            let siblingFileName = "earshot-diagnostic-\(UUID().uuidString).m4a"
            let siblingFileURL = try DownloadPaths.downloadsDirectory().appendingPathComponent(siblingFileName)
            try FileManager.default.copyItem(at: source, to: siblingFileURL)
            addTeardownBlock { try? FileManager.default.removeItem(at: siblingFileURL) }
            let survivorFileName = "earshot-diagnostic-\(UUID().uuidString).m4a"
            let survivorFileURL = try DownloadPaths.downloadsDirectory().appendingPathComponent(survivorFileName)
            try FileManager.default.copyItem(at: source, to: survivorFileURL)
            addTeardownBlock { try? FileManager.default.removeItem(at: survivorFileURL) }
            let loaded = Episode(
                guid: "loaded", title: "Loaded", audioURL: "https://example.invalid/loaded.m4a",
                downloadStatus: .downloaded, downloadPath: fileName
            )
            loaded.podcast = show
            let removedSibling = Episode(
                guid: "removed", title: "Selected sibling", audioURL: "https://example.invalid/removed.m4a",
                downloadStatus: .downloaded, downloadPath: siblingFileName
            )
            removedSibling.podcast = show
            let surviving = Episode(
                guid: "surviving", title: "Surviving", audioURL: "https://example.invalid/surviving.m4a",
                downloadStatus: .downloaded, downloadPath: survivorFileName
            )
            surviving.podcast = show
            for episode in [loaded, removedSibling, surviving] { ctx.insert(episode) }
            try ctx.save()
            let repo = QueueRepository(context: ctx)
            repo.add([loaded, removedSibling, surviving])
            let player = PlayerService()
            player.configure(context: ctx)
            if label.hasPrefix("restored-paused") {
                player.load(loaded)
            } else {
                player.play(loaded)
                if !initiallyPlaying { player.pause() }
            }
            XCTAssertEqual(player.nowPlayingEpisodeID, loaded.persistentModelID, label)
            XCTAssertEqual(player.isPlaying, initiallyPlaying, label)

            // Same ordering as QueueScreen's selected-row handler: commit the
            // selected nonloaded row first, then remove the loaded row last.
            XCTAssertEqual(repo.cancelSelectedFromQueue([removedSibling]), 1, label)
            if includesLoaded {
                player.removeFromQueue(loaded, context: ctx, keepDownload: true)
            }
            let ids = repo.queue().map(\.persistentModelID)
            XCTAssertFalse(ids.contains(removedSibling.persistentModelID), label)
            XCTAssertTrue(ids.contains(surviving.persistentModelID), label)
            XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), label)
            XCTAssertTrue(FileManager.default.fileExists(atPath: siblingFileURL.path), label)
            XCTAssertTrue(FileManager.default.fileExists(atPath: survivorFileURL.path), label)
            XCTAssertEqual(loaded.downloadStatus, .downloaded, label)
            XCTAssertEqual(removedSibling.downloadStatus, .downloaded, label)
            if includesLoaded && continueAfter {
                XCTAssertEqual(player.nowPlayingEpisodeID, surviving.persistentModelID, label)
                XCTAssertEqual(player.isPlaying, initiallyPlaying, label)
            } else if includesLoaded {
                XCTAssertNil(player.nowPlayingEpisodeID, label)
                XCTAssertFalse(player.isPlaying, label)
            } else {
                XCTAssertEqual(player.nowPlayingEpisodeID, loaded.persistentModelID, label)
                XCTAssertTrue(player.isPlaying, label)
            }
            player.stopAndUnload()
        }
    }

    func testQueueRemovalFailedSaveKeepsLoadedStateAndDownload() throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "PersonalAudioChapters", withExtension: "m4a"
        ))
        for initiallyPlaying in [false, true] {
            let ctx = TestStore.freshContext()
            AppSettingsStore(context: ctx).setBool(true, for: SettingsKey.deleteDownloadAfterPlayed)
            let show = Podcast(feedURL: "https://example.invalid/failed-save", title: "Disposable")
            ctx.insert(show)
            let name = "earshot-failed-save-\(UUID().uuidString).m4a"
            let local = try DownloadPaths.downloadsDirectory().appendingPathComponent(name)
            try FileManager.default.copyItem(at: source, to: local)
            addTeardownBlock { try? FileManager.default.removeItem(at: local) }
            let loaded = Episode(
                guid: "loaded", title: "Loaded", audioURL: "https://example.invalid/loaded.m4a",
                downloadStatus: .downloaded, downloadPath: name
            )
            loaded.podcast = show
            let survivor = Episode(guid: "survivor", title: "Survivor", audioURL: "https://example.invalid/survivor.m4a")
            survivor.podcast = show
            ctx.insert(loaded)
            ctx.insert(survivor)
            try ctx.save()
            let queue = QueueRepository(context: ctx)
            queue.add([loaded, survivor])
            let player = PlayerService()
            player.configure(context: ctx)
            player.play(loaded)
            if !initiallyPlaying { player.pause() }
            XCTAssertEqual(player.isPlaying, initiallyPlaying)

            player.removeFromQueue(
                loaded, context: ctx, keepDownload: true,
                saveQueueContext: { _ in throw QueueSaveFailureForTest.injected }
            )

            XCTAssertEqual(player.nowPlayingEpisodeID, loaded.persistentModelID)
            XCTAssertEqual(player.isPlaying, initiallyPlaying)
            XCTAssertEqual(queue.queue().map(\.persistentModelID),
                           [loaded.persistentModelID, survivor.persistentModelID])
            XCTAssertEqual(loaded.downloadStatus, .downloaded)
            XCTAssertEqual(loaded.downloadPath, name)
            XCTAssertTrue(FileManager.default.fileExists(atPath: local.path))
            player.stopAndUnload()
        }
    }

    func testQueueBulkNonloadedFailureLeavesSelectionAndPlaybackIntact() throws {
        let ctx = TestStore.freshContext()
        let show = Podcast(feedURL: "https://example.invalid/batch-fail", title: "Disposable")
        ctx.insert(show)
        let source = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "PersonalAudioChapters", withExtension: "m4a"
        ))
        let name = "earshot-batch-fail-\(UUID().uuidString).m4a"
        let local = try DownloadPaths.downloadsDirectory().appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: local)
        addTeardownBlock { try? FileManager.default.removeItem(at: local) }
        let loaded = Episode(guid: "loaded", title: "Loaded", audioURL: "https://example.invalid/loaded.m4a")
        loaded.podcast = show
        let selectedSibling = Episode(
            guid: "sibling", title: "Selected sibling", audioURL: "https://example.invalid/sibling.m4a",
            downloadStatus: .downloaded, downloadPath: name
        )
        selectedSibling.podcast = show
        ctx.insert(loaded)
        ctx.insert(selectedSibling)
        try ctx.save()
        let queue = QueueRepository(context: ctx)
        queue.add([loaded, selectedSibling])
        let player = PlayerService()
        player.configure(context: ctx)
        player.load(loaded)

        // QueueScreen aborts the batch when this first durable transaction
        // returns zero, so it never removes the loaded row afterward.
        let failingQueue = QueueRepository(
            context: ctx, saveContext: { _ in throw QueueSaveFailureForTest.injected }
        )
        XCTAssertEqual(failingQueue.cancelSelectedFromQueue([selectedSibling]), 0)
        XCTAssertEqual(queue.queue().map(\.persistentModelID),
                       [loaded.persistentModelID, selectedSibling.persistentModelID])
        XCTAssertEqual(player.nowPlayingEpisodeID, loaded.persistentModelID)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(selectedSibling.downloadStatus, .downloaded)
        XCTAssertTrue(FileManager.default.fileExists(atPath: local.path))
        player.stopAndUnload()
    }

    func testRemoveFromQueuePausedLoadedEpisodeDoesNotStartNext() throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setBool(true, for: SettingsKey.continueAfterEpisode)
        let show = Podcast(feedURL: "https://example.invalid/single", title: "Disposable")
        ctx.insert(show)
        let source = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "PersonalAudioChapters", withExtension: "m4a"
        ))
        let name = "earshot-single-paused-\(UUID().uuidString).m4a"
        let local = try DownloadPaths.downloadsDirectory().appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: local)
        addTeardownBlock { try? FileManager.default.removeItem(at: local) }
        let loaded = Episode(
            guid: "loaded", title: "Loaded", audioURL: "https://example.invalid/loaded.m4a",
            downloadStatus: .downloaded, downloadPath: name
        )
        loaded.podcast = show
        let next = Episode(guid: "next", title: "Next", audioURL: "https://example.invalid/next.m4a")
        next.podcast = show
        ctx.insert(loaded)
        ctx.insert(next)
        try ctx.save()
        let queue = QueueRepository(context: ctx)
        queue.add([loaded, next])
        let player = PlayerService()
        player.configure(context: ctx)
        player.play(loaded)
        player.pause()

        player.removeFromQueue(loaded, context: ctx, keepDownload: true)

        XCTAssertEqual(player.nowPlayingEpisodeID, next.persistentModelID)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(queue.queue().map(\.persistentModelID), [next.persistentModelID])
        XCTAssertTrue(FileManager.default.fileExists(atPath: local.path))
        player.stopAndUnload()
    }

    func test_removeFromQueue_currentEpisodeWithNextQueued_stopsAndAdvances() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        let podcast = Podcast(feedURL: "https://x/feed", title: "Show")
        ctx.insert(podcast)
        let current = Episode(guid: "current", title: "Current", audioURL: "https://x/current.mp3")
        current.podcast = podcast
        ctx.insert(current)
        let next = Episode(guid: "next", title: "Next", audioURL: "https://x/next.mp3")
        next.podcast = podcast
        ctx.insert(next)
        try? ctx.save()

        let repo = QueueRepository(context: ctx)
        repo.add(current)
        repo.add(next)
        player.play(current)
        XCTAssertEqual(player.nowPlayingEpisodeID, current.persistentModelID, "Precondition: current is playing")

        player.removeFromQueue(current, context: ctx)

        XCTAssertNil(current.queueItem, "Removed episode must leave the queue")
        XCTAssertEqual(player.nowPlayingEpisodeID, next.persistentModelID,
                       "Removing the currently playing episode must advance to the next queued episode")
    }

    func test_removeFromQueue_currentEpisodeWithNothingNext_stopsCleanly() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        let podcast = Podcast(feedURL: "https://x/feed", title: "Show")
        ctx.insert(podcast)
        let current = Episode(guid: "current", title: "Current", audioURL: "https://x/current.mp3")
        current.podcast = podcast
        ctx.insert(current)
        try? ctx.save()

        let repo = QueueRepository(context: ctx)
        repo.add(current)
        player.play(current)

        player.removeFromQueue(current, context: ctx)

        XCTAssertNil(current.queueItem, "Removed episode must leave the queue")
        XCTAssertNil(player.nowPlayingEpisodeID, "Nothing queued after it: the player must clear cleanly")
        XCTAssertFalse(player.isPlaying, "Playback must stop when nothing is next")
    }

    func test_removeFromQueue_currentEpisode_doesNotMarkPlayed() {
        // #619 must follow #614's rule: a removal is not a completion, so it must
        // never inflate the "Episodes completed" listening stat.
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        let podcast = Podcast(feedURL: "https://x/feed", title: "Show")
        ctx.insert(podcast)
        let current = Episode(guid: "current", title: "Current", audioURL: "https://x/current.mp3")
        current.podcast = podcast
        ctx.insert(current)
        try? ctx.save()

        let repo = QueueRepository(context: ctx)
        repo.add(current)
        player.play(current)

        player.removeFromQueue(current, context: ctx)

        XCTAssertFalse(current.isPlayed, "Removing must not be recorded as a completed listen")
        XCTAssertNil(current.playedAt, "Episodes-completed stat must not count this episode")
        XCTAssertTrue(current.inboxDismissed, "Must still dismiss from the inbox, matching #614's cancelFromQueue behavior")
    }

    func test_removeFromQueue_notCurrentEpisode_doesNotAffectPlayback() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)

        let podcast = Podcast(feedURL: "https://x/feed", title: "Show")
        ctx.insert(podcast)
        let current = Episode(guid: "current", title: "Current", audioURL: "https://x/current.mp3")
        current.podcast = podcast
        ctx.insert(current)
        let other = Episode(guid: "other", title: "Other", audioURL: "https://x/other.mp3")
        other.podcast = podcast
        ctx.insert(other)
        try? ctx.save()

        let repo = QueueRepository(context: ctx)
        repo.add(current)
        repo.add(other)
        player.play(current)

        player.removeFromQueue(other, context: ctx)

        XCTAssertNil(other.queueItem, "The removed (non-current) episode must still leave the queue")
        XCTAssertEqual(player.nowPlayingEpisodeID, current.persistentModelID,
                       "Removing a DIFFERENT episode must not touch what's currently playing")
        XCTAssertTrue(player.isPlaying, "Playback must be undisturbed")
    }

    // MARK: Advance respects the grouped-display order (#627 follow-up)

    /// Two shows interleaved in the REAL queue order -- exactly what "Group by
    /// podcast" hides on screen by visually clustering same-show episodes
    /// together without touching the underlying order (`QueueLogic.group`'s own
    /// doc comment: "even when the flat queue interleaves keys"). Playing X2
    /// (not X1) and turning grouping on, then finishing X2, must advance to X3
    /// -- the next episode in the GROUPED order actually shown on screen -- not
    /// Y2, which is what the raw interleaved order would give.
    private func makeInterleavedShowsQueue(_ ctx: ModelContext) -> (x1: Episode, x2: Episode, x3: Episode, y1: Episode, y2: Episode) {
        let showX = Podcast(feedURL: "https://x/feed", title: "Show X")
        ctx.insert(showX)
        let showY = Podcast(feedURL: "https://y/feed", title: "Show Y")
        ctx.insert(showY)

        let x1 = Episode(guid: "x1", title: "X1", audioURL: "https://x/1.mp3")
        x1.podcast = showX
        ctx.insert(x1)
        let y1 = Episode(guid: "y1", title: "Y1", audioURL: "https://y/1.mp3")
        y1.podcast = showY
        ctx.insert(y1)
        let x2 = Episode(guid: "x2", title: "X2", audioURL: "https://x/2.mp3")
        x2.podcast = showX
        ctx.insert(x2)
        let y2 = Episode(guid: "y2", title: "Y2", audioURL: "https://y/2.mp3")
        y2.podcast = showY
        ctx.insert(y2)
        let x3 = Episode(guid: "x3", title: "X3", audioURL: "https://x/3.mp3")
        x3.podcast = showX
        ctx.insert(x3)
        try? ctx.save()

        let repo = QueueRepository(context: ctx)
        // Real (flat) order: X1, Y1, X2, Y2, X3 -- interleaved.
        repo.add(x1)
        repo.add(y1)
        repo.add(x2)
        repo.add(y2)
        repo.add(x3)

        return (x1, x2, x3, y1, y2)
    }

    func testExplicitQueueNavigationUsesGroupedOrderAndPreservesSkippedEpisode() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let episodes = makeInterleavedShowsQueue(ctx)
        let settings = AppSettingsStore(context: ctx)
        settings.setQueueGrouping(.podcast)
        settings.setBool(false, for: SettingsKey.continueAfterEpisode)
        settings.setBool(false, for: SettingsKey.continueAfterGroupEnds)
        let repo = QueueRepository(context: ctx)
        let originalIDs = repo.queue().map(\.persistentModelID)
        episodes.x2.positionSeconds = 123
        try? ctx.save()
        player.load(episodes.x2)
        player.nextInQueue()
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes.x3.persistentModelID)
        XCTAssertFalse(episodes.x2.isPlayed)
        XCTAssertEqual(episodes.x2.positionSeconds, 123)
        XCTAssertEqual(repo.queue().map(\.persistentModelID), originalIDs)
        player.previousInQueue()
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes.x2.persistentModelID)
        XCTAssertEqual(repo.queue().map(\.persistentModelID), originalIDs)
    }

    func testExplicitQueueNavigationWithMissingAudioKeepsCurrentAndQueue() throws {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let episodes = makeInterleavedShowsQueue(ctx)
        episodes.y1.audioURL = ""
        episodes.x1.positionSeconds = 123
        try ctx.save()
        let originalIDs = QueueRepository(context: ctx).queue().map(\.persistentModelID)
        player.load(episodes.x1)
        player.nextInQueue()
        player.markCurrentPlayedAndNextInQueue()
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes.x1.persistentModelID)
        XCTAssertEqual(episodes.x1.positionSeconds, 123)
        XCTAssertFalse(episodes.x1.isPlayed)
        XCTAssertEqual(QueueRepository(context: ctx).queue().map(\.persistentModelID), originalIDs)
    }

    func testExplicitQueueNavigationStopsAtBothBoundaries() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let episodes = makeInterleavedShowsQueue(ctx)
        player.play(episodes.x1)
        player.previousInQueue()
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes.x1.persistentModelID)
        player.play(episodes.x3)
        player.nextInQueue()
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes.x3.persistentModelID)
        XCTAssertFalse(episodes.x3.isPlayed)
    }

    func testExplicitMarkAndNextDoesNotMutateUnqueuedEpisode() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let episode = makeEpisode(ctx)
        episode.positionSeconds = 123
        try? ctx.save()
        player.load(episode)
        player.markCurrentPlayedAndNextInQueue()
        XCTAssertEqual(player.nowPlayingEpisodeID, episode.persistentModelID)
        XCTAssertFalse(episode.isPlayed)
        XCTAssertEqual(episode.positionSeconds, 123)
    }

    func testExplicitMarkAndNextIgnoresAutomaticStopPreferences() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let episodes = makeInterleavedShowsQueue(ctx)
        let settings = AppSettingsStore(context: ctx)
        settings.setBool(false, for: SettingsKey.continueAfterEpisode)
        settings.setBool(false, for: SettingsKey.continueAfterGroupEnds)
        player.play(episodes.x2)
        player.markCurrentPlayedAndNextInQueue()
        XCTAssertTrue(episodes.x2.isPlayed)
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes.y2.persistentModelID)
        XCTAssertFalse(QueueRepository(context: ctx).queue().contains {
            $0.persistentModelID == episodes.x2.persistentModelID
        })
    }

    func testNaturalEndWrapsGroupedQueueAndPreservesCountdown() async throws {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let episodes = makeInterleavedShowsQueue(ctx)
        let settings = AppSettingsStore(context: ctx)
        settings.setQueueGrouping(.podcast)
        settings.setBool(true, for: SettingsKey.wrapQueue)
        episodes.x1.isPlayed = true
        episodes.x2.positionSeconds = 123
        try ctx.save()
        player.load(episodes.y2)
        player.sleepTimer.set(.thirtyMinutes)
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
        for _ in 0..<200 {
            if player.nowPlayingEpisodeID == episodes.x2.persistentModelID { break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes.x2.persistentModelID)
        XCTAssertEqual(episodes.x2.positionSeconds, 123)
        XCTAssertTrue(player.sleepTimer.isActive)
        XCTAssertTrue(episodes.y2.isPlayed)
        XCTAssertFalse(QueueRepository(context: ctx).queue().contains { $0.persistentModelID == episodes.y2.persistentModelID })
    }

    private func awaitEpisode(_ id: PersistentIdentifier?, in player: PlayerService) async {
        for _ in 0..<200 {
            if player.nowPlayingEpisodeID == id { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    func testShowRunAdvancesInCapturedOrderWithContinueOffAndPreservesQueue() async throws {
        for reverse in [false, true] {
            let ctx = TestStore.freshContext()
            let player = PlayerService()
            player.configure(context: ctx)
            defer { player.stopAndUnload() }
            let audio = try showRunAudioFixture()
            defer { try? FileManager.default.removeItem(at: audio) }
            let show = Podcast(feedURL: "https://example.com/show", title: "Show")
            ctx.insert(show)
            let episodes = (0..<3).map { index -> Episode in
                let episode = Episode(guid: "\(index)", title: "Episode \(index)",
                                      audioURL: audio.absoluteString,
                                      pubDate: Date(timeIntervalSince1970: TimeInterval(index)))
                episode.podcast = show
                ctx.insert(episode)
                return episode
            }
            let unrelated = makeEpisode(ctx, guid: "unrelated")
            try ctx.save()
            let repo = QueueRepository(context: ctx)
            repo.add(unrelated)
            repo.add(episodes[1])
            let queueBefore = repo.queue().map(\.persistentModelID)
            let positionsBefore = repo.queue().compactMap { $0.queueItem?.position }
            AppSettingsStore(context: ctx).setBool(false, for: SettingsKey.continueAfterEpisode)
            let ordered = reverse ? Array(episodes.reversed()) : episodes
            XCTAssertTrue(player.playInShowOrder(ordered.map(\.persistentModelID)))
            XCTAssertEqual(player.nowPlayingEpisodeID, ordered[0].persistentModelID)
            for next in ordered.dropFirst() {
                NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
                await awaitEpisode(next.persistentModelID, in: player)
                XCTAssertEqual(player.nowPlayingEpisodeID, next.persistentModelID)
                XCTAssertEqual(repo.queue().map(\.persistentModelID), queueBefore)
                XCTAssertEqual(repo.queue().compactMap { $0.queueItem?.position }, positionsBefore)
            }
            NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
            await awaitEpisode(nil, in: player)
            XCTAssertNil(player.nowPlayingEpisodeID)
            XCTAssertEqual(repo.queue().map(\.persistentModelID), queueBefore)
            XCTAssertEqual(repo.queue().compactMap { $0.queueItem?.position }, positionsBefore)
            XCTAssertTrue(episodes.allSatisfy(\.isPlayed))
            XCTAssertFalse(unrelated.isPlayed)
        }
    }

    func testShowRunManualReplacementCancelsRemainingEpisodes() async throws {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let audio = try showRunAudioFixture()
        defer { try? FileManager.default.removeItem(at: audio) }
        let show = Podcast(feedURL: "https://example.com/show", title: "Show")
        ctx.insert(show)
        let first = Episode(guid: "first", title: "First", audioURL: audio.absoluteString)
        let second = Episode(guid: "second", title: "Second", audioURL: audio.absoluteString)
        for episode in [first, second] { episode.podcast = show; ctx.insert(episode) }
        let other = Episode(guid: "other", title: "Other", audioURL: audio.absoluteString)
        let otherShow = Podcast(feedURL: "https://example.com/other", title: "Other")
        ctx.insert(otherShow)
        other.podcast = otherShow
        ctx.insert(other)
        try ctx.save()
        XCTAssertTrue(player.playInShowOrder([first.persistentModelID, second.persistentModelID]))
        player.play(other)
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
        await awaitEpisode(nil, in: player)
        XCTAssertNil(player.nowPlayingEpisodeID)
        XCTAssertFalse(second.isPlayed)
    }

    func testShowRunPauseRetainsCursorAndInvalidatesPendingStarts() async throws {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let audio = try showRunAudioFixture()
        defer { try? FileManager.default.removeItem(at: audio) }
        let show = Podcast(feedURL: "https://example.com/show", title: "Show")
        ctx.insert(show)
        let first = Episode(guid: "first", title: "First", audioURL: audio.absoluteString)
        let second = Episode(guid: "second", title: "Second", audioURL: audio.absoluteString)
        for episode in [first, second] { episode.podcast = show; ctx.insert(episode) }
        try ctx.save()
        let beforeStart = player.userMediaAttemptGeneration
        player.pause()
        XCTAssertGreaterThan(player.userMediaAttemptGeneration, beforeStart)
        XCTAssertTrue(player.playInShowOrder([first.persistentModelID, second.persistentModelID]))
        let beforePause = player.userMediaAttemptGeneration
        player.pause()
        XCTAssertGreaterThan(player.userMediaAttemptGeneration, beforePause)
        player.resume()
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
        await awaitEpisode(second.persistentModelID, in: player)
        XCTAssertEqual(player.nowPlayingEpisodeID, second.persistentModelID)
        let beforeUnload = player.userMediaAttemptGeneration
        player.stopAndUnload()
        XCTAssertGreaterThan(player.userMediaAttemptGeneration, beforeUnload)
    }

    func testShowRunSurvivesSameEpisodeAudioRefresh() async throws {
        let ctx = TestStore.freshContext()
        let audio = try showRunAudioFixture()
        defer { try? FileManager.default.removeItem(at: audio) }
        let show = Podcast(feedURL: "https://example.com/show", title: "Show")
        ctx.insert(show)
        let first = Episode(guid: "first", title: "First", audioURL: audio.absoluteString)
        let second = Episode(guid: "second", title: "Second", audioURL: audio.absoluteString)
        for episode in [first, second] { episode.podcast = show; ctx.insert(episode) }
        try ctx.save()
        let corrected = ParsedEpisode(
            guid: first.guid, title: first.title, audioURL: audio.absoluteString,
            description: nil, pubDate: nil, durationSeconds: 4, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
        let feed = ParsedFeed(
            title: show.title, artworkURL: nil, description: nil, author: nil,
            websiteURL: nil, language: nil, category: nil, episodes: [corrected]
        )
        let player = PlayerService(mediaRecoveryFeed: CorrectedMediaFeedStub(feed: feed))
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        XCTAssertTrue(player.playInShowOrder([first.persistentModelID, second.persistentModelID]))
        await player.refreshEpisodeAudio(first)
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
        await awaitEpisode(second.persistentModelID, in: player)
        XCTAssertEqual(player.nowPlayingEpisodeID, second.persistentModelID)
    }

    func testShowRunStopAfterCurrentDoesNotFallThroughToQueue() async throws {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let audio = try showRunAudioFixture()
        defer { try? FileManager.default.removeItem(at: audio) }
        let show = Podcast(feedURL: "https://example.com/show", title: "Show")
        ctx.insert(show)
        let first = Episode(guid: "first", title: "First", audioURL: audio.absoluteString)
        let second = Episode(guid: "second", title: "Second", audioURL: audio.absoluteString)
        for episode in [first, second] { episode.podcast = show; ctx.insert(episode) }
        let queued = makeEpisode(ctx, guid: "queued")
        try ctx.save()
        let repo = QueueRepository(context: ctx)
        repo.add(queued)
        let queueBefore = repo.queue().map(\.persistentModelID)
        XCTAssertTrue(player.playInShowOrder([first.persistentModelID, second.persistentModelID]))
        player.toggleStopAfterEpisode()
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
        await awaitEpisode(nil, in: player)
        XCTAssertNil(player.nowPlayingEpisodeID)
        XCTAssertTrue(first.isPlayed)
        XCTAssertFalse(second.isPlayed)
        XCTAssertFalse(queued.isPlayed)
        XCTAssertEqual(repo.queue().map(\.persistentModelID), queueBefore)
    }

    func testTimerExpiryImmediatelyBeforeCompletionPreventsWrap() async {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let episodes = makeInterleavedShowsQueue(ctx)
        AppSettingsStore(context: ctx).setBool(true, for: SettingsKey.wrapQueue)
        player.load(episodes.x3)
        player.sleepTimer.onExpired?()
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
        try? await Task.sleep(nanoseconds: 750_000_000)
        XCTAssertEqual(player.nowPlayingEpisodeID, episodes.x3.persistentModelID)
        XCTAssertFalse(player.isPlaying)
        XCTAssertFalse(episodes.x1.isPlayed)
    }

    func testWrappingWithUnusableTargetStopsAndKeepsRemainingQueue() async throws {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let episodes = makeInterleavedShowsQueue(ctx)
        AppSettingsStore(context: ctx).setBool(true, for: SettingsKey.wrapQueue)
        episodes.x1.audioURL = ""
        try ctx.save()
        player.load(episodes.x3)
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
        for _ in 0..<200 {
            if player.nowPlayingEpisodeID == nil { break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertNil(player.nowPlayingEpisodeID)
        XCTAssertTrue(episodes.x3.isPlayed)
        XCTAssertFalse(episodes.x1.isPlayed)
        XCTAssertTrue(QueueRepository(context: ctx).queue().contains { $0.persistentModelID == episodes.x1.persistentModelID })
    }

    func testNaturalEndWrapRespectsStopAfterCurrent() async {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        defer { player.stopAndUnload() }
        let episodes = makeInterleavedShowsQueue(ctx)
        AppSettingsStore(context: ctx).setBool(true, for: SettingsKey.wrapQueue)
        player.load(episodes.x3)
        player.toggleStopAfterEpisode()
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
        for _ in 0..<200 {
            if player.nowPlayingEpisodeID == nil { break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertNil(player.nowPlayingEpisodeID)
        XCTAssertTrue(episodes.x3.isPlayed)
        XCTAssertFalse(episodes.x1.isPlayed)
    }

    func test_markCurrentPlayedAndAdvance_groupedDisplayOn_followsGroupedOrderNotRawInterleavedOrder() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episodes = makeInterleavedShowsQueue(ctx)
        AppSettingsStore(context: ctx).setQueueGrouping(.podcast)

        player.play(episodes.x2)
        player.markCurrentPlayedAndAdvance()

        XCTAssertEqual(
            player.nowPlayingEpisodeID, episodes.x3.persistentModelID,
            "With grouped display on, advance must follow the grouped (same-show) order shown on "
                + "screen, not the raw interleaved queue order"
        )
    }

    func test_markCurrentPlayedAndAdvance_groupedDisplayOff_followsRawInterleavedOrder() {
        // Control: grouping off (the default) must preserve #627's original fix
        // -- the true flat queue order, unaffected by which show anything belongs to.
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episodes = makeInterleavedShowsQueue(ctx)

        player.play(episodes.x2)
        player.markCurrentPlayedAndAdvance()

        XCTAssertEqual(
            player.nowPlayingEpisodeID, episodes.y2.persistentModelID,
            "With grouped display off, advance must follow the true flat queue order (#627)"
        )
    }

    func test_markCurrentPlayedAndAdvance_folderGroupedDisplay_followsFolderOrder() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episodes = makeInterleavedShowsQueue(ctx)

        let showZ = Podcast(feedURL: "https://z/feed", title: "Show Z")
        ctx.insert(showZ)
        let z1 = Episode(guid: "z1", title: "Z1", audioURL: "https://z/1.mp3")
        z1.podcast = showZ
        ctx.insert(z1)
        QueueRepository(context: ctx).add(z1)

        let folders = FolderRepository(context: ctx)
        let shared = folders.createFolder(name: "Shared")
        let other = folders.createFolder(name: "Other")
        folders.add(episodes.x1.podcast!, to: shared)
        folders.add(showZ, to: shared)
        folders.add(episodes.y1.podcast!, to: other)
        AppSettingsStore(context: ctx).setQueueGrouping(.folder)

        // Raw order after X3 is Z1, so finish X2 instead: raw next is Y2, while
        // folder display clusters Shared as X1, X2, X3, Z1 and advances to X3.
        player.play(episodes.x2)
        player.markCurrentPlayedAndAdvance()

        XCTAssertEqual(
            player.nowPlayingEpisodeID, episodes.x3.persistentModelID,
            "Folder grouping must advance through the same top-level folder section shown in Queue"
        )
    }

    func test_folderGroupedAdvanceUsesExplicitEpisodeFolderBeforePodcastFolder() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let podcast = Podcast(feedURL: "https://daily/feed", title: "Daily")
        ctx.insert(podcast)
        let morningFirst = makeEpisode(ctx, guid: "morning-1", podcast: podcast)
        let saturdayLong = makeEpisode(ctx, guid: "saturday-long", podcast: podcast)
        let morningSecond = makeEpisode(ctx, guid: "morning-2", podcast: podcast)
        let folders = FolderRepository(context: ctx)
        let morning = folders.createFolder(name: "Morning")
        let saturday = folders.createFolder(name: "Saturday")
        folders.add(podcast, to: morning)
        folders.addEpisodes([saturdayLong], to: saturday)
        QueueRepository(context: ctx).add([morningFirst, saturdayLong, morningSecond])
        AppSettingsStore(context: ctx).setQueueGrouping(.folder)

        player.play(morningFirst)
        player.markCurrentPlayedAndAdvance()

        XCTAssertEqual(
            player.nowPlayingEpisodeID,
            morningSecond.persistentModelID,
            "Auto-advance must follow Morning then Saturday exactly as the grouped Queue displays it"
        )
    }

    /// Caught in security review of the grouped-display fix above: "Play Next"
    /// (#487) guarantees an episode plays immediately after `current` by
    /// inserting it right after `current` in the RAW queue. With grouping on,
    /// naively reordering by group before resolving "next" can cluster that
    /// freshly play-next-ed episode behind the REST of the current group,
    /// silently breaking the Play Next promise across podcasts. The override
    /// must win regardless of the grouped-display setting.
    func test_markCurrentPlayedAndAdvance_groupedDisplayOn_playNextOverrideStillWinsAcrossGroups() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episodes = makeInterleavedShowsQueue(ctx)
        AppSettingsStore(context: ctx).setQueueGrouping(.podcast)

        // Play-Next a brand new Show Y episode right after X2 -- raw queue
        // becomes X1, Y1, X2, Y3(new), X3, Y2. Grouped order would otherwise
        // cluster X2's remaining show (X3) ahead of Y3.
        let showY = episodes.y1.podcast!
        let y3 = Episode(guid: "y3", title: "Y3", audioURL: "https://y/3.mp3")
        y3.podcast = showY
        ctx.insert(y3)
        try? ctx.save()

        let repo = QueueRepository(context: ctx)
        player.play(episodes.x2)
        repo.playNext(y3, after: episodes.x2)
        player.registerPlayNext(y3)

        player.markCurrentPlayedAndAdvance()

        XCTAssertEqual(
            player.nowPlayingEpisodeID, y3.persistentModelID,
            "Play Next must still play immediately after the current episode, even when grouped "
                + "display would otherwise advance within the current show's group first"
        )
    }

    // MARK: persistCurrentPosition never clobbers an already-played episode (#653)

    /// Mirrors the ``PlaybackLogicTests`` coverage of `shouldPersistTick`'s
    /// `isPlayed` guard, but against the eager anchor `pause()` uses
    /// (`persistCurrentPosition()`). If an explicit Mark as Played zeroed the
    /// position while a stale `currentPositionSeconds` was still in flight, a
    /// later `pause()` must not overwrite that zeroed position.
    func test_pause_afterEpisodeMarkedPlayed_doesNotOverwriteZeroedPosition() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episode = makeEpisode(ctx)

        player.load(episode)
        player.currentPositionSeconds = 597 // stale in-flight position near the end
        episode.isPlayed = true
        episode.positionSeconds = 0 // simulates markCurrentEpisodePlayed() having already run

        player.pause()

        XCTAssertEqual(
            episode.positionSeconds, 0,
            "pause()'s eager persist must not resurrect a stale position on an already-played episode"
        )
    }

    /// Sanity check for the guard above: an episode that is NOT played still
    /// gets its position persisted normally on pause.
    func test_pause_beforeEpisodeMarkedPlayed_stillPersistsPosition() {
        let ctx = TestStore.freshContext()
        let player = PlayerService()
        player.configure(context: ctx)
        let episode = makeEpisode(ctx)

        player.load(episode)
        player.currentPositionSeconds = 123

        player.pause()

        XCTAssertEqual(episode.positionSeconds, 123, "Normal pause persistence is unaffected by the guard")
    }
}

extension AdvancedPlaybackTests {
    func testNowPlayingUsesCompletedDownloadWhenSeekingFailedStream() async throws {
        try await checkFailedStreamRecovery(seekAfterDownload: true)
    }

    func testNowPlayingUsesCompletedDownloadWhenResumingFailedStream() async throws {
        try await checkFailedStreamRecovery(seekAfterDownload: false)
    }

    func testFailedStreamResumeRebindsRewindGuardToDownload() async throws {
        try await checkFailedStreamRecovery(seekAfterDownload: false, rewind: true)
    }

    private func checkFailedStreamRecovery(seekAfterDownload: Bool, rewind: Bool = false) async throws {
        let context = makeContext()
        let episode = makeEpisode(context, guid: UUID().uuidString)
        // A refused loopback connection fails the real item without fetching a feed.
        episode.audioURL = "https://127.0.0.1:1/unavailable.mp3"
        episode.durationSeconds = 30
        if rewind {
            episode.positionSeconds = 20
            AppSettingsStore(context: context).setInt(15, for: SettingsKey.resumeRewindSeconds)
        }
        try context.save()
        let source = try showRunAudioFixture(seconds: 30)
        let file = try DownloadPaths.downloadsDirectory().appendingPathComponent(source.lastPathComponent)
        try FileManager.default.moveItem(at: source, to: file)
        let player = PlayerService(
            playbackHandoff: DisabledPlaybackHandoffClient(),
            chapterLoader: { _, _, _, _ in [] }
        )
        player.configure(context: context)
        defer {
            player.stopAndUnload()
            try? FileManager.default.removeItem(at: file)
        }
        player.playFromEpisodeList(episode)
        let deadline = ContinuousClock.now + .seconds(8)
        while player.playbackFailureMessage == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(40))
        }
        XCTAssertNotNil(player.playbackFailureMessage)
        XCTAssertEqual(player.currentMediaURLForTesting?.isFileURL, false)
        if !seekAfterDownload && !rewind {
            episode.downloadPath = "missing-\(UUID()).wav"
            LocalStateStore.setDownloadStatus(.downloaded, on: episode, in: context)
            player.seek(to: 1)
            XCTAssertEqual(player.currentMediaURLForTesting?.isFileURL, false)
            XCTAssertNotNil(player.playbackFailureMessage)
        }
        episode.downloadPath = file.lastPathComponent
        LocalStateStore.setDownloadStatus(.downloaded, on: episode, in: context)
        try context.save()
        XCTAssertEqual(player.currentMediaURLForTesting?.isFileURL, false)
        if seekAfterDownload {
            player.seek(to: 1)
            XCTAssertFalse(player.isPlaying)
            XCTAssertEqual(player.currentMediaURLForTesting, file)
        }
        player.togglePlayPause()
        XCTAssertEqual(player.currentMediaURLForTesting, file)
        XCTAssertNil(player.playbackFailureMessage)
        XCTAssertEqual(player.nowPlayingEpisodeID, episode.persistentModelID)
        let target = rewind ? 5.8 : 1.8
        let progressDeadline = ContinuousClock.now + .seconds(5)
        while player.currentPositionSeconds < target, ContinuousClock.now < progressDeadline {
            try await Task.sleep(for: .milliseconds(40))
        }
        player.pause()
        XCTAssertGreaterThanOrEqual(player.currentPositionSeconds, target)
        if rewind {
            XCTAssertLessThan(player.currentPositionSeconds, 20)
            let stored = try ModelContext(context.container).fetch(FetchDescriptor<Episode>()).first
            XCTAssertEqual(stored?.positionSeconds, 20)
        } else {
            XCTAssertGreaterThanOrEqual(episode.positionSeconds, 1)
        }
    }
}

extension AdvancedPlaybackTests {
    func testSkipFinalChapterStopsTransport() async throws {
        try await checkChapterSkip(advance: false)
    }

    func testSkipFinalChapterAfterResumeAdvancesToQueuedEpisode() async throws {
        try await checkChapterSkip(advance: true)
    }

    func testSkipPenultimateChapterSeeksToFinalChapter() async throws {
        try await checkChapterSkip(advance: false, penultimate: true)
    }

    func testNextChapterWhilePlayingFinalChapterStopsTransport() async throws {
        try await checkChapterSkip(advance: false, manual: true)
    }

    func testTransportActionWhilePlayingFinalChapterAdvancesToQueue() async throws {
        try await checkChapterSkip(advance: true, manual: true)
    }

    private func checkChapterSkip(advance: Bool, penultimate: Bool = false, manual: Bool = false) async throws {
        let audio = try showRunAudioFixture(seconds: 15)
        defer { try? FileManager.default.removeItem(at: audio) }
        let context = makeContext()
        let episode = makeEpisode(context)
        episode.audioURL = audio.absoluteString
        episode.durationSeconds = 15
        try context.save()
        let chapters = [Chapter(index: 0, startTime: 0, title: "Opening"),
                        Chapter(index: 1, startTime: 1, title: "Support"),
                        Chapter(index: 2, startTime: 3.905, title: "Security")]
            + (penultimate ? [Chapter(index: 3, startTime: 11, title: "Closing")] : [])
        let service = PlayerService(playbackHandoff: DisabledPlaybackHandoffClient(),
                                    chapterLoader: { _,_,_,_ in chapters })
        service.configure(context: context)
        defer { service.stopAndUnload() }
        let transport = try XCTUnwrap(Mirror(reflecting: service).children.compactMap { $0.value as? AVPlayer }.first)
        service.playFromEpisodeList(episode)
        for _ in 0..<100 {
            if transport.currentTime().seconds > 0.4 && service.chapterCount == chapters.count { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(service.chapterCount, chapters.count)
        XCTAssertLessThan(transport.currentTime().seconds, 3.905)
        if !manual {
            XCTAssertTrue(service.toggleChapterSkipped(chapters[2]))
            XCTAssertTrue(service.isChapterSkipped(chapters[2]))
        }
        if penultimate {
            // Arriving at 11 seconds within five more seconds requires a seek.
            for _ in 0..<100 where transport.currentTime().seconds < 11 {
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertGreaterThanOrEqual(transport.currentTime().seconds, 11)
            XCTAssertGreaterThan(transport.rate, 0)
            XCTAssertFalse(episode.isPlayed)
            XCTAssertTrue(service.isChapterSkipped(chapters[2]))
            return
        }
        if manual {
            // Cross the boundary normally, with no exclusions. Paused navigation
            // must not mark an episode played or start the next one.
            for _ in 0..<120 where service.currentChapterIndex != 2 {
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertEqual(service.currentChapterIndex, 2)
            XCTAssertGreaterThan(transport.rate, 0)
            service.pause()
            service.nextChapter()
            XCTAssertFalse(episode.isPlayed)
            XCTAssertEqual(service.nowPlayingEpisodeID, episode.persistentModelID)
            service.togglePlayPause()
            for _ in 0..<40 where transport.rate == 0 {
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertGreaterThan(transport.rate, 0)
            XCTAssertEqual(service.currentChapterIndex, 2)
            if !advance { service.nextChapter() }
        }
        if advance {
            let next = makeEpisode(context, guid: "second", podcast: try XCTUnwrap(episode.podcast))
            next.audioURL = audio.absoluteString
            next.durationSeconds = 15
            try context.save()
            QueueRepository(context: context).add(next)
            if manual {
                service.nextChapterOrAnnounceNoChapters()
            } else {
                service.pause()
                service.togglePlayPause()
                XCTAssertTrue(service.isChapterSkipped(chapters[2]))
            }
            for _ in 0..<150 {
                if service.nowPlayingEpisodeID == next.persistentModelID && transport.rate > 0 { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertTrue(episode.isPlayed)
            XCTAssertEqual(service.nowPlayingEpisodeID, next.persistentModelID)
            XCTAssertGreaterThan(transport.rate, 0)
            return
        }
        for _ in 0..<150 where service.currentTitle != nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNil(service.currentTitle)
        XCTAssertFalse(service.isPlaying)
        let stoppedAt = transport.currentTime().seconds
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(episode.isPlayed)
        XCTAssertLessThan(stoppedAt, 6)
        XCTAssertEqual(transport.rate, 0)
        XCTAssertEqual(transport.currentTime().seconds, stoppedAt, accuracy: 0.1)
    }
}
