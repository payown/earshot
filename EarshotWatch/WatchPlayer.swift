import AVFoundation
import Accessibility
import Foundation
import SwiftData
import Observation
import MediaPlayer
import WidgetKit

struct WatchPlaybackRequestGate {
    private(set) var current = UUID()

    mutating func begin(_ request: UUID = UUID()) -> UUID {
        current = request
        return current
    }

    mutating func invalidate() { current = UUID() }
    func owns(_ request: UUID) -> Bool { current == request }
}

struct WatchSeekGate {
    private var pending: UUID?
    var isPending: Bool { pending != nil }
    mutating func begin() -> UUID {
        let id = UUID()
        pending = id
        return id
    }
    mutating func finish(_ id: UUID) -> Bool {
        guard pending == id else { return false }
        pending = nil
        return true
    }
    mutating func invalidate() { pending = nil }
}

enum WatchResumePosition {
    static func select(hasLoadedItem: Bool, cached: Double, persisted: Double) -> Double {
        hasLoadedItem ? cached : persisted
    }
}

enum WatchResumeEpisode {
    static func choose(from episodes: [WatchEpisode], savedIdentity: String?) -> WatchEpisode? {
        if let savedIdentity,
           let saved = episodes.first(where: { $0.identity == savedIdentity && !$0.isPlayed }) {
            return saved
        }
        return episodes.filter { !$0.isPlayed && $0.positionSeconds > 0 }
            .max(by: { $0.updatedAt < $1.updatedAt })
    }
}

enum WatchQueueAutoAdvance {
    static func next(in queue: [WatchEpisode], after identity: String) -> WatchEpisode? {
        queue.first { $0.identity != identity && !$0.isPlayed }
    }
}

enum WatchPlaybackSource {
    static func choose(local: URL?, remoteAddress: String) -> URL? {
        if let local, FileManager.default.fileExists(atPath: local.path) { return local }
        guard let remote = URL(string: remoteAddress),
              ["https", "http"].contains(remote.scheme?.lowercased() ?? "") else { return nil }
        return remote
    }

    static func needsReplacement(currentURL: URL?, chosenURL: URL,
                                 currentIdentity: String?, chosenIdentity: String) -> Bool {
        currentURL != chosenURL || currentIdentity != chosenIdentity
    }
}

@MainActor
@Observable
final class WatchPlayer {
    private let player = AVPlayer()
    private var observer: Any?
    private var lastSavedSecond = -1
    private var sleepTask: Task<Void, Never>?
    private var sleepDeadline: Date?
    private var notificationTokens: [NSObjectProtocol] = []
    private var playbackRequests = WatchPlaybackRequestGate()
    private var seekGate = WatchSeekGate()
    // A replacement item reports provisional zero until its resume seek lands.
    // Pausing invalidates the seek, so the next play must retry it.
    private var needsInitialSeek = false
    private let library: WatchLibrary
    #if DEBUG
    var simulatedSeek: ((Double) -> Void)?
    #endif
    var onConfirmedPlayback: (() -> Void)?

    private(set) var episode: WatchEpisode?
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var positionSeconds: Double = 0
    private(set) var durationSeconds: Double = 0
    private(set) var rate: Float = 1
    private(set) var status = "Not playing"
    private(set) var sleepDescription = "Sleep timer off"
    private(set) var routeDescription = "Route unavailable"
    private(set) var chapters: [Chapter] = []

    var hasLoadedItem: Bool {
        #if DEBUG
        if simulatedSeek != nil, episode != nil { return true }
        #endif
        return player.currentItem != nil
    }
    var currentChapterIndex: Int? { chapters.activeChapterIndex(at: positionSeconds) }

    #if DEBUG
    /// Deterministic presentation fixture for Watch UI automation; it never starts audio.
    func loadUITestEpisode() {
        episode = WatchEpisode(feedURL: "https://example.com/feed", guid: "watch-ui-test",
                               title: "Sample episode", podcastTitle: "Sample podcast",
                               audioURL: "https://example.com/sample.mp3")
        positionSeconds = 125
        durationSeconds = 600
        status = "Ready to continue on Apple Watch"
        chapters = [Chapter(index: 0, startTime: 0, title: "Introduction"),
                    Chapter(index: 1, startTime: 120, title: "Interview")]
    }
    #endif

    init(library: WatchLibrary) {
        self.library = library
        let savedRate = UserDefaults.standard.float(forKey: "watchPlaybackRate")
        if (0.5...3).contains(savedRate) { rate = savedRate }
        if let resumable = WatchResumeEpisode.choose(
            from: library.episodes,
            savedIdentity: UserDefaults.standard.string(forKey: "watchCurrentEpisodeIdentity")) {
            episode = resumable
            positionSeconds = resumable.positionSeconds
            durationSeconds = Double(resumable.durationSeconds ?? 0)
            status = "Ready to continue on Apple Watch"
            WatchWidgetSnapshot.save(title: resumable.title, playing: false)
        } else {
            WatchWidgetSnapshot.save(title: nil, playing: false)
        }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 1), queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in self?.timeDidChange(time.seconds) }
        }
        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor [weak self] in self?.handleInterruption(raw) }
        })
        notificationTokens.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in self?.handleRouteChange(raw) }
        })
        notificationTokens.append(center.addObserver(forName: .AVPlayerItemPlaybackStalled, object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor [weak self] in
                guard let self, item === self.player.currentItem else { return }
                self.isBuffering = true
                self.status = "Playback is buffering. Check the watch connection if it does not resume."
            }
        })
        notificationTokens.append(center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor [weak self] in
                guard let self, item === self.player.currentItem else { return }
                self.pause(announce: false)
                self.status = "Episode playback failed. Try again or download this episode."
                AccessibilityNotification.Announcement(self.status).post()
            }
        })
        configureRemoteCommands()
        updateRoute()
        if let deadline = UserDefaults.standard.object(forKey: "watchSleepDeadline") as? Date,
           deadline > .now {
            installSleepTimer(until: deadline)
        } else {
            UserDefaults.standard.removeObject(forKey: "watchSleepDeadline")
        }
    }

    func play(_ item: WatchEpisode, at requestedPosition: Double? = nil,
              announce: Bool = true, requestID: UUID = UUID(), preciseStart: Bool = false) async {
        let local = item.downloadFilename.map { WatchDownloadManager.destination(for: $0) }
        guard let url = WatchPlaybackSource.choose(local: local, remoteAddress: item.audioURL) else {
            status = "This episode has no playable audio address"
            if announce { AccessibilityNotification.Announcement(status).post() }
            return
        }
        let request = playbackRequests.begin(requestID)
        seekGate.invalidate()
        isBuffering = true
        status = "Starting playback on Apple Watch"
        do {
            #if DEBUG
            let simulate = simulatedSeek != nil
            #else
            let simulate = false
            #endif
            if !simulate {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
                try await session.activate()
            }
            guard playbackRequests.owns(request) else { return }
            updateRoute()
            let currentURL = (player.currentItem?.asset as? AVURLAsset)?.url
            let changedEpisode = WatchPlaybackSource.needsReplacement(
                currentURL: currentURL, chosenURL: url,
                currentIdentity: episode?.identity, chosenIdentity: item.identity)
            if changedEpisode {
                if !simulate { player.replaceCurrentItem(with: AVPlayerItem(url: url)) }
                episode = item
                needsInitialSeek = true
                positionSeconds = item.positionSeconds
                durationSeconds = 0
                lastSavedSecond = -1
                chapters = ChapterParser.parseDescriptionChapters(item.summary)
                Task { @MainActor [weak self] in await self?.loadChapters(for: item) }
            }
            let resume = max(0, requestedPosition ?? item.positionSeconds)
            if needsInitialSeek || abs(positionSeconds - resume) > 2 {
                let target = CMTime(seconds: resume, preferredTimescale: 600)
                let seekID = seekGate.begin()
                #if DEBUG
                if let simulatedSeek { simulatedSeek(resume); return }
                #endif
                let completed: Bool
                if preciseStart {
                    completed = await player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                } else {
                    completed = await player.seek(to: target)
                }
                guard playbackRequests.owns(request), seekGate.finish(seekID) else { return }
                if completed { needsInitialSeek = false }
                if preciseStart && !completed {
                    isPlaying = false
                    isBuffering = false
                    status = "Apple Watch could not reach the handoff position. iPhone continues."
                    return
                }
            }
            player.defaultRate = rate
            player.play()
            player.rate = rate
            isBuffering = true
            status = "Starting playback on Apple Watch"
            for _ in 0..<20 where player.timeControlStatus != .playing {
                try await Task.sleep(for: .milliseconds(500))
                guard playbackRequests.owns(request) else { return }
            }
            guard player.timeControlStatus == .playing else {
                player.pause()
                isPlaying = false
                isBuffering = false
                status = "Apple Watch could not start audio. Check the playback route or network."
                if announce { AccessibilityNotification.Announcement(status).post() }
                return
            }
            needsInitialSeek = false
            isPlaying = true
            isBuffering = false
            UserDefaults.standard.set(item.identity, forKey: "watchCurrentEpisodeIdentity")
            onConfirmedPlayback?()
            setRemotePlaybackEnabled(true)
            let actualPosition = player.currentTime().seconds
            positionSeconds = actualPosition.isFinite && actualPosition >= 0 ? actualPosition : resume
            savePosition()
            status = "Playing on Apple Watch"
            if announce { AccessibilityNotification.Announcement(status).post() }
            publishNowPlaying()
            WatchWidgetSnapshot.save(title: item.title, playing: true)
        } catch {
            guard playbackRequests.owns(request) else { return }
            isPlaying = false
            isBuffering = false
            status = "Could not start watch playback: \(error.localizedDescription)"
            if announce { AccessibilityNotification.Announcement(status).post() }
            AppLog.player.error("Watch playback failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func pause(announce: Bool = true) {
        playbackRequests.invalidate()
        seekGate.invalidate()
        player.pause()
        isPlaying = false
        isBuffering = false
        status = "Paused on Apple Watch"
        if announce { AccessibilityNotification.Announcement(status).post() }
        savePosition()
        publishNowPlaying()
        WatchWidgetSnapshot.save(title: episode?.title, playing: false)
    }

    func alignToPausedSource(_ seconds: Double, expectedIdentity: String) async -> Bool {
        guard seconds.isFinite, seconds >= 0, isPlaying, episode?.identity == expectedIdentity else { return false }
        let request = playbackRequests.current
        let seekID = seekGate.begin()
        let aligned = await player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                                        toleranceBefore: .zero, toleranceAfter: .zero)
        guard seekGate.finish(seekID) else { return false }
        guard aligned, playbackRequests.owns(request),
              episode?.identity == expectedIdentity else { return false }
        let actual = player.currentTime().seconds
        guard actual.isFinite, abs(actual - seconds) <= 2 else { return false }
        positionSeconds = actual
        savePosition()
        publishNowPlaying()
        return true
    }

    func ownsPlaybackRequest(_ request: UUID) -> Bool { playbackRequests.owns(request) }
    var currentPlaybackRequest: UUID { playbackRequests.current }

    func toggle() async {
        if isPlaying || isBuffering { pause() }
        else if let episode {
            await play(episode, at: WatchResumePosition.select(
                hasLoadedItem: hasLoadedItem && !needsInitialSeek, cached: positionSeconds, persisted: episode.positionSeconds))
        }
    }

    func seek(to seconds: Double) async {
        let upper = durationSeconds > 0 ? durationSeconds : Double.greatestFiniteMagnitude
        let target = min(max(0, seconds), upper)
        let request = playbackRequests.current
        let seekID = seekGate.begin()
        #if DEBUG
        if let simulatedSeek {
            simulatedSeek(target)
            finishSeek(request, seekID, true, target)
            return
        }
        #endif
        let completed = await player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        finishSeek(request, seekID, completed, target)
    }

    private func finishSeek(_ request: UUID, _ seekID: UUID, _ completed: Bool, _ target: Double) {
        guard seekGate.finish(seekID) else { return }
        guard completed, playbackRequests.owns(request) else { return }
        needsInitialSeek = false
        let actual = player.currentTime().seconds
        positionSeconds = actual.isFinite && actual >= 0 ? actual : target
        savePosition()
        publishNowPlaying()
    }

    func skipBackward() async { await seek(to: positionSeconds - Double(library.skipBackward)) }
    func skipForward() async { await seek(to: positionSeconds + Double(library.skipForward)) }

    func setRate(_ newRate: Float, announce: Bool = true, persist: Bool = true) {
        rate = min(3, max(0.5, newRate))
        if persist { UserDefaults.standard.set(rate, forKey: "watchPlaybackRate") }
        if isPlaying { player.rate = rate }
        publishNowPlaying()
        if announce { AccessibilityNotification.Announcement("Speed set to \(rate.formatted()) times").post() }
    }

    func nextChapter() async {
        let next = (currentChapterIndex ?? -1) + 1
        if chapters.indices.contains(next) { await seek(to: chapters[next].startTime) }
    }

    func previousChapter() async {
        guard !chapters.isEmpty else { return }
        let current = currentChapterIndex ?? 0
        let within = positionSeconds - chapters[current].startTime
        if let index = ChapterNavLogic.previousIndex(currentIndex: current, count: chapters.count, positionWithinChapter: within) {
            await seek(to: chapters[index].startTime)
        }
    }

    private func loadChapters(for item: WatchEpisode) async {
        guard let address = item.chapterURL, let url = URL(string: address), url.scheme == "https" else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard data.count <= 2_000_000, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let parsed = ChapterParser.parsePodcastIndexJSON(data)
            if episode?.identity == item.identity, !parsed.isEmpty { chapters = parsed }
        } catch { AppLog.player.info("Watch chapter metadata unavailable") }
    }

    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        guard let minutes else {
            sleepDeadline = nil
            UserDefaults.standard.removeObject(forKey: "watchSleepDeadline")
            sleepDescription = "Sleep timer off"
            AccessibilityNotification.Announcement(sleepDescription).post()
            return
        }
        let deadline = Date.now.addingTimeInterval(Double(minutes * 60))
        UserDefaults.standard.set(deadline, forKey: "watchSleepDeadline")
        installSleepTimer(until: deadline)
        AccessibilityNotification.Announcement("Sleep timer set for \(minutes) minutes").post()
    }

    private func installSleepTimer(until deadline: Date) {
        sleepDeadline = deadline
        sleepTask?.cancel()
        sleepDescription = "Sleep timer on, \(max(1, Int(ceil(deadline.timeIntervalSinceNow / 60)))) minutes remaining"
        sleepTask = Task { @MainActor [weak self] in
            var lastAnnounced = Int(ceil(deadline.timeIntervalSinceNow / 60))
            while !Task.isCancelled {
                let remaining = deadline.timeIntervalSinceNow
                if remaining <= 0 {
                    self?.pause(announce: false)
                    self?.sleepDescription = "Sleep timer finished"
                    self?.sleepDeadline = nil
                    UserDefaults.standard.removeObject(forKey: "watchSleepDeadline")
                    AccessibilityNotification.Announcement("Sleep timer finished").post()
                    return
                }
                let minutes = max(1, Int(ceil(remaining / 60)))
                self?.sleepDescription = "Sleep timer on, \(minutes) minutes remaining"
                if minutes % 5 == 0, minutes != lastAnnounced {
                    AccessibilityNotification.Announcement("Sleep timer: \(minutes) minutes remaining").post()
                    lastAnnounced = minutes
                }
                try? await Task.sleep(for: .seconds(min(60, remaining)))
            }
        }
    }

    private func timeDidChange(_ seconds: Double) {
        guard !needsInitialSeek, !seekGate.isPending, seconds.isFinite, seconds >= 0 else { return }
        positionSeconds = seconds
        let duration = player.currentItem?.duration.seconds ?? 0
        if duration.isFinite, duration > 0 { durationSeconds = duration }
        isBuffering = isPlaying && player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        let currentSecond = Int(seconds)
        if currentSecond / 15 != lastSavedSecond / 15, currentSecond > 0 {
            lastSavedSecond = currentSecond
            savePosition()
        }
        if durationSeconds > 0, seconds >= durationSeconds - 1, isPlaying {
            playbackRequests.invalidate()
            let completionRequest = playbackRequests.current
            isPlaying = false
            // Select before the completion mutation; retained Played rows are
            // visible in Queue but are never automatic playback candidates.
            let next = episode.flatMap { WatchQueueAutoAdvance.next(in: library.queue, after: $0.identity) }
            if let episode { library.finishPlayback(episode, at: seconds) }
            status = "Episode finished"
            publishNowPlaying()
            WatchWidgetSnapshot.save(title: episode?.title, playing: false)
            if let next {
                Task { @MainActor [weak self] in
                    guard let self, self.playbackRequests.owns(completionRequest) else { return }
                    await self.play(next)
                }
            }
        }
    }

    private func savePosition() {
        guard !needsInitialSeek else { return }
        // Check before staging. An earlier failed or structural mutation
        // still needs the normal three collection reads on a successful retry.
        let positionOnly = episode != nil && !library.context.hasChanges
        let previous = episode?.positionSeconds
        episode?.positionSeconds = positionSeconds
        episode?.updatedAt = .now
        if let episode { library.stageListeningPosition(episode, previousPosition: previous) }
        library.persist(positionOnly: positionOnly)
    }

    func saveForLifecycle() { if isPlaying { savePosition() } }

    private func handleInterruption(_ raw: UInt?) {
        guard let raw,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            pause(announce: false)
            status = "Playback interrupted"
            AccessibilityNotification.Announcement(status).post()
        }
        else { status = "Interruption ended. Resume playback when ready." }
    }

    private func handleRouteChange(_ raw: UInt?) {
        updateRoute()
        guard let raw,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        if reason == .oldDeviceUnavailable {
            pause(announce: false)
            status = "Headphones disconnected. Playback paused."
            AccessibilityNotification.Announcement(status).post()
        }
    }

    private func updateRoute() {
        let names = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portName)
        routeDescription = names.isEmpty ? "No audio output selected" : names.joined(separator: ", ")
    }

    private func publishNowPlaying() {
        guard let episode else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: episode.title,
            MPMediaItemPropertyArtist: episode.podcastTitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: positionSeconds,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? rate : 0
        ]
        if durationSeconds > 0 { info[MPMediaItemPropertyPlaybackDuration] = durationSeconds }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// A confirmed transfer gives the phone the system media surface. Ordinary
    /// Watch pause leaves it intact so remote Play and Magic Tap can resume.
    func relinquishRemotePlayback() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        setRemotePlaybackEnabled(false)
    }

    private func setRemotePlaybackEnabled(_ enabled: Bool) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = enabled
        center.pauseCommand.isEnabled = enabled
        center.togglePlayPauseCommand.isEnabled = enabled
        center.skipForwardCommand.isEnabled = enabled
        center.skipBackwardCommand.isEnabled = enabled
        center.changePlaybackPositionCommand.isEnabled = enabled
    }

    func resumeFromRemoteCommand(_ episode: WatchEpisode) async {
        let resume = needsInitialSeek ? episode.positionSeconds : positionSeconds
        if let runtime = WatchRuntimeRegistry.runtime, runtime.player === self {
            await runtime.playOnWatch(episode, at: resume)
        } else {
            await play(episode, at: resume)
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard self != nil else { return .commandFailed }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let runtime = WatchRuntimeRegistry.runtime, runtime.player === self {
                    await runtime.toggleWatch()
                } else { await self.toggle() }
            }
            return .success
        }
        center.playCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            Task { @MainActor [weak self] in
                guard let self, let episode = self.episode else { return }
                await self.resumeFromRemoteCommand(episode)
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.pause() }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: library.skipForward)]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in await self?.skipForward() }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: library.skipBackward)]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in await self?.skipBackward() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor [weak self] in await self?.seek(to: position) }
            return .success
        }
    }
}
