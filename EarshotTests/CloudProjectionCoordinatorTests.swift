import SQLite3
import SwiftData
import Synchronization
import XCTest
@testable import Earshot

private actor QueueApplicationRaceGate {
    private var isPaused = false
    private var isFinished = false
    private var pauseWaiters: [CheckedContinuation<Bool, Never>] = []
    private var resumeWaiter: CheckedContinuation<Void, Never>?

    func pause() async {
        guard !isFinished else { return }
        isPaused = true
        let waiters = pauseWaiters
        pauseWaiters.removeAll()
        for waiter in waiters { waiter.resume(returning: true) }
        await withCheckedContinuation { resumeWaiter = $0 }
    }

    func waitUntilPaused() async -> Bool {
        if isPaused { return true }
        if isFinished { return false }
        return await withCheckedContinuation { pauseWaiters.append($0) }
    }

    func resume() {
        isPaused = false
        resumeWaiter?.resume()
        resumeWaiter = nil
    }

    func finish() {
        isFinished = true
        isPaused = false
        let waiters = pauseWaiters
        pauseWaiters.removeAll()
        for waiter in waiters { waiter.resume(returning: false) }
        resumeWaiter?.resume()
        resumeWaiter = nil
    }
}

private actor ProjectionRefreshFeed: FeedFetching {
    let parsed: ParsedFeed

    init(_ parsed: ParsedFeed) { self.parsed = parsed }

    func fetch(_ urlString: String) async throws -> ParsedFeed { parsed }
}

private actor ConditionalProjectionRefreshFeed: FeedFetching {
    let parsed: ParsedFeed
    private var requests: [Bool] = []

    init(_ parsed: ParsedFeed) { self.parsed = parsed }

    func fetch(_ urlString: String) async throws -> ParsedFeed { parsed }

    func refresh(_ request: FeedRefreshRequest) async throws -> FeedRefreshFetchResult {
        requests.append(request.validators != nil)
        if request.validators != nil { return .notModified(validators: request.validators) }
        return .modified(parsed, validators: nil)
    }

    func receivedConditionalRequest() -> Bool { requests.contains(true) }
    func requestCount() -> Int { requests.count }
}

@MainActor
final class CloudProjectionCoordinatorTests: XCTestCase {
    func testProjectionOriginMarkerDistinguishesSelfGeneratedUIEvents() {
        let external = Notification(name: .earshotInboxDidChange)
        XCTAssertFalse(CloudProjectionCoordinator.isProjectionOriginated(external))

        let projected = Notification(
            name: .earshotInboxDidChange,
            userInfo: [CloudProjectionCoordinator.notificationOriginKey: true]
        )
        XCTAssertTrue(CloudProjectionCoordinator.isProjectionOriginated(projected))
    }

    func testBackgroundConstructionKeepsProjectionWorkFromBlockingMainActor() async throws {
        let app = try makeApplicationContainer()
        for index in 0..<2_000 {
            app.mainContext.insert(Podcast(
                feedURL: "https://background.example/\(index)",
                title: "Podcast \(index)"
            ))
        }
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection
        )
        let executorRunsOnMainThread = await coordinator.executorRunsOnMainThreadForTesting()
        XCTAssertFalse(
            executorRunsOnMainThread,
            "Cloud projection store work must never borrow VoiceOver's main thread"
        )

        let heartbeatState = Mutex((isFinished: false, count: 0))
        let heartbeat = Task { @MainActor in
            while heartbeatState.withLock({ state in
                guard !state.isFinished else { return false }
                state.count += 1
                return true
            }) {
                await Task.yield()
            }
        }
        await Task.yield()
        let countBeforeReconciliation = heartbeatState.withLock { $0.count }
        try await coordinator.reconcile()
        let countAfterReconciliation = heartbeatState.withLock { $0.count }
        heartbeatState.withLock { $0.isFinished = true }
        await heartbeat.value

        XCTAssertGreaterThan(countAfterReconciliation, countBeforeReconciliation)
    }

    /// Reproduces the build-204 failure shape: a cold catalog with 99 current
    /// subscriptions, 948 remote deletion tombstones left by Delete Everywhere,
    /// and one unusually large Podcast-to-Episodes relationship.
    /// This is opt-in because constructing 54,000 persisted Episodes is too
    /// expensive for every unit-test run; it is mandatory for release candidates.
    func testLargeMigratedLibraryFirstProjectionAndFolderReadStayBelowWatchdog() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RUN_CLOUD_PROJECTION_SCALE"] != nil,
            "Set TEST_RUNNER_RUN_CLOUD_PROJECTION_SCALE=1 for the build-202 watchdog regression."
        )
        let root = FileManager.default.temporaryDirectory
            .appending(path: "cloud-watchdog-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let applicationURL = root.appending(path: "application.store")
        let localURL = root.appending(path: "local.store")
        let projectionURL = root.appending(path: "projection.store")
        let feedCount = 99
        let tombstoneCount = 948
        let largeFeedEpisodeCount = 12_000
        let ordinaryFeedEpisodeCount = 428

        do {
            let app = try makeOnDiskApplicationContainer(
                applicationURL: applicationURL,
                localURL: localURL
            )
            let context = app.mainContext
            let parent = PodcastFolder(name: "Imported", createdAt: Date(timeIntervalSince1970: 1))
            let child = PodcastFolder(name: "Large OPML", createdAt: Date(timeIntervalSince1970: 2))
            child.parent = parent
            context.insert(parent)
            context.insert(child)
            for feedIndex in 0..<feedCount {
                let podcast = Podcast(
                    feedURL: "https://scale.example/\(feedIndex)/feed",
                    title: String(format: "Show %03d", feedIndex)
                )
                context.insert(podcast)
                context.insert(FolderMembership(
                    folder: child,
                    podcast: podcast,
                    sortOrder: feedIndex
                ))
                let episodeCount = feedIndex == 0
                    ? largeFeedEpisodeCount : ordinaryFeedEpisodeCount
                for episodeIndex in 0..<episodeCount {
                    let episode = Episode(
                        guid: "\(feedIndex)-\(episodeIndex)",
                        title: "Episode \(episodeIndex)",
                        audioURL: "https://scale.example/\(feedIndex)/\(episodeIndex).mp3"
                    )
                    if feedIndex == 0, episodeIndex == 0 {
                        episode.positionSeconds = 120
                    }
                    episode.podcast = podcast
                    context.insert(episode)
                }
                if feedIndex.isMultiple(of: 5) { try context.save() }
            }
            try context.save()
        }

        let app = try makeOnDiskApplicationContainer(
            applicationURL: applicationURL,
            localURL: localURL
        )
        let projection = try makeOnDiskProjectionContainer(at: projectionURL)
        for feedIndex in 0..<feedCount {
            let row = CloudPodcastProjection()
            row.feedURL = "https://scale.example/\(feedIndex)/feed"
            row.title = String(format: "Show %03d", feedIndex)
            projection.mainContext.insert(row)
        }
        for index in 0..<tombstoneCount {
            let row = CloudPodcastProjection()
            row.feedURL = "https://deleted.example/\(index)/feed"
            row.title = "Deleted Show \(index)"
            row.deletedAt = Date(timeIntervalSince1970: 10)
            projection.mainContext.insert(row)
        }
        try projection.mainContext.save()

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "scale-phone"
        )
        let firstStarted = ContinuousClock.now
        try await coordinator.reconcile()
        let firstSeconds = secondsSince(firstStarted)
        let secondStarted = ContinuousClock.now
        try await coordinator.reconcile()
        let secondSeconds = secondsSince(secondStarted)
        let folders = try app.mainContext.fetch(FetchDescriptor<PodcastFolder>())
        let parent = try XCTUnwrap(folders.first { $0.name == "Imported" })
        let subscriptions = FolderRepository(context: app.mainContext)
            .subtreeSubscriptions(of: parent)
        let expectedEpisodeCount = largeFeedEpisodeCount
            + (feedCount - 1) * ordinaryFeedEpisodeCount

        XCTAssertEqual(subscriptions.count, feedCount)
        XCTAssertEqual(
            try app.mainContext.fetchCount(FetchDescriptor<Episode>()),
            expectedEpisodeCount
        )
        XCTAssertEqual(
            try projection.mainContext.fetchCount(FetchDescriptor<CloudPodcastProjection>()),
            feedCount + tombstoneCount
        )
        XCTAssertLessThan(
            firstSeconds,
            5,
            "First tombstone reconciliation consumed half the iOS scene watchdog budget"
        )
        XCTAssertLessThan(
            secondSeconds,
            5,
            "Repeated tombstone reconciliation consumed half the iOS scene watchdog budget"
        )
        print(String(format:
            "CLOUDWATCHDOG|feeds|%d|tombstones|%d|episodes|%d|firstSeconds|%.3f|secondSeconds|%.3f",
            feedCount, tombstoneCount, expectedEpisodeCount, firstSeconds, secondSeconds
        ))
    }

    private func secondsSince(_ start: ContinuousClock.Instant) -> Double {
        let components = (ContinuousClock.now - start).components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    func testDevelopmentSeedMarkersBracketDurableProjectionWithAllEntityCounts() async throws {
        let app = try makeApplicationContainer()
        app.mainContext.insert(Podcast(feedURL: "https://example.com/feed", title: "Show"))
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let markers = Mutex<[CompactProjectionSeedMarker]>([])
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone",
            seedInstrumentationEnabled: { true },
            seedMarkerRecorder: { marker in markers.withLock { $0.append(marker) } }
        )

        try await coordinator.start()

        let recordedMarkers = markers.withLock { $0 }
        XCTAssertEqual(recordedMarkers.count, 2)
        guard case .start(let startRunID) = recordedMarkers[0],
              case .complete(let completeRunID, let duration, let counts) = recordedMarkers[1]
        else {
            return XCTFail("Expected one start marker followed by one completion marker")
        }
        XCTAssertEqual(startRunID, completeRunID)
        XCTAssertGreaterThanOrEqual(duration, 0)
        XCTAssertEqual(
            counts,
            CompactProjectionSeedCounts(
                podcasts: 1,
                episodeStates: 0,
                queueItems: 0,
                settings: 0,
                bookmarks: 0,
                listeningSessions: 0,
                folders: 0
            )
        )
        XCTAssertEqual(
            try projection.mainContext.fetchCount(FetchDescriptor<CloudPodcastProjection>()),
            counts.podcasts
        )
    }

    func testSyncDisabledStartCreatesNoSeedMarker() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let markers = Mutex<[CompactProjectionSeedMarker]>([])
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            seedInstrumentationEnabled: { false },
            seedMarkerRecorder: { marker in markers.withLock { $0.append(marker) } }
        )

        try await coordinator.start()

        XCTAssertTrue(markers.withLock { $0.isEmpty })
    }

    func testStartObservesLocalChangesAndStopFullyDetaches() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let center = NotificationCenter()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: center,
            deviceID: "phone"
        )
        try await coordinator.start()
        app.mainContext.insert(Podcast(
            feedURL: "https://example.com/first",
            title: "First"
        ))
        try app.mainContext.save()
        center.post(name: .earshotSubscriptionsDidChange, object: nil)
        try await waitForProjectionPodcastCount(1, in: projection)
        projection.mainContext.rollback()
        XCTAssertEqual(
            try projection.mainContext.fetchCount(FetchDescriptor<CloudPodcastProjection>()),
            1
        )

        await coordinator.stop()
        app.mainContext.insert(Podcast(
            feedURL: "https://example.com/second",
            title: "Second"
        ))
        try app.mainContext.save()
        center.post(name: .earshotSubscriptionsDidChange, object: nil)
        XCTAssertEqual(
            try projection.mainContext.fetchCount(FetchDescriptor<CloudPodcastProjection>()),
            1,
            "a stopped coordinator must not retain a persistence observer"
        )
    }

    func testStopClosesReconciliationAdmissionAndJoinsScheduledWork() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let center = NotificationCenter()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: center
        )
        try await coordinator.start(performInitialReconciliation: false)
        let checkpointCalls = Mutex(0)
        let cancelledCheckpoints = Mutex(0)
        await coordinator.setScheduledReconciliationCheckpointForTesting {
            checkpointCalls.withLock { $0 += 1 }
            do {
                try await Task.sleep(for: .seconds(30))
            } catch {
                cancelledCheckpoints.withLock { $0 += 1 }
            }
        }

        await coordinator.scheduleInitialReconciliationInBackground()
        // The scheduled task has background priority and may not start within
        // one second on a loaded CI simulator. Wait for admission before
        // testing that stop cancels and joins the already-running work.
        for _ in 0..<400 where checkpointCalls.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(checkpointCalls.withLock { $0 }, 1)

        // Race another cold-launch request against stop's suspended join. It
        // either coalesces into the running task or arrives after the gate has
        // closed; in both orders it must not start work after stop returns.
        let lateSchedule = Task {
            await coordinator.scheduleInitialReconciliationInBackground()
        }
        let stop = Task { await coordinator.stop() }
        await stop.value
        await lateSchedule.value
        await coordinator.scheduleInitialReconciliationInBackground()
        center.post(name: .earshotCloudKitImportDidFinish, object: nil)

        XCTAssertEqual(cancelledCheckpoints.withLock { $0 }, 1)
        do {
            try await coordinator.publishLocalSubscriptionGraphChange(feedURL: nil)
            XCTFail("Stopped coordinators must reject projection writers")
        } catch CloudProjectionCoordinator.ResetProjectionError.coordinatorStopped {
            // Expected: ordinary writers have no admission after stop.
        } catch {
            XCTFail("Unexpected stop error: \(error)")
        }
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(checkpointCalls.withLock { $0 }, 1)
        XCTAssertEqual(
            try projection.mainContext.fetchCount(FetchDescriptor<CloudPodcastProjection>()),
            0
        )
    }

    func testStopWaitsForAlreadyAdmittedDirectReconciliation() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection
        )
        let gate = QueueApplicationRaceGate()
        await coordinator.setDirectReconciliationCheckpointForTesting {
            await gate.pause()
        }

        let reconciliation = Task { try await coordinator.reconcile() }
        let reconciliationIsPaused = await gate.waitUntilPaused()
        XCTAssertTrue(reconciliationIsPaused)
        let stopReturned = Mutex(false)
        let stop = Task {
            await coordinator.stop()
            stopReturned.withLock { $0 = true }
        }
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertFalse(stopReturned.withLock { $0 })

        await gate.resume()
        try await reconciliation.value
        await stop.value

        XCTAssertTrue(stopReturned.withLock { $0 })
        XCTAssertEqual(
            try projection.mainContext.fetchCount(FetchDescriptor<CloudPodcastProjection>()),
            0,
            "stop must wait for admitted reconciliation and prevent post-stop projection writes"
        )
    }

    func testTargetedSubscriptionNotificationUpdatesOnlyNamedPodcast() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let center = NotificationCenter()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: center,
            deviceID: "phone"
        )
        try await coordinator.start(performInitialReconciliation: false)
        let first = Podcast(feedURL: "https://example.com/first", title: "First")
        let second = Podcast(feedURL: "https://example.com/second", title: "Second")
        app.mainContext.insert(first)
        app.mainContext.insert(second)
        try app.mainContext.save()
        // Seed synchronously so no earlier graph reconciliation is still in flight.
        try await coordinator.publishLocalSubscriptionGraphChange(feedURL: nil)

        first.speedOverride = 1.5
        second.speedOverride = 1.75
        try app.mainContext.save()
        try PodcastSettingsPersistence.save(first, in: app.mainContext, center: center)
        try await waitForProjectedSpeed(1.5, feedURL: first.feedURL, in: projection)
        projection.mainContext.rollback()

        let rows = try projection.mainContext.fetch(
            FetchDescriptor<CloudPodcastProjection>()
        )
        let values = Dictionary(uniqueKeysWithValues: rows.map { ($0.feedURL, $0.speedOverride) })
        XCTAssertEqual(values[first.feedURL]!, 1.5)
        XCTAssertNil(values[second.feedURL]!)
        await coordinator.stop()
    }

    func testPlayerSpeedProjectsWithoutSchedulingCatalogWork() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, center: .default, deviceID: "phone"
        )
        let context = app.mainContext
        let show = Podcast(feedURL: "https://example.invalid/speed", title: "Speed")
        let episode = Episode(guid: "one", title: "One", audioURL: "https://example.invalid/one.mp3")
        context.insert(show)
        episode.podcast = show
        context.insert(episode)
        try context.save()
        let player = PlayerService()
        player.configure(context: context)
        player.load(episode)
        defer { player.stopAndUnload() }
        try await coordinator.start(performInitialReconciliation: false)
        defer { Task { await coordinator.stop() } }
        try await coordinator.publishLocalSubscriptionGraphChange(feedURL: nil)
        let starts = Mutex(0)
        await coordinator.setScheduledReconciliationCheckpointForTesting {
            starts.withLock { $0 += 1 }
        }

        player.setPodcastSpeedOverride(1.5, announce: false)
        try await waitForProjectedSpeed(1.5, feedURL: show.feedURL, in: projection)
        player.clearPodcastSpeedOverride()
        try await waitForProjectedSpeed(nil, feedURL: show.feedURL, in: projection)
        player.setPodcastSpeedOverride(1.75, announce: false)
        try await waitForProjectedSpeed(1.75, feedURL: show.feedURL, in: projection)
        player.setGlobalSpeed(1.25, announce: false)
        try await waitForProjectedSpeed(nil, feedURL: show.feedURL, in: projection)
        XCTAssertEqual(starts.withLock { $0 }, 0)

        // A real subscription graph change still needs the full pass.
        context.insert(Podcast(feedURL: "https://example.invalid/new", title: "New"))
        try context.save()
        NotificationCenter.default.post(name: .earshotSubscriptionsDidChange, object: nil)
        for _ in 0..<100 where starts.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(starts.withLock { $0 }, 1)
        await coordinator.stop()
    }

    func testInboxExclusionRoutesPublishOneFeedWithoutCatalogReconciliation() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let center = NotificationCenter.default
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, center: center, deviceID: "phone"
        )
        defer { Task { await coordinator.stop() } }
        try await coordinator.start(performInitialReconciliation: false)
        let first = Podcast(feedURL: "https://fixture.test/exclusion-first", title: "First")
        let second = Podcast(feedURL: "https://fixture.test/exclusion-second", title: "Second")
        app.mainContext.insert(first)
        app.mainContext.insert(second)
        try app.mainContext.save()
        try await coordinator.publishLocalSubscriptionGraphChange(feedURL: nil)
        let catalogEvents = Mutex(0)
        let reconciles = Mutex(0)
        await coordinator.setCatalogNotificationCheckpointForTesting {
            catalogEvents.withLock { $0 += 1 }
        }
        await coordinator.setScheduledReconciliationCheckpointForTesting {
            reconciles.withLock { $0 += 1 }
        }

        func waitForExclusion(_ expected: Bool) async throws {
            let feedURL = first.feedURL
            for _ in 0..<100 {
                let read = ModelContext(projection)
                let row = try read.fetch(FetchDescriptor<CloudPodcastProjection>(
                    predicate: #Predicate { $0.feedURL == feedURL }
                )).first
                if row?.inboxExcluded == expected { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTFail("Cloud projection didn't receive saved exclusion \(expected)")
        }

        // A broad export would leak this unrelated saved scalar change.
        second.speedOverride = 1.75
        try app.mainContext.save()
        let action = buildPodcastActions(
            podcast: first, order: [.toggleInboxExclude], context: app.mainContext,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        try XCTUnwrap(action.first).run()
        try await waitForExclusion(true)
        try PodcastSettingsPersistence.setInboxExcluded(false, for: first, in: app.mainContext)
        try await waitForExclusion(false)
        let rows = try ModelContext(projection).fetch(FetchDescriptor<CloudPodcastProjection>())
        XCTAssertNil(rows.first { $0.feedURL == second.feedURL }?.speedOverride)
        XCTAssertEqual(catalogEvents.withLock { $0 }, 0)
        XCTAssertEqual(reconciles.withLock { $0 }, 0)

        // Unmarked Inbox notifications still represent actual catalog changes.
        center.post(name: .earshotInboxDidChange, object: nil)
        for _ in 0..<100 where catalogEvents.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(catalogEvents.withLock { $0 }, 1)
        await coordinator.stop()
    }

    func testBurstOfRemoteImportNotificationsCoalescesAndStopsCleanly() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let center = NotificationCenter()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: center,
            deviceID: "phone"
        )
        try await coordinator.start()
        let remote = CloudPodcastProjection()
        remote.feedURL = "https://example.com/remote"
        remote.title = "Remote"
        projection.mainContext.insert(remote)
        try projection.mainContext.save()
        let applyCount = Mutex(0)
        let token = center.addObserver(
            forName: .earshotCloudProjectionDidApply,
            object: nil,
            queue: nil
        ) { _ in
            applyCount.withLock { $0 += 1 }
        }
        defer { center.removeObserver(token) }

        for _ in 0..<100 {
            center.post(name: .earshotCloudKitImportDidFinish, object: nil)
        }
        // The applied notification follows the durable write. Repeatedly
        // fetching the store while its background actor is reconciling can
        // contend with the work this test is waiting for.
        for _ in 0..<2_000 {
            if applyCount.withLock({ $0 }) == 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertEqual(
            try app.mainContext.fetchCount(FetchDescriptor<Podcast>()),
            1
        )
        XCTAssertEqual(applyCount.withLock { $0 }, 1)

        await coordinator.stop()
        let afterStop = CloudPodcastProjection()
        afterStop.feedURL = "https://example.com/after-stop"
        afterStop.title = "After stop"
        projection.mainContext.insert(afterStop)
        try projection.mainContext.save()
        center.post(name: .earshotCloudKitImportDidFinish, object: nil)
        for _ in 0..<3 { await Task.yield() }
        XCTAssertEqual(
            try app.mainContext.fetchCount(FetchDescriptor<Podcast>()),
            1
        )
        XCTAssertEqual(applyCount.withLock { $0 }, 1)
    }

    func testExistingSubscriptionsSeedOnlyCompactProjectionRows() async throws {
        let app = try makeApplicationContainer()
        for index in 0..<662 {
            app.mainContext.insert(Podcast(
                feedURL: "https://example.com/\(index).xml",
                title: "Podcast \(index)"
            ))
        }
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection
        )

        try await coordinator.reconcile()

        XCTAssertEqual(
            try projection.mainContext.fetchCount(
                FetchDescriptor<CloudPodcastProjection>()
            ),
            662
        )
        XCTAssertEqual(
            Set(projection.schema.entities.map(\.name)),
            [
                "CloudEpisodeStateProjection",
                "CloudPodcastProjection",
                "CloudQueueItemProjection",
                "CloudSettingProjection",
                "CloudBookmarkProjection",
                "CloudListeningSessionProjection",
                "CloudFolderProjection",
            ]
        )
    }

    func testCompletedSubscriptionBackfillIsRestartableOnDiskWithoutDuplicates() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let applicationURL = directory.appending(path: "application.store")
        let localURL = directory.appending(path: "local.store")
        let projectionURL = directory.appending(path: "projection.store")

        do {
            let app = try makeOnDiskApplicationContainer(
                applicationURL: applicationURL,
                localURL: localURL
            )
            for index in 0..<662 {
                app.mainContext.insert(Podcast(
                    feedURL: "https://example.com/\(index).xml",
                    title: "Podcast \(index)"
                ))
            }
            try app.mainContext.save()
            let projection = try makeOnDiskProjectionContainer(at: projectionURL)
            let coordinator = await CloudProjectionCoordinator.makeForTesting(
                applicationContainer: app,
                projectionContainer: projection,
                center: NotificationCenter(),
                deviceID: "phone"
            )
            try await coordinator.reconcile()
            XCTAssertEqual(
                try projection.mainContext.fetchCount(
                    FetchDescriptor<CloudPodcastProjection>()
                ),
                662
            )
        }

        do {
            let app = try makeOnDiskApplicationContainer(
                applicationURL: applicationURL,
                localURL: localURL
            )
            let projection = try makeOnDiskProjectionContainer(at: projectionURL)
            let restarted = await CloudProjectionCoordinator.makeForTesting(
                applicationContainer: app,
                projectionContainer: projection,
                center: NotificationCenter(),
                deviceID: "phone"
            )
            try await restarted.reconcile()
            XCTAssertEqual(
                try projection.mainContext.fetchCount(
                    FetchDescriptor<CloudPodcastProjection>()
                ),
                662
            )
            XCTAssertEqual(
                try app.mainContext.fetchCount(FetchDescriptor<Podcast>()),
                662
            )
        }
    }

    func testPartialSubscriptionBackfillResumesOnDiskWithoutDuplicates() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let applicationURL = directory.appending(path: "application.store")
        let localURL = directory.appending(path: "local.store")
        let projectionURL = directory.appending(path: "projection.store")

        try autoreleasepool {
            let app = try makeOnDiskApplicationContainer(
                applicationURL: applicationURL,
                localURL: localURL
            )
            for index in 0..<662 {
                app.mainContext.insert(Podcast(
                    feedURL: "https://example.com/\(index).xml",
                    title: "Podcast \(index)"
                ))
            }
            try app.mainContext.save()
            let projection = try makeOnDiskProjectionContainer(at: projectionURL)
            // A process death after two complete 50-row checkpoints plus a
            // partially committed server import can leave any natural-key
            // prefix. Reopen from 137 durable rows to exercise that state.
            for index in 0..<137 {
                let row = CloudPodcastProjection()
                row.feedURL = "https://example.com/\(index).xml"
                row.title = "Podcast \(index)"
                projection.mainContext.insert(row)
            }
            try projection.mainContext.save()
        }

        do {
            let app = try makeOnDiskApplicationContainer(
                applicationURL: applicationURL,
                localURL: localURL
            )
            let projection = try makeOnDiskProjectionContainer(at: projectionURL)
            try await CloudProjectionCoordinator.makeForTesting(
                applicationContainer: app,
                projectionContainer: projection,
                center: NotificationCenter(),
                deviceID: "phone"
            ).reconcile()

            let rows = try projection.mainContext.fetch(
                FetchDescriptor<CloudPodcastProjection>()
            )
            XCTAssertEqual(rows.count, 662)
            XCTAssertEqual(Set(rows.map { FeedURLIdentity.canonical($0.feedURL) }).count, 662)
            XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Podcast>()), 662)
        }
    }

    func testFreshAliasTombstoneDeletionAndCancellationAfterActiveScan() async throws {
        for action in ["tombstone", "delete", "cancel", "update"] {
            let app = try makeApplicationContainer()
            let projection = try makeProjectionContainer()
            let row = CloudPodcastProjection()
            row.feedURL = "https://example.test/feed"
            row.modifiedAt = Date(timeIntervalSince1970: 1)
            projection.mainContext.insert(row)
            let unrelated = CloudPodcastProjection()
            unrelated.feedURL = "https://example.test/Feed"
            unrelated.deletedAt = .now
            projection.mainContext.insert(unrelated)
            try projection.mainContext.save()
            let committed = Mutex<[String]>([])
            let coordinator = await CloudProjectionCoordinator.makeForTesting(
                applicationContainer: app, projectionContainer: projection,
                remoteSubscriptionSave: { context in
                    let titles = try context.fetch(FetchDescriptor<Podcast>()).map(\.title)
                    try context.save()
                    committed.withLock { $0.append(contentsOf: titles) }
                }
            )
            await coordinator.setBeforeActiveReadsForTesting {
                let context = projection.mainContext
                if action == "cancel" {
                    withUnsafeCurrentTask { $0?.cancel() }
                } else if action == "delete" {
                    context.delete(try XCTUnwrap(context.fetch(FetchDescriptor<CloudPodcastProjection>()).first { $0.deletedAt == nil }))
                } else {
                    let newer = CloudPodcastProjection()
                    newer.feedURL = "HTTPS://EXAMPLE.TEST:443/feed#alias"
                    newer.modifiedAt = .now
                    newer.title = "Updated"
                    if action == "tombstone" { newer.deletedAt = newer.modifiedAt }
                    context.insert(newer)
                }
                try context.save()
            }
            let task = Task { try await coordinator.reconcile() }
            do {
                try await task.value
                XCTAssertNotEqual(action, "cancel")
            } catch is CancellationError { XCTAssertEqual(action, "cancel") }
            XCTAssertEqual(committed.withLock { $0 }, action == "update" ? ["Updated"] : [])
            XCTAssertEqual(try ModelContext(app).fetchCount(FetchDescriptor<Podcast>()), action == "update" ? 1 : 0)
        }
    }

    func testImportedProjectionCreatesApplicationSubscription() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let remote = CloudPodcastProjection()
        remote.feedURL = "HTTPS://EXAMPLE.COM:443/feed.xml#fragment"
        remote.title = "Remote podcast"
        remote.autoQueue = true
        projection.mainContext.insert(remote)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection
        )

        try await coordinator.reconcile()

        let podcasts = try app.mainContext.fetch(FetchDescriptor<Podcast>())
        XCTAssertEqual(podcasts.count, 1)
        XCTAssertEqual(podcasts[0].feedURL, "https://example.com/feed.xml")
        XCTAssertEqual(podcasts[0].title, "Remote podcast")
        XCTAssertTrue(podcasts[0].autoQueue)
    }

    func testRemoteInboxScopeChangeInvalidatesOpenInboxSnapshot() async throws {
        let app = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/inbox.xml", title: "Inbox show")
        let episode = Episode(
            guid: "inbox-episode",
            title: "New episode",
            audioURL: "https://example.com/audio.mp3"
        )
        episode.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(episode)
        try app.mainContext.save()
        let before = try await InboxSnapshotLoader.all(modelContainer: app, optInOnly: false)
        XCTAssertEqual(before.ids.count, 1)

        let projection = try makeProjectionContainer()
        let remote = CloudPodcastProjection()
        remote.feedURL = podcast.feedURL
        remote.title = podcast.title
        remote.createdAt = podcast.createdAt
        remote.inboxExcluded = true
        projection.mainContext.insert(remote)
        try projection.mainContext.save()

        let center = NotificationCenter()
        let inboxEvents = Mutex(0)
        let token = center.addObserver(forName: .earshotInboxDidChange, object: nil, queue: nil) { _ in
            inboxEvents.withLock { $0 += 1 }
        }
        defer { center.removeObserver(token) }
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: center,
            deviceID: "second-device"
        )

        try await coordinator.reconcile()

        XCTAssertTrue(try XCTUnwrap(app.mainContext.fetch(FetchDescriptor<Podcast>()).first).inboxExcluded)
        let after = try await InboxSnapshotLoader.all(modelContainer: app, optInOnly: false)
        XCTAssertEqual(after.ids.count, 0)
        XCTAssertEqual(inboxEvents.withLock { $0 }, 1,
                       "Open Inbox must reload when remote podcast scope changes")
        try await coordinator.reconcile()
        XCTAssertEqual(inboxEvents.withLock { $0 }, 1,
                       "Unchanged projection must not cause another Inbox reload")

        remote.inboxExcluded = false
        remote.inboxIncluded = true
        try projection.mainContext.save()
        try await coordinator.reconcile()
        let included = try await InboxSnapshotLoader.all(modelContainer: app, optInOnly: true)
        XCTAssertEqual(included.ids.count, 1)
        XCTAssertEqual(inboxEvents.withLock { $0 }, 2,
                       "A remote opt-in change must refresh the open Inbox")

        remote.title = "Renamed show"
        try projection.mainContext.save()
        try await coordinator.reconcile()
        XCTAssertEqual(inboxEvents.withLock { $0 }, 2,
                       "A title-only projection must not reload the Inbox snapshot")

        remote.inboxMaxEpisodes = 1
        try projection.mainContext.save()
        try await coordinator.reconcile()
        XCTAssertEqual(inboxEvents.withLock { $0 }, 3,
                       "A synced count limit must refresh the open Inbox")
        remote.inboxAgeLimitHours = 24
        try projection.mainContext.save()
        try await coordinator.reconcile()
        XCTAssertEqual(inboxEvents.withLock { $0 }, 4,
                       "A synced age limit must refresh the open Inbox")
    }

    func testSavedRemoteInboxScopeStillNotifiesWhenLaterFeedFails() async throws {
        enum Injected: Error { case laterSave }
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        for name in ["a", "z"] {
            let feedURL = "https://example.com/\(name).xml"
            app.mainContext.insert(Podcast(feedURL: feedURL, title: name))
            let remote = CloudPodcastProjection()
            remote.feedURL = feedURL
            remote.title = name
            remote.inboxExcluded = true
            projection.mainContext.insert(remote)
        }
        try app.mainContext.save()
        try projection.mainContext.save()

        let center = NotificationCenter()
        let inboxEvents = Mutex(0)
        let token = center.addObserver(forName: .earshotInboxDidChange, object: nil, queue: nil) { _ in
            inboxEvents.withLock { $0 += 1 }
        }
        defer { center.removeObserver(token) }
        let saves = Mutex(0)
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, center: center,
            remoteSubscriptionSave: { context in
                let count = saves.withLock { value in
                    value += 1
                    return value
                }
                if count == 2 { throw Injected.laterSave }
                try context.save()
            }
        )
        do {
            try await coordinator.reconcile()
            XCTFail("The later feed should fail after the first scope was saved")
        } catch Injected.laterSave { }

        let fresh = ModelContext(app)
        let first = try XCTUnwrap(
            PodcastIdentityService(context: fresh).existingFollowed(
                feedURL: "https://example.com/a.xml"
            )
        )
        XCTAssertTrue(first.inboxExcluded)
        XCTAssertEqual(inboxEvents.withLock { $0 }, 1,
                       "A later failure must not strand the saved scope in an open Inbox")
    }

    func testRemoteUnfollowPostsOneInboxInvalidationAfterCascade() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 30)
        let projection = try makeProjectionContainer()
        let tombstone = CloudPodcastProjection()
        tombstone.feedURL = "https://example.com/feed"
        tombstone.title = "Show"
        tombstone.deletedAt = Date.distantFuture
        tombstone.modifiedAt = Date.distantFuture
        tombstone.sourceDeviceID = "mac"
        projection.mainContext.insert(tombstone)
        try projection.mainContext.save()

        // Unsubscribe publishes through NotificationCenter.default, so the
        // production center is required to detect a duplicate coordinator post.
        let inboxEvents = Mutex(0)
        let token = NotificationCenter.default.addObserver(
            forName: .earshotInboxDidChange, object: nil, queue: nil
        ) { _ in
            inboxEvents.withLock { $0 += 1 }
        }
        defer { NotificationCenter.default.removeObserver(token) }
        try await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            deviceID: "phone"
        ).reconcile()

        XCTAssertEqual(try ModelContext(app).fetchCount(FetchDescriptor<Podcast>()), 0)
        XCTAssertEqual(inboxEvents.withLock { $0 }, 1)
    }

    func testLocalDeletionPersistsTombstoneAndSurvivesCoordinatorRestart() async throws {
        let source = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed.xml", title: "Podcast")
        source.mainContext.insert(podcast)
        try source.mainContext.save()
        let projection = try makeProjectionContainer()
        let first = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: source,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )
        try await first.reconcile()
        source.mainContext.delete(podcast)
        try source.mainContext.save()
        let deletedAt = Date(timeIntervalSince1970: 1_800_000_000)

        try await first.publishLocalSubscriptionChanges(now: deletedAt)

        let rows = try projection.mainContext.fetch(
            FetchDescriptor<CloudPodcastProjection>()
        )
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].deletedAt, deletedAt)

        let secondDevice = try makeApplicationContainer()
        secondDevice.mainContext.insert(
            Podcast(feedURL: "https://example.com/feed.xml", title: "Stale copy")
        )
        try secondDevice.mainContext.save()
        let restarted = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: secondDevice,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )
        try await restarted.reconcile()

        XCTAssertEqual(
            try secondDevice.mainContext.fetchCount(FetchDescriptor<Podcast>()),
            0
        )
        XCTAssertEqual(rows[0].deletedAt, deletedAt)
    }

    func testRemoteUnfollowReleasesActivePlayerBeforeCascadeDelete() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 30)
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        let player = PlayerService()
        player.configure(context: app.mainContext)
        player.play(episode)
        XCTAssertEqual(player.nowPlayingEpisodeID, episode.persistentModelID)

        let projection = try makeProjectionContainer()
        let tombstone = CloudPodcastProjection()
        tombstone.feedURL = "https://example.com/feed"
        tombstone.title = "Show"
        tombstone.deletedAt = Date.distantFuture
        tombstone.modifiedAt = Date.distantFuture
        tombstone.sourceDeviceID = "mac"
        projection.mainContext.insert(tombstone)
        try projection.mainContext.save()

        try await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        ).reconcile()

        XCTAssertNil(player.nowPlayingEpisode)
        XCTAssertNil(player.nowPlayingEpisodeID)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Podcast>()), 0)
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Episode>()), 0)
        player.pause()
        player.seek(to: 60)
        try app.mainContext.save()
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Episode>()), 0)
    }

    func testRemoteUnfollowNotifiesBeforeDelayedCascadeDelete() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 30)
        let podcast = try XCTUnwrap(
            app.mainContext.fetch(FetchDescriptor<Podcast>()).first
        )
        let podcastID = podcast.persistentModelID
        let projection = try makeProjectionContainer()
        let tombstone = CloudPodcastProjection()
        tombstone.feedURL = "https://example.com/feed"
        tombstone.title = "Show"
        tombstone.deletedAt = Date.distantFuture
        tombstone.modifiedAt = Date.distantFuture
        tombstone.sourceDeviceID = "mac"
        projection.mainContext.insert(tombstone)
        try projection.mainContext.save()

        let center = NotificationCenter()
        var notifiedPodcastID: PersistentIdentifier?
        let token = center.addObserver(
            forName: .earshotWillDeleteEpisodes,
            object: nil,
            queue: .main
        ) { note in
            let podcastID = note.userInfo?[PlayerService.willDeletePodcastIDKey]
                as? PersistentIdentifier
            MainActor.assumeIsolated {
                notifiedPodcastID = podcastID
            }
        }
        defer { center.removeObserver(token) }
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: center,
            deviceID: "phone",
            // Leave enough separation for reconcile() and its assertions even
            // on a loaded simulator; one millisecond raced the test process.
            remotePodcastDeletionDelayNanoseconds: 100_000_000
        )

        try await coordinator.reconcile()

        XCTAssertEqual(notifiedPodcastID, podcastID)
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Podcast>()), 1)
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Episode>()), 1)

        try await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Podcast>()), 0)
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Episode>()), 0)
    }

    func testReconcileRemovesOrphansLeftByRemoteUnfollowRefreshRace() async throws {
        let app = try makeApplicationContainer()
        let orphan = Episode(
            guid: "orphan",
            title: "Detached episode",
            audioURL: "https://example.com/orphan.mp3"
        )
        let session = ListeningSession(durationSeconds: 30)
        session.episode = orphan
        app.mainContext.insert(orphan)
        app.mainContext.insert(session)
        try app.mainContext.save()

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: try makeProjectionContainer(),
            center: NotificationCenter(),
            deviceID: "phone"
        )

        try await coordinator.reconcile()

        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Episode>()), 0)
        XCTAssertEqual(
            try app.mainContext.fetchCount(FetchDescriptor<ListeningSession>()),
            0
        )
    }

    func testReconcileUnloadsPlayerBeforeRemovingLoadedOrphan() async throws {
        let app = try makeApplicationContainer()
        let orphan = Episode(
            guid: "playing-orphan",
            title: "Playing orphan",
            audioURL: "https://example.com/orphan.mp3"
        )
        app.mainContext.insert(orphan)
        try app.mainContext.save()

        let player = PlayerService()
        player.configure(context: app.mainContext)
        player.load(orphan)
        XCTAssertEqual(player.nowPlayingEpisodeID, orphan.persistentModelID)

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: try makeProjectionContainer(),
            center: .default,
            deviceID: "phone"
        )

        try await coordinator.reconcile()

        XCTAssertNil(player.nowPlayingEpisode)
        XCTAssertNil(player.nowPlayingEpisodeID)
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Episode>()), 0)
    }

    func testRemoteUnfollowDelayDoesNotDeleteRapidRefollow() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 30)
        let projection = try makeProjectionContainer()
        let tombstone = CloudPodcastProjection()
        tombstone.feedURL = "https://example.com/feed"
        tombstone.title = "Show"
        tombstone.deletedAt = Date.distantFuture
        tombstone.modifiedAt = Date.distantFuture
        tombstone.sourceDeviceID = "mac"
        projection.mainContext.insert(tombstone)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone",
            remotePodcastDeletionDelayNanoseconds: 20_000_000
        )

        try await coordinator.reconcile()
        tombstone.deletedAt = nil
        tombstone.modifiedAt = .now
        try projection.mainContext.save()

        try await Task.sleep(nanoseconds: 40_000_000)

        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Podcast>()), 1)
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Episode>()), 1)
    }

    func testPromotionActivationRestartsAndPublishesEntireGraphWithoutReorderingQueue() async throws {
        enum Injected: Error { case afterQueue, markerSave }
        let app = try makeApplicationContainer()
        let context = app.mainContext
        let feedURL = "https://example.com/promoted-graph"
        let podcast = Podcast(
            feedURL: feedURL, title: "Promoted graph",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue
        )
        let first = Episode(
            guid: "first", title: "First", audioURL: "https://example.com/first.mp3",
            status: .inQueue, positionSeconds: 42, inboxDismissed: true
        )
        let second = Episode(
            guid: "second", title: "Second", audioURL: "https://example.com/second.mp3",
            status: .inQueue
        )
        first.podcast = podcast
        second.podcast = podcast
        let catalog = Podcast(
            feedURL: "https://catalog.example/feed", title: "Catalog anchors",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue
        )
        let before = Episode(
            guid: "before", title: "Before", audioURL: "https://example.com/before.mp3",
            status: .inQueue
        )
        let middle = Episode(
            guid: "middle", title: "Middle", audioURL: "https://example.com/middle.mp3",
            status: .inQueue
        )
        before.podcast = catalog
        middle.podcast = catalog
        context.insert(podcast)
        context.insert(first)
        context.insert(second)
        context.insert(catalog)
        context.insert(before)
        context.insert(middle)
        context.insert(QueueItem(episode: before, position: 0))
        context.insert(QueueItem(episode: first, position: 1))
        context.insert(QueueItem(episode: middle, position: 2))
        context.insert(QueueItem(episode: second, position: 3))
        context.insert(Bookmark(episode: first, positionSeconds: 12, note: "Keep"))
        context.insert(ListeningSession(
            episode: first, podcast: podcast, durationSeconds: 30
        ))
        let folder = PodcastFolder(name: "Promoted folder")
        context.insert(folder)
        context.insert(FolderMembership(folder: folder, podcast: podcast))
        context.insert(EpisodeFolderMembership(folder: folder, episode: first))
        try AppSettingIdentity.setValue(
            "all", for: SettingsKey.podcastFilter(feedURL: feedURL), in: context
        )
        try context.save()
        XCTAssertEqual(QueueLineupStore(context: context).save([second, first]).savedCount, 2)
        podcast.subscriptionStateRaw = nil
        try PendingCloudFollowIntent.set(feedURL: feedURL, in: context)
        context.insert(AppSetting(
            key: SettingsKey.pendingCloudFollowPrefix + UUID().uuidString, value: feedURL
        ))
        try context.save()
        let originalQueue = try context.fetch(FetchDescriptor<QueueItem>(
            sortBy: [SortDescriptor(\.position)]
        )).compactMap { $0.episode?.guid }
        let projection = try makeProjectionContainer()
        let tombstone = CloudPodcastProjection()
        tombstone.feedURL = feedURL
        tombstone.deletedAt = .distantFuture
        tombstone.sourceDeviceID = "remote"
        let unrelatedQueue = CloudQueueItemProjection()
        unrelatedQueue.feedURL = "https://unrelated.example/feed"
        unrelatedQueue.episodeGUID = "unrelated"
        unrelatedQueue.isQueued = true
        unrelatedQueue.position = 99
        unrelatedQueue.sourceDeviceID = "remote"
        let unrelatedSetting = CloudSettingProjection()
        unrelatedSetting.key = SettingsKey.globalSpeed
        unrelatedSetting.value = "1.75"
        unrelatedSetting.sourceDeviceID = "remote"
        let unrelatedState = CloudEpisodeStateProjection()
        unrelatedState.feedURL = "https://unrelated.example/feed"
        unrelatedState.episodeGUID = "state"
        unrelatedState.positionSeconds = 77
        unrelatedState.sourceDeviceID = "phone"
        let remoteOnlyQueue = CloudQueueItemProjection()
        remoteOnlyQueue.feedURL = feedURL
        remoteOnlyQueue.episodeGUID = "remote-only"
        remoteOnlyQueue.isQueued = true
        remoteOnlyQueue.position = 20
        remoteOnlyQueue.sourceDeviceID = "remote"
        projection.mainContext.insert(unrelatedQueue)
        projection.mainContext.insert(unrelatedSetting)
        projection.mainContext.insert(unrelatedState)
        projection.mainContext.insert(remoteOnlyQueue)
        projection.mainContext.insert(tombstone)
        try projection.mainContext.save()
        let interrupted = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            deviceID: "phone",
            followActivationCheckpoint: { if $0 == "queue" { throw Injected.afterQueue } }
        )
        do { try await interrupted.publishLocalSubscriptionChange(feedURL: feedURL) }
        catch Injected.afterQueue { }
        XCTAssertTrue(try PendingCloudFollowIntent.exists(feedURL: feedURL, in: ModelContext(app)))
        let clearFailing = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, deviceID: "phone",
            pendingIntentSave: { _ in throw Injected.markerSave }
        )
        do { try await clearFailing.publishLocalSubscriptionChange(feedURL: feedURL) }
        catch Injected.markerSave { }
        XCTAssertTrue(try PendingCloudFollowIntent.exists(feedURL: feedURL, in: ModelContext(app)))
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, deviceID: "phone"
        )
        try await coordinator.publishLocalSubscriptionChange(feedURL: feedURL)
        let projected = ModelContext(projection)
        XCTAssertEqual(try projected.fetchCount(FetchDescriptor<CloudPodcastProjection>()), 1)
        XCTAssertEqual(try projected.fetchCount(FetchDescriptor<CloudEpisodeStateProjection>()), 2)
        XCTAssertEqual(try projected.fetchCount(FetchDescriptor<CloudQueueItemProjection>()), 4)
        XCTAssertGreaterThanOrEqual(
            try projected.fetchCount(FetchDescriptor<CloudSettingProjection>()), 2
        )
        XCTAssertEqual(try projected.fetchCount(FetchDescriptor<CloudBookmarkProjection>()), 1)
        XCTAssertEqual(
            try projected.fetchCount(FetchDescriptor<CloudListeningSessionProjection>()), 1
        )
        let projectedFolder = try XCTUnwrap(
            projected.fetch(FetchDescriptor<CloudFolderProjection>()).first
        )
        XCTAssertTrue(try folderFeeds(projectedFolder.podcastMembersJSON).contains(feedURL))
        XCTAssertTrue(try folderFeeds(projectedFolder.episodeMembersJSON).contains(feedURL))
        try await coordinator.reconcile()
        XCTAssertEqual(
            try ModelContext(app).fetch(FetchDescriptor<QueueItem>(
                sortBy: [SortDescriptor(\.position)]
            )).compactMap { $0.episode?.guid },
            originalQueue
        )
        let remoteOnlyRows = try projected.fetch(FetchDescriptor<CloudQueueItemProjection>())
            .filter { $0.feedURL == feedURL && $0.episodeGUID == "remote-only" }
        XCTAssertEqual(remoteOnlyRows.count, 1)
        XCTAssertTrue(remoteOnlyRows[0].isQueued)
        XCTAssertEqual(remoteOnlyRows[0].sourceDeviceID, "remote")

        let targetRows = try projected.fetch(FetchDescriptor<CloudQueueItemProjection>())
            .filter { $0.feedURL == feedURL && ["first", "second"].contains($0.episodeGUID) }
        for row in targetRows {
            row.position = row.episodeGUID == "second" ? 1 : 3
            row.modifiedAt = .distantFuture
            row.sourceDeviceID = "remote"
        }
        try projected.save()
        try await coordinator.reconcile()
        XCTAssertEqual(
            try ModelContext(app).fetch(FetchDescriptor<QueueItem>(sortBy: [SortDescriptor(\.position)]))
                .compactMap { $0.episode?.guid },
            ["before", "second", "middle", "first"]
        )
        XCTAssertFalse(try PendingCloudFollowIntent.exists(feedURL: feedURL, in: context))
        XCTAssertEqual(unrelatedQueue.position, 99)
        XCTAssertEqual(unrelatedSetting.value, "1.75")
        XCTAssertEqual(unrelatedState.positionSeconds, 77)
    }

    func testMidActivationUnfollowNeutralizesTargetGraphAndPreservesUnrelatedRows() async throws {
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/mid-unfollow"
        let podcast = Podcast(feedURL: feedURL, title: "Mid Unfollow")
        let episode = Episode(
            guid: "episode", title: "Episode", audioURL: "https://example.com/audio",
            status: .inQueue, positionSeconds: 20
        )
        episode.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(episode)
        app.mainContext.insert(QueueItem(episode: episode, position: 0))
        app.mainContext.insert(Bookmark(episode: episode, positionSeconds: 4))
        app.mainContext.insert(ListeningSession(
            episode: episode, podcast: podcast, durationSeconds: 10
        ))
        let folder = PodcastFolder(name: "Target folder")
        app.mainContext.insert(folder)
        app.mainContext.insert(FolderMembership(folder: folder, podcast: podcast))
        try AppSettingIdentity.setValue(
            "all", for: SettingsKey.podcastFilter(feedURL: feedURL), in: app.mainContext
        )
        try PendingCloudFollowIntent.set(feedURL: feedURL, in: app.mainContext)
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let unrelated = CloudQueueItemProjection()
        unrelated.feedURL = "https://unrelated.example/feed"
        unrelated.episodeGUID = "keep"
        unrelated.isQueued = true
        unrelated.sourceDeviceID = "phone"
        let unrelatedState = CloudEpisodeStateProjection()
        unrelatedState.feedURL = unrelated.feedURL
        unrelatedState.episodeGUID = "state"
        unrelatedState.positionSeconds = 55
        unrelatedState.sourceDeviceID = "phone"
        projection.mainContext.insert(unrelated)
        projection.mainContext.insert(unrelatedState)
        try projection.mainContext.save()
        let didUnfollow = Mutex(false)
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            deviceID: "phone",
            followActivationCheckpoint: { stage in
                guard stage == "verified", !didUnfollow.withLock({ value in
                    defer { value = true }
                    return value
                }) else { return }
                let context = ModelContext(app)
                if let target = try PodcastIdentityService(context: context)
                    .existingFollowed(feedURL: feedURL) {
                    _ = SubscriptionDeletionRepository(context: context).unsubscribe(target)
                }
            }
        )
        do { try await coordinator.publishLocalSubscriptionChange(feedURL: feedURL) }
        catch is CancellationError { }
        try await coordinator.reconcile()
        let check = ModelContext(projection)
        XCTAssertEqual(try ModelContext(app).fetchCount(FetchDescriptor<Podcast>()), 0)
        XCTAssertFalse(try check.fetch(FetchDescriptor<CloudPodcastProjection>()).contains {
            $0.feedURL == feedURL && $0.deletedAt == nil
        })
        XCTAssertFalse(try check.fetch(FetchDescriptor<CloudEpisodeStateProjection>()).contains {
            $0.feedURL == feedURL && $0.deletedAt == nil
        })
        XCTAssertFalse(try check.fetch(FetchDescriptor<CloudQueueItemProjection>()).contains {
            $0.feedURL == feedURL && $0.isQueued && $0.deletedAt == nil
        })
        XCTAssertFalse(try check.fetch(FetchDescriptor<CloudSettingProjection>()).contains {
            $0.key.contains(feedURL) && $0.deletedAt == nil
        })
        XCTAssertFalse(try check.fetch(FetchDescriptor<CloudBookmarkProjection>()).contains {
            $0.feedURL == feedURL && $0.deletedAt == nil
        })
        XCTAssertFalse(try check.fetch(FetchDescriptor<CloudListeningSessionProjection>()).contains {
            $0.feedURL == feedURL && $0.deletedAt == nil
        })
        for row in try check.fetch(FetchDescriptor<CloudFolderProjection>()) {
            XCTAssertFalse(try folderFeeds(row.podcastMembersJSON).contains(feedURL))
            XCTAssertFalse(try folderFeeds(row.episodeMembersJSON).contains(feedURL))
        }
        XCTAssertTrue(try check.fetch(FetchDescriptor<CloudQueueItemProjection>()).contains {
            $0.feedURL == unrelated.feedURL && $0.isQueued
        })
        XCTAssertTrue(try check.fetch(FetchDescriptor<CloudEpisodeStateProjection>()).contains {
            $0.feedURL == unrelated.feedURL && $0.positionSeconds == 55 && $0.deletedAt == nil
        })
    }

    func testPendingUnfollowSurvivesRestartAndPreventsRemoteRecreation() async throws {
        enum Injected: Error { case markerSave }
        let app = try makeApplicationContainerWithEpisode(position: 30)
        let feedURL = "https://example.com/feed"
        let projection = try makeProjectionContainer()
        let active = CloudPodcastProjection()
        active.feedURL = feedURL
        active.title = "Remote"
        active.sourceDeviceID = "remote"
        projection.mainContext.insert(active)
        try projection.mainContext.save()
        let podcast = try XCTUnwrap(
            PodcastIdentityService(context: app.mainContext).existingFollowed(feedURL: feedURL)
        )
        XCTAssertTrue(SubscriptionDeletionRepository(context: app.mainContext).unsubscribe(podcast))
        XCTAssertTrue(try PendingCloudUnfollowIntent.feedURLs(in: ModelContext(app)).contains(feedURL))

        let failing = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, deviceID: "phone",
            pendingIntentSave: { _ in throw Injected.markerSave }
        )
        do { try await failing.reconcile(); XCTFail("Expected marker-save failure") }
        catch Injected.markerSave { }
        XCTAssertTrue(try PendingCloudUnfollowIntent.feedURLs(in: ModelContext(app)).contains(feedURL))
        let restarted = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, deviceID: "phone"
        )
        try await restarted.reconcile()

        XCTAssertNil(try PodcastIdentityService(context: ModelContext(app))
            .existingFollowed(feedURL: feedURL))
        XCTAssertFalse(try projection.mainContext.fetch(FetchDescriptor<CloudPodcastProjection>())
            .contains { $0.feedURL == feedURL && $0.deletedAt == nil })
        XCTAssertFalse(try PendingCloudUnfollowIntent.feedURLs(in: ModelContext(app)).contains(feedURL))
    }
    func testCatalogShellWithoutFollowIntentIgnoresRemoteTombstone() async throws {
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/catalog-feed"
        app.mainContext.insert(Podcast(
            feedURL: feedURL, title: "Catalog",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue
        ))
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let tombstone = CloudPodcastProjection()
        tombstone.feedURL = feedURL
        tombstone.title = "Old Follow"
        tombstone.deletedAt = Date.distantFuture
        projection.mainContext.insert(tombstone)
        try projection.mainContext.save()

        try await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        ).reconcile()

        let shell = try XCTUnwrap(
            PodcastIdentityService(context: ModelContext(app))
                .existingAnyState(feedURL: feedURL)
        )
        XCTAssertFalse(shell.isFollowed)
        XCTAssertEqual(try ModelContext(app).fetchCount(FetchDescriptor<Podcast>()), 1)
    }

    func testPlacesUnfollowDoesNotPublishPrivateDeleteOrReactivate() async throws {
        let app = try makeApplicationContainer()
        let url = "https://example.com/shared"
        let show = Podcast(feedURL: url, title: "Synthetic",
                           subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue)
        app.mainContext.insert(show)
        let id = try XCTUnwrap(ListeningPlacesSubscriptionIdentity.shareableID(url))
        try LocalAppSettingIdentity.setValue(PlacesRow.stamp(.now), for: PlacesLedger.deletion + id, in: app.mainContext)
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let remote = CloudPodcastProjection()
        remote.feedURL = url
        remote.title = "Private library"
        remote.sourceDeviceID = "local"
        remote.modifiedAt = .now
        projection.mainContext.insert(remote)
        try projection.mainContext.save()
        let service = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, deviceID: "local")
        try await service.publishLocalSubscriptionChanges()
        try await service.reconcile()
        XCTAssertEqual(try PodcastQuery.followedCount(in: ModelContext(app)), 0)
        let rows = try ModelContext(projection).fetch(FetchDescriptor<CloudPodcastProjection>())
        XCTAssertEqual(rows.count, 1)
        XCTAssertNil(rows.first?.deletedAt)
    }

    func testActiveRemoteSubscriptionPromotesCatalogAndRestartsGraphActivation() async throws {
        enum Injected: Error { case afterQueue }
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/remote-promoted"
        let catalog = Podcast(
            feedURL: feedURL, title: "Catalog title",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue,
            speedOverride: 1.6
        )
        let episode = Episode(
            guid: "kept", title: "Catalog episode", audioURL: "https://example.com/kept.mp3",
            status: .inQueue, positionSeconds: 90, inboxDismissed: true
        )
        episode.podcast = catalog
        app.mainContext.insert(catalog)
        app.mainContext.insert(episode)
        app.mainContext.insert(QueueItem(episode: episode, position: 0))
        app.mainContext.insert(Bookmark(episode: episode, positionSeconds: 12, note: "Keep"))
        app.mainContext.insert(ListeningSession(
            episode: episode, podcast: catalog, durationSeconds: 30
        ))
        try AppSettingIdentity.setValue(
            "all", for: SettingsKey.podcastFilter(feedURL: feedURL), in: app.mainContext
        )
        try app.mainContext.save()
        let podcastID = catalog.persistentModelID
        let episodeID = episode.persistentModelID
        let projection = try makeProjectionContainer()
        let remote = CloudPodcastProjection()
        remote.feedURL = feedURL
        remote.title = "Remote title"
        remote.speedOverride = 1.2
        remote.sourceDeviceID = "older-device"
        remote.modifiedAt = Date(timeIntervalSince1970: 500)
        let unrelated = CloudSettingProjection()
        unrelated.key = SettingsKey.globalSpeed
        unrelated.value = "1.75"
        unrelated.sourceDeviceID = "older-device"
        projection.mainContext.insert(remote)
        projection.mainContext.insert(unrelated)
        try projection.mainContext.save()

        let interrupted = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, deviceID: "new-device",
            followActivationCheckpoint: { if $0 == "queue" { throw Injected.afterQueue } }
        )
        do {
            try await interrupted.reconcile()
            XCTFail("Expected activation interruption")
        } catch Injected.afterQueue { }

        var stored = try XCTUnwrap(
            PodcastIdentityService(context: ModelContext(app)).existingFollowed(feedURL: feedURL)
        )
        XCTAssertEqual(stored.persistentModelID, podcastID)
        XCTAssertEqual(stored.title, "Remote title")
        XCTAssertTrue(try PendingCloudRemoteActivationIntent.exists(
            feedURL: feedURL, in: ModelContext(app)
        ))

        let restarted = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, deviceID: "new-device"
        )
        try await restarted.reconcile()

        let application = ModelContext(app)
        stored = try XCTUnwrap(
            PodcastIdentityService(context: application).existingFollowed(feedURL: feedURL)
        )
        XCTAssertEqual(stored.persistentModelID, podcastID)
        let retained = try XCTUnwrap(application.fetch(FetchDescriptor<Episode>()).first)
        XCTAssertEqual(retained.persistentModelID, episodeID)
        XCTAssertEqual(retained.positionSeconds, 90)
        XCTAssertTrue(retained.inboxDismissed)
        XCTAssertEqual(retained.queueItem?.position, 0)
        XCTAssertEqual(retained.bookmarks?.first?.note, "Keep")
        XCTAssertFalse(try PendingCloudRemoteActivationIntent.exists(
            feedURL: feedURL, in: application
        ))

        let projected = ModelContext(projection)
        let subscription = try XCTUnwrap(
            projected.fetch(FetchDescriptor<CloudPodcastProjection>()).first {
                FeedURLIdentity.matches($0.feedURL, feedURL)
            }
        )
        XCTAssertNil(subscription.deletedAt)
        XCTAssertEqual(subscription.sourceDeviceID, "older-device")
        XCTAssertTrue(try projected.fetch(FetchDescriptor<CloudEpisodeStateProjection>()).contains {
            FeedURLIdentity.matches($0.feedURL, feedURL) && $0.episodeGUID == "kept"
        })
        XCTAssertTrue(try projected.fetch(FetchDescriptor<CloudQueueItemProjection>()).contains {
            FeedURLIdentity.matches($0.feedURL, feedURL) && $0.episodeGUID == "kept" && $0.isQueued
        })
        XCTAssertTrue(try projected.fetch(FetchDescriptor<CloudBookmarkProjection>()).contains {
            FeedURLIdentity.matches($0.feedURL, feedURL) && $0.episodeGUID == "kept"
        })
        XCTAssertTrue(try projected.fetch(FetchDescriptor<CloudListeningSessionProjection>()).contains {
            FeedURLIdentity.matches($0.feedURL, feedURL)
        })
        XCTAssertEqual(unrelated.value, "1.75")
    }

    func testRemoteCatalogPromotionSaveFailureRollsBackStateAndMarker() async throws {
        enum Injected: Error { case save }
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/remote-save-failure"
        let catalog = Podcast(
            feedURL: feedURL, title: "Catalog",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue
        )
        let episode = Episode(
            guid: "kept", title: "Keep", audioURL: "https://example.com/kept.mp3",
            positionSeconds: 44
        )
        episode.podcast = catalog
        app.mainContext.insert(catalog)
        app.mainContext.insert(episode)
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let remote = CloudPodcastProjection()
        remote.feedURL = feedURL
        remote.title = "Remote"
        remote.sourceDeviceID = "remote"
        projection.mainContext.insert(remote)
        try projection.mainContext.save()
        let failing = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            remoteSubscriptionSave: { _ in throw Injected.save }
        )

        do {
            try await failing.reconcile()
            XCTFail("Expected promotion save failure")
        } catch Injected.save { }

        var fresh = ModelContext(app)
        var stored = try XCTUnwrap(
            PodcastIdentityService(context: fresh).existingAnyState(feedURL: feedURL)
        )
        XCTAssertFalse(stored.isFollowed)
        XCTAssertEqual(stored.title, "Catalog")
        XCTAssertEqual(stored.episodes?.first?.positionSeconds, 44)
        XCTAssertFalse(try PendingCloudRemoteActivationIntent.exists(feedURL: feedURL, in: fresh))
        XCTAssertEqual(try ModelContext(projection).fetchCount(
            FetchDescriptor<CloudEpisodeStateProjection>()
        ), 0)

        try await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection
        ).reconcile()
        fresh = ModelContext(app)
        stored = try XCTUnwrap(
            PodcastIdentityService(context: fresh).existingFollowed(feedURL: feedURL)
        )
        XCTAssertEqual(stored.title, "Remote")
        XCTAssertEqual(stored.episodes?.first?.positionSeconds, 44)
        XCTAssertFalse(try PendingCloudRemoteActivationIntent.exists(feedURL: feedURL, in: fresh))
    }

    func testConcurrentCatalogAddAndRemoteFollowConvergeOnOneGraph() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let feedURL = "https://example.com/concurrent-remote"
        let remote = CloudPodcastProjection()
        remote.feedURL = feedURL
        remote.title = "Remote show"
        remote.sourceDeviceID = "remote"
        projection.mainContext.insert(remote)
        try projection.mainContext.save()
        let repository = CatalogEpisodeQueueRepository(container: app)
        let preview = PreviewEpisode(
            podcastFeedURL: feedURL, podcastTitle: "Catalog show",
            podcastArtworkURL: nil, id: "episode", title: "Episode",
            pubDate: Date(timeIntervalSince1970: 100), durationSeconds: 60,
            audioURL: "https://example.com/episode.mp3",
            episodeDescription: nil, searchableDescription: "", artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection
        )

        let addTask = Task { @MainActor in await repository.add(preview) }
        let reconcileTask = Task { try await coordinator.reconcile() }
        let addResult: Result<CatalogEpisodeQueueOutcome, CatalogEpisodeQueueFailure> =
            await addTask.value
        XCTAssertEqual(addResult, .success(.added))
        try await reconcileTask.value

        let fresh = ModelContext(app)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Podcast>()), 1)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Episode>()), 1)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<QueueItem>()), 1)
        XCTAssertNotNil(
            try PodcastIdentityService(context: fresh).existingFollowed(feedURL: feedURL)
        )
        XCTAssertFalse(try PendingCloudRemoteActivationIntent.exists(feedURL: feedURL, in: fresh))
    }

    func testFollowIntentReadFailureAbortsRemoteDeletionFailClosed() async throws {
        enum IntentReadFailure: Error { case injected }
        let app = try makeApplicationContainerWithEpisode(position: 30)
        let projection = try makeProjectionContainer()
        let tombstone = CloudPodcastProjection()
        tombstone.feedURL = "https://example.com/feed"
        tombstone.title = "Old remote state"
        tombstone.deletedAt = Date.distantFuture
        projection.mainContext.insert(tombstone)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone",
            pendingFollowFeedURLs: { _ in throw IntentReadFailure.injected }
        )

        do {
            try await coordinator.reconcile()
            XCTFail("A critical intent read failure must abort remote application")
        } catch IntentReadFailure.injected { }

        let check = ModelContext(app)
        XCTAssertEqual(try check.fetchCount(FetchDescriptor<Podcast>()), 1)
        XCTAssertEqual(try check.fetchCount(FetchDescriptor<Episode>()), 1)
        XCTAssertNotNil(tombstone.deletedAt)
    }

    func testRepeatedReconciliationSchedulesOneDelayedRemoteDelete() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 30)
        let projection = try makeProjectionContainer()
        let tombstone = CloudPodcastProjection()
        tombstone.feedURL = "https://example.com/feed"
        tombstone.title = "Show"
        tombstone.deletedAt = Date.distantFuture
        tombstone.modifiedAt = Date.distantFuture
        tombstone.sourceDeviceID = "mac"
        projection.mainContext.insert(tombstone)
        try projection.mainContext.save()
        let center = NotificationCenter()
        var notificationCount = 0
        let token = center.addObserver(
            forName: .earshotWillDeleteEpisodes,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { notificationCount += 1 }
        }
        defer { center.removeObserver(token) }
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: center,
            deviceID: "phone",
            remotePodcastDeletionDelayNanoseconds: 20_000_000
        )

        try await coordinator.reconcile()
        try await coordinator.reconcile()

        XCTAssertEqual(notificationCount, 1)
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Podcast>()), 1)

        try await Task.sleep(nanoseconds: 40_000_000)

        XCTAssertEqual(notificationCount, 1)
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Podcast>()), 0)
    }

    func testDuplicateCloudRowsConvergeToNewestRecord() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let older = CloudPodcastProjection()
        older.feedURL = "https://example.com/feed.xml"
        older.title = "Older"
        older.modifiedAt = Date(timeIntervalSince1970: 100)
        let newer = CloudPodcastProjection()
        newer.feedURL = "HTTPS://EXAMPLE.COM:443/feed.xml#ignored"
        newer.title = "Newer"
        newer.modifiedAt = Date(timeIntervalSince1970: 200)
        projection.mainContext.insert(older)
        projection.mainContext.insert(newer)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )

        try await coordinator.reconcile()

        XCTAssertEqual(
            try projection.mainContext.fetchCount(
                FetchDescriptor<CloudPodcastProjection>()
            ),
            1
        )
        XCTAssertEqual(
            try app.mainContext.fetch(FetchDescriptor<Podcast>()).first?.title,
            "Newer"
        )
    }

    func testMatchingSubscriptionsDoNotSaveAndRealChangesStillCommit() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let mark = Date(timeIntervalSince1970: 500)
        for suffix in ["same", "older", "changed"] {
            let feed = "https://example.test/\(suffix)"
            let podcast = Podcast(feedURL: feed, title: suffix, createdAt: mark, lastSeenPubDate: mark)
            app.mainContext.insert(podcast)
            let remote = CloudPodcastProjection()
            remote.feedURL = feed
            remote.title = suffix
            remote.createdAt = mark
            remote.lastSeenPubDate = suffix == "older" ? mark.addingTimeInterval(-10) : mark
            remote.inboxExcluded = suffix == "changed"
            projection.mainContext.insert(remote)
        }
        try app.mainContext.save()
        try projection.mainContext.save()
        let writes = Mutex(0)
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "fixture",
            remoteSubscriptionSave: { context in
                try context.save()
                writes.withLock { $0 += 1 }
            }
        )
        try await coordinator.reconcile()
        XCTAssertEqual(writes.withLock { $0 }, 1, "Only the Inbox exclusion changes the local subscription")
        try await coordinator.reconcile()
        XCTAssertEqual(writes.withLock { $0 }, 1, "An identical pass must not save each subscription again")
        let local = try ModelContext(app).fetch(FetchDescriptor<Podcast>())
        XCTAssertEqual(local.filter(\.inboxExcluded).map(\.title), ["changed"])
        XCTAssertEqual(local.count, 3)
        XCTAssertTrue(local.allSatisfy { $0.lastSeenPubDate == mark })
        let remote = try ModelContext(projection).fetch(FetchDescriptor<CloudPodcastProjection>())
        XCTAssertEqual(remote.count, 3)
        XCTAssertTrue(remote.allSatisfy { $0.lastSeenPubDate == mark })
    }

    func testReconciliationNeverRewindsFeedHighWaterMark() async throws {
        let app = try makeApplicationContainer()
        let localMark = Date(timeIntervalSince1970: 300)
        let local = Podcast(
            feedURL: "https://example.com/feed.xml",
            title: "Show",
            lastSeenPubDate: localMark
        )
        app.mainContext.insert(local)
        try app.mainContext.save()

        let projection = try makeProjectionContainer()
        let cloudMark = Date(timeIntervalSince1970: 100)
        let cloud = CloudPodcastProjection()
        cloud.feedURL = local.feedURL
        cloud.title = local.title
        cloud.lastSeenPubDate = cloudMark
        projection.mainContext.insert(cloud)
        try projection.mainContext.save()

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )

        try await coordinator.reconcile()
        let refreshedLocal = try XCTUnwrap(
            ModelContext(app).fetch(FetchDescriptor<Podcast>()).first
        )
        let refreshedCloud = try XCTUnwrap(
            ModelContext(projection).fetch(FetchDescriptor<CloudPodcastProjection>()).first
        )

        XCTAssertEqual(refreshedLocal.lastSeenPubDate, localMark)
        XCTAssertEqual(refreshedCloud.lastSeenPubDate, localMark)
    }

    func testReconciliationAdvancesLocalFeedHighWaterMarkFromCloud() async throws {
        let app = try makeApplicationContainer()
        let localMark = Date(timeIntervalSince1970: 100)
        let local = Podcast(
            feedURL: "https://example.com/feed.xml",
            title: "Show",
            lastSeenPubDate: localMark
        )
        app.mainContext.insert(local)
        try app.mainContext.save()

        let projection = try makeProjectionContainer()
        let cloudMark = Date(timeIntervalSince1970: 300)
        let cloud = CloudPodcastProjection()
        cloud.feedURL = local.feedURL
        cloud.title = local.title
        cloud.lastSeenPubDate = cloudMark
        projection.mainContext.insert(cloud)
        try projection.mainContext.save()

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )

        try await coordinator.reconcile()
        let refreshedLocal = try XCTUnwrap(
            ModelContext(app).fetch(FetchDescriptor<Podcast>()).first
        )

        XCTAssertEqual(refreshedLocal.lastSeenPubDate, cloudMark)
        XCTAssertEqual(cloud.lastSeenPubDate, cloudMark)
    }

    func testRemoteFeedMarkDoesNotHideLocallyMissingRecentEpisodes() async throws {
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/synced-feed.xml"
        let earlier = Date(timeIntervalSince1970: 1_700_000_000)
        let missingDate = earlier.addingTimeInterval(60)
        let remoteMark = earlier.addingTimeInterval(120)
        let local = Podcast(feedURL: feedURL, title: "Show", lastSeenPubDate: earlier)
        let saved = Episode(
            guid: "saved", title: "Saved", audioURL: "https://example.com/saved.mp3",
            pubDate: earlier
        )
        saved.podcast = local
        saved.positionSeconds = 37
        saved.inboxDismissed = true
        let played = Episode(
            guid: "played", title: "Played", audioURL: "https://example.com/played.mp3",
            pubDate: earlier.addingTimeInterval(-60)
        )
        played.podcast = local
        played.status = .played
        played.inboxDismissed = true
        app.mainContext.insert(local)
        app.mainContext.insert(saved)
        app.mainContext.insert(played)
        try app.mainContext.save()

        let projection = try makeProjectionContainer()
        let remote = CloudPodcastProjection()
        remote.feedURL = feedURL
        remote.title = "Show"
        remote.lastSeenPubDate = remoteMark
        projection.mainContext.insert(remote)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "second-device"
        )
        try await coordinator.reconcile()
        XCTAssertEqual(
            try ModelContext(app).fetch(FetchDescriptor<Podcast>()).first?.lastSeenPubDate,
            remoteMark
        )

        let parsed = ParsedFeed(
            title: "Show", artworkURL: nil, description: nil, author: nil,
            websiteURL: nil, language: nil, category: nil,
            episodes: [
                ParsedEpisode(guid: "played", title: "Played", audioURL: "https://example.com/played.mp3",
                              description: nil, pubDate: earlier.addingTimeInterval(-60), durationSeconds: nil),
                ParsedEpisode(guid: "saved", title: "Saved", audioURL: "https://example.com/saved.mp3",
                              description: nil, pubDate: earlier, durationSeconds: nil),
                ParsedEpisode(guid: "missing", title: "Missing", audioURL: "https://example.com/missing.mp3",
                              description: nil, pubDate: missingDate, durationSeconds: nil),
                ParsedEpisode(guid: "remote-latest", title: "Latest", audioURL: "https://example.com/latest.mp3",
                              description: nil, pubDate: remoteMark, durationSeconds: nil),
            ]
        )
        let feed = ProjectionRefreshFeed(parsed)
        let first = try await FeedRefreshActor(modelContainer: app).refreshOne(
            feedURL: feedURL, feed: feed, autoQueueEnabled: true
        )
        let rows = try ModelContext(app).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(Set(rows.map(\.guid)), ["played", "saved", "missing", "remote-latest"])
        XCTAssertEqual(first?.added, 0, "Remote-known rows must not announce as new")
        XCTAssertTrue(rows.filter { $0.guid == "missing" || $0.guid == "remote-latest" }.allSatisfy(\.inboxDismissed))
        let preserved = try XCTUnwrap(rows.first { $0.guid == "saved" })
        XCTAssertFalse(preserved.isPlayed)
        XCTAssertEqual(preserved.positionSeconds, 37)
        XCTAssertTrue(try XCTUnwrap(rows.first { $0.guid == "played" }).isPlayed)
        XCTAssertEqual(try ModelContext(app).fetchCount(FetchDescriptor<QueueItem>()), 0)

        let again = try await FeedRefreshActor(modelContainer: app).refreshOne(
            feedURL: feedURL, feed: feed, autoQueueEnabled: true
        )
        XCTAssertEqual(again?.added, 0)
        XCTAssertEqual(try ModelContext(app).fetchCount(FetchDescriptor<Episode>()), 4)
    }

    func testSingleFeedRecoveryAppliesPreviouslyImportedPlayedState() async throws {
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/recovered-played.xml"
        let oldMark = Date(timeIntervalSince1970: 1_700_000_000)
        let missingDate = oldMark.addingTimeInterval(60)
        let remoteMark = oldMark.addingTimeInterval(120)
        let podcast = Podcast(feedURL: feedURL, title: "Show", lastSeenPubDate: oldMark)
        let known = Episode(
            guid: "known", title: "Known", audioURL: "https://example.com/known.mp3",
            pubDate: oldMark
        )
        known.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(known)
        try app.mainContext.save()

        let projection = try makeProjectionContainer()
        let remote = CloudPodcastProjection()
        remote.feedURL = feedURL
        remote.title = "Show"
        remote.lastSeenPubDate = remoteMark
        projection.mainContext.insert(remote)
        let remotePlayed = CloudEpisodeStateProjection()
        remotePlayed.feedURL = feedURL
        remotePlayed.episodeGUID = "missing"
        remotePlayed.sourceDeviceID = "first-device"
        remotePlayed.isPlayed = true
        remotePlayed.playedUpdatedAt = Date.now
        projection.mainContext.insert(remotePlayed)
        try projection.mainContext.save()

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: .default, deviceID: "second-device"
        )
        try await coordinator.start()
        defer { Task { await coordinator.stop() } }
        let catalogEvents = Mutex(0)
        await coordinator.setCatalogNotificationCheckpointForTesting {
            catalogEvents.withLock { $0 += 1 }
        }

        let parsed = ParsedFeed(
            title: "Show", artworkURL: nil, description: nil, author: nil,
            websiteURL: nil, language: nil, category: nil,
            episodes: [
                ParsedEpisode(guid: "known", title: "Known", audioURL: "https://example.com/known.mp3",
                              description: nil, pubDate: oldMark, durationSeconds: nil),
                ParsedEpisode(guid: "missing", title: "Missing", audioURL: "https://example.com/missing.mp3",
                              description: nil, pubDate: missingDate, durationSeconds: nil),
                ParsedEpisode(guid: "latest", title: "Latest", audioURL: "https://example.com/latest.mp3",
                              description: nil, pubDate: remoteMark, durationSeconds: nil),
            ]
        )
        let outcome = try await SubscriptionRepository(
            context: app.mainContext, feed: ProjectionRefreshFeed(parsed)
        ).refresh(podcast)
        XCTAssertEqual(outcome.added, 0)
        XCTAssertEqual(outcome.recoveredLocalCount, 2)

        for _ in 0..<400 where catalogEvents.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertGreaterThan(catalogEvents.withLock { $0 }, 0)
        var reconciliationIdle = false
        for _ in 0..<400 {
            reconciliationIdle = await coordinator.reconciliationIsIdleForTesting()
            if reconciliationIdle { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let reconciliationState = await coordinator.reconciliationStateForTesting()
        XCTAssertTrue(reconciliationIdle,
                      "Catalog reconciliation must finish (\(reconciliationState), " +
                      "catalog events: \(catalogEvents.withLock { $0 }))")
        let recovered = try ModelContext(app).fetch(FetchDescriptor<Episode>())
            .first { $0.guid == "missing" }
        XCTAssertTrue(recovered?.isPlayed == true,
                      "Single-feed recovery must apply the prior remote Played contribution")
        XCTAssertTrue(recovered?.inboxDismissed == true)
        await coordinator.stop()
    }

    func testCatalogChangeSchedulesReconciliationAtUtilityPriority() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let center = NotificationCenter()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection, center: center
        )
        try await coordinator.start(performInitialReconciliation: false)
        defer { Task { await coordinator.stop() } }

        let scheduledPriority = Mutex<TaskPriority?>(nil)
        await coordinator.setScheduledReconciliationCheckpointForTesting {
            scheduledPriority.withLock { $0 = Task.currentPriority }
        }
        center.post(name: .earshotInboxDidChange, object: nil)
        for _ in 0..<400 where scheduledPriority.withLock({ $0 }) == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(scheduledPriority.withLock { $0 }, .utility,
                       "A catalog update must schedule utility-priority reconciliation")
        await coordinator.stop()
    }

    func testCatalogChangeDuringRemoteReconciliationAppliesNewEpisodeState() async throws {
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/overlap.xml"
        let podcast = Podcast(feedURL: feedURL, title: "Show")
        app.mainContext.insert(podcast)
        try app.mainContext.save()

        let projection = try makeProjectionContainer()
        let remotePodcast = CloudPodcastProjection()
        remotePodcast.feedURL = feedURL
        remotePodcast.title = "Show"
        projection.mainContext.insert(remotePodcast)
        let remotePlayed = CloudEpisodeStateProjection()
        remotePlayed.feedURL = feedURL
        remotePlayed.episodeGUID = "new"
        remotePlayed.sourceDeviceID = "first-device"
        remotePlayed.isPlayed = true
        remotePlayed.playedUpdatedAt = .now
        projection.mainContext.insert(remotePlayed)
        try projection.mainContext.save()

        let center = NotificationCenter()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: center, deviceID: "second-device"
        )
        try await coordinator.start(performInitialReconciliation: false)
        let gate = QueueApplicationRaceGate()
        let reconciliationCount = Mutex(0)
        let catalogNotificationCount = Mutex(0)
        await coordinator.setFinalReconciliationCheckpointForTesting {
            let isFirst = reconciliationCount.withLock { count in
                count += 1
                return count == 1
            }
            if isFirst { await gate.pause() }
        }
        await coordinator.setCatalogNotificationCheckpointForTesting {
            catalogNotificationCount.withLock { $0 += 1 }
        }

        let initialReconciliation = Task { try await coordinator.reconcile() }
        for _ in 0..<500 where reconciliationCount.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        guard reconciliationCount.withLock({ $0 }) == 1 else {
            XCTFail("The initial reconciliation did not reach its final checkpoint")
            await coordinator.stop()
            return
        }

        let episode = Episode(
            guid: "new", title: "New", audioURL: "https://example.com/new.mp3",
            pubDate: .now
        )
        episode.podcast = podcast
        app.mainContext.insert(episode)
        try app.mainContext.save()
        center.post(name: .earshotInboxDidChange, object: nil)
        for _ in 0..<200 where catalogNotificationCount.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(catalogNotificationCount.withLock { $0 }, 1)

        await gate.resume()
        try await initialReconciliation.value
        var reconciliationIdle = false
        for _ in 0..<400 {
            reconciliationIdle = await coordinator.reconciliationIsIdleForTesting()
            if reconciliationIdle { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(reconciliationIdle, "Deferred catalog reconciliation must finish")
        let recovered = try ModelContext(app).fetch(FetchDescriptor<Episode>())
            .first { $0.guid == "new" }
        XCTAssertTrue(recovered?.isPlayed == true,
                      "A catalog change during reconciliation must apply prior remote Played state")
        await coordinator.stop()
    }

    func testRemoteFeedGapRecoversInBoundedBatchesWithSameDateAndOutOfOrderFeed() async throws {
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/batched-sync.xml"
        let localMark = Date(timeIntervalSince1970: 1_700_000_000)
        let remoteMark = localMark.addingTimeInterval(120)
        let podcast = Podcast(feedURL: feedURL, title: "Batched", lastSeenPubDate: localMark)
        let existing = Episode(
            guid: "existing", title: "Existing", audioURL: "https://example.com/existing.mp3",
            pubDate: localMark
        )
        existing.podcast = podcast
        existing.inboxDismissed = true
        app.mainContext.insert(podcast)
        app.mainContext.insert(existing)
        try app.mainContext.save()

        let projection = try makeProjectionContainer()
        let remote = CloudPodcastProjection()
        remote.feedURL = feedURL
        remote.title = "Batched"
        remote.lastSeenPubDate = remoteMark
        projection.mainContext.insert(remote)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "second-device"
        )
        try await coordinator.reconcile()

        let items = (0..<13).reversed().map { index in
            ParsedEpisode(
                guid: "missing-\(index)", title: "Missing \(index)",
                audioURL: "https://example.com/\(index).mp3", description: nil,
                pubDate: index.isMultiple(of: 2)
                    ? localMark : localMark.addingTimeInterval(60),
                durationSeconds: nil
            )
        }
        let parsed = ParsedFeed(
            title: "Batched", artworkURL: nil, description: nil, author: nil,
            websiteURL: nil, language: nil, category: nil,
            episodes: items + [
                ParsedEpisode(
                    guid: "existing", title: "Existing",
                    audioURL: "https://example.com/existing.mp3", description: nil,
                    pubDate: localMark, durationSeconds: nil
                )
            ]
        )
        let feed = ProjectionRefreshFeed(parsed)
        let refresh = FeedRefreshActor(modelContainer: app)
        let first = try await refresh.refreshOne(
            feedURL: feedURL, feed: feed, autoQueueEnabled: true
        )
        XCTAssertEqual(first?.added, 0)
        XCTAssertEqual(try ModelContext(app).fetchCount(FetchDescriptor<Episode>()), 11)
        XCTAssertNotNil(try PendingRemoteFeedGap.range(feedURL: feedURL, in: ModelContext(app)))

        let second = try await refresh.refreshOne(
            feedURL: feedURL, feed: feed, autoQueueEnabled: true
        )
        XCTAssertEqual(second?.added, 0)
        let rows = try ModelContext(app).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(rows.count, 14)
        XCTAssertEqual(Set(rows.map(\.guid)), Set(["existing"] + (0..<13).map { "missing-\($0)" }))
        XCTAssertTrue(rows.allSatisfy(\.inboxDismissed))
        XCTAssertEqual(try ModelContext(app).fetchCount(FetchDescriptor<QueueItem>()), 0)
        XCTAssertNil(try PendingRemoteFeedGap.range(feedURL: feedURL, in: ModelContext(app)))
    }

    func testOrdinaryConditionalRefreshFetchesBodyForPendingRemoteGap() async throws {
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/conditional-gap.xml"
        let oldMark = Date(timeIntervalSince1970: 1_700_000_000)
        let remoteMark = oldMark.addingTimeInterval(60)
        let podcast = Podcast(feedURL: feedURL, title: "Conditional", lastSeenPubDate: remoteMark)
        let existing = Episode(
            guid: "existing", title: "Existing", audioURL: "https://example.com/old.mp3",
            pubDate: oldMark
        )
        existing.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(existing)
        try PendingRemoteFeedGap.recordAdvance(
            from: oldMark, to: remoteMark, feedURL: feedURL, in: app.mainContext
        )
        try FeedRefreshValidatorStore.set(
            FeedHTTPValidators(etag: "\"previous\"", lastModified: nil, representationURL: nil),
            feedURL: feedURL, in: app.mainContext
        )
        try app.mainContext.save()

        let parsed = ParsedFeed(
            title: "Conditional", artworkURL: nil, description: nil, author: nil,
            websiteURL: nil, language: nil, category: nil, episodes: [
                ParsedEpisode(
                    guid: "existing", title: "Existing", audioURL: "https://example.com/old.mp3",
                    description: nil, pubDate: oldMark, durationSeconds: nil
                ),
                ParsedEpisode(
                    guid: "missing", title: "Missing", audioURL: "https://example.com/new.mp3",
                    description: nil, pubDate: remoteMark, durationSeconds: nil
                )
            ]
        )
        let feed = ConditionalProjectionRefreshFeed(parsed)
        let report = await FeedRefreshActor(modelContainer: app).refreshAllReport(
            feed: feed, autoQueueEnabled: false, trigger: .backgroundTask,
            isCancelled: { false }, onProgress: { _, _ in }
        )
        XCTAssertEqual(report.failed, 0)
        XCTAssertEqual(report.results.count, 1)
        XCTAssertFalse(report.results[0].wasNotModified)
        let receivedConditionalRequest = await feed.receivedConditionalRequest()
        let requestCount = await feed.requestCount()
        XCTAssertFalse(receivedConditionalRequest)
        XCTAssertEqual(requestCount, 1)
        let rows = try ModelContext(app).fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(Set(rows.map(\.guid)), ["existing", "missing"])
        XCTAssertEqual(report.results[0].outcome.added, 0)
    }

    func testTruncatedFeedKeepsRecoveryUntilOlderPageAppears() async throws {
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/truncated-gap.xml"
        let oldMark = Date(timeIntervalSince1970: 1_700_000_000)
        let remoteMark = oldMark.addingTimeInterval(90)
        let podcast = Podcast(feedURL: feedURL, title: "Truncated", lastSeenPubDate: remoteMark)
        let existing = Episode(
            guid: "existing", title: "Existing", audioURL: "https://example.com/old.mp3",
            pubDate: oldMark
        )
        existing.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(existing)
        try PendingRemoteFeedGap.recordAdvance(
            from: oldMark, to: remoteMark, feedURL: feedURL, in: app.mainContext
        )
        try app.mainContext.save()
        func item(_ guid: String, _ date: Date) -> ParsedEpisode {
            ParsedEpisode(
                guid: guid, title: guid, audioURL: "https://example.com/\(guid).mp3",
                description: nil, pubDate: date, durationSeconds: nil
            )
        }
        func feed(_ items: [ParsedEpisode]) -> ProjectionRefreshFeed {
            ProjectionRefreshFeed(ParsedFeed(
                title: "Truncated", artworkURL: nil, description: nil, author: nil,
                websiteURL: nil, language: nil, category: nil, episodes: items
            ))
        }
        let refresh = FeedRefreshActor(modelContainer: app)
        let first = try await refresh.refreshOne(
            feedURL: feedURL, feed: feed([item("recent", remoteMark)]), autoQueueEnabled: false
        )
        XCTAssertEqual(first?.added, 0)
        XCTAssertNotNil(try PendingRemoteFeedGap.range(feedURL: feedURL, in: ModelContext(app)))

        let second = try await refresh.refreshOne(
            feedURL: feedURL,
            feed: feed([
                item("recent", remoteMark), item("older-missing", oldMark.addingTimeInterval(30)),
                item("existing", oldMark)
            ]),
            autoQueueEnabled: false
        )
        XCTAssertEqual(second?.added, 0)
        XCTAssertEqual(Set(try ModelContext(app).fetch(FetchDescriptor<Episode>()).map(\.guid)),
                       ["existing", "recent", "older-missing"])
        XCTAssertNil(try PendingRemoteFeedGap.range(feedURL: feedURL, in: ModelContext(app)))
    }

    func testFutureRemoteMarkKeepsRecoveryJournal() async throws {
        let app = try makeApplicationContainer()
        let feedURL = "https://example.com/future-gap.xml"
        let oldMark = Date.now.addingTimeInterval(-120)
        let remoteMark = Date.now.addingTimeInterval(3_600)
        let podcast = Podcast(feedURL: feedURL, title: "Future", lastSeenPubDate: remoteMark)
        let existing = Episode(
            guid: "existing", title: "Existing", audioURL: "https://example.com/old.mp3",
            pubDate: oldMark
        )
        existing.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(existing)
        try PendingRemoteFeedGap.recordAdvance(
            from: oldMark, to: remoteMark, feedURL: feedURL, in: app.mainContext
        )
        try app.mainContext.save()
        let parsed = ParsedFeed(
            title: "Future", artworkURL: nil, description: nil, author: nil,
            websiteURL: nil, language: nil, category: nil, episodes: [
                ParsedEpisode(guid: "existing", title: "Existing", audioURL: "https://example.com/old.mp3",
                              description: nil, pubDate: oldMark, durationSeconds: nil),
                ParsedEpisode(guid: "future", title: "Future", audioURL: "https://example.com/future.mp3",
                              description: nil, pubDate: remoteMark, durationSeconds: nil)
            ]
        )
        _ = try await FeedRefreshActor(modelContainer: app).refreshOne(
            feedURL: feedURL, feed: ProjectionRefreshFeed(parsed), autoQueueEnabled: false
        )
        XCTAssertNotNil(try PendingRemoteFeedGap.range(feedURL: feedURL, in: ModelContext(app)))
        XCTAssertEqual(try ModelContext(app).fetchCount(FetchDescriptor<Episode>()), 1)
    }

    func testPublishingLegacyDuplicateLocalFeedURLsDoesNotTrap() async throws {
        let app = try makeApplicationContainer()
        app.mainContext.insert(Podcast(
            feedURL: "https://example.com/feed.xml",
            title: "First",
            createdAt: Date(timeIntervalSince1970: 100)
        ))
        app.mainContext.insert(Podcast(
            feedURL: "HTTPS://EXAMPLE.COM:443/feed.xml#duplicate",
            title: "Second",
            createdAt: Date(timeIntervalSince1970: 200)
        ))
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )

        try await coordinator.publishLocalSubscriptionChanges()

        let rows = try projection.mainContext.fetch(
            FetchDescriptor<CloudPodcastProjection>()
        )
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].title, "First")
    }

    func testEverywhereDeleteIntentPrecedesApplicationStoreDeletion() async throws {
        let app = try makeApplicationContainer()
        app.mainContext.insert(Podcast(
            feedURL: "https://example.com/feed.xml",
            title: "Podcast"
        ))
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )
        try await coordinator.reconcile()
        let deletionDate = Date(timeIntervalSince1970: 1_800_000_001)
        let episodeRow = episodeStateRow(device: "phone", position: 90, updatedAt: 100)
        projection.mainContext.insert(episodeRow)
        try projection.mainContext.save()

        try await coordinator.markAllSubscriptionsDeleted(now: deletionDate)
        let refreshedProjectionContext = ModelContext(projection)

        let row = try XCTUnwrap(
            refreshedProjectionContext.fetch(
                FetchDescriptor<CloudPodcastProjection>()
            ).first
        )
        XCTAssertEqual(row.deletedAt, deletionDate)
        XCTAssertEqual(
            try refreshedProjectionContext.fetch(
                FetchDescriptor<CloudEpisodeStateProjection>()
            ).first?.deletedAt,
            deletionDate
        )

        let freshApplicationStore = try makeApplicationContainer()
        let restarted = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: freshApplicationStore,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )
        try await restarted.reconcile()
        XCTAssertEqual(
            try freshApplicationStore.mainContext.fetchCount(FetchDescriptor<Podcast>()),
            0
        )
    }

    func testFailedResetPreparationDoesNotLeakPartialTombstonesIntoLaterSave() async throws {
        enum Failure: Error { case fetch }
        let app = try makeApplicationContainer()
        let feed = "https://example.com/feed"
        app.mainContext.insert(Podcast(feedURL: feed, title: "Original"))
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.publishLocalSubscriptionChanges()
        do {
            try await coordinator.markAllSubscriptionsDeleted {
                throw Failure.fetch
            }
            XCTFail("A failed fetch must abort the reset")
        } catch is Failure { } catch {
            XCTFail("Unexpected error: \(error)")
        }
        let state = try await coordinator.projectionStateForTesting(feedURL: feed)
        XCTAssertFalse(state.0)
        XCTAssertNil(state.2)
        // A later unrelated save must not publish the abandoned deletion.
        try await coordinator.stageProjectionChangeForTesting(feedURL: feed, title: "Updated")
        try await coordinator.saveProjectionContextForTesting()
        let row = try XCTUnwrap(ModelContext(projection).fetch(FetchDescriptor<CloudPodcastProjection>()).first)
        XCTAssertEqual(row.title, "Updated")
        XCTAssertNil(row.deletedAt)
    }

    func testResetPreservesDirtySharedProjectionWorkWithoutPublishingIt() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let feed = "https://example.com/feed"
        let existing = CloudPodcastProjection()
        existing.feedURL = feed
        existing.title = "Saved"
        projection.mainContext.insert(existing)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.stageProjectionChangeForTesting(feedURL: feed, title: "Unsaved")
        do {
            try await coordinator.markAllSubscriptionsDeleted()
            XCTFail("Dirty projection work must block reset preparation")
        } catch CloudProjectionCoordinator.ResetProjectionError.uncommittedProjectionChanges { } catch {
            XCTFail("Unexpected error: \(error)")
        }
        let staged = try await coordinator.projectionStateForTesting(feedURL: feed)
        XCTAssertTrue(staged.0)
        XCTAssertEqual(staged.1, "Unsaved")
        XCTAssertNil(staged.2)
        let saved = try XCTUnwrap(ModelContext(projection).fetch(FetchDescriptor<CloudPodcastProjection>()).first)
        XCTAssertEqual(saved.title, "Saved")
        XCTAssertNil(saved.deletedAt)
        try await coordinator.saveProjectionContextForTesting()
        let after = try XCTUnwrap(ModelContext(projection).fetch(FetchDescriptor<CloudPodcastProjection>()).first)
        XCTAssertEqual(after.title, "Unsaved")
        XCTAssertNil(after.deletedAt)
    }

    func testResetSaveFailureDoesNotLeakTombstonesIntoLaterWritableContext() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "projection-reset-readonly-\(UUID().uuidString)", isDirectory: true
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("projection.store")
        let feed = "https://example.com/feed"
        try autoreleasepool {
            let seed = try makeOnDiskProjectionContainer(at: url)
            let row = CloudPodcastProjection()
            row.feedURL = feed
            row.title = "Saved"
            seed.mainContext.insert(row)
            try seed.mainContext.save()
        }
        let app = try makeApplicationContainer()
        let readonly = try makeOnDiskProjectionContainer(at: url, readOnly: true)
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: readonly,
            center: NotificationCenter(), deviceID: "phone"
        )
        let reachedSave = Mutex(false)
        await coordinator.setResetSaveCheckpointForTesting { reachedSave.withLock { $0 = true } }
        do {
            try await coordinator.markAllSubscriptionsDeleted()
            XCTFail("A read-only store must reject the deletion save")
        } catch { }
        XCTAssertTrue(reachedSave.withLock { $0 }, "Failure must occur at the save boundary")
        let state = try await coordinator.projectionStateForTesting(feedURL: feed)
        XCTAssertFalse(state.0)
        XCTAssertEqual(state.1, "Saved")
        XCTAssertNil(state.2)
        let writable = try makeOnDiskProjectionContainer(at: url)
        let context = ModelContext(writable)
        let row = try XCTUnwrap(context.fetch(FetchDescriptor<CloudPodcastProjection>()).first)
        XCTAssertNil(row.deletedAt)
        row.title = "Later update"
        try context.save()
        let after = try XCTUnwrap(ModelContext(writable).fetch(FetchDescriptor<CloudPodcastProjection>()).first)
        XCTAssertEqual(after.title, "Later update")
        XCTAssertNil(after.deletedAt)
    }

    func testResetSuccessfulSaveRefreshesPreviouslyCachedProjection() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let row = CloudPodcastProjection()
        row.feedURL = "https://example.com/feed"
        projection.mainContext.insert(row)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        let before = try await coordinator.projectionStateForTesting(feedURL: row.feedURL)
        XCTAssertNil(before.2)
        let date = Date(timeIntervalSince1970: 1_800_000_004)
        try await coordinator.markAllSubscriptionsDeleted(now: date)
        let after = try await coordinator.projectionStateForTesting(feedURL: row.feedURL, refresh: true)
        XCTAssertFalse(after.0)
        XCTAssertEqual(after.2, date)
    }

    func testEverywhereDeleteIsIdempotentAndTombstonesEveryLibraryProjection() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )
        let podcast = CloudPodcastProjection()
        podcast.feedURL = "https://example.com/feed"
        let episode = episodeStateRow(device: "phone", position: 30, updatedAt: 10)
        let queue = CloudQueueItemProjection()
        queue.feedURL = "https://example.com/feed"
        queue.episodeGUID = "episode"
        queue.sourceDeviceID = "phone"
        queue.isQueued = true
        let bookmark = CloudBookmarkProjection()
        bookmark.bookmarkID = "bookmark"
        bookmark.feedURL = "https://example.com/feed"
        bookmark.episodeGUID = "episode"
        let session = CloudListeningSessionProjection()
        session.sessionID = "session"
        session.feedURL = "https://example.com/feed"
        let folder = CloudFolderProjection()
        folder.folderID = "folder"
        projection.mainContext.insert(podcast)
        projection.mainContext.insert(episode)
        projection.mainContext.insert(queue)
        projection.mainContext.insert(bookmark)
        projection.mainContext.insert(session)
        projection.mainContext.insert(folder)
        try projection.mainContext.save()
        let deletionDate = Date(timeIntervalSince1970: 500)

        try await coordinator.markAllSubscriptionsDeleted(now: deletionDate)
        try await coordinator.markAllSubscriptionsDeleted(now: Date(timeIntervalSince1970: 600))
        let refreshed = ModelContext(projection)

        XCTAssertEqual(
            try refreshed.fetch(FetchDescriptor<CloudPodcastProjection>()).first?.deletedAt,
            deletionDate
        )
        XCTAssertEqual(
            try refreshed.fetch(FetchDescriptor<CloudEpisodeStateProjection>()).first?.deletedAt,
            deletionDate
        )
        let refreshedQueue = try XCTUnwrap(
            refreshed.fetch(FetchDescriptor<CloudQueueItemProjection>()).first
        )
        XCTAssertEqual(refreshedQueue.deletedAt, deletionDate)
        XCTAssertFalse(refreshedQueue.isQueued)
        XCTAssertEqual(
            try refreshed.fetch(FetchDescriptor<CloudBookmarkProjection>()).first?.deletedAt,
            deletionDate
        )
        XCTAssertEqual(
            try refreshed.fetch(FetchDescriptor<CloudListeningSessionProjection>()).first?.deletedAt,
            deletionDate
        )
        XCTAssertEqual(
            try refreshed.fetch(FetchDescriptor<CloudFolderProjection>()).first?.deletedAt,
            deletionDate
        )
    }

    func testEpisodeProjectionContainsOnlyMeaningfulUserState() async throws {
        let app = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        app.mainContext.insert(podcast)
        var meaningful: [Episode] = []
        for index in 0..<1_000 {
            let episode = Episode(
                guid: "episode-\(index)", title: "Episode \(index)",
                audioURL: "https://example.com/\(index).mp3"
            )
            episode.podcast = podcast
            app.mainContext.insert(episode)
            if index == 42 || index == 73 { meaningful.append(episode) }
        }
        meaningful[0].positionSeconds = 120
        meaningful[1].isPlayed = true
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )

        try await coordinator.reconcile()

        let rows = try projection.mainContext.fetch(
            FetchDescriptor<CloudEpisodeStateProjection>()
        )
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(Set(rows.map(\.episodeGUID)), ["episode-42", "episode-73"])
    }

    func testStaleProgressCannotMovePlaybackBackward() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 200)
        let projection = try makeProjectionContainer()
        let phone = episodeStateRow(device: "phone", position: 200, updatedAt: 200)
        let staleMac = episodeStateRow(device: "mac", position: 100, updatedAt: 100)
        projection.mainContext.insert(phone)
        projection.mainContext.insert(staleMac)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )

        try await coordinator.reconcile()

        XCTAssertEqual(try XCTUnwrap(applicationEpisode(in: app)).positionSeconds, 200)
    }

    func testExplicitRewindOverridesOlderProgressThenLaterProgressAdvances() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 200)
        let projection = try makeProjectionContainer()
        let stale = episodeStateRow(device: "phone", position: 200, updatedAt: 100)
        let rewind = episodeStateRow(device: "mac", position: 50, updatedAt: 200)
        rewind.positionResetAt = Date(timeIntervalSince1970: 200)
        projection.mainContext.insert(stale)
        projection.mainContext.insert(rewind)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )

        try await coordinator.reconcile()
        XCTAssertEqual(try XCTUnwrap(applicationEpisode(in: app)).positionSeconds, 50)

        rewind.positionSeconds = 80
        rewind.positionUpdatedAt = Date(timeIntervalSince1970: 300)
        rewind.modifiedAt = Date(timeIntervalSince1970: 300)
        try projection.mainContext.save()
        try await coordinator.reconcile()
        XCTAssertEqual(try XCTUnwrap(applicationEpisode(in: app)).positionSeconds, 80)
    }

    func testStaleUnplayedDeviceCannotUndoNewerPlayedStateWithoutExplicitAction() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 100)
        let projection = try makeProjectionContainer()
        let played = episodeStateRow(device: "phone", position: 0, updatedAt: 200)
        played.isPlayed = true
        projection.mainContext.insert(played)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )

        try await coordinator.reconcile()

        XCTAssertTrue(try XCTUnwrap(applicationEpisode(in: app)).isPlayed)
    }

    func testRemotePositionImportInvalidatesOldLocalListeningPlaceClock() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 10)
        let local = try XCTUnwrap(applicationEpisode(in: app))
        try ListeningPlacesEventJournal.stageLocalMutation(
            of: local, in: app.mainContext, deviceID: "phone",
            now: Date(timeIntervalSince1970: 100)
        )
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        projection.mainContext.insert(episodeStateRow(
            device: "other-device", position: 30, updatedAt: 200
        ))
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.reconcile()

        let fresh = ModelContext(app)
        let imported = try XCTUnwrap(fresh.fetch(FetchDescriptor<Episode>()).first)
        XCTAssertEqual(imported.positionSeconds, 30)
        XCTAssertEqual(try ListeningPlacesEventJournal.read(
            for: imported, in: fresh
        ), .unknownLegacy)
        imported.positionSeconds = 10
        try fresh.save() // Deliberately bypass staging: the old event must not reactivate.
        let returned = try XCTUnwrap(ModelContext(app).fetch(FetchDescriptor<Episode>()).first)
        XCTAssertEqual(try ListeningPlacesEventJournal.read(
            for: returned, in: ModelContext(app)
        ), .unknownLegacy)
    }

    func testAcceptedPeerRewindSurvivesOlderCloudAndYieldsToNewerCloudAfterReload() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 300)
        let projection = try makeProjectionContainer()
        let old = episodeStateRow(device: "phone", position: 300, updatedAt: 100)
        projection.mainContext.insert(old)
        try projection.mainContext.save()
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        episode.positionSeconds = 80
        let peer = ListeningPlacesStateEvent(
            id: ListeningPlacesFormat.episodeID(guid: episode.guid, enclosureURL: episode.audioURL),
            positionMilliseconds: 80_000, played: false,
            updatedAt: Date(timeIntervalSince1970: 200), sourceDeviceID: "cast", isReset: true
        )
        try ListeningPlacesEventJournal.stagePeerEvent(peer, for: episode, in: app.mainContext)
        try app.mainContext.save()

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.reconcile()
        let reloaded = try XCTUnwrap(ModelContext(app).fetch(FetchDescriptor<Episode>()).first)
        XCTAssertEqual(reloaded.positionSeconds, 80)
        XCTAssertEqual(try ListeningPlacesEventJournal.read(for: reloaded, in: ModelContext(app)), .event(peer))

        old.positionSeconds = 40
        old.positionUpdatedAt = Date(timeIntervalSince1970: 300)
        old.positionResetAt = old.positionUpdatedAt
        try projection.mainContext.save()
        try await coordinator.reconcile()
        let newer = try XCTUnwrap(ModelContext(app).fetch(FetchDescriptor<Episode>()).first)
        XCTAssertEqual(newer.positionSeconds, 40)
        XCTAssertEqual(try ListeningPlacesEventJournal.read(for: newer, in: ModelContext(app)), .unknownLegacy)
    }

    func testExplicitLocalPlayedSaveSurvivesReconciliationBeforeNotificationPublishes() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 2_400)
        let projection = try makeProjectionContainer()
        let staleOwnRow = episodeStateRow(
            device: "phone", position: 2_400,
            updatedAt: Date.now.addingTimeInterval(-60).timeIntervalSince1970
        )
        projection.mainContext.insert(staleOwnRow)
        try projection.mainContext.save()

        let episode = try XCTUnwrap(applicationEpisode(in: app))
        XCTAssertTrue(QueueRepository(context: app.mainContext).markPlayedAndRemove(episode))
        XCTAssertTrue(episode.isPlayed)
        XCTAssertNotNil(episode.playedAt)
        // A projection import can reach reconciliation before the asynchronous
        // explicit-action notification writes the new own-device contribution.
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.reconcile()

        let stored = try XCTUnwrap(ModelContext(app).fetch(FetchDescriptor<Episode>()).first)
        XCTAssertTrue(stored.isPlayed, "An old own-device projection must not undo a manual completion")
        XCTAssertTrue(stored.inboxDismissed)
        XCTAssertEqual(stored.positionSeconds, 2_400,
                       "Manual Played must preserve the saved checkpoint")
        XCTAssertTrue(try PendingCloudPlayedMutation.records(in: ModelContext(app)).isEmpty)
        let own = try XCTUnwrap(
            ModelContext(projection).fetch(FetchDescriptor<CloudEpisodeStateProjection>()).first
        )
        XCTAssertTrue(own.isPlayed)
    }

    func testNewerRemoteUnplayedActionCanOverridePendingLocalPlayedAction() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 2_400)
        let projection = try makeProjectionContainer()
        let own = episodeStateRow(
            device: "phone", position: 2_400,
            updatedAt: Date.now.addingTimeInterval(-60).timeIntervalSince1970
        )
        projection.mainContext.insert(own)
        try projection.mainContext.save()
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        XCTAssertTrue(QueueRepository(context: app.mainContext).markPlayedAndRemove(episode))

        let newer = episodeStateRow(
            device: "mac", position: 37,
            updatedAt: Date.now.addingTimeInterval(60).timeIntervalSince1970
        )
        newer.isPlayed = false
        newer.positionResetAt = newer.positionUpdatedAt
        projection.mainContext.insert(newer)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.reconcile()

        let stored = try XCTUnwrap(ModelContext(app).fetch(FetchDescriptor<Episode>()).first)
        XCTAssertFalse(stored.isPlayed, "A later explicit remote Unplayed action must remain authoritative")
        XCTAssertEqual(stored.positionSeconds, 37, "An old completion reset must not erase newer remote progress")
        XCTAssertTrue(try PendingCloudPlayedMutation.records(in: ModelContext(app)).isEmpty)
    }

    func testPendingPlayedActionPublishesWhenCatalogRowIsTemporarilyMissing() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 2_400)
        let projection = try makeProjectionContainer()
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        PendingCloudPlayedMutation.stage([episode], played: true, in: app.mainContext)
        try app.mainContext.save()
        app.mainContext.delete(episode)
        try app.mainContext.save()

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.reconcile()

        let row = try XCTUnwrap(
            ModelContext(projection).fetch(FetchDescriptor<CloudEpisodeStateProjection>()).first
        )
        XCTAssertTrue(row.isPlayed)
        XCTAssertEqual(row.positionSeconds, 2_400,
                       "The journal carries the saved place even without the catalog row")
        XCTAssertTrue(try PendingCloudPlayedMutation.records(in: ModelContext(app)).isEmpty)
    }

    func testDelayedOlderPositionSnapshotCannotRewindNewerProjection() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 10)
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        let older = try XCTUnwrap(EpisodeUserStateSnapshot(
            episode: episode, positionSeconds: 50
        ))
        let newer = try XCTUnwrap(EpisodeUserStateSnapshot(
            episode: episode, positionSeconds: 100
        ))
        try await coordinator.publishLocalEpisodeStateChanges(
            snapshots: [newer], now: Date(timeIntervalSince1970: 200)
        )
        try await coordinator.publishLocalEpisodeStateChanges(
            snapshots: [older], now: Date(timeIntervalSince1970: 100)
        )

        let row = try XCTUnwrap(
            ModelContext(projection).fetch(FetchDescriptor<CloudEpisodeStateProjection>()).first
        )
        XCTAssertEqual(row.positionSeconds, 100)
        XCTAssertEqual(row.positionUpdatedAt, Date(timeIntervalSince1970: 200))
        XCTAssertNil(row.positionResetAt)
    }

    func testPendingUnplayedActionKeepsNonzeroSavedPosition() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 2_400)
        let projection = try makeProjectionContainer()
        let own = episodeStateRow(
            device: "phone", position: 0,
            updatedAt: Date.now.addingTimeInterval(-60).timeIntervalSince1970
        )
        own.isPlayed = true
        projection.mainContext.insert(own)
        try projection.mainContext.save()
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        episode.isPlayed = false
        PendingCloudPlayedMutation.stage([episode], played: false, in: app.mainContext)
        try app.mainContext.save()

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.reconcile()

        let stored = try XCTUnwrap(ModelContext(app).fetch(FetchDescriptor<Episode>()).first)
        XCTAssertFalse(stored.isPlayed)
        XCTAssertEqual(stored.positionSeconds, 2_400)
    }

    func testDelayedCompletionCannotResetNewerOwnDevicePosition() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 0)
        let projection = try makeProjectionContainer()
        let now = Date.now
        let own = episodeStateRow(
            device: "phone", position: 45,
            updatedAt: now.addingTimeInterval(60).timeIntervalSince1970
        )
        own.playedUpdatedAt = now.addingTimeInterval(-60)
        projection.mainContext.insert(own)
        try projection.mainContext.save()
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        episode.isPlayed = true
        PendingCloudPlayedMutation.stage(
            [episode], played: true, eventDate: now, in: app.mainContext
        )
        try app.mainContext.save()

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.reconcile()

        let stored = try XCTUnwrap(ModelContext(app).fetch(FetchDescriptor<Episode>()).first)
        XCTAssertTrue(stored.isPlayed)
        XCTAssertEqual(stored.positionSeconds, 45)
        let row = try XCTUnwrap(
            ModelContext(projection).fetch(FetchDescriptor<CloudEpisodeStateProjection>()).first
        )
        XCTAssertNil(row.positionResetAt)
    }

    func testPendingPlayedBacklogPublishesAcrossBoundedBatches() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 0)
        let projection = try makeProjectionContainer()
        let podcast = try XCTUnwrap(app.mainContext.fetch(FetchDescriptor<Podcast>()).first)
        let staleTime = Date.now.addingTimeInterval(-60).timeIntervalSince1970
        var episodes: [Episode] = []
        for index in 0..<120 {
            let guid = "pending-\(index)"
            let episode = Episode(
                guid: guid, title: guid, audioURL: "https://example.com/\(guid).mp3"
            )
            episode.podcast = podcast
            episode.isPlayed = true
            episode.positionSeconds = index + 1
            app.mainContext.insert(episode)
            episodes.append(episode)

            let row = episodeStateRow(
                device: "phone", position: index + 1, updatedAt: staleTime
            )
            row.episodeGUID = guid
            projection.mainContext.insert(row)
        }
        PendingCloudPlayedMutation.stage(Array(episodes[0..<60]), in: app.mainContext)
        PendingCloudPlayedMutation.stage(Array(episodes[60..<120]), in: app.mainContext)
        try app.mainContext.save()
        try projection.mainContext.save()

        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.reconcile()

        let rows = try ModelContext(projection).fetch(
            FetchDescriptor<CloudEpisodeStateProjection>()
        ).filter { $0.episodeGUID.hasPrefix("pending-") }
        XCTAssertEqual(rows.count, 120)
        XCTAssertTrue(rows.allSatisfy(\.isPlayed))
        XCTAssertEqual(rows.first(where: { $0.episodeGUID == "pending-119" })?.positionSeconds, 120)
        XCTAssertTrue(try PendingCloudPlayedMutation.records(in: ModelContext(app)).isEmpty)
    }

    func testExplicitMarkUnplayedCanOverrideNewerPlayedState() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 100)
        let projection = try makeProjectionContainer()
        let played = episodeStateRow(device: "phone", position: 0, updatedAt: 200)
        played.isPlayed = true
        projection.mainContext.insert(played)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )
        try await coordinator.reconcile()
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        episode.isPlayed = false
        try app.mainContext.save()
        let snapshot = try XCTUnwrap(EpisodeUserStateSnapshot(
            episode: episode,
            playedChangedExplicitly: true
        ))

        try await coordinator.publishLocalEpisodeStateChanges(
            snapshots: [snapshot],
            now: Date(timeIntervalSince1970: 300)
        )
        try await coordinator.reconcile()

        XCTAssertFalse(episode.isPlayed)
    }

    func testRemoteMarkUnplayedDoesNotReusePreCompletionLiveTick() async throws {
        try await assertRemoteMarkUnplayedResume(liveTickOffset: -60, expectedPosition: 0)
    }

    func testRemoteMarkUnplayedDiscardsTickBetweenCompletionAndReset() async throws {
        try await assertRemoteMarkUnplayedResume(liveTickOffset: 1, expectedPosition: 0)
    }

    func testRemoteMarkUnplayedPreservesTickNewerThanReset() async throws {
        try await assertRemoteMarkUnplayedResume(liveTickOffset: 120, expectedPosition: 598)
    }

    func testRemoteMarkUnplayedClearsOldTickWhenLocalStateIsAlreadyUnplayed() async throws {
        try await assertRemoteMarkUnplayedResume(
            liveTickOffset: 1, expectedPosition: 0,
            locallyUnplayedBeforeReset: true
        )
    }

    private func assertRemoteMarkUnplayedResume(
        liveTickOffset: TimeInterval, expectedPosition: Int,
        locallyUnplayedBeforeReset: Bool = false
    ) async throws {
        let app = try makeApplicationContainerWithEpisode(position: 0)
        let projection = try makeProjectionContainer()
        let remote = episodeStateRow(
            device: "other-device", position: 0,
            updatedAt: Date.now.addingTimeInterval(-120).timeIntervalSince1970
        )
        remote.isPlayed = true
        projection.mainContext.insert(remote)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await coordinator.reconcile()
        let completed = try XCTUnwrap(applicationEpisode(in: app))
        XCTAssertTrue(completed.isPlayed)
        let completedAt = try XCTUnwrap(completed.playedAt)
        if locallyUnplayedBeforeReset {
            completed.isPlayed = false
            try app.mainContext.save()
        }

        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: completed.podcast?.feedURL, guid: completed.guid)
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(598, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(completedAt.addingTimeInterval(liveTickOffset),
                     forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        remote.isPlayed = false
        remote.playedUpdatedAt = Date.now.addingTimeInterval(60)
        remote.positionUpdatedAt = remote.playedUpdatedAt
        remote.positionResetAt = remote.playedUpdatedAt
        remote.modifiedAt = remote.playedUpdatedAt
        try projection.mainContext.save()
        try await coordinator.reconcile()

        let context = ModelContext(app)
        let episode = try XCTUnwrap(context.fetch(FetchDescriptor<Episode>()).first)
        XCTAssertFalse(episode.isPlayed)
        XCTAssertEqual(episode.positionSeconds, 0)
        AppSettingsStore(context: context).setRawValue(key, for: SettingsKey.lastPlayingEpisodeID)
        let player = PlayerService()
        player.configure(context: context)
        defer { player.stopAndUnload() }
        player.load(episode)
        XCTAssertEqual(player.currentPositionSeconds, Double(expectedPosition),
                       "Remote Unplayed must discard only ticks older than its reset event")
    }

    func testInboxDismissalSyncsIndependentlyFromPlayedState() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 0)
        let projection = try makeProjectionContainer()
        let dismissed = episodeStateRow(device: "phone", position: 0, updatedAt: 100)
        dismissed.inboxDismissed = true
        dismissed.inboxDismissedUpdatedAt = Date(timeIntervalSince1970: 100)
        projection.mainContext.insert(dismissed)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )

        try await coordinator.reconcile()

        let episode = try XCTUnwrap(applicationEpisode(in: app))
        XCTAssertTrue(episode.inboxDismissed)
        XCTAssertFalse(episode.isPlayed)
    }

    func testNewerInboxReentryWinsOverOlderDismissal() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 0)
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        episode.inboxDismissed = true
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let dismissed = episodeStateRow(device: "phone", position: 0, updatedAt: 100)
        dismissed.inboxDismissed = true
        dismissed.inboxDismissedUpdatedAt = Date(timeIntervalSince1970: 100)
        projection.mainContext.insert(dismissed)
        let reentered = episodeStateRow(device: "mac", position: 0, updatedAt: 200)
        reentered.inboxDismissed = false
        reentered.inboxDismissedUpdatedAt = Date(timeIntervalSince1970: 200)
        projection.mainContext.insert(reentered)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "ipad"
        )

        try await coordinator.reconcile()
        let refreshedEpisode = try XCTUnwrap(
            ModelContext(app).fetch(FetchDescriptor<Episode>()).first
        )

        XCTAssertFalse(refreshedEpisode.inboxDismissed)
        XCTAssertFalse(refreshedEpisode.isPlayed)
    }

    func testLegacyEpisodeProjectionDoesNotChangeInboxDismissal() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 0)
        let projection = try makeProjectionContainer()
        let legacy = episodeStateRow(device: "phone", position: 0, updatedAt: 100)
        legacy.inboxDismissed = true
        projection.mainContext.insert(legacy)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )

        try await coordinator.reconcile()

        XCTAssertFalse(try XCTUnwrap(applicationEpisode(in: app)).inboxDismissed)
    }

    func testLivePositionSnapshotPublishesWithoutSavingApplicationEpisode() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 10)
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        let snapshot = try XCTUnwrap(EpisodeUserStateSnapshot(
            episode: episode,
            positionSeconds: 180
        ))

        try await coordinator.publishLocalEpisodeStateChanges(
            snapshots: [snapshot],
            now: Date(timeIntervalSince1970: 200)
        )

        let passes = await coordinator.episodeLookupPasses
        XCTAssertEqual(passes, 0)
        XCTAssertEqual(episode.positionSeconds, 10,
                       "compact publication must not mutate the application store")
        let row = try XCTUnwrap(projection.mainContext.fetch(
            FetchDescriptor<CloudEpisodeStateProjection>()
        ).first)
        XCTAssertEqual(row.positionSeconds, 180)
        XCTAssertEqual(row.positionUpdatedAt, Date(timeIntervalSince1970: 200))
    }

    func testQueueProjectionConvergesOrderAndRemovalAcrossDevices() async throws {
        let phone = try makeApplicationContainer()
        let phonePodcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let phoneA = Episode(guid: "a", title: "A", audioURL: "https://example.com/a")
        let phoneB = Episode(guid: "b", title: "B", audioURL: "https://example.com/b")
        phoneA.podcast = phonePodcast
        phoneB.podcast = phonePodcast
        phone.mainContext.insert(phonePodcast)
        phone.mainContext.insert(phoneA)
        phone.mainContext.insert(phoneB)
        phone.mainContext.insert(QueueItem(episode: phoneB, position: 0))
        phone.mainContext.insert(QueueItem(episode: phoneA, position: 1))
        try phone.mainContext.save()
        let projection = try makeProjectionContainer()
        let phoneCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: phone,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )
        try await phoneCoordinator.reconcile()

        let mac = try makeApplicationContainer()
        let macPodcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let macA = Episode(guid: "a", title: "A", audioURL: "https://example.com/a")
        let macB = Episode(guid: "b", title: "B", audioURL: "https://example.com/b")
        macA.podcast = macPodcast
        macB.podcast = macPodcast
        mac.mainContext.insert(macPodcast)
        mac.mainContext.insert(macA)
        mac.mainContext.insert(macB)
        try mac.mainContext.save()
        let macCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: mac,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )

        try await macCoordinator.reconcile()

        XCTAssertEqual(
            try mac.mainContext.fetch(FetchDescriptor<QueueItem>(
                sortBy: [SortDescriptor(\.position)]
            )).compactMap { $0.episode?.guid },
            ["b", "a"]
        )

        let rows = try projection.mainContext.fetch(
            FetchDescriptor<CloudQueueItemProjection>()
        )
        XCTAssertEqual(rows.count, 2)
        let projectedA = try XCTUnwrap(rows.first { $0.episodeGUID == "a" })
        XCTAssertEqual(projectedA.episodeTitle, "A")
        XCTAssertEqual(projectedA.episodeAudioURL, "https://example.com/a")
        let removal = CloudQueueItemProjection()
        removal.feedURL = "https://example.com/feed"
        removal.episodeGUID = "b"
        removal.sourceDeviceID = "phone-2"
        removal.isQueued = false
        removal.modifiedAt = Date(timeIntervalSinceNow: 100)
        projection.mainContext.insert(removal)
        try projection.mainContext.save()
        try await macCoordinator.reconcile()

        XCTAssertEqual(
            try mac.mainContext.fetch(FetchDescriptor<QueueItem>())
                .compactMap { $0.episode?.guid },
            ["a"]
        )
    }

    func testQueueReorderOnStaleDeviceCannotResurrectExplicitRemoval() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 0)
        let episode = try XCTUnwrap(applicationEpisode(in: app))
        app.mainContext.insert(QueueItem(episode: episode, position: 0))
        try app.mainContext.save()
        let projection = try makeProjectionContainer()

        let removal = queueRow(
            device: "phone", guid: "episode", queued: false, position: 0,
            membershipUpdatedAt: 200, modifiedAt: 200
        )
        let staleReorder = queueRow(
            device: "mac", guid: "episode", queued: true, position: 7,
            membershipUpdatedAt: 100, modifiedAt: 300
        )
        projection.mainContext.insert(removal)
        projection.mainContext.insert(staleReorder)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "ipad"
        )

        try await coordinator.reconcile()

        XCTAssertTrue(
            try app.mainContext.fetch(FetchDescriptor<QueueItem>()).isEmpty,
            "a newer order-only edit must not override an explicit remove decision"
        )
    }

    func testExplicitQueueReaddWinsAfterRemovalAndStaleReorder() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 0)
        let projection = try makeProjectionContainer()
        projection.mainContext.insert(queueRow(
            device: "phone", guid: "episode", queued: false, position: 0,
            membershipUpdatedAt: 200, modifiedAt: 200
        ))
        projection.mainContext.insert(queueRow(
            device: "mac", guid: "episode", queued: true, position: 7,
            membershipUpdatedAt: 100, modifiedAt: 400
        ))
        projection.mainContext.insert(queueRow(
            device: "ipad", guid: "episode", queued: true, position: 1,
            membershipUpdatedAt: 300, modifiedAt: 300
        ))
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "receiver"
        )

        try await coordinator.reconcile()

        XCTAssertEqual(
            try app.mainContext.fetch(FetchDescriptor<QueueItem>())
                .compactMap { $0.episode?.guid },
            ["episode"]
        )
    }

    func testQueuePositionStillUsesNewestOrderEditWhenMembershipClockIsOlder() async throws {
        let app = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let a = Episode(guid: "a", title: "A", audioURL: "https://example.com/a")
        let b = Episode(guid: "b", title: "B", audioURL: "https://example.com/b")
        a.podcast = podcast
        b.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(a)
        app.mainContext.insert(b)
        app.mainContext.insert(QueueItem(episode: b, position: 0))
        app.mainContext.insert(QueueItem(episode: a, position: 1))
        try app.mainContext.save()
        let projection = try makeProjectionContainer()

        projection.mainContext.insert(queueRow(
            device: "phone", guid: "a", queued: true, position: 2,
            membershipUpdatedAt: 200, modifiedAt: 200
        ))
        projection.mainContext.insert(queueRow(
            device: "mac", guid: "a", queued: true, position: 0,
            membershipUpdatedAt: 100, modifiedAt: 300
        ))
        projection.mainContext.insert(queueRow(
            device: "phone", guid: "b", queued: true, position: 1,
            membershipUpdatedAt: 200, modifiedAt: 200
        ))
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "ipad"
        )

        try await coordinator.reconcile()

        XCTAssertEqual(
            try app.mainContext.fetch(FetchDescriptor<QueueItem>(
                sortBy: [SortDescriptor(\.position)]
            )).compactMap { $0.episode?.guid },
            ["a", "b"]
        )
    }

    func testPublishingQueueReorderDoesNotAdvanceMembershipClock() async throws {
        let app = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let a = Episode(guid: "a", title: "A", audioURL: "https://example.com/a")
        let b = Episode(guid: "b", title: "B", audioURL: "https://example.com/b")
        a.podcast = podcast
        b.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(a)
        app.mainContext.insert(b)
        let aItem = QueueItem(episode: a, position: 0)
        let bItem = QueueItem(episode: b, position: 1)
        app.mainContext.insert(aItem)
        app.mainContext.insert(bItem)
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )

        try await coordinator.publishLocalQueueChanges(now: Date(timeIntervalSince1970: 100))
        let repository = QueueRepository(context: app.mainContext)
        XCTAssertTrue(repository.moveToBottom(a))
        let reorderDate = try XCTUnwrap(
            PendingCloudQueueMutation.orderings(in: app.mainContext)
                .max { $0.eventDate < $1.eventDate }?.eventDate
        )
        try await coordinator.publishLocalQueueChanges(now: Date(timeIntervalSince1970: 200))

        var rows = try projection.mainContext.fetch(FetchDescriptor<CloudQueueItemProjection>())
        let reorderedA = try XCTUnwrap(rows.first { $0.episodeGUID == "a" })
        XCTAssertEqual(reorderedA.modifiedAt, reorderDate)
        XCTAssertEqual(reorderedA.membershipUpdatedAt, Date(timeIntervalSince1970: 100))

        XCTAssertTrue(repository.cancelFromQueue(a))
        let removalDate = try XCTUnwrap(
            PendingCloudQueueMutation.memberships(in: app.mainContext)
                .filter { $0.guid == "a" && !$0.isQueued }
                .max { $0.eventDate < $1.eventDate }?.eventDate
        )
        try await coordinator.publishLocalQueueChanges(now: Date(timeIntervalSince1970: 300))

        rows = try projection.mainContext.fetch(FetchDescriptor<CloudQueueItemProjection>())
        let removedA = try XCTUnwrap(rows.first { $0.episodeGUID == "a" })
        XCTAssertFalse(removedA.isQueued)
        XCTAssertEqual(removedA.membershipUpdatedAt, removalDate)
    }

    func testUnprojectableQueueItemIsPreserved() async throws {
        let app = try makeApplicationContainer()
        let orphan = Episode(
            guid: "unrelated", title: "Unrelated", audioURL: "https://example.com/audio",
            status: .inQueue
        )
        let queueItem = QueueItem(episode: orphan, position: 0)
        app.mainContext.insert(orphan)
        app.mainContext.insert(queueItem)
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let coordinator = await queueCoordinator(app, projection)

        try await coordinator.publishLocalQueueChanges()

        XCTAssertEqual(
            try app.mainContext.fetchCount(FetchDescriptor<Episode>()), 1
        )
        XCTAssertEqual(queueItem.episode?.guid, "unrelated")
        XCTAssertEqual(
            try projection.mainContext.fetchCount(
                FetchDescriptor<CloudQueueItemProjection>()
            ),
            0
        )
    }

    func testQueuePublisherNeverInfersRemovalFromRemoteOrLateOwnRows() async throws {
        let app = try makeApplicationContainer()
        _ = queueEpisode(in: app, guid: "legacy")
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let remote = queueRow(
            device: "phone", guid: "remote-only", queued: true, position: 0,
            membershipUpdatedAt: 100, modifiedAt: 100
        )
        projection.mainContext.insert(remote)
        try projection.mainContext.save()
        let coordinator = await queueCoordinator(app, projection)

        try await coordinator.publishLocalQueueChanges(now: Date(timeIntervalSince1970: 200))

        let rows = try projection.mainContext.fetch(FetchDescriptor<CloudQueueItemProjection>())
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.sourceDeviceID, "phone")
        XCTAssertEqual(rows.first?.isQueued, true)

        let lateOwn = queueRow(
            device: "mac", guid: "legacy", queued: true, position: 1,
            membershipUpdatedAt: 75, modifiedAt: 75
        )
        projection.mainContext.insert(lateOwn)
        try projection.mainContext.save()
        try await coordinator.publishLocalQueueChanges(now: Date(timeIntervalSince1970: 300))
        XCTAssertTrue(lateOwn.isQueued)
        XCTAssertEqual(lateOwn.membershipUpdatedAt, Date(timeIntervalSince1970: 75))
        XCTAssertTrue(try PendingCloudQueueMutation.memberships(in: app.mainContext).isEmpty)
    }

    func testDurableQueueRemovalIntentPublishesAfterCoordinatorRestart() async throws {
        let app = try makeApplicationContainer()
        let episode = queueEpisode(in: app, guid: "episode")
        try app.mainContext.save()
        let repository = QueueRepository(context: app.mainContext)
        repository.add(episode)

        let projection = try makeProjectionContainer()
        let first = await queueCoordinator(app, projection)
        try await first.publishLocalQueueChanges()
        XCTAssertTrue(try PendingCloudQueueMutation.memberships(in: app.mainContext).isEmpty)

        XCTAssertTrue(repository.cancelFromQueue(episode))
        let removal = try XCTUnwrap(
            try PendingCloudQueueMutation.memberships(in: app.mainContext)
                .filter { !$0.isQueued }
                .max { $0.eventDate < $1.eventDate }
        )

        let restarted = await queueCoordinator(app, projection)
        try await restarted.publishLocalQueueChanges()

        let own = try XCTUnwrap(
            try projection.mainContext.fetch(FetchDescriptor<CloudQueueItemProjection>())
                .first { $0.sourceDeviceID == "mac" && $0.episodeGUID == "episode" }
        )
        XCTAssertFalse(own.isQueued)
        XCTAssertEqual(
            own.membershipUpdatedAt.timeIntervalSinceReferenceDate,
            removal.eventDate.timeIntervalSinceReferenceDate,
            accuracy: 0.01
        )
        XCTAssertTrue(try PendingCloudQueueMutation.memberships(in: app.mainContext).isEmpty)
        XCTAssertTrue(try PendingCloudQueueMutation.orderings(in: app.mainContext).isEmpty)
    }

    func testExpiredQueueRemovalPublishesAfterCoordinatorRestart() async throws {
        let app = try makeApplicationContainer()
        _ = queueEpisode(
            in: app, guid: "expired", queuedAt: 0,
            addedAt: Date(timeIntervalSince1970: 0), ageLimit: 1
        )
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        projection.mainContext.insert(queueRow(
            device: "mac", guid: "expired", queued: true, position: 0,
            membershipUpdatedAt: 100, modifiedAt: 100
        ))
        try projection.mainContext.save()
        let expirationDate = Date(timeIntervalSince1970: 300_000)

        ExpirationService(context: app.mainContext).runExpiration(now: expirationDate)
        let restarted = await queueCoordinator(app, projection)
        try await restarted.publishLocalQueueChanges(now: Date(timeIntervalSince1970: 400_000))

        let own = try XCTUnwrap(
            projection.mainContext.fetch(FetchDescriptor<CloudQueueItemProjection>()).first {
                $0.sourceDeviceID == "mac" && $0.episodeGUID == "expired"
            }
        )
        XCTAssertFalse(own.isQueued)
        XCTAssertEqual(own.membershipUpdatedAt, expirationDate)
        XCTAssertTrue(try PendingCloudQueueMutation.memberships(in: app.mainContext).isEmpty)
        XCTAssertTrue(try PendingCloudQueueMutation.orderings(in: app.mainContext).isEmpty)
    }

    func testQueueBootstrapPublishesOnlyLocalKeyWithNoCloudContribution() async throws {
        let app = try makeApplicationContainer()
        _ = queueEpisode(
            in: app, guid: "local", feedURL: "https://local.example/feed", queuedAt: 0
        )
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        projection.mainContext.insert(queueRow(
            device: "phone", guid: "unrelated", queued: true, position: 0,
            membershipUpdatedAt: 100, modifiedAt: 100
        ))
        try projection.mainContext.save()
        let coordinator = await queueCoordinator(app, projection)

        try await coordinator.publishLocalQueueChanges(now: Date(timeIntervalSince1970: 200))

        let rows = try projection.mainContext.fetch(FetchDescriptor<CloudQueueItemProjection>())
        let local = try XCTUnwrap(rows.first {
            $0.sourceDeviceID == "mac" && $0.episodeGUID == "local"
        })
        XCTAssertTrue(local.isQueued)
        XCTAssertFalse(rows.contains {
            $0.sourceDeviceID == "mac" && $0.episodeGUID == "unrelated"
        })
        XCTAssertTrue(try PendingCloudQueueMutation.bootstrapCompleted(in: app.mainContext))

        let eventFeed = try XCTUnwrap(local.episodeGUID == "local" ? local.feedURL : nil)
        PendingCloudQueueMutation.stageMembership(
            feedURL: eventFeed, guid: "local", isQueued: true,
            eventDate: Date(timeIntervalSince1970: 300), in: app.mainContext
        )
        PendingCloudQueueMutation.stageOrdering(
            eventDate: Date(timeIntervalSince1970: 400), in: app.mainContext
        )
        try app.mainContext.save()
        let clockCoordinator = await queueCoordinator(app, projection)
        try await clockCoordinator.publishLocalQueueChanges(now: Date(timeIntervalSince1970: 500))
        let clocked = try XCTUnwrap(ModelContext(projection)
            .fetch(FetchDescriptor<CloudQueueItemProjection>()).first { $0.episodeGUID == "local" })
        XCTAssertEqual(clocked.membershipUpdatedAt, Date(timeIntervalSince1970: 300))
        XCTAssertEqual(clocked.modifiedAt, Date(timeIntervalSince1970: 400))
    }

    func testRemoteQueueLookupBatchesSharedGUIDsWithoutCrossingShows() throws {
        let app = try makeApplicationContainer()
        let context = app.mainContext
        typealias Key = CloudProjectionCoordinator.EpisodeKey
        var shows: [String: Podcast] = [:]
        var expected: [Key: Episode] = [:]
        for index in 0..<300 {
            let feed = "https://queue.example/\(index)"
            let show = Podcast(feedURL: feed, title: "Show \(index)")
            context.insert(show)
            shows[feed] = show
            for guid in ["even", "odd"] {
                let episode = Episode(guid: guid, title: guid, audioURL: feed + "/\(guid)")
                context.insert(episode)
                episode.podcast = show
                if guid == (index.isMultiple(of: 2) ? "even" : "odd") {
                    expected[Key(feedURL: feed, guid: guid)] = episode
                }
            }
        }
        try context.save()
        var fetches = 0
        let resolved = try CloudProjectionCoordinator.resolveQueueEpisodes(
            expected.keys.sorted(), podcastByFeed: shows
        ) { descriptor in
            fetches += 1
            return try context.fetch(descriptor)
        }
        XCTAssertEqual(resolved.count, expected.count)
        for (key, episode) in expected { XCTAssertTrue(resolved[key] === episode) }
        XCTAssertFalse(context.hasChanges)
        XCTAssertLessThanOrEqual(fetches, 2, "Avoid one main-thread fetch per followed show")
    }

    func testRemoteQueueLookupKeepsExactDuplicateWinnerAcrossBatches() throws {
        let app = try makeApplicationContainer()
        let context = app.mainContext
        typealias Key = CloudProjectionCoordinator.EpisodeKey
        let feed = "https://queue.example/a"
        let first = queueEpisode(in: app, guid: "shared", feedURL: "HTTPS://QUEUE.EXAMPLE:443/a")
        let show = try XCTUnwrap(first.podcast)
        let duplicate = Episode(guid: first.guid, title: "Another copy", audioURL: "https://a.example/2")
        context.insert(duplicate)
        duplicate.podcast = show
        let other = queueEpisode(in: app, guid: "shared", feedURL: feed)
        let second = queueEpisode(in: app, guid: "shared", feedURL: "https://queue.example/b")
        let next = try XCTUnwrap(second.podcast)
        try context.save()

        // Compare to the original unsorted fetch. Equal natural keys retain
        // their fetch order. The other Podcast with the same URL must not win.
        let id = show.persistentModelID
        let guids = ["shared"]
        let winner = try XCTUnwrap(context.fetch(FetchDescriptor<Episode>(predicate: #Predicate {
            $0.podcast?.persistentModelID == id && guids.contains($0.guid)
        })).first)
        let a = Key(feedURL: feed, guid: "shared")
        let b = Key(feedURL: next.feedURL, guid: "shared")
        let absent = Key(feedURL: "https://missing.example", guid: "shared")
        let shows = [feed: show, next.feedURL: next]
        let resolved = try CloudProjectionCoordinator.resolveQueueEpisodes(
            [a, b, absent], podcastByFeed: shows, fetch: { try context.fetch($0) }
        )
        XCTAssertEqual(resolved.count, 2)
        XCTAssertTrue(resolved[a] === winner)
        XCTAssertFalse(resolved[a] === other)
        XCTAssertTrue(resolved[b] === second)
        XCTAssertNil(resolved[absent])

        var requests = (0..<800).map { Key(feedURL: feed, guid: "missing-\($0)") }
        requests.append(b)
        var count = 0
        let last = try CloudProjectionCoordinator.resolveQueueEpisodes(requests, podcastByFeed: shows) {
            count += 1
            return try context.fetch($0)
        }
        XCTAssertEqual(last.count, 1)
        XCTAssertTrue(last[b] === second)
        XCTAssertGreaterThan(count, 1)
        XCTAssertLessThanOrEqual(count, 4)
    }

    func testRemoteQueueLookupDiscardsTruncatedCrossMatches() throws {
        let app = try makeApplicationContainer()
        let context = app.mainContext
        typealias Key = CloudProjectionCoordinator.EpisodeKey
        var shows: [String: Podcast] = [:]
        var requested: [Key: Episode] = [:]
        for i in 0..<8 {
            let feed = "https://queue.example/\(i)"
            let podcast = Podcast(feedURL: feed, title: feed)
            shows[feed] = podcast
            context.insert(podcast)
            for j in 0..<8 {
                let episode = Episode(guid: "\(j)", title: "\(i)-\(j)", audioURL: feed)
                context.insert(episode)
                episode.podcast = podcast
                if i == j { requested[Key(feedURL: feed, guid: episode.guid)] = episode }
            }
        }
        try context.save()
        var reads = [Int]()
        let resolved = try CloudProjectionCoordinator.resolveQueueEpisodes(
            requested.keys.sorted(), podcastByFeed: shows
        ) { descriptor in
            let rows = try context.fetch(descriptor)
            reads.append(rows.count)
            return rows
        }
        XCTAssertLessThan(try XCTUnwrap(reads.first), 64)
        XCTAssertEqual(resolved.count, requested.count)
        for (key, episode) in requested { XCTAssertTrue(resolved[key] === episode) }
    }

    func testRemoteQueueReconcilesSharedGUIDsAndPreservesProgress() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let urls = ["https://first.example/feed", "https://second.example/feed", "https://third.example/feed"]
        let episodes = urls.enumerated().map { i, feed in
            queueEpisode(in: app, guid: "same", feedURL: feed, queuedAt: i)
        }
        episodes[0].isPlayed = true
        let played = episodes[0].playedAt
        episodes[2].positionSeconds = 73
        try PendingCloudQueueMutation.markBootstrapCompleted(in: app.mainContext)
        try app.mainContext.save()
        for (index, feed) in urls.enumerated() {
            let row = queueRow(device: "phone", guid: "same", queued: index != 1,
                               position: 2 - index, membershipUpdatedAt: 200, modifiedAt: 200)
            row.feedURL = feed
            projection.mainContext.insert(row)
        }
        try projection.mainContext.save()
        let coordinator = await queueCoordinator(app, projection)
        for _ in 0..<2 {
            try await coordinator.reconcile()
            let fresh = ModelContext(app)
            let queue = try fresh.fetch(FetchDescriptor<QueueItem>(sortBy: [SortDescriptor(\.position)]))
            XCTAssertEqual(queue.compactMap { $0.episode?.podcast?.feedURL }, [urls[2], urls[0]])
            XCTAssertEqual(queue.first?.episode?.positionSeconds, 73)
            XCTAssertEqual(queue.last?.episode?.playedAt, played)
            XCTAssertEqual(queue.last?.episode?.isPlayed, true)
            XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Episode>()), 3)
        }
    }

    /// Opt in with TEST_RUNNER_RUN_QUEUE_LOOKUP_SCALE=1. Time only episode
    /// resolution, excluding fixture creation, plan construction and playback.
    func testRemoteQueueLookupAcrossLargeDiskCatalog() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RUN_QUEUE_LOOKUP_SCALE"] == "1")
        typealias Key = CloudProjectionCoordinator.EpisodeKey
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = try makeOnDiskApplicationContainer(
            applicationURL: root.appending(path: "catalog.store"), localURL: root.appending(path: "local.store")
        )
        let seed = ModelContext(app)
        for index in 0..<300 {
            let feed = "https://show\(index).example/feed"
            let podcast = Podcast(feedURL: feed, title: "Show \(index)")
            seed.insert(podcast)
            for number in 0..<100 {
                let episode = Episode(guid: "episode-\(number)", title: "Episode \(number)", audioURL: feed)
                seed.insert(episode)
                episode.podcast = podcast
                if number == 0 { seed.insert(QueueItem(episode: episode, position: index)) }
            }
            if index % 25 == 24 { try seed.save() }
        }
        let context = app.mainContext
        let shows = try context.fetch(FetchDescriptor<Podcast>())
        let byFeed = Dictionary(uniqueKeysWithValues: shows.map { ($0.feedURL, $0) })
        let keys = byFeed.keys.sorted().map { Key(feedURL: $0, guid: "episode-0") }
        XCTAssertEqual(keys.count, 300)

        // Each show contributes exactly one row. The original lookup had
        // one fetch per show and no sorting work for singleton results.
        let clock = ContinuousClock()
        for pass in 0..<4 {
            var baseline: [Key: Episode] = [:]
            var candidate: [Key: Episode] = [:]
            var reads = 0
            for old in [pass.isMultiple(of: 2), !pass.isMultiple(of: 2)] {
                let start = clock.now
                if old {
                    for key in keys {
                        let id = try XCTUnwrap(byFeed[key.feedURL]).persistentModelID
                        let guids = [key.guid]
                        baseline[key] = try context.fetch(FetchDescriptor<Episode>(predicate: #Predicate {
                            $0.podcast?.persistentModelID == id && guids.contains($0.guid)
                        })).first
                    }
                } else {
                    candidate = try CloudProjectionCoordinator.resolveQueueEpisodes(keys, podcastByFeed: byFeed) {
                        reads += 1
                        return try context.fetch($0)
                    }
                }
                let elapsed = start.duration(to: clock.now)
                print("QUEUE_LOOKUP pass=\(pass) baseline=\(old) duration=\(elapsed)")
            }
            XCTAssertEqual(baseline.count, 300)
            XCTAssertEqual(candidate.count, 300)
            XCTAssertLessThanOrEqual(reads, 2)
            for key in keys { XCTAssertTrue(candidate[key] === baseline[key]) }
        }
        XCTAssertFalse(context.hasChanges)
    }

    func testRemoteQueueRefreshPreservesRetainedPlayedEpisode() async throws {
        let app = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let episode = Episode(guid: "retained", title: "Retained", audioURL: "https://example.com/audio")
        app.mainContext.insert(podcast)
        app.mainContext.insert(episode)
        episode.podcast = podcast
        app.mainContext.insert(QueueItem(episode: episode, position: 0))
        episode.isPlayed = true
        let playedAt = try XCTUnwrap(episode.playedAt)
        try PendingCloudQueueMutation.markBootstrapCompleted(in: app.mainContext)
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        projection.mainContext.insert(queueRow(device: "remote", guid: "retained", queued: true,
                                               position: 0, membershipUpdatedAt: 100, modifiedAt: 100))
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "receiver"
        )
        try await coordinator.reconcile()
        let fresh = ModelContext(app)
        let retained = try XCTUnwrap(fresh.fetch(FetchDescriptor<Episode>()).first)
        XCTAssertTrue(retained.isPlayed)
        XCTAssertEqual(retained.playedAt, playedAt)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<QueueItem>()), 1)
    }

    func testRemoteQueueMaterializesEpisodeMissingFromLocalCatalog() async throws {
        let app = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        app.mainContext.insert(podcast)
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let row = CloudQueueItemProjection()
        row.feedURL = podcast.feedURL
        row.episodeGUID = "remote-episode"
        row.episodeTitle = "Remote episode"
        row.episodeAudioURL = "https://example.com/remote.mp3"
        row.episodeDescription = "Description"
        row.episodeDurationSeconds = 321
        row.episodePubDate = Date(timeIntervalSince1970: 200)
        row.sourceDeviceID = "phone"
        row.isQueued = true
        row.position = 4
        row.modifiedAt = Date(timeIntervalSince1970: 300)
        projection.mainContext.insert(row)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )

        try await coordinator.reconcile()

        let episode = try XCTUnwrap(
            app.mainContext.fetch(FetchDescriptor<Episode>()).first {
                $0.guid == "remote-episode"
            }
        )
        XCTAssertEqual(episode.podcast?.feedURL, podcast.feedURL)
        XCTAssertEqual(episode.title, "Remote episode")
        XCTAssertEqual(episode.audioURL, "https://example.com/remote.mp3")
        XCTAssertEqual(episode.durationSeconds, 321)
        XCTAssertTrue(episode.inboxDismissed)
        XCTAssertEqual(episode.status, .inQueue)
        XCTAssertEqual(
            try app.mainContext.fetch(FetchDescriptor<QueueItem>()).first?.episode?.guid,
            "remote-episode"
        )

        // Applying another device's Queue must not manufacture this device's
        // affirmative contribution when the queue-change notification is later
        // reconciled. Only a subsequent local semantic edit may do that.
        try await coordinator.publishLocalQueueChanges(now: Date(timeIntervalSince1970: 400))
        let contributions = try projection.mainContext.fetch(
            FetchDescriptor<CloudQueueItemProjection>()
        ).filter { $0.episodeGUID == "remote-episode" && $0.deletedAt == nil }
        XCTAssertEqual(contributions.map(\.sourceDeviceID), ["phone"])
        XCTAssertTrue(try PendingCloudQueueMutation.memberships(in: app.mainContext).isEmpty)
        XCTAssertTrue(try PendingCloudQueueMutation.orderings(in: app.mainContext).isEmpty)
    }

    func testRemoteQueueBoundaryDoesNotPreserveOldClockForDirtyPlaybackState() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "cloud-queue-place-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = try makeOnDiskApplicationContainer(
            applicationURL: root.appending(path: "application.store"),
            localURL: root.appending(path: "local.store")
        )
        let projection = try makeOnDiskProjectionContainer(
            at: root.appending(path: "projection.store")
        )
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let episode = Episode(guid: "queue-place", title: "Episode",
                              audioURL: "https://example.com/place.mp3",
                              status: .inQueue, positionSeconds: 10)
        episode.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(episode)
        app.mainContext.insert(QueueItem(episode: episode, position: 0))
        try PendingCloudQueueMutation.markBootstrapCompleted(in: app.mainContext)
        try ListeningPlacesEventJournal.stageLocalMutation(
            of: episode, in: app.mainContext, deviceID: "receiver",
            now: Date(timeIntervalSince1970: 1_000)
        )
        try app.mainContext.save()
        projection.mainContext.insert(queueRow(
            device: "remote", guid: episode.guid, queued: true, position: 0,
            membershipUpdatedAt: 100, modifiedAt: 100
        ))
        try projection.mainContext.save()

        // The queue coordinator commits pre-existing main-context UI work.
        episode.positionSeconds = 20
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "receiver"
        )
        try await coordinator.reconcile()
        XCTAssertEqual(episode.positionSeconds, 20)
        episode.positionSeconds = 10 // A later unclassified return.
        try app.mainContext.save()
        let fresh = ModelContext(app)
        let saved = try XCTUnwrap(fresh.fetch(FetchDescriptor<Episode>()).first)
        XCTAssertEqual(try ListeningPlacesEventJournal.read(for: saved, in: fresh),
                       .unknownLegacy)
    }

    func testPlaybackCompletionDuringRemoteQueueApplyDoesNotResurrectFinishedEpisode() async throws {
        try await checkPlaybackCompletionDuringQueueApply(includeUnresolvedFeed: false)
    }

    func testPlaybackCompletionDuringBatchedQueueApplyIgnoresUnresolvedEpisode() async throws {
        try await checkPlaybackCompletionDuringQueueApply(includeUnresolvedFeed: true)
    }

    private func checkPlaybackCompletionDuringQueueApply(includeUnresolvedFeed: Bool) async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "cloud-queue-race-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = try makeOnDiskApplicationContainer(
            applicationURL: root.appending(path: "application.store"),
            localURL: root.appending(path: "local.store")
        )
        let projection = try makeOnDiskProjectionContainer(
            at: root.appending(path: "projection.store")
        )

        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let finished = Episode(
            guid: "finished", title: "Finished", audioURL: "https://example.com/finished.mp3",
            status: .inQueue
        )
        let next = Episode(
            guid: "next", title: "Next", audioURL: "https://example.com/next.mp3",
            status: .inQueue
        )
        finished.podcast = podcast
        next.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(finished)
        app.mainContext.insert(next)
        app.mainContext.insert(QueueItem(episode: finished, position: 0))
        app.mainContext.insert(QueueItem(episode: next, position: 1))
        if includeUnresolvedFeed {
            // A second followed feed selects the batched path. Its requested
            // GUID only exists on the first feed and has no remote metadata.
            let other = Podcast(feedURL: "https://other.example/feed", title: "Other")
            app.mainContext.insert(other)
            let unresolved = queueRow(device: "remote", guid: "next", queued: true, position: 2, modifiedAt: 100)
            unresolved.feedURL = other.feedURL
            projection.mainContext.insert(unresolved)
        }
        try PendingCloudQueueMutation.markBootstrapCompleted(in: app.mainContext)
        try app.mainContext.save()

        projection.mainContext.insert(queueRow(
            device: "remote", guid: "finished", queued: true, position: 0,
            membershipUpdatedAt: 100, modifiedAt: 100
        ))
        try projection.mainContext.save()

        let queueApplicationGate = QueueApplicationRaceGate()
        let shouldPause = Mutex(true)
        let observedStages = Mutex<[String]>([])
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "receiver",
            queueApplicationCheckpoint: { stage in
                observedStages.withLock { $0.append(stage) }
                guard stage.hasPrefix("episodes-resolved:"),
                      shouldPause.withLock({ pause in
                          defer { pause = false }
                          return pause
                      }) else { return }
                await queueApplicationGate.pause()
            }
        )

        let racedReconciliation = Task {
            do {
                try await coordinator.reconcile()
                await queueApplicationGate.finish()
            } catch {
                await queueApplicationGate.finish()
                throw error
            }
        }
        guard await queueApplicationGate.waitUntilPaused() else {
            try await racedReconciliation.value
            return XCTFail("Reconciliation ended before the queue race checkpoint")
        }
        XCTAssertTrue(observedStages.withLock { $0.contains("episodes-resolved:1") })

        do {
            let playbackContext = app.mainContext
            let playbackEpisode = try XCTUnwrap(
                playbackContext.fetch(FetchDescriptor<Episode>()).first { $0.guid == "finished" }
            )
            XCTAssertNotNil(playbackEpisode.queueItem)
            XCTAssertTrue(
                QueueRepository(context: playbackContext).markPlayedAndRemove(playbackEpisode)
            )
            XCTAssertTrue(playbackEpisode.isPlayed)
            XCTAssertTrue(try PendingCloudQueueMutation.memberships(in: playbackContext).contains {
                $0.guid == "finished" && !$0.isQueued
            })
        } catch {
            await queueApplicationGate.resume()
            _ = try? await racedReconciliation.value
            throw error
        }

        await queueApplicationGate.resume()
        try await racedReconciliation.value

        let racedStages = observedStages.withLock { $0 }
        XCTAssertTrue(
            racedStages.contains("episodes-resolved:1"),
            "The coordinator must retain the finished Episode's QueueItem inverse"
        )
        XCTAssertTrue(
            racedStages.contains("existing-fetched:0"),
            "The post-completion fetch must observe no QueueItem before materialization"
        )
        var fresh = ModelContext(app)
        var items = try fresh.fetch(FetchDescriptor<QueueItem>())
        XCTAssertFalse(items.contains { $0.episode?.guid == "finished" })
        XCTAssertEqual(items.filter { $0.episode?.guid == "next" }.count, 1)

        // The raced pass must defer the stale affirmative row. A clean pass then
        // publishes playback's newer durable removal and converges all contexts.
        try await coordinator.reconcile()

        fresh = ModelContext(app)
        items = try fresh.fetch(FetchDescriptor<QueueItem>())
        XCTAssertFalse(items.contains { $0.episode?.guid == "finished" })
        XCTAssertEqual(items.filter { $0.episode?.guid == "next" }.count, 1)
        XCTAssertTrue(try PendingCloudQueueMutation.memberships(in: fresh).isEmpty)
        let contributions = try ModelContext(projection)
            .fetch(FetchDescriptor<CloudQueueItemProjection>())
            .filter { $0.episodeGUID == "finished" && $0.deletedAt == nil }
        let winner = try XCTUnwrap(contributions.sorted {
            if $0.membershipUpdatedAt != $1.membershipUpdatedAt {
                return $0.membershipUpdatedAt > $1.membershipUpdatedAt
            }
            return $0.sourceDeviceID < $1.sourceDeviceID
        }.first)
        XCTAssertFalse(winner.isQueued)
        XCTAssertEqual(winner.sourceDeviceID, "receiver")
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Episode>()), 2)
        XCTAssertEqual(items.count, 1)
        let episodeIDs = items.compactMap { $0.episode?.persistentModelID }
        XCTAssertEqual(Set(episodeIDs).count, episodeIDs.count)

        // Cloud application must refresh the same graph the UI and player use.
        // A subsequent real repository add/remove on mainContext must neither
        // see a stale inverse nor trap in SwiftData's relationship setter.
        let mainRepository = QueueRepository(context: app.mainContext)
        mainRepository.add(finished)
        XCTAssertNotNil(finished.queueItem)
        XCTAssertTrue(mainRepository.markPlayedAndRemove(finished))
        XCTAssertNil(finished.queueItem)
    }

    func testEqualClockPendingRemovalWinsByOrderingThenDeviceTie() async throws {
        struct Scenario: Sendable {
            let name: String
            let orderingTime: TimeInterval
            let remoteModifiedTime: TimeInterval
            let receiverDevice: String
            let remoteDevice: String
        }
        let membershipTime: TimeInterval = 100
        let scenarios = [
            Scenario(
                name: "newer ordering",
                orderingTime: 200,
                remoteModifiedTime: 150,
                receiverDevice: "z-receiver",
                remoteDevice: "a-remote"
            ),
            Scenario(
                name: "device tie",
                orderingTime: 100,
                remoteModifiedTime: 100,
                receiverDevice: "a-receiver",
                remoteDevice: "z-remote"
            ),
        ]

        for scenario in scenarios {
            let app = try makeApplicationContainer()
            let episode = queueEpisode(in: app, guid: "episode")
            try PendingCloudQueueMutation.markBootstrapCompleted(in: app.mainContext)
            try app.mainContext.save()
            let projection = try makeProjectionContainer()
            projection.mainContext.insert(queueRow(
                device: scenario.remoteDevice,
                guid: episode.guid,
                queued: true,
                position: 0,
                membershipUpdatedAt: membershipTime,
                modifiedAt: scenario.remoteModifiedTime
            ))
            try projection.mainContext.save()
            let didStage = Mutex(false)
            let coordinator = await CloudProjectionCoordinator.makeForTesting(
                applicationContainer: app,
                projectionContainer: projection,
                center: NotificationCenter(),
                deviceID: scenario.receiverDevice,
                queueApplicationCheckpoint: { stage in
                    guard stage.hasPrefix("episodes-resolved:"),
                          didStage.withLock({ staged in
                              defer { staged = true }
                              return !staged
                          }) else { return }
                    try await MainActor.run {
                        PendingCloudQueueMutation.stageMembership(
                            feedURL: "https://example.com/feed",
                            guid: "episode",
                            isQueued: false,
                            eventDate: Date(timeIntervalSince1970: membershipTime),
                            in: app.mainContext
                        )
                        PendingCloudQueueMutation.stageOrdering(
                            eventDate: Date(timeIntervalSince1970: scenario.orderingTime),
                            in: app.mainContext
                        )
                        try app.mainContext.save()
                    }
                }
            )

            try await coordinator.reconcile()

            XCTAssertTrue(
                try ModelContext(app).fetch(FetchDescriptor<QueueItem>()).isEmpty,
                scenario.name
            )
            XCTAssertFalse(
                try PendingCloudQueueMutation.memberships(in: app.mainContext).isEmpty,
                scenario.name
            )

            try await coordinator.reconcile()

            XCTAssertTrue(
                try ModelContext(app).fetch(FetchDescriptor<QueueItem>()).isEmpty,
                scenario.name
            )
            XCTAssertTrue(
                try PendingCloudQueueMutation.memberships(in: app.mainContext).isEmpty,
                scenario.name
            )
            let own = try XCTUnwrap(
                try ModelContext(projection).fetch(FetchDescriptor<CloudQueueItemProjection>())
                    .first { $0.sourceDeviceID == scenario.receiverDevice },
                scenario.name
            )
            XCTAssertFalse(own.isQueued, scenario.name)
            XCTAssertEqual(
                own.membershipUpdatedAt,
                Date(timeIntervalSince1970: membershipTime),
                scenario.name
            )
            XCTAssertEqual(
                own.modifiedAt,
                Date(timeIntervalSince1970: scenario.orderingTime),
                scenario.name
            )
        }
    }

    func testRemoteReorderPreservesCatalogSlotAndSecondReconcileIsIdempotent() async throws {
        let app = try makeApplicationContainer()
        let followed = Podcast(feedURL: "https://example.com/feed", title: "Followed")
        let catalog = Podcast(
            feedURL: "https://catalog.example/feed",
            title: "Catalog",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue
        )
        let a = Episode(guid: "a", title: "A", audioURL: "https://example.com/a.mp3")
        let b = Episode(guid: "b", title: "B", audioURL: "https://example.com/b.mp3")
        let localCatalog = Episode(
            guid: "catalog",
            title: "Catalog",
            audioURL: "https://catalog.example/catalog.mp3"
        )
        a.podcast = followed
        b.podcast = followed
        localCatalog.podcast = catalog
        app.mainContext.insert(followed)
        app.mainContext.insert(catalog)
        app.mainContext.insert(a)
        app.mainContext.insert(b)
        app.mainContext.insert(localCatalog)
        app.mainContext.insert(QueueItem(episode: a, position: 0))
        app.mainContext.insert(QueueItem(episode: localCatalog, position: 1))
        app.mainContext.insert(QueueItem(episode: b, position: 2))
        try PendingCloudQueueMutation.markBootstrapCompleted(in: app.mainContext)
        try app.mainContext.save()

        let projection = try makeProjectionContainer()
        projection.mainContext.insert(queueRow(
            device: "remote", guid: "a", queued: true, position: 1,
            membershipUpdatedAt: 100, modifiedAt: 200
        ))
        projection.mainContext.insert(queueRow(
            device: "remote", guid: "b", queued: true, position: 0,
            membershipUpdatedAt: 100, modifiedAt: 200
        ))
        try projection.mainContext.save()
        let coordinator = await queueCoordinator(app, projection)

        try await coordinator.reconcile()

        var context = ModelContext(app)
        var items = try context.fetch(FetchDescriptor<QueueItem>(
            sortBy: [SortDescriptor(\.position)]
        ))
        XCTAssertEqual(items.compactMap { $0.episode?.guid }, ["b", "catalog", "a"])
        XCTAssertEqual(items.map(\.position), [0, 1, 2])
        let firstIDs = items.map(\.persistentModelID)
        XCTAssertTrue(catalog.isCatalogOnly)

        try await coordinator.reconcile()

        context = ModelContext(app)
        items = try context.fetch(FetchDescriptor<QueueItem>(
            sortBy: [SortDescriptor(\.position)]
        ))
        XCTAssertEqual(items.compactMap { $0.episode?.guid }, ["b", "catalog", "a"])
        XCTAssertEqual(items.map(\.position), [0, 1, 2])
        XCTAssertEqual(items.map(\.persistentModelID), firstIDs)
        XCTAssertEqual(
            try ModelContext(projection).fetchCount(FetchDescriptor<CloudQueueItemProjection>()),
            2
        )
    }

    func testSimultaneousQueueAddReorderAndRemoveConvergesInEitherArrivalOrder() async throws {
        for reverseArrival in [false, true] {
            let app = try makeApplicationContainer()
            let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
            app.mainContext.insert(podcast)
            for guid in ["a", "b", "c", "d"] {
                let episode = Episode(
                    guid: guid,
                    title: guid.uppercased(),
                    audioURL: "https://example.com/\(guid)"
                )
                episode.podcast = podcast
                app.mainContext.insert(episode)
                if guid == "b" {
                    app.mainContext.insert(QueueItem(episode: episode, position: 0))
                }
            }
            try LocalAppSettingIdentity.setValue(
                "b",
                for: SettingsKey.lastPlayingEpisodeID,
                in: app.mainContext
            )
            try app.mainContext.save()
            let projection = try makeProjectionContainer()
            let rows = [
                queueRow(device: "phone", guid: "a", queued: true, position: 2, modifiedAt: 100),
                queueRow(device: "mac", guid: "a", queued: true, position: 0, modifiedAt: 200),
                queueRow(device: "phone", guid: "b", queued: true, position: 0, modifiedAt: 200),
                queueRow(device: "mac", guid: "b", queued: false, position: 0, modifiedAt: 300),
                queueRow(device: "phone", guid: "c", queued: true, position: 1, modifiedAt: 200),
                queueRow(device: "mac", guid: "d", queued: true, position: 1, modifiedAt: 250),
            ]
            let arrival = reverseArrival ? Array(rows.reversed()) : rows
            for row in arrival {
                projection.mainContext.insert(row)
            }
            try projection.mainContext.save()
            let coordinator = await CloudProjectionCoordinator.makeForTesting(
                applicationContainer: app,
                projectionContainer: projection,
                center: NotificationCenter(),
                deviceID: "receiver"
            )

            try await coordinator.reconcile()

            let queue = try app.mainContext.fetch(FetchDescriptor<QueueItem>(
                sortBy: [SortDescriptor(\.position)]
            ))
            XCTAssertEqual(queue.compactMap { $0.episode?.guid }, ["a", "c", "d"])
            XCTAssertEqual(queue.map(\.position), [0, 1, 2])
            XCTAssertNotNil(
                try app.mainContext.fetch(FetchDescriptor<Episode>()).first { $0.guid == "b" },
                "removing the current item from the queue must not delete its episode"
            )
            XCTAssertEqual(
                LocalAppSettingIdentity.value(
                    for: SettingsKey.lastPlayingEpisodeID,
                    in: app.mainContext
                ),
                "b",
                "remote queue reconciliation must not replace this device's current player"
            )
        }
    }

    func testPersonalPodcastNamePersistsAcrossDiskStoreReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let applicationURL = directory.appendingPathComponent("application.store")
        let localURL = directory.appendingPathComponent("local.store")
        do {
            let app = try makeOnDiskApplicationContainer(applicationURL: applicationURL, localURL: localURL)
            let podcast = Podcast(feedURL: "https://reopen.example/feed", title: "Publisher Audio")
            app.mainContext.insert(podcast)
            try app.mainContext.save()
            try PodcastDisplayNames.shared.save("Personal Show", for: podcast, context: app.mainContext)
        }
        let reopened = try makeOnDiskApplicationContainer(applicationURL: applicationURL, localURL: localURL)
        let podcast = try XCTUnwrap(reopened.mainContext.fetch(FetchDescriptor<Podcast>()).first)
        PodcastDisplayNames.shared.reload(context: reopened.mainContext)
        XCTAssertEqual(podcast.displayName, "Personal Show")
        XCTAssertEqual(podcast.title, "Publisher Audio")
    }

    func testPersonalPodcastNameAndExplicitRestoreRoundTrip() async throws {
        let phone = try makeApplicationContainerWithEpisode(position: 120)
        let episode = try XCTUnwrap(applicationEpisode(in: phone))
        let podcast = try XCTUnwrap(episode.podcast)
        let key = SettingsKey.podcastDisplayName(feedURL: podcast.feedURL)
        try PodcastDisplayNames.shared.save("Personal Show", for: podcast, context: phone.mainContext)
        let projection = try makeProjectionContainer()
        let phoneCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: phone, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        try await phoneCoordinator.reconcile()
        let mac = try makeApplicationContainerWithEpisode(position: 0)
        let macCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: mac, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "mac"
        )
        try await macCoordinator.reconcile()
        XCTAssertEqual(AppSettingsStore(context: mac.mainContext).rawValue(key), "Personal Show")
        try AppSettingIdentity.setValue("", for: key, in: mac.mainContext)
        try mac.mainContext.save()
        try await macCoordinator.publishLocalSettingChange(key: key, now: .distantFuture)
        try await phoneCoordinator.reconcile()
        XCTAssertEqual(AppSettingsStore(context: phone.mainContext).rawValue(key), "")
        XCTAssertEqual(episode.positionSeconds, 120)
    }

    func testNewestMirroredSettingWinsWithoutCopyingLocalSettings() async throws {
        let phone = try makeApplicationContainer()
        let phoneSettings = AppSettingsStore(context: phone.mainContext)
        phoneSettings.setDouble(1.5, for: SettingsKey.globalSpeed)
        phoneSettings.setRawValue("phone-only", for: SettingsKey.lastPlayingEpisodeID)
        let projection = try makeProjectionContainer()
        let phoneCenter = NotificationCenter()
        let phoneCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: phone,
            projectionContainer: projection,
            center: phoneCenter,
            deviceID: "phone"
        )
        try await phoneCoordinator.reconcile()

        let mac = try makeApplicationContainer()
        let macCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: mac,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )
        try await macCoordinator.reconcile()
        let macSettings = AppSettingsStore(context: mac.mainContext)
        XCTAssertEqual(macSettings.double(SettingsKey.globalSpeed, default: 1), 1.5)
        XCTAssertNil(macSettings.rawValue(SettingsKey.lastPlayingEpisodeID))

        macSettings.setDouble(2, for: SettingsKey.globalSpeed)
        try await macCoordinator.publishLocalSettingChange(
            key: SettingsKey.globalSpeed,
            now: .distantFuture
        )
        var settingsApplyCount = 0
        let token = phoneCenter.addObserver(
            forName: .earshotCloudSettingsProjectionDidApply,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { settingsApplyCount += 1 }
        }
        defer { phoneCenter.removeObserver(token) }
        try await phoneCoordinator.reconcile()

        XCTAssertEqual(phoneSettings.double(SettingsKey.globalSpeed, default: 1), 2)
        XCTAssertEqual(settingsApplyCount, 1)
    }

    func testCoreLibraryRoundTripFromPhoneToMacAndBack() async throws {
        let projection = try makeProjectionContainer()
        let phone = try makeApplicationContainerWithEpisode(position: 120)
        let phoneEpisode = try XCTUnwrap(applicationEpisode(in: phone))
        phone.mainContext.insert(QueueItem(episode: phoneEpisode, position: 0))
        let phoneSettings = AppSettingsStore(context: phone.mainContext)
        phoneSettings.setDouble(1.5, for: SettingsKey.globalSpeed)
        try phone.mainContext.save()
        let phoneCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: phone,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )
        try await phoneCoordinator.reconcile()

        let mac = try makeApplicationContainerWithEpisode(position: 0)
        let macCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: mac,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )
        try await macCoordinator.reconcile()
        let macEpisode = try XCTUnwrap(applicationEpisode(in: mac))
        XCTAssertEqual(macEpisode.positionSeconds, 120)
        XCTAssertEqual(
            try mac.mainContext.fetch(FetchDescriptor<QueueItem>()).first?.episode?.guid,
            "episode"
        )
        XCTAssertEqual(
            AppSettingsStore(context: mac.mainContext)
                .double(SettingsKey.globalSpeed, default: 1),
            1.5
        )

        let macPodcast = try XCTUnwrap(
            mac.mainContext.fetch(FetchDescriptor<Podcast>()).first
        )
        macPodcast.title = "Renamed on Mac"
        macEpisode.positionSeconds = 240
        XCTAssertTrue(QueueRepository(context: mac.mainContext).cancelFromQueue(macEpisode))
        let macSettings = AppSettingsStore(context: mac.mainContext)
        macSettings.setDouble(2, for: SettingsKey.globalSpeed)
        let later = Date.distantFuture
        try await macCoordinator.publishLocalSubscriptionChanges(now: later)
        try await macCoordinator.publishLocalEpisodeStateChanges(
            snapshots: [try XCTUnwrap(EpisodeUserStateSnapshot(episode: macEpisode))],
            now: later
        )
        try await macCoordinator.publishLocalQueueChanges(now: later)
        try await macCoordinator.publishLocalSettingChange(
            key: SettingsKey.globalSpeed,
            now: later
        )

        try await phoneCoordinator.reconcile()
        let refreshedPhoneContext = ModelContext(phone)
        XCTAssertEqual(
            try refreshedPhoneContext.fetch(FetchDescriptor<Podcast>()).first?.title,
            "Renamed on Mac"
        )
        XCTAssertEqual(
            try refreshedPhoneContext.fetch(FetchDescriptor<Episode>()).first?.positionSeconds,
            240
        )
        XCTAssertTrue(try refreshedPhoneContext.fetch(FetchDescriptor<QueueItem>()).isEmpty)
        XCTAssertEqual(
            AppSettingsStore(context: refreshedPhoneContext)
                .double(SettingsKey.globalSpeed, default: 1),
            2
        )
    }

    func testFreshDeviceCannotReduceGrandfatheredPodcastAllowance() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        let olderPhone = CloudSettingProjection()
        olderPhone.key = SettingsKey.grandfatheredPodcastCount
        olderPhone.value = "662"
        olderPhone.sourceDeviceID = "phone"
        olderPhone.modifiedAt = Date(timeIntervalSince1970: 100)
        projection.mainContext.insert(olderPhone)
        let newerMac = CloudSettingProjection()
        newerMac.key = SettingsKey.grandfatheredPodcastCount
        newerMac.value = "0"
        newerMac.sourceDeviceID = "mac"
        newerMac.modifiedAt = Date(timeIntervalSince1970: 200)
        projection.mainContext.insert(newerMac)
        try projection.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "test"
        )

        try await coordinator.reconcile()

        XCTAssertEqual(
            AppSettingsStore(context: app.mainContext).grandfatheredPodcastCount(),
            662
        )
    }

    func testBookmarksShareEpisodeLookupAcrossAliases() async throws {
        let app = try makeApplicationContainerWithEpisode(position: 0)
        let cloud = try makeProjectionContainer()
        for index in 1...25 {
            let row = CloudBookmarkProjection()
            row.bookmarkID = "bookmark-\(index)"
            row.feedURL = index.isMultiple(of: 2) ? "HTTPS://EXAMPLE.COM:443/feed#alias" : "https://example.com/feed"
            row.episodeGUID = "episode"
            row.positionSeconds = index
            row.createdAt = Date(timeIntervalSince1970: Double(index))
            row.modifiedAt = row.createdAt
            row.sourceDeviceID = "peer"
            cloud.mainContext.insert(row)
        }
        try cloud.mainContext.save()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: cloud, center: NotificationCenter()
        )
        try await coordinator.reconcile()
        let passes = await coordinator.episodeLookupPasses
        let bookmarks = try ModelContext(app).fetch(FetchDescriptor<Bookmark>())
        XCTAssertEqual(bookmarks.map(\.positionSeconds).sorted(), Array(1...25))
        XCTAssertEqual(passes, 1)
    }

    func testBookmarksArriveAfterCatalogAndDeletionPropagates() async throws {
        let phone = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let episode = Episode(guid: "episode", title: "Episode", audioURL: "https://example.com/audio")
        episode.podcast = podcast
        phone.mainContext.insert(podcast)
        phone.mainContext.insert(episode)
        let bookmark = Bookmark(
            episode: episode,
            positionSeconds: 42,
            note: "Remember",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        phone.mainContext.insert(bookmark)
        try phone.mainContext.save()
        let projection = try makeProjectionContainer()
        let phoneCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: phone,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )
        try await phoneCoordinator.reconcile()

        let mac = try makeApplicationContainer()
        let macCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: mac,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )
        try await macCoordinator.reconcile()
        XCTAssertTrue(try mac.mainContext.fetch(FetchDescriptor<Bookmark>()).isEmpty)

        let macPodcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let macEpisode = Episode(guid: "episode", title: "Episode", audioURL: "https://example.com/audio")
        macEpisode.podcast = macPodcast
        mac.mainContext.insert(macPodcast)
        mac.mainContext.insert(macEpisode)
        try mac.mainContext.save()
        try await macCoordinator.reconcile()
        XCTAssertEqual(try mac.mainContext.fetch(FetchDescriptor<Bookmark>()).first?.note, "Remember")

        phone.mainContext.delete(bookmark)
        try phone.mainContext.save()
        try await phoneCoordinator.publishLocalBookmarkChanges(now: Date(timeIntervalSince1970: 200))
        try await macCoordinator.reconcile()
        XCTAssertTrue(try mac.mainContext.fetch(FetchDescriptor<Bookmark>()).isEmpty)
    }

    func testListeningHistorySyncsWithoutRequiringEpisodeCatalog() async throws {
        let phone = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        phone.mainContext.insert(podcast)
        let session = ListeningSession(
            podcast: podcast,
            durationSeconds: 90,
            speed: 1.5,
            date: Date(timeIntervalSince1970: 100)
        )
        phone.mainContext.insert(session)
        try phone.mainContext.save()
        let projection = try makeProjectionContainer()
        let phoneCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: phone,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )
        try await phoneCoordinator.reconcile()

        let mac = try makeApplicationContainer()
        let macCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: mac,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )
        try await macCoordinator.reconcile()
        let imported = try XCTUnwrap(
            mac.mainContext.fetch(FetchDescriptor<ListeningSession>()).first
        )
        XCTAssertEqual(imported.durationSeconds, 90)
        XCTAssertEqual(imported.speed, 1.5)
        XCTAssertEqual(imported.podcast?.feedURL, "https://example.com/feed")

        phone.mainContext.delete(session)
        try phone.mainContext.save()
        try await phoneCoordinator.publishLocalListeningHistoryChanges(
            now: Date(timeIntervalSince1970: 200)
        )
        try await macCoordinator.reconcile()
        XCTAssertTrue(try mac.mainContext.fetch(FetchDescriptor<ListeningSession>()).isEmpty)
    }

    /// Reproduces the two build-205 TestFlight crashes: an old history row can
    /// retain a Podcast foreign key after its destination row has disappeared.
    /// SwiftData then supplies a future fault whose first stored-property read
    /// traps instead of throwing. Reconciliation must discard only that
    /// irrecoverable history row and remain idempotent across later launches.
    func testDanglingListeningSessionPodcastIsRepairedWithoutFaulting() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let applicationURL = directory.appending(path: "application.store")
        let projectionURL = directory.appending(path: "projection.store")

        try autoreleasepool {
            let app = try StoreMigration.openOrMigrate(at: applicationURL)
            let podcast = Podcast(feedURL: "https://example.com/dangling", title: "Show")
            app.mainContext.insert(podcast)
            app.mainContext.insert(ListeningSession(
                podcast: podcast,
                durationSeconds: 90,
                speed: 1.5,
                date: Date(timeIntervalSince1970: 100)
            ))
            try app.mainContext.save()
        }
        try executeSQLite(
            at: applicationURL,
            sql: "UPDATE ZLISTENINGSESSION SET ZPODCAST = 999999"
        )

        for _ in 0..<2 {
            do {
                let app = try StoreMigration.openOrMigrate(at: applicationURL)
                let projection = try makeOnDiskProjectionContainer(at: projectionURL)
                try await CloudProjectionCoordinator.makeForTesting(
                    applicationContainer: app,
                    projectionContainer: projection,
                    center: NotificationCenter(),
                    deviceID: "phone"
                ).reconcile()

                XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Podcast>()), 1)
                XCTAssertEqual(
                    try app.mainContext.fetchCount(FetchDescriptor<ListeningSession>()),
                    0
                )
                XCTAssertEqual(
                    try projection.mainContext.fetchCount(
                        FetchDescriptor<CloudListeningSessionProjection>()
                    ),
                    0
                )
            }
        }
    }

    /// A missing Episode must not cost the user an otherwise valid podcast-level
    /// history record. This is the complementary dangling-reference shape.
    func testDanglingListeningSessionEpisodePreservesPodcastHistory() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let applicationURL = directory.appending(path: "application.store")
        let projectionURL = directory.appending(path: "projection.store")

        try autoreleasepool {
            let app = try StoreMigration.openOrMigrate(at: applicationURL)
            let podcast = Podcast(feedURL: "https://example.com/preserved", title: "Show")
            let episode = Episode(
                guid: "missing-episode",
                title: "Episode",
                audioURL: "https://example.com/episode.mp3"
            )
            episode.podcast = podcast
            app.mainContext.insert(podcast)
            app.mainContext.insert(episode)
            app.mainContext.insert(ListeningSession(
                episode: episode,
                podcast: podcast,
                durationSeconds: 120,
                speed: 1.25,
                date: Date(timeIntervalSince1970: 200)
            ))
            try app.mainContext.save()
        }
        try executeSQLite(
            at: applicationURL,
            sql: "UPDATE ZLISTENINGSESSION SET ZEPISODE = 999999"
        )

        for _ in 0..<2 {
            do {
                let app = try StoreMigration.openOrMigrate(at: applicationURL)
                let projection = try makeOnDiskProjectionContainer(at: projectionURL)
                try await CloudProjectionCoordinator.makeForTesting(
                    applicationContainer: app,
                    projectionContainer: projection,
                    center: NotificationCenter(),
                    deviceID: "phone"
                ).reconcile()

                let session = try XCTUnwrap(
                    app.mainContext.fetch(FetchDescriptor<ListeningSession>()).first
                )
                XCTAssertNil(session.episode)
                XCTAssertEqual(session.podcast?.feedURL, "https://example.com/preserved")
                let row = try XCTUnwrap(
                    projection.mainContext.fetch(
                        FetchDescriptor<CloudListeningSessionProjection>()
                    ).first
                )
                XCTAssertEqual(row.feedURL, "https://example.com/preserved")
                XCTAssertNil(row.episodeGUID)
                XCTAssertEqual(row.durationSeconds, 120)
            }
        }
    }

    func testPartialListeningHistoryBackfillResumesOnDiskWithoutDuplicates() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let applicationURL = directory.appending(path: "application.store")
        let localURL = directory.appending(path: "local.store")
        let projectionURL = directory.appending(path: "projection.store")
        let sessionCount = 139
        let partialProjectionCount = 46

        try autoreleasepool {
            let app = try makeOnDiskApplicationContainer(
                applicationURL: applicationURL,
                localURL: localURL
            )
            let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
            app.mainContext.insert(podcast)
            for index in 0..<sessionCount {
                app.mainContext.insert(ListeningSession(
                    podcast: podcast,
                    durationSeconds: index + 1,
                    speed: 1.5,
                    date: Date(timeIntervalSince1970: TimeInterval(index + 1))
                ))
            }
            try app.mainContext.save()

            let projection = try makeOnDiskProjectionContainer(at: projectionURL)
            for index in 0..<partialProjectionCount {
                let row = CloudListeningSessionProjection()
                row.sessionID = "existing-\(index)"
                row.feedURL = "https://example.com/feed"
                row.durationSeconds = index + 1
                row.speed = 1.5
                row.date = Date(timeIntervalSince1970: TimeInterval(index + 1))
                row.modifiedAt = Date(timeIntervalSince1970: 500)
                row.sourceDeviceID = "remote"
                projection.mainContext.insert(row)
            }
            try projection.mainContext.save()
        }

        for _ in 0..<2 {
            do {
                let app = try makeOnDiskApplicationContainer(
                    applicationURL: applicationURL,
                    localURL: localURL
                )
                let projection = try makeOnDiskProjectionContainer(at: projectionURL)
                try await CloudProjectionCoordinator.makeForTesting(
                    applicationContainer: app,
                    projectionContainer: projection,
                    center: NotificationCenter(),
                    deviceID: "phone"
                ).reconcile()

                let rows = try projection.mainContext.fetch(
                    FetchDescriptor<CloudListeningSessionProjection>()
                )
                XCTAssertEqual(rows.count, sessionCount)
                XCTAssertEqual(Set(rows.map { $0.sessionID }).count, sessionCount)
                XCTAssertEqual(
                    Set(rows.map {
                        "\($0.feedURL)|\($0.durationSeconds)|\($0.speed)|\($0.date.timeIntervalSince1970)"
                    }).count,
                    sessionCount
                )
                XCTAssertEqual(
                    try app.mainContext.fetchCount(FetchDescriptor<ListeningSession>()),
                    sessionCount
                )
            }
        }
    }

    func testListeningHistoryBackfillPreservesTombstoneAcrossRestart() async throws {
        let app = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        app.mainContext.insert(podcast)
        app.mainContext.insert(ListeningSession(
            podcast: podcast,
            durationSeconds: 90,
            speed: 1.5,
            date: Date(timeIntervalSince1970: 100)
        ))
        try app.mainContext.save()

        let projection = try makeProjectionContainer()
        let tombstone = CloudListeningSessionProjection()
        tombstone.sessionID = "deleted-session"
        tombstone.feedURL = "https://example.com/feed"
        tombstone.durationSeconds = 90
        tombstone.speed = 1.5
        tombstone.date = Date(timeIntervalSince1970: 100)
        tombstone.modifiedAt = Date(timeIntervalSince1970: 200)
        tombstone.deletedAt = Date(timeIntervalSince1970: 200)
        tombstone.sourceDeviceID = "remote"
        projection.mainContext.insert(tombstone)
        try projection.mainContext.save()

        for _ in 0..<2 {
            try await CloudProjectionCoordinator.makeForTesting(
                applicationContainer: app,
                projectionContainer: projection,
                center: NotificationCenter(),
                deviceID: "phone"
            ).reconcile()

            XCTAssertTrue(
                try app.mainContext.fetch(FetchDescriptor<ListeningSession>()).isEmpty
            )
            let rows = try projection.mainContext.fetch(
                FetchDescriptor<CloudListeningSessionProjection>()
            )
            XCTAssertEqual(rows.count, 1)
            XCTAssertEqual(rows.first?.sessionID, "deleted-session")
            XCTAssertNotNil(rows.first?.deletedAt)
        }
    }

    func testNestedFoldersAndMembershipsConvergeWithoutCycles() async throws {
        let phone = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let episode = Episode(guid: "episode", title: "Episode", audioURL: "https://example.com/audio")
        episode.podcast = podcast
        phone.mainContext.insert(podcast)
        phone.mainContext.insert(episode)
        let parent = PodcastFolder(name: "Parent", createdAt: Date(timeIntervalSince1970: 10))
        let child = PodcastFolder(name: "Child", createdAt: Date(timeIntervalSince1970: 20))
        child.parent = parent
        phone.mainContext.insert(parent)
        phone.mainContext.insert(child)
        phone.mainContext.insert(FolderMembership(folder: child, podcast: podcast, sortOrder: 2))
        phone.mainContext.insert(EpisodeFolderMembership(folder: child, episode: episode, sortOrder: 3))
        try phone.mainContext.save()
        let projection = try makeProjectionContainer()
        let phoneCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: phone,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "phone"
        )
        try await phoneCoordinator.reconcile()

        let mac = try makeApplicationContainer()
        let macPodcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let macEpisode = Episode(guid: "episode", title: "Episode", audioURL: "https://example.com/audio")
        macEpisode.podcast = macPodcast
        mac.mainContext.insert(macPodcast)
        mac.mainContext.insert(macEpisode)
        try mac.mainContext.save()
        let macCoordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: mac,
            projectionContainer: projection,
            center: NotificationCenter(),
            deviceID: "mac"
        )
        try await macCoordinator.reconcile()

        let macFolders = try mac.mainContext.fetch(FetchDescriptor<PodcastFolder>())
        let macChild = try XCTUnwrap(macFolders.first { $0.name == "Child" })
        XCTAssertEqual(macChild.parent?.name, "Parent")
        XCTAssertEqual(macChild.memberships?.first?.podcast?.feedURL, "https://example.com/feed")
        XCTAssertEqual(
            try mac.mainContext.fetch(FetchDescriptor<EpisodeFolderMembership>())
                .first?.episode?.guid,
            "episode"
        )

        phone.mainContext.delete(child)
        try phone.mainContext.save()
        try await phoneCoordinator.publishLocalFolderChanges(now: Date(timeIntervalSince1970: 100))
        try await macCoordinator.reconcile()

        let remainingFolders = try mac.mainContext.fetch(FetchDescriptor<PodcastFolder>())
        XCTAssertEqual(remainingFolders.map(\.name), ["Parent"])
        XCTAssertTrue(try mac.mainContext.fetch(FetchDescriptor<FolderMembership>()).isEmpty)
        XCTAssertTrue(
            try mac.mainContext.fetch(FetchDescriptor<EpisodeFolderMembership>()).isEmpty
        )
    }

    func testRemoteFolderCycleRepairsPersistAndNotifyOnce() async throws {
        let app = try makeApplicationContainer()
        let projection = try makeProjectionContainer()
        for (index, id, parentID) in [
            (0, "a", "b"),
            (1, "b", "c"),
            (2, "c", "a"),
        ] {
            let row = CloudFolderProjection()
            row.folderID = id
            row.name = id.uppercased()
            row.parentFolderID = parentID
            row.createdAt = Date(timeIntervalSince1970: TimeInterval(index + 1))
            row.modifiedAt = Date(timeIntervalSince1970: 100)
            row.sourceDeviceID = "remote"
            projection.mainContext.insert(row)
        }
        try projection.mainContext.save()
        let center = NotificationCenter()
        var repairNotices = 0
        let token = center.addObserver(
            forName: .earshotFolderSyncConflictRepaired,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { repairNotices += 1 }
        }
        defer { center.removeObserver(token) }

        try await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            center: center,
            deviceID: "phone"
        ).reconcile()

        let folders = try app.mainContext.fetch(FetchDescriptor<PodcastFolder>())
        let byName = Dictionary(uniqueKeysWithValues: folders.map { ($0.name, $0) })
        XCTAssertEqual(folders.count, 3)
        XCTAssertEqual(byName["A"]?.parent?.name, "B")
        XCTAssertEqual(byName["B"]?.parent?.name, "C")
        XCTAssertNil(byName["C"]?.parent)
        XCTAssertEqual(repairNotices, 1)
        for folder in folders {
            var seen: Set<PersistentIdentifier> = []
            var cursor: PodcastFolder? = folder
            while let current = cursor {
                XCTAssertTrue(seen.insert(current.persistentModelID).inserted)
                cursor = current.parent
            }
        }
    }

    func testCatalogGraphStaysLocalAcrossEveryProjectionEntity() async throws {
        let app = try makeApplicationContainer()
        let context = app.mainContext
        let feedURL = "https://catalog-local.example/feed"
        let podcast = Podcast(
            feedURL: feedURL,
            title: "Catalog local",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue
        )
        context.insert(podcast)
        let episode = Episode(
            guid: "catalog-episode",
            title: "Catalog episode",
            audioURL: "https://catalog-local.example/episode.mp3",
            positionSeconds: 42,
            inboxDismissed: true
        )
        episode.podcast = podcast
        context.insert(episode)
        context.insert(QueueItem(episode: episode, position: 0))
        context.insert(Bookmark(episode: episode, positionSeconds: 12, note: "Local"))
        context.insert(ListeningSession(
            episode: episode,
            podcast: podcast,
            durationSeconds: 30
        ))
        let folder = PodcastFolder(name: "Corrupt catalog folder")
        context.insert(folder)
        context.insert(FolderMembership(folder: folder, podcast: podcast))
        context.insert(EpisodeFolderMembership(folder: folder, episode: episode))
        try AppSettingIdentity.setValue(
            "all",
            for: SettingsKey.podcastFilter(feedURL: feedURL),
            in: context
        )
        try context.save()

        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection
        )
        try await coordinator.reconcile()

        let projected = projection.mainContext
        XCTAssertEqual(try projected.fetchCount(FetchDescriptor<CloudPodcastProjection>()), 0)
        XCTAssertEqual(try projected.fetchCount(FetchDescriptor<CloudEpisodeStateProjection>()), 0)
        XCTAssertEqual(try projected.fetchCount(FetchDescriptor<CloudQueueItemProjection>()), 0)
        XCTAssertEqual(try projected.fetchCount(FetchDescriptor<CloudSettingProjection>()), 0)
        XCTAssertEqual(try projected.fetchCount(FetchDescriptor<CloudBookmarkProjection>()), 0)
        XCTAssertEqual(try projected.fetchCount(FetchDescriptor<CloudListeningSessionProjection>()), 0)
        let folderRows = try projected.fetch(FetchDescriptor<CloudFolderProjection>())
        XCTAssertEqual(folderRows.count, 1)
        XCTAssertFalse(folderRows[0].podcastMembersJSON.contains(feedURL))
        XCTAssertFalse(folderRows[0].episodeMembersJSON.contains(feedURL))

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<QueueItem>()), 1)
        XCTAssertNotNil(
            try PodcastIdentityService(context: context)
                .existingAnyState(feedURL: feedURL)
        )

        let remoteEpisode = CloudEpisodeStateProjection()
        remoteEpisode.feedURL = feedURL
        remoteEpisode.episodeGUID = episode.guid
        remoteEpisode.sourceDeviceID = "remote"
        remoteEpisode.positionSeconds = 999
        remoteEpisode.positionUpdatedAt = Date(timeIntervalSince1970: 200)
        remoteEpisode.isPlayed = true
        remoteEpisode.playedUpdatedAt = Date(timeIntervalSince1970: 200)
        remoteEpisode.modifiedAt = Date(timeIntervalSince1970: 200)
        let remoteQueue = CloudQueueItemProjection()
        remoteQueue.feedURL = feedURL
        remoteQueue.episodeGUID = episode.guid
        remoteQueue.sourceDeviceID = "remote"
        remoteQueue.isQueued = false
        remoteQueue.position = 99
        remoteQueue.membershipUpdatedAt = Date(timeIntervalSince1970: 200)
        remoteQueue.modifiedAt = Date(timeIntervalSince1970: 200)
        let remoteSetting = CloudSettingProjection()
        remoteSetting.key = SettingsKey.podcastFilter(feedURL: feedURL)
        remoteSetting.value = "unplayed"
        remoteSetting.sourceDeviceID = "remote"
        remoteSetting.modifiedAt = Date(timeIntervalSince1970: 200)
        projected.insert(remoteEpisode)
        projected.insert(remoteQueue)
        projected.insert(remoteSetting)
        try projected.save()

        try await coordinator.reconcile()

        XCTAssertTrue(podcast.isCatalogOnly)
        XCTAssertEqual(podcast.title, "Catalog local")
        XCTAssertEqual(episode.positionSeconds, 42)
        XCTAssertFalse(episode.isPlayed)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<QueueItem>()), 1)
        XCTAssertEqual(
            AppSettingIdentity.value(
                for: SettingsKey.podcastFilter(feedURL: feedURL),
                in: context
            ),
            "all"
        )
        XCTAssertNil(remoteEpisode.deletedAt)
        XCTAssertNil(remoteQueue.deletedAt)
        XCTAssertEqual(remoteSetting.value, "unplayed")
    }

    func testMorningLineupProjectsFollowedOnlyAndMergesWithoutErasingLocalCatalog() async throws {
        let app = try makeApplicationContainer()
        let context = app.mainContext
        let followedA = Podcast(feedURL: "https://followed.example/a", title: "A")
        let followedB = Podcast(feedURL: "https://followed.example/b", title: "B")
        let catalog = Podcast(
            feedURL: "https://catalog.example/feed",
            title: "Catalog",
            subscriptionStateRaw: PodcastSubscriptionState.catalogOnly.rawValue
        )
        func episode(_ guid: String, podcast: Podcast) -> Episode {
            let value = Episode(
                guid: guid,
                title: guid,
                audioURL: "https://example.com/\(guid).mp3"
            )
            value.podcast = podcast
            context.insert(value)
            return value
        }
        [followedA, followedB, catalog].forEach(context.insert)
        let a = episode("a", podcast: followedA)
        let localCatalog = episode("catalog", podcast: catalog)
        let b = episode("b", podcast: followedB)
        try context.save()
        XCTAssertEqual(
            QueueLineupStore(context: context).save([a, localCatalog, b]).savedCount,
            3
        )
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app,
            projectionContainer: projection,
            deviceID: "phone"
        )

        try await coordinator.reconcile()

        let lineupKey = SettingsKey.morningLineup
        let cloudRows = try projection.mainContext.fetch(
            FetchDescriptor<CloudSettingProjection>(predicate: #Predicate {
                $0.key == lineupKey
            })
        )
        let phoneRow = try XCTUnwrap(cloudRows.first { $0.sourceDeviceID == "phone" })
        XCTAssertEqual(
            QueueLineupIdentityPolicy.identities(from: phoneRow.value)?.map(\.episodeGUID),
            ["a", "b"]
        )
        XCTAssertFalse(phoneRow.value.contains("catalog.example"))

        let remote = CloudSettingProjection()
        remote.key = SettingsKey.morningLineup
        remote.value = QueueLineupIdentityPolicy.encoded([
            QueueLineupIdentity(feedURL: followedB.feedURL, episodeGUID: b.guid),
            QueueLineupIdentity(feedURL: followedA.feedURL, episodeGUID: a.guid),
        ])
        remote.sourceDeviceID = "remote"
        remote.modifiedAt = .distantFuture
        projection.mainContext.insert(remote)
        try projection.mainContext.save()
        try await coordinator.reconcile()

        let localAfterRemote = try XCTUnwrap(
            AppSettingIdentity.value(for: SettingsKey.morningLineup, in: context)
        )
        XCTAssertEqual(
            QueueLineupIdentityPolicy.identities(from: localAfterRemote)?.map(\.episodeGUID),
            ["b", "catalog", "a"],
            "remote followed order replaces followed slots without erasing local catalog"
        )

        remote.value = "invalid remote lineup"
        try projection.mainContext.save()
        try await coordinator.reconcile()
        XCTAssertEqual(
            AppSettingIdentity.value(for: SettingsKey.morningLineup, in: context),
            localAfterRemote,
            "invalid remote input leaves the richer local lineup intact"
        )

        try AppSettingIdentity.setValue(
            "invalid local lineup",
            for: SettingsKey.morningLineup,
            in: context
        )
        try context.save()
        let cloudBeforeInvalidPublish = phoneRow.value
        try await coordinator.publishLocalSettingChange(
            key: SettingsKey.morningLineup,
            now: Date(timeIntervalSince1970: 300)
        )
        XCTAssertEqual(phoneRow.value, cloudBeforeInvalidPublish)

        // Promotion makes the formerly local-only identity eligible for the next
        // outbound projection without requiring any lineup rewrite.
        catalog.subscriptionStateRaw = nil
        QueueLineupStore(context: context).save([b, localCatalog, a])
        for row in try projection.mainContext.fetch(FetchDescriptor<CloudSettingProjection>())
            where row.key == SettingsKey.morningLineup {
            projection.mainContext.delete(row)
        }
        try projection.mainContext.save()
        try await coordinator.publishLocalSettingChange(
            key: SettingsKey.morningLineup,
            now: Date(timeIntervalSince1970: 400)
        )
        let promoted = try XCTUnwrap(
            try projection.mainContext.fetch(
                FetchDescriptor<CloudSettingProjection>(predicate: #Predicate {
                    $0.key == lineupKey
                })
            ).first {
                $0.sourceDeviceID == "phone"
            }
        )
        XCTAssertEqual(
            QueueLineupIdentityPolicy.identities(from: promoted.value)?.map(\.episodeGUID),
            ["b", "catalog", "a"]
        )
    }

    func testPairedQueueRowsMaterializeMissingEpisodeAndIgnoreDuplicateDelivery() async throws {
        let app = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Example Show")
        app.mainContext.insert(podcast)
        try app.mainContext.save()
        let projection = try makeProjectionContainer()
        let coordinator = await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: "phone"
        )
        let remote = CloudQueueItemProjection()
        remote.feedURL = podcast.feedURL
        remote.episodeGUID = "watch-only"
        remote.episodeTitle = "Watch-only episode"
        remote.episodeAudioURL = "https://example.com/watch-only.mp3"
        remote.sourceDeviceID = "watch"
        remote.isQueued = true
        remote.position = 0
        remote.membershipUpdatedAt = Date(timeIntervalSinceNow: -60)
        remote.modifiedAt = remote.membershipUpdatedAt
        let row = PairedQueueContribution(remote, podcastTitle: podcast.title)

        try await coordinator.acceptPairedQueueContributions([row])
        XCTAssertEqual(try app.mainContext.fetch(FetchDescriptor<QueueItem>())
            .compactMap { $0.episode?.guid }, ["watch-only"])
        let imported = try await coordinator.pairedQueueContributions()
        XCTAssertTrue(imported.contains { $0.guid == "watch-only" && $0.sourceDeviceID == "watch" })
        try await coordinator.acceptPairedQueueContributions([row, row])
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<QueueItem>()), 1)
        XCTAssertEqual(try projection.mainContext.fetchCount(FetchDescriptor<CloudQueueItemProjection>()), 0,
                       "Paired transport must not create duplicate CloudKit records")
    }

    private func makeApplicationContainer() throws -> ModelContainer {
        let full = Schema(versionedSchema: EarshotSchemaV14.self)
        return try ModelContainer(
            for: full,
            configurations:
                ModelConfiguration(
                    "FutureMirrored",
                    schema: Schema(EarshotSchemaV14.mirroredModels),
                    isStoredInMemoryOnly: true,
                    cloudKitDatabase: .none
                ),
                ModelConfiguration(
                    "DeviceLocal",
                    schema: Schema(EarshotSchemaV14.localModels),
                    isStoredInMemoryOnly: true,
                    cloudKitDatabase: .none
                )
        )
    }

    private func makeProjectionContainer() throws -> ModelContainer {
        let schema = Schema([
            CloudPodcastProjection.self,
            CloudEpisodeStateProjection.self,
            CloudQueueItemProjection.self,
            CloudSettingProjection.self,
            CloudBookmarkProjection.self,
            CloudListeningSessionProjection.self,
            CloudFolderProjection.self,
        ])
        return try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(
                "CloudProjection",
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
        )
    }

    private func makeOnDiskApplicationContainer(
        applicationURL: URL,
        localURL: URL
    ) throws -> ModelContainer {
        let full = Schema(versionedSchema: EarshotSchemaV14.self)
        return try ModelContainer(
            for: full,
            configurations:
                ModelConfiguration(
                    "FutureMirrored",
                    schema: Schema(EarshotSchemaV14.mirroredModels),
                    url: applicationURL,
                    cloudKitDatabase: .none
                ),
                ModelConfiguration(
                    "DeviceLocal",
                    schema: Schema(EarshotSchemaV14.localModels),
                    url: localURL,
                    cloudKitDatabase: .none
                )
        )
    }

    private func makeOnDiskProjectionContainer(at url: URL, readOnly: Bool = false) throws -> ModelContainer {
        let schema = Schema([
            CloudPodcastProjection.self,
            CloudEpisodeStateProjection.self,
            CloudQueueItemProjection.self,
            CloudSettingProjection.self,
            CloudBookmarkProjection.self,
            CloudListeningSessionProjection.self,
            CloudFolderProjection.self,
        ])
        return try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(
                "CloudProjection",
                schema: schema,
                url: url,
                allowsSave: !readOnly,
                cloudKitDatabase: .none
            )
        )
    }

    private func makeApplicationContainerWithEpisode(position: Int) throws -> ModelContainer {
        let container = try makeApplicationContainer()
        let podcast = Podcast(feedURL: "https://example.com/feed", title: "Show")
        let episode = Episode(
            guid: "episode", title: "Episode", audioURL: "https://example.com/episode.mp3",
            positionSeconds: position
        )
        episode.podcast = podcast
        container.mainContext.insert(podcast)
        container.mainContext.insert(episode)
        try container.mainContext.save()
        return container
    }

    private func waitForProjectionPodcastCount(
        _ expectedCount: Int,
        in container: ModelContainer
    ) async throws {
        for _ in 0..<100 {
            let context = ModelContext(container)
            if try context.fetchCount(FetchDescriptor<CloudPodcastProjection>()) == expectedCount {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for \(expectedCount) projected podcasts")
    }

    private func waitForProjectedSpeed(
        _ expectedSpeed: Double?,
        feedURL: String,
        in container: ModelContainer
    ) async throws {
        for _ in 0..<100 {
            let context = ModelContext(container)
            let rows = try context.fetch(FetchDescriptor<CloudPodcastProjection>())
            if let row = rows.first(where: { $0.feedURL == feedURL }), row.speedOverride == expectedSpeed {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for projected subscription update")
    }

    private func executeSQLite(at url: URL, sql: String) throws {
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            throw CocoaError(.fileReadUnknown)
        }
        defer { sqlite3_close(database) }
        // Core Data can release its last WAL writer just after the seed
        // container leaves scope. Let SQLite wait for that bounded lock handoff
        // instead of making the test depend on executor/autorelease timing.
        sqlite3_busy_timeout(database, 5_000)
        // Do not demand an exclusive TRUNCATE checkpoint here. SwiftData may
        // retain a read handle briefly after the fixture's seed container leaves
        // scope, especially when these async tests run back-to-back. A new SQLite
        // connection sees the committed Core Data WAL and commits this fixture
        // mutation into that same WAL, so checkpointing is unnecessary. Requiring
        // it made otherwise-correct tests fail with SQLITE_BUSY / Cocoa 512 and
        // could provoke "vnode unlinked while in use" diagnostics during cleanup.
        let result = sqlite3_exec(database, sql, nil, nil, nil)
        guard result == SQLITE_OK else {
            let detail = database.map { String(cString: sqlite3_errmsg($0)) }
                ?? "Unknown SQLite error"
            throw NSError(
                domain: "CloudProjectionCoordinatorTests.SQLiteFixture",
                code: Int(result),
                userInfo: [NSLocalizedDescriptionKey: detail]
            )
        }
    }

    private func applicationEpisode(in container: ModelContainer) throws -> Episode? {
        try container.mainContext.fetch(FetchDescriptor<Episode>()).first
    }

    private func folderFeeds(_ json: String) throws -> Set<String> {
        let values = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]]
        )
        return Set(values.compactMap { $0["feedURL"] as? String }.map(FeedURLIdentity.canonical))
    }

    private func episodeStateRow(
        device: String,
        position: Int,
        updatedAt: TimeInterval
    ) -> CloudEpisodeStateProjection {
        let row = CloudEpisodeStateProjection()
        row.feedURL = "https://example.com/feed"
        row.episodeGUID = "episode"
        row.sourceDeviceID = device
        row.positionSeconds = position
        row.positionUpdatedAt = Date(timeIntervalSince1970: updatedAt)
        row.playedUpdatedAt = Date(timeIntervalSince1970: updatedAt)
        row.modifiedAt = Date(timeIntervalSince1970: updatedAt)
        return row
    }

    private func queueEpisode(
        in app: ModelContainer,
        guid: String,
        feedURL: String = "https://example.com/feed",
        queuedAt position: Int? = nil,
        addedAt: Date = .now,
        ageLimit: Int? = nil
    ) -> Episode {
        let podcast = Podcast(feedURL: feedURL, title: "Show")
        podcast.queueAgeLimitDays = ageLimit
        let episode = Episode(
            guid: guid, title: guid, audioURL: "https://example.com/\(guid).mp3",
            status: position == nil ? .newEpisode : .inQueue
        )
        episode.podcast = podcast
        app.mainContext.insert(podcast)
        app.mainContext.insert(episode)
        if let position {
            app.mainContext.insert(QueueItem(episode: episode, position: position, addedAt: addedAt))
        }
        return episode
    }

    private func queueCoordinator(
        _ app: ModelContainer,
        _ projection: ModelContainer,
        device: String = "mac"
    ) async -> CloudProjectionCoordinator {
        await CloudProjectionCoordinator.makeForTesting(
            applicationContainer: app, projectionContainer: projection,
            center: NotificationCenter(), deviceID: device
        )
    }

    private func queueRow(
        device: String,
        guid: String,
        queued: Bool,
        position: Int,
        membershipUpdatedAt: TimeInterval? = nil,
        modifiedAt: TimeInterval
    ) -> CloudQueueItemProjection {
        let row = CloudQueueItemProjection()
        row.feedURL = "https://example.com/feed"
        row.episodeGUID = guid
        row.sourceDeviceID = device
        row.isQueued = queued
        row.position = position
        row.membershipUpdatedAt = membershipUpdatedAt.map(Date.init(timeIntervalSince1970:))
            ?? .distantPast
        row.modifiedAt = Date(timeIntervalSince1970: modifiedAt)
        return row
    }
}
