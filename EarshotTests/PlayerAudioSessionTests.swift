import AVFoundation
import MediaPlayer
import XCTest
@testable import Earshot

@MainActor
final class PlayerAudioSessionTests: XCTestCase {
    func testOptionalResumeRewindDoesNotPersistOrProjectOffsetOnImmediatePause() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let context = container.mainContext
        let audioURL = try makeSilentAudioURL()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        let episode = Episode(guid: "rewind", title: "Rewind", audioURL: audioURL.absoluteString)
        episode.positionSeconds = 12
        context.insert(episode)
        try context.save()
        AppSettingsStore(context: context).setInt(5, for: SettingsKey.resumeRewindSeconds)

        let player = PlayerService(audioSession: MockPlayerAudioSession())
        player.configure(context: context)
        player.play(episode)
        XCTAssertEqual(player.currentPositionSeconds, 7)
        player.pause()
        XCTAssertEqual(episode.positionSeconds, 12,
                       "An automatic listening offset is not a shared seek")
        player.stopAndUnload()
    }

    func testDownloadedInterruptionAndRouteLossPreserveRemoteResumePosition() async throws {
        let source = try makeSilentAudioURL(durationSeconds: 1_800)
        let file = try DownloadPaths.downloadsDirectory().appendingPathComponent(source.lastPathComponent)
        try FileManager.default.moveItem(at: source, to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let container = try ModelContainerFactory.makeInMemory()
        let context = container.mainContext
        let episode = Episode(guid: UUID().uuidString, title: "Local", audioURL: file.absoluteString,
                              downloadStatus: .downloaded, downloadPath: file.lastPathComponent)
        episode.positionSeconds = 675
        context.insert(episode)
        try context.save()
        let session = MockPlayerAudioSession()
        let player = PlayerService(audioSession: session)
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.play(episode)
        try await pollUntil(timeout: .seconds(8)) { player.currentPositionSeconds > 675 }
        postInterruption(.began, session: session)
        try await pollUntil { !player.isPlaying }
        let interrupted = episode.positionSeconds
        XCTAssertGreaterThanOrEqual(interrupted, 675)
        postInterruption(.ended, options: .shouldResume, session: session)
        try await pollUntil { player.isPlaying && player.isActuallyPlaying }
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification,
                                        object: session.notificationObject, userInfo: [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        ])
        try await pollUntil { !player.isPlaying && !player.isAudiblyPlayingForWatchHandoff }
        XCTAssertGreaterThanOrEqual(episode.positionSeconds, interrupted)
        XCTAssertEqual(player.handleRemotePlaybackCommand(.toggle), .success)
        try await pollUntil { player.isPlaying && player.isActuallyPlaying }
        XCTAssertGreaterThanOrEqual(player.currentPositionSeconds, Double(interrupted))
        XCTAssertEqual(episode.localAudioURL, file)
    }

    func testUnrelatedProjectionBeforeRemotePlayPreservesDownloadedRecoveryTick() throws {
        let source = try makeSilentAudioURL(durationSeconds: 1_800)
        let file = try DownloadPaths.downloadsDirectory().appendingPathComponent(source.lastPathComponent)
        try FileManager.default.moveItem(at: source, to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let bytes = try Data(contentsOf: file)
        for offset in [0, 15] {
            let container = try ModelContainerFactory.makeInMemory()
            let context = container.mainContext
            let show = Podcast(feedURL: "https://fixture.invalid/feed", title: "Local")
            context.insert(show)
            let episode = Episode(guid: UUID().uuidString, title: "Recovery", audioURL: file.absoluteString,
                                  downloadStatus: .downloaded, downloadPath: file.lastPathComponent)
            episode.podcast = show
            episode.positionSeconds = 600
            context.insert(episode)
            try context.save()
            let key = DownloadTaskKey.key(feedURL: show.feedURL, guid: episode.guid)
            let settings = AppSettingsStore(context: context)
            settings.setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
            settings.setInt(offset, for: SettingsKey.resumeRewindSeconds)
            let defaults = UserDefaults.standard
            defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
            defaults.set(675, forKey: PlayerService.LivePositionKey.seconds)
            defaults.set(Date.now, forKey: PlayerService.LivePositionKey.updatedAt)
            let player = PlayerService(audioSession: MockPlayerAudioSession())
            player.configure(context: context)
            defer { player.stopAndUnload() }

            PlaybackStartup.restoreLastEpisode(into: player, context: context)
            XCTAssertEqual(player.currentMediaURLForTesting, file)
            XCTAssertEqual(player.currentPositionSeconds, 675)
            player.refreshProjectedPlaybackPosition()
            XCTAssertEqual(player.currentPositionSeconds, 675)
            XCTAssertEqual(defaults.integer(forKey: PlayerService.LivePositionKey.seconds), 675)
            XCTAssertEqual(player.handleRemotePlaybackCommand(.play), .success)
            XCTAssertEqual(player.currentPositionSeconds, Double(675 - offset))
            XCTAssertEqual(player.handleRemotePlaybackCommand(.pause), .success)
            XCTAssertEqual(episode.positionSeconds, 675)
            XCTAssertEqual(episode.localAudioURL, file)
            XCTAssertTrue(try Data(contentsOf: file) == bytes)
        }
    }

    func testRemoteStartRestoresBeforeMaintenanceAndLateStartupDoesNotPauseIt() throws {
        for command in [PlayerService.RemotePlaybackCommand.play, .toggle] {
            let container = try ModelContainerFactory.makeInMemory()
            let context = container.mainContext
            let audioURL = try makeSilentAudioURL()
            defer { try? FileManager.default.removeItem(at: audioURL) }
            let episode = Episode(guid: "cold-start", title: "Saved", audioURL: audioURL.absoluteString)
            episode.positionSeconds = 8
            context.insert(episode)
            try context.save()
            AppSettingsStore(context: context).setRawValue("cold-start", for: SettingsKey.lastPlayingEpisodeID)
            let player = PlayerService(audioSession: MockPlayerAudioSession())
            player.configure(context: context)

            XCTAssertNil(player.nowPlayingEpisodeID)
            XCTAssertEqual(player.handleRemotePlaybackCommand(command), .success)
            XCTAssertEqual(player.nowPlayingEpisodeID, episode.persistentModelID)
            XCTAssertTrue(player.isPlaying)
            XCTAssertEqual(player.currentPositionSeconds, 8)
            PlaybackStartup.restoreLastEpisode(into: player, context: context)
            XCTAssertTrue(player.isPlaying, "Late startup must not reload paused")
            XCTAssertEqual(player.handleRemotePlaybackCommand(.pause), .success)
            XCTAssertFalse(player.isPlaying)
            PlaybackStartup.restoreLastEpisode(into: player, context: context)
            XCTAssertFalse(player.isPlaying)
            player.stopAndUnload()
            XCTAssertEqual(player.handleRemotePlaybackCommand(.play), .noSuchContent)
        }
    }

    func testRemoteStartWithoutSavedEpisodeDoesNotClaimSuccess() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let player = PlayerService(audioSession: MockPlayerAudioSession())
        player.configure(context: container.mainContext)
        XCTAssertEqual(player.handleRemotePlaybackCommand(.play), .noSuchContent)
        XCTAssertEqual(player.handleRemotePlaybackCommand(.toggle), .noSuchContent)
        XCTAssertFalse(player.isPlaying)
    }

    func testOrdinaryStartupRemainsPausedAndPreservesManualPlayback() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let context = container.mainContext
        let audioURL = try makeSilentAudioURL()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        let episode = Episode(guid: "saved", title: "Saved", audioURL: audioURL.absoluteString)
        context.insert(episode)
        try context.save()
        AppSettingsStore(context: context).setRawValue("saved", for: SettingsKey.lastPlayingEpisodeID)
        let player = PlayerService(audioSession: MockPlayerAudioSession())
        player.configure(context: context)
        XCTAssertEqual(player.handleRemotePlaybackCommand(.pause), .noSuchContent)
        PlaybackStartup.restoreLastEpisode(into: player, context: context)
        XCTAssertEqual(player.nowPlayingEpisodeID, episode.persistentModelID)
        XCTAssertFalse(player.isPlaying)
        player.stopAndUnload()

        let manual = PlayerService(audioSession: MockPlayerAudioSession())
        manual.configure(context: context)
        manual.playPreview(guid: "manual", title: "Manual", audioURL: audioURL.absoluteString, showTitle: "Show")
        PlaybackStartup.restoreLastEpisode(into: manual, context: context)
        XCTAssertEqual(manual.currentTitle, "Manual")
        XCTAssertTrue(manual.isPlaying)
        manual.stopAndUnload()
    }

    func testActivationFailureDoesNotPretendToResume() throws {
        let session = MockPlayerAudioSession()
        let player = PlayerService(audioSession: session)
        let audioURL = try makeSilentAudioURL()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        player.playPreview(guid: "test", title: "Test", audioURL: audioURL.absoluteString, showTitle: "Show")
        player.pause()
        session.activationFails = true
        player.resume()
        XCTAssertFalse(player.isPlaying)
        player.stopAndUnload()
    }

    func testExplicitPauseAndBackgroundPreserveNowPlayingWithoutReactivation() throws {
        let session = MockPlayerAudioSession()
        let player = PlayerService(audioSession: session)
        let audioURL = try makeSilentAudioURL()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        player.playPreview(guid: "paused", title: "Paused episode", audioURL: audioURL.absoluteString, showTitle: "Show")
        player.pause()
        player.persistForBackground()

        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentTitle, "Paused episode")
        XCTAssertEqual(session.activationCount, 1)
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
        XCTAssertEqual(info?[MPMediaItemPropertyTitle] as? String, "Paused episode")
        XCTAssertEqual((info?[MPNowPlayingInfoPropertyPlaybackRate] as? NSNumber)?.doubleValue, 0)
        player.stopAndUnload()
    }

    func testInterruptionDoesNotResumeExplicitlyPausedEpisode() async throws {
        let session = MockPlayerAudioSession()
        let player = PlayerService(audioSession: session)
        let container = try ModelContainerFactory.makeInMemory()
        let audioURL = try makeSilentAudioURL()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        player.configure(context: container.mainContext)
        player.playPreview(guid: "paused", title: "Paused episode", audioURL: audioURL.absoluteString, showTitle: "Show")
        player.pause()
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: session.notificationObject, userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue,
            AVAudioSessionInterruptionReasonKey: AVAudioSession.InterruptionReason.default.rawValue,
        ])
        try await Task.sleep(for: .milliseconds(50))
        postInterruption(.ended, options: .shouldResume, session: session)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(session.activationCount, 1)
        XCTAssertNotNil(MPNowPlayingInfoCenter.default().nowPlayingInfo)
        player.stopAndUnload()
    }

    func testPlaybackStartConfiguresAndActivatesProductionRoutingOptions() {
        let session = MockPlayerAudioSession()
        let player = PlayerService(audioSession: session)

        player.playPreview(
            guid: "preview",
            title: "Preview",
            audioURL: "https://example.com/preview.mp3",
            showTitle: "Show"
        )

        XCTAssertEqual(session.category, .playback)
        XCTAssertEqual(session.mode, .spokenAudio)
        XCTAssertEqual(
            session.options,
            []
        )
        XCTAssertEqual(session.activationCount, 1)
        XCTAssertEqual(session.preferredChannelCounts, [2])
    }

    func testLegacyVoiceEnhanceValueDoesNotChangeBaselineSession() throws {
        let container = try ModelContainerFactory.makeInMemory()
        AppSettingsStore(context: container.mainContext).setBool(
            true,
            for: SettingsKey.voiceEnhanceEnabled
        )
        let session = MockPlayerAudioSession()
        let player = PlayerService(audioSession: session)
        player.configure(context: container.mainContext)

        player.playPreview(
            guid: "preview",
            title: "Preview",
            audioURL: "https://example.com/preview.mp3",
            showTitle: "Show"
        )

        XCTAssertEqual(session.category, .playback)
        XCTAssertEqual(session.mode, .spokenAudio)
        XCTAssertEqual(
            session.options,
            []
        )
        XCTAssertEqual(session.activationCount, 1)
        XCTAssertEqual(session.preferredChannelCounts, [2])
    }

    func testInterruptionPausesThenResumesOnlyWhenSystemAllowsIt() async throws {
        let session = MockPlayerAudioSession()
        let player = PlayerService(audioSession: session)
        let container = try ModelContainerFactory.makeInMemory()
        let audioURL = try makeSilentAudioURL()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        player.configure(context: container.mainContext)
        player.playPreview(
            guid: "preview",
            title: "Preview",
            audioURL: audioURL.absoluteString,
            showTitle: "Show"
        )
        XCTAssertTrue(player.isPlaying)

        postInterruption(.began, session: session)
        try await pollUntil { !player.isPlaying }

        postInterruption(.ended, options: .shouldResume, session: session)
        try await pollUntil { player.isPlaying }
    }

    func testExplicitPauseDuringSiriInterruptionPreventsAutomaticResume() async throws {
        let session = MockPlayerAudioSession()
        let player = PlayerService(audioSession: session)
        let container = try ModelContainerFactory.makeInMemory()
        let audioURL = try makeSilentAudioURL()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        player.configure(context: container.mainContext)
        player.playPreview(
            guid: "preview",
            title: "Preview",
            audioURL: audioURL.absoluteString,
            showTitle: "Show"
        )

        postInterruption(.began, session: session)
        try await pollUntil { !player.isPlaying }

        // Models a pause remote command issued through Siri while its audio
        // session owns the route.
        player.pause()
        postInterruption(.ended, options: .shouldResume, session: session)
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertFalse(player.isPlaying)
    }

    func testRemovingInterruptedQueueEpisodeDoesNotResumeAnotherEpisode() async throws {
        let session = MockPlayerAudioSession()
        let player = PlayerService(audioSession: session)
        let container = try ModelContainerFactory.makeInMemory()
        let context = container.mainContext
        let audioURL = try makeSilentAudioURL()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        let podcast = Podcast(feedURL: "https://example.invalid/interruption", title: "Disposable")
        let loaded = Episode(guid: "loaded", title: "Loaded", audioURL: audioURL.absoluteString)
        let survivor = Episode(guid: "survivor", title: "Survivor", audioURL: audioURL.absoluteString)
        loaded.podcast = podcast
        survivor.podcast = podcast
        context.insert(podcast)
        context.insert(loaded)
        context.insert(survivor)
        try context.save()
        let queue = QueueRepository(context: context)
        queue.add([loaded, survivor])
        player.configure(context: context)
        player.play(loaded)
        XCTAssertTrue(player.hasActivePlaybackRequest)

        postInterruption(.began, session: session)
        try await pollUntil { !player.isPlaying }
        XCTAssertFalse(player.hasActivePlaybackRequest)
        player.removeFromQueue(loaded, context: context, keepDownload: true)
        postInterruption(.ended, options: .shouldResume, session: session)
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(player.nowPlayingEpisodeID, survivor.persistentModelID)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(queue.queue().map(\.persistentModelID), [survivor.persistentModelID])
        player.stopAndUnload()
    }

    func testInterruptionEndWithoutResumeOptionsConsumesPendingResume() async throws {
        let session = MockPlayerAudioSession()
        let player = PlayerService(audioSession: session)
        let container = try ModelContainerFactory.makeInMemory()
        let audioURL = try makeSilentAudioURL()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        player.configure(context: container.mainContext)
        player.playPreview(
            guid: "preview",
            title: "Preview",
            audioURL: audioURL.absoluteString,
            showTitle: "Show"
        )

        postInterruption(.began, session: session)
        try await pollUntil { !player.isPlaying }

        postInterruption(.ended, session: session)
        try await Task.sleep(for: .milliseconds(50))
        postInterruption(.ended, options: .shouldResume, session: session)
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertFalse(player.isPlaying)
    }

    private func postInterruption(
        _ type: AVAudioSession.InterruptionType,
        options: AVAudioSession.InterruptionOptions? = nil,
        session: MockPlayerAudioSession
    ) {
        var userInfo: [AnyHashable: Any] = [
            AVAudioSessionInterruptionTypeKey: type.rawValue,
        ]
        if let options {
            userInfo[AVAudioSessionInterruptionOptionKey] = options.rawValue
        }
        NotificationCenter.default.post(
            name: AVAudioSession.interruptionNotification,
            object: session.notificationObject,
            userInfo: userInfo
        )
    }

    private func pollUntil(
        timeout: Duration = .seconds(2),
        _ condition: @escaping @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition(), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "Timed out waiting for interruption state")
    }

    /// A real local asset keeps AVPlayer alive while interruption behavior is
    /// exercised. A remote example URL can fail before the resume notification
    /// is handled, which turns this into a network-timing test on CI.
    private func makeSilentAudioURL(durationSeconds: UInt32 = 30) throws -> URL {
        let sampleRate: UInt32 = 8_000
        let channelCount: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let bytesPerSample = UInt32(bitsPerSample / 8)
        let dataByteCount = sampleRate * durationSeconds * UInt32(channelCount) * bytesPerSample

        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: "RIFF".utf8)
        append(UInt32(36) + dataByteCount)
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(channelCount)
        append(sampleRate)
        append(sampleRate * UInt32(channelCount) * bytesPerSample)
        append(channelCount * UInt16(bytesPerSample))
        append(bitsPerSample)
        data.append(contentsOf: "data".utf8)
        append(dataByteCount)
        data.append(Data(count: Int(dataByteCount)))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("earshot-player-session-\(UUID().uuidString).wav")
        try data.write(to: url, options: .atomic)
        return url
    }
}

@MainActor
private final class MockPlayerAudioSession: PlayerAudioSession {
    var activationFails = false
    let notificationObject: AnyObject = NSObject()
    private(set) var category: AVAudioSession.Category?
    private(set) var mode: AVAudioSession.Mode?
    private(set) var options: AVAudioSession.CategoryOptions = []
    private(set) var activationCount = 0
    private(set) var preferredChannelCounts: [Int] = []

    func setCategory(
        _ category: AVAudioSession.Category,
        mode: AVAudioSession.Mode,
        options: AVAudioSession.CategoryOptions
    ) throws {
        self.category = category
        self.mode = mode
        self.options = options
    }

    func activate() throws {
        if activationFails { throw NSError(domain: NSOSStatusErrorDomain, code: -50) }
        activationCount += 1
    }

    func setPreferredOutputNumberOfChannels(_ count: Int) throws {
        preferredChannelCounts.append(count)
    }
}
