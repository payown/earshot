import XCTest
import SwiftData
import Observation
import os
@testable import Earshot

@MainActor
final class QuickActionBuildersTests: XCTestCase {
    private struct InboxRouteEvent: Equatable, Sendable {
        let name: String
        let feedURL: String?
        let eligibilityOnly: Bool
        let settingsOnly: Bool
    }

    func testInboxExclusionThroughBothRoutesScopesEventsAndRefreshesLargeInbox() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let ctx = container.mainContext
        var shows: [Podcast] = []
        var queuedEpisode: Episode?
        var inboxEpisodes: [Episode] = []
        for i in 0..<288 {
            let show = Podcast(
                feedURL: "https://fixture.test/\(i)", title: "Show \(i)",
                inboxExcluded: i == 1, inboxIncluded: i == 1 || i == 2
            )
            ctx.insert(show)
            shows.append(show)
            for j in 0..<10 {
                let episode = Episode(
                    guid: "\(i)-\(j)", title: "Episode \(j)", audioURL: "https://fixture.test/\(i)/\(j).mp3",
                    pubDate: Date(timeIntervalSince1970: Double(i * 10 + j)), inboxDismissed: j > 0
                )
                episode.podcast = show
                ctx.insert(episode)
                if j == 0 { inboxEpisodes.append(episode) }
                if i == 0, j == 1 { queuedEpisode = episode }
            }
        }
        try ctx.save()
        let matchingEpisodeIDs = inboxEpisodes.map(\.persistentModelID)
        let target = shows[0]
        let folderRepo = FolderRepository(context: ctx)
        let folder = folderRepo.createFolder(name: "Synthetic folder")
        folderRepo.add(target, to: folder)
        folderRepo.add(shows[1], to: folder)
        QueueRepository(context: ctx).add(try XCTUnwrap(queuedEpisode))
        try ctx.save()

        let originalLibrary = try ctx.fetch(LibraryPodcastSnapshot.descriptor()).map(\.persistentModelID)
        let originalCounts = try await LibraryUnplayedCounts.load(container: container, podcastIDs: originalLibrary)
        XCTAssertEqual(originalLibrary.count, 288)
        XCTAssertEqual(originalCounts.count, 288)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Episode>()), 2_880)
        let initialQueue = await TabBadgeSnapshotLoader.queueCount(modelContainer: container)
        XCTAssertEqual(initialQueue.count, 1)

        let names: [Notification.Name] = [.earshotSubscriptionsDidChange, .earshotInboxDidChange, .earshotQueueDidChange]
        let recorded = OSAllocatedUnfairLock(initialState: [InboxRouteEvent]())
        let tokens = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { notification in
                recorded.withLock {
                    $0.append(InboxRouteEvent(
                        name: notification.name.rawValue, feedURL: notification.object as? String,
                        eligibilityOnly: PodcastSettingsPersistence.isInboxEligibilityOnly(notification),
                        settingsOnly: notification.userInfo?[PodcastSettingsPersistence.settingsOnlyKey] as? Bool == true
                    ))
                }
            }
        }
        defer { tokens.forEach { NotificationCenter.default.removeObserver($0) } }

        func assertInbox(_ expected: Bool) async throws {
            let size = expected ? 287 : 288
            let listing = try await InboxSnapshotLoader.all(modelContainer: container, optInOnly: false)
            let badge = await TabBadgeSnapshotLoader.inboxCount(modelContainer: container, optInOnly: false)
            let foldered = try await InboxSnapshotLoader.folder(modelContainer: container, id: folder.persistentModelID, optInOnly: false)
            let optIn = try await InboxSnapshotLoader.all(modelContainer: container, optInOnly: true)
            XCTAssertEqual(listing.inspectedCount, size)
            XCTAssertEqual(listing.ids.count, size)
            XCTAssertEqual(badge.count, size)
            XCTAssertEqual(listing.ids.contains(matchingEpisodeIDs[0]), !expected)
            XCTAssertTrue(listing.ids.contains(matchingEpisodeIDs[1]), "An explicit opt-in still overrides exclusion")
            XCTAssertEqual(foldered.ids.count, expected ? 1 : 2)
            XCTAssertEqual(Set(optIn.ids), Set([matchingEpisodeIDs[1], matchingEpisodeIDs[2]]))
            let fresh = ModelContext(container)
            let id = target.persistentModelID
            let saved = try fresh.fetch(FetchDescriptor<Podcast>(predicate: #Predicate { $0.persistentModelID == id })).first
            XCTAssertEqual(saved?.inboxExcluded, expected)
            XCTAssertEqual(saved?.inboxIncluded, false)
        }

        let rowObserved = OSAllocatedUnfairLock(initialState: false)
        let originalLabel = withObservationTracking {
            PodcastAction.presentations([.toggleInboxExclude], for: target).first?.label
        } onChange: { rowObserved.withLock { $0 = true } }
        XCTAssertEqual(originalLabel, "Exclude from Inbox")
        func activateRotor() throws {
            let action = buildPodcastActions(
                podcast: target, order: [.toggleInboxExclude], context: ctx,
                onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
            )
            try XCTUnwrap(action.first).run()
        }

        try await assertInbox(false)
        try activateRotor()
        XCTAssertTrue(rowObserved.withLock { $0 }, "The existing Library model invalidates its action without a Library reload")
        XCTAssertEqual(PodcastAction.presentations([.toggleInboxExclude], for: target).first?.label, "Include in Inbox")
        try await assertInbox(true)
        try activateRotor()
        try await assertInbox(false)
        // This is the same synchronous setter invoked by the Settings Toggle.
        XCTAssertTrue(try PodcastSettingsPersistence.setInboxExcluded(true, for: target, in: ctx))
        try await assertInbox(true)
        XCTAssertTrue(try PodcastSettingsPersistence.setInboxExcluded(false, for: target, in: ctx))
        try await assertInbox(false)
        XCTAssertFalse(try PodcastSettingsPersistence.setInboxExcluded(false, for: target, in: ctx))
        let events = recorded.withLock { $0 }
        XCTAssertEqual(events, Array(repeating: [
            InboxRouteEvent(name: Notification.Name.earshotSubscriptionsDidChange.rawValue, feedURL: target.feedURL, eligibilityOnly: true, settingsOnly: true),
            InboxRouteEvent(name: Notification.Name.earshotInboxDidChange.rawValue, feedURL: nil, eligibilityOnly: true, settingsOnly: false)
        ], count: 4).flatMap { $0 })
        XCTAssertEqual(try ctx.fetch(LibraryPodcastSnapshot.descriptor()).map(\.persistentModelID), originalLibrary)
        let finalCounts = try await LibraryUnplayedCounts.load(container: container, podcastIDs: originalLibrary)
        XCTAssertEqual(finalCounts, originalCounts)
        let finalQueue = await TabBadgeSnapshotLoader.queueCount(modelContainer: container)
        XCTAssertEqual(finalQueue, initialQueue)

        let other = buildPodcastActions(podcast: target, order: [.toggleNotifications], context: ctx,
                                       onOpenDetail: {}, onShare: {}, onUnsubscribe: {})
        try XCTUnwrap(other.first).run()
        XCTAssertEqual(recorded.withLock { Array($0.dropFirst(events.count)).map(\.eligibilityOnly) }, [false, false])
    }

    func testInboxExclusionFailureRestoresOnlyPreferenceAndDoesNotNotify() throws {
        enum SaveFailure: Error { case fixture }
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://fixture.test/failure", title: "Original")
        ctx.insert(podcast)
        try ctx.save()
        podcast.title = "An unrelated pending title"
        let center = NotificationCenter()
        let events = OSAllocatedUnfairLock(initialState: 0)
        let tokens = [Notification.Name.earshotInboxDidChange, .earshotSubscriptionsDidChange].map { name in
            center.addObserver(forName: name, object: nil, queue: nil) { _ in events.withLock { $0 += 1 } }
        }
        defer { tokens.forEach { center.removeObserver($0) } }
        XCTAssertThrowsError(try PodcastSettingsPersistence.setInboxExcluded(
            true, for: podcast, in: ctx, center: center, save: { _ in throw SaveFailure.fixture }
        ))
        XCTAssertFalse(podcast.inboxExcluded)
        XCTAssertEqual(podcast.title, "An unrelated pending title")
        XCTAssertTrue(ctx.hasChanges)
        XCTAssertEqual(events.withLock { $0 }, 0)
        let fresh = ModelContext(ctx.container)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<Podcast>()).first?.inboxExcluded, false)
    }


    private func makeEpisode(_ ctx: ModelContext, played: Bool = false) -> Episode {
        let p = Podcast(feedURL: "https://x/a.xml", title: "Show")
        ctx.insert(p)
        let e = Episode(guid: "g", title: "Ep", audioURL: "https://x/a.mp3")
        e.podcast = p
        e.isPlayed = played
        ctx.insert(e)
        return e
    }

    func testEpisodeActionsPreserveConfiguredOrder() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildEpisodeActions(
            episode: episode,
            order: [.share, .playNow, .addToQueueTop],
            player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx,
            onShowNotes: {},
            onShare: {},
            onBookmarks: {}
        )
        XCTAssertEqual(items.map(\.label), ["Share", "Play now", "Play next"])
    }

    func testRefreshEpisodeAudioHasApprovedExactLabelAndRequiresPodcast() {
        let context = TestStore.freshContext()
        let episode = makeEpisode(context)
        XCTAssertEqual(EpisodeAction.refreshAudio.label, "Refresh episode audio")
        XCTAssertEqual(
            availableEpisodeActions(episode: episode, order: [.refreshAudio]),
            [.refreshAudio]
        )

        let detached = Episode(
            guid: "preview", title: "Preview", audioURL: "https://x/preview.mp3"
        )
        XCTAssertEqual(
            availableEpisodeActions(episode: detached, order: [.refreshAudio]),
            []
        )
    }

    func testEpisodeMarkPlayedLabelReflectsState() {
        let ctx = TestStore.freshContext()
        let played = makeEpisode(ctx, played: true)
        let items = buildEpisodeActions(
            episode: played, order: [.markPlayed], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}
        )
        XCTAssertEqual(items.map(\.label), ["Mark as unplayed"])
    }

    func testDeferredEpisodeActionLabelsMatchDynamicBuilderLabels() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx, played: true)
        episode.downloadStatus = .downloaded

        XCTAssertEqual(EpisodeAction.markPlayed.label(for: episode), "Mark as unplayed")
        XCTAssertEqual(EpisodeAction.download.label(for: episode), "Remove download")
        XCTAssertEqual(EpisodeAction.share.label(for: episode), "Share")
    }

    func testDeferredEpisodeActionDestructiveRolesMatchBuilderMetadata() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)

        XCTAssertFalse(EpisodeAction.download.isDestructive(for: episode))
        episode.downloadStatus = .downloaded
        XCTAssertTrue(EpisodeAction.download.isDestructive(for: episode))
        XCTAssertTrue(EpisodeAction.unfollow.isDestructive(for: episode))
        XCTAssertFalse(EpisodeAction.markPlayed.isDestructive(for: episode))
    }

    func testAvailableEpisodeActionsPreserveOrderAndSurfaceCapabilities() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        episode.transcriptURL = "https://x/transcript.vtt"
        let order: [EpisodeAction] = [
            .share, .unfollow, .exportTranscript, .exportAudio,
            .addToFolder, .moveToFolder, .playNow,
        ]

        XCTAssertEqual(
            availableEpisodeActions(episode: episode, order: order),
            [.share, .playNow]
        )
        XCTAssertEqual(
            availableEpisodeActions(
                episode: episode,
                order: order,
                supportsUnfollow: true,
                supportsExport: true,
                supportsTranscriptExport: true,
                supportsAddToFolder: true,
                supportsMoveToFolder: true
            ),
            order
        )
    }

    func testRemoveFromInboxIsAvailableOnlyOnInboxSurface() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)

        XCTAssertEqual(
            availableEpisodeActions(episode: episode, order: [.removeFromInbox, .share]),
            [.share]
        )
        XCTAssertEqual(
            availableEpisodeActions(
                episode: episode,
                order: [.removeFromInbox, .share],
                supportsRemoveFromInbox: true
            ),
            [.removeFromInbox, .share]
        )
    }

    func testRemoveFromInboxActionInvokesCallback() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        var removed = false
        let items = buildEpisodeActions(
            episode: episode,
            order: [.removeFromInbox],
            player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx,
            onShowNotes: {},
            onShare: {},
            onBookmarks: {},
            onRemoveFromInbox: { removed = true }
        )

        XCTAssertEqual(items.map(\.label), ["Remove from Inbox"])
        items.first?.run()
        XCTAssertTrue(removed)
    }

    func testAvailableEpisodeActionsRequireAudioAndPodcast() {
        let ctx = TestStore.freshContext()
        let episode = Episode(guid: "detached", title: "Detached", audioURL: "")
        ctx.insert(episode)

        XCTAssertEqual(
            availableEpisodeActions(
                episode: episode,
                order: [.exportTranscript, .exportAudio, .unfollow, .share],
                supportsUnfollow: true,
                supportsExport: true,
                supportsTranscriptExport: true
            ),
            [.share]
        )
    }

    func testEpisodeBookmarksActionInvokesCallback() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        var opened = false
        let items = buildEpisodeActions(
            episode: episode, order: [.viewBookmarks], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: { opened = true }
        )
        XCTAssertEqual(items.map(\.label), ["Bookmarks"])
        items.first?.run()
        XCTAssertTrue(opened)
    }

    func testEpisodeQueueActionsInvokeFocusHookBeforeMutation() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        var calls = 0
        let items = buildEpisodeActions(
            episode: episode,
            order: [.playNow, .addToQueueTop, .addToQueueFront, .addToQueueBottom, .markPlayed],
            player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx,
            onShowNotes: {},
            onShare: {},
            onBookmarks: {},
            onWillQueue: { calls += 1 }
        )

        items.forEach { $0.run() }

        XCTAssertEqual(calls, 4, "Only the four actions that queue an episode invoke the focus hook")
    }

    func testAddToTopEpisodeActionEnqueuesAtFront() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let previous = Episode(guid: "previous", title: "Previous", audioURL: "https://x/previous.mp3")
        previous.podcast = episode.podcast
        ctx.insert(previous)
        let repo = QueueRepository(context: ctx)
        repo.add(previous)
        let settings = SettingsStore()
        settings.queueGrouping = .podcast

        let actions = buildEpisodeActions(
            episode: episode, order: [.addToQueueFront], player: PlayerService(),
            downloads: DownloadManager(), context: ctx, settings: settings,
            onShowNotes: {}, onShare: {}, onBookmarks: {}
        )
        XCTAssertEqual(actions.map(\.label), ["Add to top of Queue"])
        actions.first?.run()
        XCTAssertEqual(repo.queue().map(\.title), ["Ep", "Previous"])
        XCTAssertEqual(settings.queueGrouping, .none)
    }

    func testQueueActionsDropAllMovesInNoneMode() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildQueueActions(
            episode: episode,
            order: defaultQueueItemActions,
            moveMode: .none,
            player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx,
            onShowNotes: {},
            onFocus: { _ in }
        )
        XCTAssertEqual(items.map(\.label), ["Play now", "Remove from queue", "Open show notes", "Download"])
    }

    func testQueueActionsGroupedModeScopesAllMovesToGroup() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildQueueActions(
            episode: episode,
            order: [.moveToTop, .moveUp, .playNow, .moveDown, .moveToBottom],
            moveMode: .grouped,
            player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx,
            onShowNotes: {},
            onFocus: { _ in }
        )
        XCTAssertEqual(items.map(\.label), ["Move to top of group", "Move up", "Play now", "Move down", "Move to bottom of group"])
    }

    func testQueueActionsFolderGroupedModeKeepsSameAccessibleMoveActions() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildQueueActions(
            episode: episode,
            order: [.moveToTop, .moveUp, .playNow, .moveDown, .moveToBottom],
            moveMode: .groupedByFolder(resolution: .empty),
            player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx,
            onShowNotes: {},
            onFocus: { _ in }
        )
        XCTAssertEqual(items.map(\.label), ["Move to top of group", "Move up", "Play now", "Move down", "Move to bottom of group"])
    }

    func testQueueActionsFlatModeIncludesAllMovesInConfiguredOrder() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildQueueActions(
            episode: episode,
            order: [.moveToTop, .playNow, .removeFromQueue],
            moveMode: .flat,
            player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx,
            onShowNotes: {},
            onFocus: { _ in }
        )
        XCTAssertEqual(items.map(\.label), ["Move to top", "Play now", "Remove from queue"])
    }

    func testAvailableQueueActionsMirrorMoveModeWithoutBuildingRunners() {
        let order: [QueueItemAction] = [
            .moveToTop, .moveUp, .playNow, .moveDown, .moveToBottom,
        ]
        XCTAssertEqual(
            availableQueueActions(order: order, moveMode: .none),
            [.playNow]
        )
        XCTAssertEqual(
            availableQueueActions(order: order, moveMode: .grouped),
            order
        )
        XCTAssertEqual(availableQueueActions(order: order, moveMode: .flat), order)
    }

    func testDeferredQueueMetadataMatchesDynamicBuilderMetadata() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        XCTAssertEqual(QueueItemAction.download.label(for: episode), "Download")
        XCTAssertFalse(QueueItemAction.download.isDestructive(for: episode))
        episode.downloadStatus = .downloaded
        XCTAssertEqual(QueueItemAction.download.label(for: episode), "Remove download")
        XCTAssertTrue(QueueItemAction.download.isDestructive(for: episode))
        XCTAssertTrue(QueueItemAction.removeFromQueue.isDestructive(for: episode))
    }

    func testQueueCatalogSharesEpisodePresentationAndOmitsInapplicableActions() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let configured: [QueueItemAction] = [
            .markPlayed, .viewBookmarks, .share, .exportTranscript, .exportAudio,
            .refreshAudio, .addToFolder, .moveToFolder, .unfollow, .removeFromQueue
        ]
        XCTAssertEqual(availableQueueActions(order: configured, moveMode: .flat, episode: episode),
                       configured.filter { $0 != .exportTranscript })
        XCTAssertEqual(QueueItemAction.markPlayed.settingsLabel, EpisodeAction.markPlayed.settingsLabel)
        XCTAssertEqual(QueueItemAction.markPlayed.label(for: episode), "Mark as played")
        episode.isPlayed = true
        XCTAssertEqual(QueueItemAction.markPlayed.label(for: episode), "Mark as unplayed")
        XCTAssertTrue(QueueItemAction.unfollow.isDestructive(for: episode))
        episode.transcriptURL = "https://fixture.test/transcript.vtt"
        XCTAssertEqual(availableQueueActions(order: configured, moveMode: .flat, episode: episode), configured)
        episode.audioURL = ""
        XCTAssertFalse(availableQueueActions(order: configured, moveMode: .flat, episode: episode).contains(.exportAudio))
        XCTAssertNil(ConfiguredRowDefault.action(
            configured: [.exportAudio, .markPlayed],
            applicable: availableQueueActions(order: [.exportAudio, .markPlayed], moveMode: .flat, episode: episode)
        ), "An inapplicable first choice must retain native row activation")
    }

    func testSharedQueueRunnersReachExistingEpisodePresenters() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        episode.transcriptURL = "https://fixture.test/transcript.vtt"
        var called: [String] = []
        for action in [QueueItemAction.viewBookmarks, .share, .exportTranscript,
                       .exportAudio, .addToFolder, .moveToFolder, .unfollow, .openShowNotes] {
            let item = buildQueueActions(
                episode: episode, order: [action], moveMode: .flat,
                player: PlayerService(), downloads: DownloadManager(), context: ctx,
                onShowNotes: { called.append("notes") }, onFocus: { _ in },
                onShare: { called.append("share") }, onBookmarks: { called.append("bookmarks") },
                onExport: { called.append("audio") },
                onExportTranscript: { called.append("transcript") },
                onAddToFolder: { _ in called.append("add folder") },
                onMoveToFolder: { _ in called.append("move folder") },
                onUnfollow: { called.append("unfollow") }
            ).first
            XCTAssertNotNil(item, "\(action)")
            item?.run()
        }
        XCTAssertEqual(called, ["bookmarks", "share", "transcript", "audio",
                                "add folder", "move folder", "unfollow", "notes"])
    }

    func testQueuePlainMarkPlayedFollowsSettingWithoutPlayingNext() throws {
        for keep in [false, true] {
            let ctx = TestStore.freshContext()
            let first = makeEpisode(ctx)
            let second = Episode(guid: "second", title: "Second", audioURL: "https://x/second.mp3")
            second.podcast = first.podcast
            ctx.insert(second)
            try ctx.save()
            let repo = QueueRepository(context: ctx)
            repo.add(first)
            repo.add(second)
            AppSettingsStore(context: ctx).setBool(keep, for: SettingsKey.keepFinishedEpisodesInQueue)
            let player = PlayerService()
            let item = buildQueueActions(
                episode: first, order: [.markPlayed], moveMode: .flat,
                player: player, downloads: DownloadManager(), context: ctx,
                onShowNotes: {}, onFocus: { _ in }
            ).first
            XCTAssertEqual(item?.label, "Mark as played")
            item?.run()
            XCTAssertTrue(first.isPlayed)
            XCTAssertEqual(repo.queue().map(\.guid), keep ? ["g", "second"] : ["second"])
            XCTAssertNil(player.nowPlayingEpisodeID, "Plain Mark as played does not start the next item")
            let unplayed = buildQueueActions(
                episode: first, order: [.markPlayed], moveMode: .flat,
                player: player, downloads: DownloadManager(), context: ctx,
                onShowNotes: {}, onFocus: { _ in }
            ).first
            XCTAssertEqual(unplayed?.label, "Mark as unplayed")
            unplayed?.run()
            XCTAssertFalse(first.isPlayed)
            XCTAssertEqual(repo.queue().map(\.guid), keep ? ["g", "second"] : ["second"])
        }
    }

    // MARK: #572 — configurable Unfollow on episode rows

    func testUnfollowOmittedWhenSurfaceCannotUnfollow() {
        // Acceptance criterion: #572 — surfaces that pass no onUnfollow (the
        // detached search preview, #517 zero-store-writes contract) get no
        // "Unfollow this podcast" item; the other available actions stay intact
        // and in order, including the always-reachable audio repair escape hatch.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildEpisodeActions(
            episode: episode, order: defaultEpisodeActions, player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}
        )
        XCTAssertEqual(items.map(\.label), [
            "Play now", "Add to end of queue", "Play next", "Add to top of Queue", "Download",
            "Mark as played", "Bookmarks", "Open show notes", "Share",
            "Refresh episode audio",
        ])
        XCTAssertFalse(items.map(\.label).contains("Unfollow this podcast"))
    }

    func testUnfollowPresentDestructiveAtConfiguredPosition() {
        // Acceptance criterion: #572 — the item sits exactly where the user put
        // `.unfollow` (mid-list here, not forced last) and is destructive.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildEpisodeActions(
            episode: episode, order: [.share, .unfollow, .playNow], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}, onUnfollow: {}
        )
        XCTAssertEqual(items.map(\.label), ["Share", "Unfollow this podcast", "Play now"])
        XCTAssertTrue(items[1].isDestructive)
        XCTAssertFalse(items[0].isDestructive)
        XCTAssertFalse(items[2].isDestructive)
    }

    func testUnfollowOmittedForDetachedEpisode() {
        // Acceptance criterion: #572 — an episode with no podcast (detached
        // search-preview episode) never offers Unfollow even with a handler.
        let ctx = TestStore.freshContext()
        let detached = Episode(guid: "d", title: "Detached", audioURL: "https://x/d.mp3")
        ctx.insert(detached)
        let items = buildEpisodeActions(
            episode: detached, order: [.unfollow, .share], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}, onUnfollow: {}
        )
        XCTAssertEqual(items.map(\.label), ["Share"])
    }

    func testUnfollowRunnerRequestsConfirmationAndDeletesNothing() throws {
        // Acceptance criterion: #572 — activation only asks the caller to open
        // its confirmation dialog; the runner itself never unfollows.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        var confirmationRequested = false
        let items = buildEpisodeActions(
            episode: episode, order: [.unfollow], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {},
            onUnfollow: { confirmationRequested = true }
        )
        items.first?.run()
        XCTAssertTrue(confirmationRequested)
        // The podcast (and the episode's link to it) must survive the run.
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Podcast>()), 1)
        XCTAssertNotNil(episode.podcast)
    }

    func testShuffledFullOrderBuildsAllNineLabelsInOrder() {
        // Regression guard: a full 9-action order in an arbitrary shuffle comes
        // back label-for-label in that order — compactMap must not reorder.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let shuffled: [EpisodeAction] = [
            .markPlayed, .unfollow, .share, .download, .playNow,
            .openShowNotes, .addToQueueBottom, .viewBookmarks, .addToQueueTop,
        ]
        let items = buildEpisodeActions(
            episode: episode, order: shuffled, player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}, onUnfollow: {}
        )
        XCTAssertEqual(items.map(\.label), [
            "Mark as played", "Unfollow this podcast", "Share", "Download",
            "Play now", "Open show notes", "Add to end of queue", "Bookmarks",
            "Play next",
        ])
    }

    func testFirstBuiltActionIsFirstConfiguredAction() {
        // The default double-tap reads `actions.first` (EpisodeRow) — it must
        // be the user's FIRST configured action, never the rotor-reversed one.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildEpisodeActions(
            episode: episode, order: defaultEpisodeActions, player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}, onUnfollow: {}
        )
        XCTAssertEqual(items.first?.label, "Play now")
    }

    // MARK: #579 — onMarkPlayed focus runner on the .markPlayed action

    func testMarkPlayedRunnerReceivesNewValueBeforeFlip() {
        // Acceptance criterion: #579 — the runner fires with the NEW played
        // value BEFORE episode.isPlayed flips, so the surface can still find
        // this row's neighbor in its visible list and move VoiceOver focus.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx, played: false)
        var receivedNewValue: Bool?
        var isPlayedWhenSpyFired: Bool?
        let items = buildEpisodeActions(
            episode: episode, order: [.markPlayed], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {},
            onMarkPlayed: { newValue in
                receivedNewValue = newValue
                isPlayedWhenSpyFired = episode.isPlayed
            }
        )
        XCTAssertEqual(items.map(\.label), ["Mark as played"])
        items.first?.run()
        XCTAssertEqual(receivedNewValue, true, "spy receives the NEW played value")
        XCTAssertEqual(isPlayedWhenSpyFired, false, "spy fires BEFORE the state flips")
        XCTAssertTrue(episode.isPlayed, "state still flips after the spy returns")
    }

    func testMarkPlayedRunnerFiresOnUnplayDirectionToo() {
        // Acceptance criterion: #579 — played→unplayed fires the runner as
        // well, delivering the new value (false) before the flip.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx, played: true)
        var receivedNewValue: Bool?
        var isPlayedWhenSpyFired: Bool?
        let items = buildEpisodeActions(
            episode: episode, order: [.markPlayed], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {},
            onMarkPlayed: { newValue in
                receivedNewValue = newValue
                isPlayedWhenSpyFired = episode.isPlayed
            }
        )
        XCTAssertEqual(items.map(\.label), ["Mark as unplayed"])
        items.first?.run()
        XCTAssertEqual(receivedNewValue, false, "spy receives the NEW played value")
        XCTAssertEqual(isPlayedWhenSpyFired, true, "spy fires BEFORE the state flips")
        XCTAssertFalse(episode.isPlayed, "state still flips after the spy returns")
    }

    func testMarkUnplayedQuickActionClearsOnlyOlderMatchingRecoveryTick() throws {
        let context = TestStore.freshContext()
        let episode = makeEpisode(context, played: true)
        let completedAt = try XCTUnwrap(episode.playedAt)
        let key = DownloadTaskKey.key(feedURL: episode.podcast?.feedURL, guid: episode.guid)
        let defaults = UserDefaults.standard
        defaults.set(key, forKey: PlayerService.LivePositionKey.episode)
        defaults.set(598, forKey: PlayerService.LivePositionKey.seconds)
        defaults.set(completedAt.addingTimeInterval(-60),
                     forKey: PlayerService.LivePositionKey.updatedAt)
        defer {
            defaults.removeObject(forKey: PlayerService.LivePositionKey.episode)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.seconds)
            defaults.removeObject(forKey: PlayerService.LivePositionKey.updatedAt)
        }

        let actions = buildEpisodeActions(
            episode: episode, order: [.markPlayed], player: PlayerService(),
            downloads: DownloadManager(), context: context,
            onShowNotes: {}, onShare: {}, onBookmarks: {}
        )
        actions.first?.run()

        XCTAssertFalse(episode.isPlayed)
        XCTAssertNil(defaults.object(forKey: PlayerService.LivePositionKey.episode))
        XCTAssertNil(defaults.object(forKey: PlayerService.LivePositionKey.seconds))
    }

    func testMarkUnplayedQuickActionResetsPausedLoadedCheckpoint() throws {
        let context = TestStore.freshContext()
        try LocalAppSettingIdentity.setValue(
            "synthetic-phone", for: SettingsKey.listeningPlacesDeviceID, in: context
        )
        let episode = makeEpisode(context, played: true)
        episode.positionSeconds = 0
        episode.playedAt = Date.now.addingTimeInterval(-120)
        try context.save()
        let player = PlayerService()
        player.configure(context: context)
        let defaults = UserDefaults.standard
        let key = DownloadTaskKey.key(feedURL: episode.podcast?.feedURL, guid: episode.guid)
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
        XCTAssertEqual(player.currentPositionSeconds, 18)
        let actions = buildEpisodeActions(
            episode: episode, order: [.markPlayed], player: player,
            downloads: DownloadManager(), context: context,
            onShowNotes: {}, onShare: {}, onBookmarks: {}
        )
        XCTAssertEqual(actions.map(\.label), ["Mark as unplayed"])
        actions.first?.run()
        XCTAssertFalse(episode.isPlayed)
        XCTAssertEqual(episode.positionSeconds, 0)
        XCTAssertEqual(player.currentPositionSeconds, 0)
        player.play(episode)
        XCTAssertEqual(player.currentPositionSeconds, 0)
        XCTAssertEqual(episode.positionSeconds, 0)
    }

    func testMarkPlayedNilRunnerStillFlipsAndSaves() {
        // Regression guard: #579 — surfaces that pass no onMarkPlayed (the
        // default) keep the pre-#579 behavior: activation flips isPlayed and
        // persists the change.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx, played: false)
        let items = buildEpisodeActions(
            episode: episode, order: [.markPlayed], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}
        )
        items.first?.run()
        XCTAssertTrue(episode.isPlayed, "flip still happens with no runner")
        XCTAssertTrue(episode.inboxDismissed, "marking played dismisses from inbox (#546)")
        XCTAssertFalse(ctx.hasChanges, "runner saved the flip (saveQuickAction ran)")
    }

    // MARK: #457 — search-aware neighbor focus for Remove from queue

    /// Three distinct queued episodes (unique guids + feed URLs so the shared
    /// summary cache and Podcast.feedURL uniqueness never collide).
    private func makeQueuedTrio(_ ctx: ModelContext) -> [Episode] {
        let repo = QueueRepository(context: ctx)
        return (1...3).map { i in
            let p = Podcast(feedURL: "https://x/q\(i).xml", title: "Show \(i)")
            ctx.insert(p)
            let e = Episode(guid: "q\(i)", title: "Queued \(i)", audioURL: "https://x/q\(i).mp3")
            e.podcast = p
            ctx.insert(e)
            repo.add(e)
            return e
        }
    }

    private func removeAction(
        for episode: Episode,
        ctx: ModelContext,
        visibleQueue: (() -> [Episode])? = nil,
        onFocus: @escaping (PersistentIdentifier?) -> Void
    ) -> QuickActionItem? {
        buildQueueActions(
            episode: episode,
            order: [.removeFromQueue],
            moveMode: .flat,
            player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx,
            onShowNotes: {},
            onFocus: onFocus,
            visibleQueue: visibleQueue
        ).first
    }

    func testRemoveFromQueueNilProviderFocusesFullQueueNeighbor() {
        // Acceptance criterion: #457 — with no visibleQueue provider (the
        // default), removal focuses the neighbor in the FULL queue, exactly
        // the pre-#457 behavior.
        let ctx = TestStore.freshContext()
        let eps = makeQueuedTrio(ctx)
        var focused: PersistentIdentifier?
        removeAction(for: eps[0], ctx: ctx) { focused = $0 }?.run()
        XCTAssertEqual(focused, eps[1].persistentModelID,
                       "full-queue neighbor (the next row) takes focus")
        XCTAssertEqual(QueueRepository(context: ctx).queue().map(\.guid), ["q2", "q3"],
                       "the episode actually left the queue")
    }

    func testRemoveFromQueueVisibleQueueFocusesNeighborWithinSubset() {
        // Acceptance criterion: #457 — when a search narrows the list, the
        // focused neighbor is the adjacent VISIBLE row, not a filtered-out
        // full-queue neighbor whose id matches no rendered row.
        let ctx = TestStore.freshContext()
        let eps = makeQueuedTrio(ctx)
        var focused: PersistentIdentifier?
        // Search shows q1 and q3; q2 is hidden by the filter.
        removeAction(for: eps[0], ctx: ctx, visibleQueue: { [eps[0], eps[2]] }) {
            focused = $0
        }?.run()
        XCTAssertEqual(focused, eps[2].persistentModelID,
                       "focus lands on the next VISIBLE row (q3), not hidden q2")
        XCTAssertNotEqual(focused, eps[1].persistentModelID)
    }

    func testRemoveFromQueueLastVisibleRowFallsBackToPreviousVisible() {
        // Acceptance criterion: #457 — removing the last visible row focuses
        // the previous visible row.
        let ctx = TestStore.freshContext()
        let eps = makeQueuedTrio(ctx)
        var focused: PersistentIdentifier?
        removeAction(for: eps[2], ctx: ctx, visibleQueue: { [eps[0], eps[2]] }) {
            focused = $0
        }?.run()
        XCTAssertEqual(focused, eps[0].persistentModelID,
                       "no next visible row, so the previous visible row takes focus")
    }

    func testRemoveFromQueueSoleVisibleRowFocusesNil() {
        // Acceptance criterion: #457 — removing the only matching row leaves
        // nothing to focus; the callback still fires with nil so the caller
        // can clear its focus state.
        let ctx = TestStore.freshContext()
        let eps = makeQueuedTrio(ctx)
        var focusFired = false
        var focused: PersistentIdentifier?
        removeAction(for: eps[1], ctx: ctx, visibleQueue: { [eps[1]] }) {
            focusFired = true
            focused = $0
        }?.run()
        XCTAssertTrue(focusFired, "onFocus still fires so the caller can reset")
        XCTAssertNil(focused)
    }

    func testRemoveFromQueueCurrentEpisodeAdvancesPlayback() {
        // #619: removing the CURRENTLY PLAYING row via the Queue quick action
        // must stop it and advance to the next queued episode, not leave it
        // playing untouched.
        let ctx = TestStore.freshContext()
        let eps = makeQueuedTrio(ctx)
        let player = PlayerService()
        player.configure(context: ctx)
        player.play(eps[0])
        XCTAssertEqual(player.nowPlayingEpisodeID, eps[0].persistentModelID, "Precondition")

        let action = buildQueueActions(
            episode: eps[0],
            order: [.removeFromQueue],
            moveMode: .flat,
            player: player,
            downloads: DownloadManager(),
            context: ctx,
            onShowNotes: {},
            onFocus: { _ in }
        ).first

        action?.run()

        XCTAssertNil(eps[0].queueItem, "The removed episode must leave the queue")
        XCTAssertEqual(player.nowPlayingEpisodeID, eps[1].persistentModelID,
                       "Removing the row that's currently playing must advance to the next queued episode")
    }

    // MARK: displayedQueueOrder — grouped-display neighbor focus (#629)

    /// Two shows interleaved in the raw queue order: X1, Y1, X2, X3, Y2. Grouped
    /// order (matching what the grouped Queue screen renders) is X1, X2, X3, Y1, Y2.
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
        let x3 = Episode(guid: "x3", title: "X3", audioURL: "https://x/3.mp3")
        x3.podcast = showX
        ctx.insert(x3)
        let y2 = Episode(guid: "y2", title: "Y2", audioURL: "https://y/2.mp3")
        y2.podcast = showY
        ctx.insert(y2)

        let repo = QueueRepository(context: ctx)
        repo.add(x1)
        repo.add(y1)
        repo.add(x2)
        repo.add(x3)
        repo.add(y2)

        return (x1, x2, x3, y1, y2)
    }

    func testDisplayedQueueOrder_flatMode_returnsRawQueueOrder() {
        let ctx = TestStore.freshContext()
        _ = makeInterleavedShowsQueue(ctx)
        let repo = QueueRepository(context: ctx)

        let order = displayedQueueOrder(moveMode: .flat, flat: repo.queue(), grouped: repo.groupedQueue())

        XCTAssertEqual(
            order.map(\.guid), ["x1", "y1", "x2", "x3", "y2"],
            "Flat mode must use the raw interleaved queue order, unchanged"
        )
    }

    func testDisplayedQueueOrder_groupedMode_returnsGroupedFlattenedOrder() {
        let ctx = TestStore.freshContext()
        _ = makeInterleavedShowsQueue(ctx)
        let repo = QueueRepository(context: ctx)

        let order = displayedQueueOrder(moveMode: .grouped, flat: repo.queue(), grouped: repo.groupedQueue())

        XCTAssertEqual(
            order.map(\.guid), ["x1", "x2", "x3", "y1", "y2"],
            "Grouped mode must match the grouped-by-podcast order the screen actually renders"
        )
    }

    func testDisplayedQueueOrder_folderGroupedMode_returnsProvidedFolderOrder() {
        let ctx = TestStore.freshContext()
        _ = makeInterleavedShowsQueue(ctx)
        let repo = QueueRepository(context: ctx)
        let podcastGroups = repo.groupedQueue()
        let reversedGroups = Array(podcastGroups.reversed())

        let order = displayedQueueOrder(
            moveMode: .groupedByFolder(resolution: .empty),
            flat: repo.queue(),
            grouped: reversedGroups
        )

        XCTAssertEqual(order.map(\.guid), ["y1", "y2", "x1", "x2", "x3"])
    }

    /// End-to-end regression for #629: with grouped display, removing X1 (whose
    /// screen-adjacent row is X2, in Show X's own section) must focus X2 -- not
    /// Y1, which is only "next" in the raw interleaved order the user never sees.
    func testRemoveFromQueue_groupedDisplay_focusesScreenAdjacentNeighborNotRawNeighbor() {
        let ctx = TestStore.freshContext()
        let episodes = makeInterleavedShowsQueue(ctx)
        let repo = QueueRepository(context: ctx)
        var focused: PersistentIdentifier?

        let action = buildQueueActions(
            episode: episodes.x1,
            order: [.removeFromQueue],
            moveMode: .grouped,
            player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx,
            onShowNotes: {},
            onFocus: { focused = $0 },
            visibleQueue: {
                displayedQueueOrder(moveMode: .grouped, flat: repo.queue(), grouped: repo.groupedQueue())
            }
        ).first

        action?.run()

        XCTAssertEqual(
            focused, episodes.x2.persistentModelID,
            "Focus must land on X2 (screen-adjacent, same group), not Y1 (raw-order neighbor from a different group)"
        )
    }

    // MARK: #562 — Queue "Play now" honors open-player-on-play (Item 1)

    /// A player configured against `ctx` with `openPlayerOnPlay` set to `on`.
    private func makeConfiguredPlayer(_ ctx: ModelContext, openPlayerOnPlay on: Bool) -> PlayerService {
        let store = AppSettingsStore(context: ctx)
        store.setBool(on, for: SettingsKey.openPlayerOnPlay)
        let player = PlayerService()
        player.configure(context: ctx)
        return player
    }

    func testQueuePlayNowSettingOnRaisesFullPlayer() {
        // Acceptance criterion: Item 1 — the Queue rotor's "Play now" must route
        // through playFromEpisodeList so it honors #562, matching Inbox. Before
        // the fix it called player.play directly and never raised the player.
        let ctx = TestStore.freshContext()
        let player = makeConfiguredPlayer(ctx, openPlayerOnPlay: true)
        let episode = makeEpisode(ctx)
        let items = buildQueueActions(
            episode: episode, order: [.playNow], moveMode: .flat,
            player: player, downloads: DownloadManager(), context: ctx, onShowNotes: {}, onFocus: { _ in }
        )
        XCTAssertEqual(items.map(\.label), ["Play now"])
        XCTAssertFalse(player.pendingFullPlayerPresentation, "precondition: flag starts clear")
        items.first?.run()
        XCTAssertTrue(player.pendingFullPlayerPresentation,
                      "Queue Play now with setting ON must raise the full player")
    }

    func testQueuePlayNowSettingOffDoesNotRaiseFullPlayer() {
        // Acceptance criterion: Item 1 — with #562 OFF, the Queue rotor's
        // "Play now" plays in the background and never raises the player.
        let ctx = TestStore.freshContext()
        let player = makeConfiguredPlayer(ctx, openPlayerOnPlay: false)
        let episode = makeEpisode(ctx)
        let items = buildQueueActions(
            episode: episode, order: [.playNow], moveMode: .flat,
            player: player, downloads: DownloadManager(), context: ctx, onShowNotes: {}, onFocus: { _ in }
        )
        items.first?.run()
        XCTAssertFalse(player.pendingFullPlayerPresentation,
                       "Queue Play now with setting OFF must not raise the full player")
    }

    /// A podcast with `count` episodes already added to the queue, for exercising
    /// the group/binge play sequences.
    private func makeQueuedGroup(_ ctx: ModelContext, count: Int = 2) -> Podcast {
        let repo = QueueRepository(context: ctx)
        let p = Podcast(feedURL: "https://x/group.xml", title: "Group Show")
        ctx.insert(p)
        for i in 1...count {
            let e = Episode(guid: "grp\(i)", title: "Group Ep \(i)", audioURL: "https://x/grp\(i).mp3")
            e.podcast = p
            e.pubDate = Date(timeIntervalSince1970: TimeInterval(i))
            ctx.insert(e)
            repo.add(e)
        }
        return p
    }

    // These two view closures (QueueScreen "Play Group", EpisodeListView "Play
    // oldest first") aren't directly reachable from a unit test, so each test
    // replays the exact two-line sequence the button runs — repo returns the
    // episode to start, player.playFromEpisodeList starts it — and asserts #562
    // is honored. On-device verification is the real gate that the call sites
    // actually use playFromEpisodeList and not player.play.

    func testPlayGroupSequenceHonorsOpenPlayerSetting() {
        let ctxOn = TestStore.freshContext()
        let playerOn = makeConfiguredPlayer(ctxOn, openPlayerOnPlay: true)
        let repoOn = QueueRepository(context: ctxOn)
        let groupOn = makeQueuedGroup(ctxOn)
        let firstOn = try? XCTUnwrap(repoOn.playGroup(groupOn))
        playerOn.playFromEpisodeList(firstOn!)
        XCTAssertTrue(playerOn.pendingFullPlayerPresentation,
                      "Play Group with setting ON must raise the full player")

        let ctxOff = TestStore.freshContext()
        let playerOff = makeConfiguredPlayer(ctxOff, openPlayerOnPlay: false)
        let repoOff = QueueRepository(context: ctxOff)
        let groupOff = makeQueuedGroup(ctxOff)
        let firstOff = try? XCTUnwrap(repoOff.playGroup(groupOff))
        playerOff.playFromEpisodeList(firstOff!)
        XCTAssertFalse(playerOff.pendingFullPlayerPresentation,
                       "Play Group with setting OFF must not raise the full player")
    }

    func testPlayOldestFirstSequenceHonorsOpenPlayerSetting() {
        let ctxOn = TestStore.freshContext()
        let playerOn = makeConfiguredPlayer(ctxOn, openPlayerOnPlay: true)
        let repoOn = QueueRepository(context: ctxOn)
        let podOn = makeQueuedGroup(ctxOn)
        let episodesOn = QueueRepository(context: ctxOn).queue()
        let firstOn = try? XCTUnwrap(repoOn.bingeOldestFirst(podOn, episodes: episodesOn))
        playerOn.playFromEpisodeList(firstOn!)
        XCTAssertTrue(playerOn.pendingFullPlayerPresentation,
                      "Play oldest first with setting ON must raise the full player")

        let ctxOff = TestStore.freshContext()
        let playerOff = makeConfiguredPlayer(ctxOff, openPlayerOnPlay: false)
        let repoOff = QueueRepository(context: ctxOff)
        let podOff = makeQueuedGroup(ctxOff)
        let episodesOff = QueueRepository(context: ctxOff).queue()
        let firstOff = try? XCTUnwrap(repoOff.bingeOldestFirst(podOff, episodes: episodesOff))
        playerOff.playFromEpisodeList(firstOff!)
        XCTAssertFalse(playerOff.pendingFullPlayerPresentation,
                       "Play oldest first with setting OFF must not raise the full player")
    }

    // MARK: Queue Download action (Item 3)

    private func queueDownloadItem(_ ctx: ModelContext, episode: Episode, downloads: DownloadManager) -> QuickActionItem? {
        buildQueueActions(
            episode: episode, order: [.download], moveMode: .flat,
            player: PlayerService(), downloads: downloads, context: ctx,
            onShowNotes: {}, onFocus: { _ in }
        ).first
    }

    func testQueueDownloadActionLabelWhenNotDownloaded() {
        // Acceptance criterion: Item 3 — a not-downloaded episode offers a
        // non-destructive "Download", mirroring the episode-row builder.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx) // default status .none
        let item = queueDownloadItem(ctx, episode: episode, downloads: DownloadManager())
        XCTAssertEqual(item?.label, "Download")
        XCTAssertEqual(item?.isDestructive, false)
    }

    func testQueueDownloadActionLabelWhenDownloaded() {
        // Acceptance criterion: Item 3 — a downloaded episode flips the label to
        // the destructive "Remove download".
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        episode.downloadStatus = .downloaded
        let item = queueDownloadItem(ctx, episode: episode, downloads: DownloadManager())
        XCTAssertEqual(item?.label, "Remove download")
        XCTAssertEqual(item?.isDestructive, true)
    }

    func testQueueRemoveDownloadRunResetsStatus() {
        // Acceptance criterion: Item 3 — running the action on a downloaded
        // episode removes the download (status resets, path cleared).
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        episode.downloadStatus = .downloaded
        episode.downloadPath = "ep.mp3"
        let downloads = DownloadManager()
        downloads.configure(context: ctx)
        queueDownloadItem(ctx, episode: episode, downloads: downloads)?.run()
        XCTAssertEqual(episode.downloadStatus, .none, "Remove download resets the status")
        XCTAssertNil(episode.downloadPath, "Remove download clears the stored path")
    }

    func testQueueDefaultActionsAppendDownloadLast() {
        // Acceptance criterion: Item 3 — Download is the last default queue
        // action, so existing users get it appended at the end of their rotor.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildQueueActions(
            episode: episode, order: defaultQueueItemActions, moveMode: .flat,
            player: PlayerService(), downloads: DownloadManager(), context: ctx,
            onShowNotes: {}, onFocus: { _ in }
        )
        XCTAssertEqual(items.map(\.label).last, "Download")
    }

    func testPodcastToggleLabelsReflectState() {
        let ctx = TestStore.freshContext()
        let p = Podcast(feedURL: "https://x/a.xml", title: "Show", autoQueue: true)
        ctx.insert(p)
        let items = buildPodcastActions(
            podcast: p,
            order: [.toggleAutoQueue, .toggleNotifications],
            context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        XCTAssertEqual(
            items.map(\.label),
            ["Turn off auto-queue", "Turn on new episode notifications"]
        )
    }

    func testFailedFeedRowsOmitDownloadAllWithoutChangingLibraryActions() {
        let configured: [PodcastAction] = [
            .downloadAll, .share, .openDetail, .toggleInboxInclude, .toggleInboxExclude,
            .unsubscribe, .changeDownloadCount,
        ]

        XCTAssertEqual(
            visiblePodcastRowActions(configured, inboxOptInOnly: false),
            [.downloadAll, .share, .toggleInboxExclude, .unsubscribe, .changeDownloadCount]
        )
        XCTAssertEqual(
            visibleFeedRefreshPodcastActions(configured, inboxOptInOnly: true),
            [.share, .toggleInboxInclude, .unsubscribe, .changeDownloadCount]
        )
    }

    func testPodcastSettingsEditorActionsPreserveOrderAndInvokeCallbacks() {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://x/a.xml", title: "Show")
        ctx.insert(podcast)
        var opened: [String] = []

        let items = buildPodcastActions(
            podcast: podcast,
            order: [.editPodcastSpeed, .changeDownloadCount, .changeQueueAgeLimit],
            context: ctx,
            onOpenDetail: {},
            onShare: {},
            onUnsubscribe: {},
            onChangeDownloadCount: { opened.append("downloads") },
            onChangeQueueAgeLimit: { _ in opened.append("queue") },
            onEditPodcastSpeed: { _ in opened.append("speed") }
        )

        XCTAssertEqual(items.map(\.label), [
            "Edit per-podcast speed",
            "Change download count",
            "Change queue age limit",
        ])
        items.forEach { $0.run() }
        XCTAssertEqual(opened, ["speed", "downloads", "queue"])
        XCTAssertTrue(items.allSatisfy { !$0.isDestructive })
    }

    func testPodcastSettingsEditorActionsAreOmittedWithoutPresentationCallbacks() {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://x/a.xml", title: "Show")
        ctx.insert(podcast)

        let items = buildPodcastActions(
            podcast: podcast,
            order: [.changeDownloadCount, .changeQueueAgeLimit, .editPodcastSpeed, .share],
            context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )

        XCTAssertEqual(items.map(\.label), ["Share podcast"])
    }

    func testDefaultPodcastActionsContainSettingsEditorsBeforeUnfollow() throws {
        let editors: [PodcastAction] = [
            .changeDownloadCount, .changeQueueAgeLimit, .editPodcastSpeed,
        ]
        for editor in editors {
            XCTAssertTrue(PodcastAction.allCases.contains(editor))
            XCTAssertTrue(defaultPodcastActions.contains(editor))
            XCTAssertLessThan(
                try XCTUnwrap(defaultPodcastActions.firstIndex(of: editor)),
                try XCTUnwrap(defaultPodcastActions.firstIndex(of: .unsubscribe))
            )
        }
    }

    func testPodcastAutoQueueOptInActionQueuesLatestRecentEpisode() throws {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://x/a.xml", title: "Show")
        ctx.insert(podcast)
        let episode = Episode(
            guid: "latest",
            title: "Latest",
            audioURL: "https://x/latest.mp3",
            pubDate: Date().addingTimeInterval(-86_400)
        )
        episode.podcast = podcast
        ctx.insert(episode)
        try ctx.save()

        let items = buildPodcastActions(
            podcast: podcast,
            order: [.toggleAutoQueue],
            context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        items.first?.run()

        XCTAssertTrue(podcast.autoQueue)
        XCTAssertEqual(QueueRepository(context: ctx).queue().map(\.guid), ["latest"])
    }

    func testPodcastPreferenceQuickActionsUseScopedProjectionAndInboxInvalidation() throws {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://x/scoped.xml", title: "Scoped")
        ctx.insert(podcast)
        try ctx.save()
        var subscriptionNotices: [Notification] = []
        var inboxNotices: [Notification] = []
        let center = NotificationCenter.default
        let subscriptionToken = center.addObserver(forName: .earshotSubscriptionsDidChange, object: nil, queue: nil) {
            subscriptionNotices.append($0)
        }
        let inboxToken = center.addObserver(forName: .earshotInboxDidChange, object: nil, queue: nil) {
            inboxNotices.append($0)
        }
        defer {
            center.removeObserver(subscriptionToken)
            center.removeObserver(inboxToken)
        }

        for action in [PodcastAction.toggleAutoQueue, .toggleInboxExclude, .toggleInboxInclude] {
            let item = try XCTUnwrap(buildPodcastActions(
                podcast: podcast, order: [action], context: ctx,
                onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
            ).first)
            let beforeInbox = inboxNotices.count
            item.run()
            XCTAssertEqual(subscriptionNotices.last?.object as? String, podcast.feedURL)
            XCTAssertEqual(subscriptionNotices.last?.userInfo?[PodcastSettingsPersistence.settingsOnlyKey] as? Bool, true)
            XCTAssertEqual(inboxNotices.count - beforeInbox, action == .toggleAutoQueue ? 0 : 1)
            XCTAssertFalse(ctx.hasChanges)
        }
    }

    func testLargeLibraryPodcastActionAndSelectedStatusTimings() async throws {
        let ctx = TestStore.freshContext()
        var target: Podcast?
        for index in 0..<288 {
            let podcast = Podcast(feedURL: "https://scale.example/\(index).xml", title: "Show \(index)")
            ctx.insert(podcast)
            if index == 144 { target = podcast }
            for episodeIndex in 0..<10 {
                let episode = Episode(
                    guid: "\(index)-\(episodeIndex)", title: "Episode \(episodeIndex)",
                    audioURL: "https://scale.example/audio.mp3",
                    pubDate: Date().addingTimeInterval(-Double(episodeIndex + 1) * 86_400)
                )
                episode.podcast = podcast
                ctx.insert(episode)
            }
        }
        try ctx.save()
        let podcast = try XCTUnwrap(target)
        let podcastID = podcast.persistentModelID
        let targetIDs = Set(try ctx.fetch(FetchDescriptor<Episode>(predicate: #Predicate {
            $0.podcast?.persistentModelID == podcastID
        })).map(\.persistentModelID))
        let clock = ContinuousClock()
        for action in [PodcastAction.toggleAutoQueue, .toggleInboxExclude] {
            let item = try XCTUnwrap(buildPodcastActions(
                podcast: podcast, order: [action], context: ctx,
                onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
            ).first)
            let start = clock.now
            item.run()
            print("PERF_288x10 quick_\(action) \(clock.now - start)")
        }
        let settingsStart = clock.now
        podcast.inboxExcluded = false
        try PodcastSettingsPersistence.save(podcast, in: ctx)
        print("PERF_288x10 settings_exclude \(clock.now - settingsStart)")
        let repo = EpisodeRepository(context: ctx)
        let playedStart = clock.now
        let playedCount = await repo.markSelectedPlayed(in: podcast, ids: targetIDs)
        XCTAssertEqual(playedCount, 10)
        print("PERF_288x10 selected_played \(clock.now - playedStart)")
        let unplayedStart = clock.now
        let unplayedCount = await repo.markSelectedUnplayed(in: podcast, ids: targetIDs)
        XCTAssertEqual(unplayedCount, 10)
        print("PERF_288x10 selected_unplayed \(clock.now - unplayedStart)")
    }

    // MARK: #668 — opt-in inbox inclusion toggle

    func testDefaultPodcastActionsIncludesToggleInboxInclude() {
        // Acceptance criterion: #668 — the backing field (`Podcast.inboxIncluded`)
        // has existed since F2, so per the "no dead no-op" rule this joins the
        // default set directly rather than sitting behind a future-feature gate.
        XCTAssertTrue(PodcastAction.allCases.contains(.toggleInboxInclude))
        XCTAssertTrue(defaultPodcastActions.contains(.toggleInboxInclude))
    }

    func testToggleInboxIncludeLabelReflectsState() {
        let ctx = TestStore.freshContext()
        let notIncluded = Podcast(feedURL: "https://x/a.xml", title: "Show A", inboxIncluded: false)
        ctx.insert(notIncluded)
        let included = Podcast(feedURL: "https://x/b.xml", title: "Show B", inboxIncluded: true)
        ctx.insert(included)

        let notIncludedItems = buildPodcastActions(
            podcast: notIncluded, order: [.toggleInboxInclude], context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        XCTAssertEqual(notIncludedItems.map(\.label), ["Add to Inbox"])

        let includedItems = buildPodcastActions(
            podcast: included, order: [.toggleInboxInclude], context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        XCTAssertEqual(includedItems.map(\.label), ["Remove from Inbox"])
    }

    func testToggleInboxIncludeRunFlipsAndPersists() throws {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://x/a.xml", title: "Show", inboxIncluded: false)
        ctx.insert(podcast)
        try ctx.save()

        let items = buildPodcastActions(
            podcast: podcast, order: [.toggleInboxInclude], context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        items.first?.run()
        XCTAssertTrue(podcast.inboxIncluded, "activation toggles inboxIncluded on")
        XCTAssertFalse(ctx.hasChanges, "the runner saved the flip (saveQuickAction ran)")
        XCTAssertFalse(items.first?.isDestructive ?? true, "opting into the inbox is not destructive")

        // Rebuild (label + effect are state-derived) and run the reverse direction.
        let reverseItems = buildPodcastActions(
            podcast: podcast, order: [.toggleInboxInclude], context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        XCTAssertEqual(reverseItems.map(\.label), ["Remove from Inbox"])
        reverseItems.first?.run()
        XCTAssertFalse(podcast.inboxIncluded, "activation toggles inboxIncluded back off")
    }

    /// The rotor-scoping rule lives inline in `SubscriptionsView.rotorActions(for:)`
    /// as a `.filter` over the user's configured order — this exercises the same
    /// predicate in isolation, since the view itself isn't unit-testable here.
    func testToggleInboxIncludeDroppedFromOrderWhenOptInOff() {
        let order: [PodcastAction] = [.openDetail, .toggleNotifications, .toggleInboxInclude, .unsubscribe, .share]
        let inboxOptInOnly = false
        let filtered = order.filter { $0 != .openDetail && ($0 != .toggleInboxInclude || inboxOptInOnly) }
        XCTAssertFalse(filtered.contains(.toggleInboxInclude), "dropped from the rotor order entirely when opt-in mode is off")
        XCTAssertEqual(filtered, [.toggleNotifications, .unsubscribe, .share])
    }

    func testToggleInboxIncludeKeptInOrderWhenOptInOn() {
        let order: [PodcastAction] = [.openDetail, .toggleNotifications, .toggleInboxInclude, .unsubscribe, .share]
        let inboxOptInOnly = true
        let filtered = order.filter { $0 != .openDetail && ($0 != .toggleInboxInclude || inboxOptInOnly) }
        XCTAssertTrue(filtered.contains(.toggleInboxInclude), "kept in the rotor order once opt-in mode is on")
        XCTAssertEqual(filtered, [.toggleNotifications, .toggleInboxInclude, .unsubscribe, .share])
    }

    // MARK: #671 — normal-mode inbox exclusion toggle

    func testDefaultPodcastActionsIncludesToggleInboxExclude() {
        // Acceptance criterion: #671 — the backing field (`Podcast.inboxExcluded`)
        // already exists and is enforced by InboxRepository/InboxLogic, so this
        // joins the default set directly, mirroring `.toggleInboxInclude` (#668).
        XCTAssertTrue(PodcastAction.allCases.contains(.toggleInboxExclude))
        XCTAssertTrue(defaultPodcastActions.contains(.toggleInboxExclude))
    }

    func testToggleInboxExcludeLabelReflectsState() {
        let ctx = TestStore.freshContext()
        let notExcluded = Podcast(feedURL: "https://x/a.xml", title: "Show A", inboxExcluded: false)
        ctx.insert(notExcluded)
        let excluded = Podcast(feedURL: "https://x/b.xml", title: "Show B", inboxExcluded: true)
        ctx.insert(excluded)

        let notExcludedItems = buildPodcastActions(
            podcast: notExcluded, order: [.toggleInboxExclude], context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        XCTAssertEqual(notExcludedItems.map(\.label), ["Exclude from Inbox"])

        let excludedItems = buildPodcastActions(
            podcast: excluded, order: [.toggleInboxExclude], context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        XCTAssertEqual(excludedItems.map(\.label), ["Include in Inbox"])
    }

    func testToggleInboxExcludeRunFlipsAndPersists() throws {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://x/a.xml", title: "Show", inboxExcluded: false)
        ctx.insert(podcast)
        try ctx.save()

        let items = buildPodcastActions(
            podcast: podcast, order: [.toggleInboxExclude], context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        items.first?.run()
        XCTAssertTrue(podcast.inboxExcluded, "activation toggles inboxExcluded on")
        XCTAssertFalse(ctx.hasChanges, "the runner saved the flip (saveQuickAction ran)")
        XCTAssertFalse(items.first?.isDestructive ?? true, "excluding from the inbox is not destructive")

        // Rebuild (label + effect are state-derived) and run the reverse direction.
        let reverseItems = buildPodcastActions(
            podcast: podcast, order: [.toggleInboxExclude], context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        XCTAssertEqual(reverseItems.map(\.label), ["Include in Inbox"])
        reverseItems.first?.run()
        XCTAssertFalse(podcast.inboxExcluded, "activation toggles inboxExcluded back off")
    }

    /// The rotor-scoping rule lives inline in `SubscriptionsView.rotorActions(for:)`
    /// as a `.filter` over the user's configured order — this exercises the same
    /// predicate in isolation, since the view itself isn't unit-testable here.
    func testToggleInboxExcludeDroppedFromOrderWhenOptInOn() {
        let order: [PodcastAction] = [.openDetail, .toggleNotifications, .toggleInboxExclude, .unsubscribe, .share]
        let inboxOptInOnly = true
        let filtered = order.filter {
            guard $0 != .openDetail else { return false }
            if $0 == .toggleInboxInclude { return inboxOptInOnly }
            if $0 == .toggleInboxExclude { return !inboxOptInOnly }
            return true
        }
        XCTAssertFalse(filtered.contains(.toggleInboxExclude), "dropped from the rotor order entirely when opt-in mode is on")
        XCTAssertEqual(filtered, [.toggleNotifications, .unsubscribe, .share])
    }

    func testToggleInboxExcludeKeptInOrderWhenOptInOff() {
        let order: [PodcastAction] = [.openDetail, .toggleNotifications, .toggleInboxExclude, .unsubscribe, .share]
        let inboxOptInOnly = false
        let filtered = order.filter {
            guard $0 != .openDetail else { return false }
            if $0 == .toggleInboxInclude { return inboxOptInOnly }
            if $0 == .toggleInboxExclude { return !inboxOptInOnly }
            return true
        }
        XCTAssertTrue(filtered.contains(.toggleInboxExclude), "kept in the rotor order once opt-in mode is off (normal mode)")
        XCTAssertEqual(filtered, [.toggleNotifications, .toggleInboxExclude, .unsubscribe, .share])
    }

    // MARK: #689 — Export audio action

    func testExportTranscriptRequiresSourceAndRunner() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        episode.transcriptURL = "https://x/transcript.vtt"

        var exported = false
        let items = buildEpisodeActions(
            episode: episode, order: [.exportTranscript], player: PlayerService(),
            downloads: DownloadManager(), context: ctx,
            onShowNotes: {}, onShare: {}, onBookmarks: {},
            onExportTranscript: { exported = true }
        )
        XCTAssertEqual(items.map(\.label), ["Export transcript"])
        items.first?.run()
        XCTAssertTrue(exported)

        episode.transcriptURL = "   "
        let missing = buildEpisodeActions(
            episode: episode, order: [.exportTranscript], player: PlayerService(),
            downloads: DownloadManager(), context: ctx,
            onShowNotes: {}, onShare: {}, onBookmarks: {},
            onExportTranscript: {}
        )
        XCTAssertTrue(missing.isEmpty)
    }

    func testExportAudioIncludedWhenRunnerProvided() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildEpisodeActions(
            episode: episode, order: [.exportAudio, .share], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}, onExport: {}
        )
        XCTAssertEqual(items.map(\.label), ["Export audio", "Share"])
    }

    func testExportAudioOmittedWhenNoRunner() {
        // Mirrors the optional-onUnfollow pattern: a surface that passes no
        // onExport (the detached search preview) gets no "Export audio".
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildEpisodeActions(
            episode: episode, order: [.exportAudio, .share], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}
        )
        XCTAssertEqual(items.map(\.label), ["Share"])
    }

    func testExportAudioOmittedWhenEpisodeHasNoAudioURL() {
        let ctx = TestStore.freshContext()
        let noAudio = Episode(guid: "n", title: "No audio", audioURL: "")
        ctx.insert(noAudio)
        let items = buildEpisodeActions(
            episode: noAudio, order: [.exportAudio, .share], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}, onExport: {}
        )
        XCTAssertFalse(items.map(\.label).contains("Export audio"))
    }

    func testExportAudioRunnerInvokesCallback() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        var exported = false
        let items = buildEpisodeActions(
            episode: episode, order: [.exportAudio], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}, onExport: { exported = true }
        )
        items.first?.run()
        XCTAssertTrue(exported)
    }

    func testDefaultOrderPlacesExportAudioLateAndBeforeUnfollow() {
        // Placement matters for the migration append (#689): exportAudio must sit
        // late (after Share) and before the destructive Unfollow, in BOTH the
        // default order and the enum declaration order (which drives the append
        // for existing users via QuickActionRepository.resolve).
        XCTAssertTrue(defaultEpisodeActions.contains(.exportAudio))
        if let e = defaultEpisodeActions.firstIndex(of: .exportAudio),
           let u = defaultEpisodeActions.firstIndex(of: .unfollow) {
            XCTAssertLessThan(e, u)
        } else {
            XCTFail("default order must contain both exportAudio and unfollow")
        }
        if let e = EpisodeAction.allCases.firstIndex(of: .exportAudio),
           let u = EpisodeAction.allCases.firstIndex(of: .unfollow) {
            XCTAssertLessThan(e, u, "declaration order feeds the upgrade append")
        }
    }

    // MARK: #756 — Add/Move to folder episode actions

    func testEpisodeFolderActionsIncludedWhenRunnersProvided() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildEpisodeActions(
            episode: episode, order: [.addToFolder, .moveToFolder], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {},
            onAddToFolder: { _ in }, onMoveToFolder: { _ in }
        )
        XCTAssertEqual(items.map(\.label), ["Add to another folder", "Move to one folder"])
    }

    func testEpisodeFolderActionsOmittedWhenNoRunners() {
        // Same optional-callback contract as onExport/onUnfollow: the detached
        // search preview passes no folder runners and gets neither action.
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildEpisodeActions(
            episode: episode, order: [.addToFolder, .moveToFolder, .share], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {}
        )
        XCTAssertEqual(items.map(\.label), ["Share"])
    }

    func testEpisodeAddToFolderRunnerInvokesCallbackWithEpisode() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        var received: Episode?
        let items = buildEpisodeActions(
            episode: episode, order: [.addToFolder], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {},
            onAddToFolder: { received = $0 }
        )
        items.first?.run()
        XCTAssertIdentical(received, episode)
    }

    func testEpisodeMoveToFolderRunnerInvokesCallbackWithEpisode() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        var received: Episode?
        let items = buildEpisodeActions(
            episode: episode, order: [.moveToFolder], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {},
            onMoveToFolder: { received = $0 }
        )
        items.first?.run()
        XCTAssertIdentical(received, episode)
    }

    func testEpisodeFolderActionsAreNonDestructive() {
        let ctx = TestStore.freshContext()
        let episode = makeEpisode(ctx)
        let items = buildEpisodeActions(
            episode: episode, order: [.addToFolder, .moveToFolder], player: PlayerService(),
            downloads: DownloadManager(),
            context: ctx, onShowNotes: {}, onShare: {}, onBookmarks: {},
            onAddToFolder: { _ in }, onMoveToFolder: { _ in }
        )
        XCTAssertEqual(items.map(\.isDestructive), [false, false])
    }

    func testDefaultEpisodeOrderPlacesFolderActionsBeforeUnfollow() {
        // Destructive unfollow must stay last by default; folder actions sit
        // before it in both the default order and the enum declaration order
        // (the latter drives the upgrade append via QuickActionRepository.resolve).
        for action in [EpisodeAction.addToFolder, .moveToFolder] {
            XCTAssertTrue(defaultEpisodeActions.contains(action))
            if let a = defaultEpisodeActions.firstIndex(of: action),
               let u = defaultEpisodeActions.firstIndex(of: .unfollow) {
                XCTAssertLessThan(a, u)
            } else {
                XCTFail("default order must contain \(action) and unfollow")
            }
            if let a = EpisodeAction.allCases.firstIndex(of: action),
               let u = EpisodeAction.allCases.firstIndex(of: .unfollow) {
                XCTAssertLessThan(a, u, "declaration order feeds the upgrade append")
            }
        }
    }

    // MARK: #756 — Add/Move to folder podcast actions

    func testPodcastFolderActionsIncludedWhenRunnersProvided() {
        let ctx = TestStore.freshContext()
        let p = Podcast(feedURL: "https://x/a.xml", title: "Show")
        ctx.insert(p)
        let items = buildPodcastActions(
            podcast: p,
            order: [.addToFolder, .moveToFolder],
            context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {},
            onAddToFolder: { _ in }, onMoveToFolder: { _ in }
        )
        XCTAssertEqual(items.map(\.label), ["Add to another folder", "Move to one folder"])
    }

    func testPodcastDownloadAllActionRequiresRunnerAndTargetsSelectedShow() {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://x/a.xml", title: "Show")
        ctx.insert(podcast)
        var requested: Podcast?
        let items = buildPodcastActions(
            podcast: podcast, order: [.downloadAll], context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {},
            onDownloadAll: { requested = $0 }
        )
        XCTAssertEqual(items.map(\.label), ["Download all episodes"])
        items.first?.run()
        XCTAssertEqual(requested?.persistentModelID, podcast.persistentModelID)

        XCTAssertTrue(buildPodcastActions(
            podcast: podcast, order: [.downloadAll], context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        ).isEmpty)
    }

    func testPodcastFolderActionsOmittedWhenNoRunners() {
        let ctx = TestStore.freshContext()
        let p = Podcast(feedURL: "https://x/a.xml", title: "Show")
        ctx.insert(p)
        let items = buildPodcastActions(
            podcast: p,
            order: [.addToFolder, .moveToFolder, .share],
            context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {}
        )
        XCTAssertEqual(items.map(\.label), ["Share podcast"])
    }

    func testPodcastAddToFolderRunnerInvokesCallbackWithPodcast() {
        let ctx = TestStore.freshContext()
        let p = Podcast(feedURL: "https://x/a.xml", title: "Show")
        ctx.insert(p)
        var received: Podcast?
        let items = buildPodcastActions(
            podcast: p,
            order: [.addToFolder],
            context: ctx,
            onOpenDetail: {}, onShare: {}, onUnsubscribe: {},
            onAddToFolder: { received = $0 }
        )
        items.first?.run()
        XCTAssertIdentical(received, p)
    }

    func testDeferredPodcastMetadataMatchesDynamicBuilderLabels() {
        let ctx = TestStore.freshContext()
        let podcast = Podcast(feedURL: "https://x/a.xml", title: "Show")
        ctx.insert(podcast)

        XCTAssertEqual(
            PodcastAction.toggleNotifications.label(for: podcast),
            "Turn on new episode notifications"
        )
        XCTAssertEqual(PodcastAction.toggleAutoQueue.label(for: podcast), "Turn on auto-queue")
        XCTAssertEqual(PodcastAction.toggleInboxInclude.label(for: podcast), "Add to Inbox")
        XCTAssertEqual(PodcastAction.toggleInboxExclude.label(for: podcast), "Exclude from Inbox")
        XCTAssertTrue(PodcastAction.unsubscribe.isDestructive)
        XCTAssertFalse(PodcastAction.share.isDestructive)

        podcast.notificationEnabled = true
        podcast.autoQueue = true
        podcast.inboxIncluded = true
        podcast.inboxExcluded = true
        XCTAssertEqual(
            PodcastAction.toggleNotifications.label(for: podcast),
            "Turn off new episode notifications"
        )
        XCTAssertEqual(PodcastAction.toggleAutoQueue.label(for: podcast), "Turn off auto-queue")
        XCTAssertEqual(PodcastAction.toggleInboxInclude.label(for: podcast), "Remove from Inbox")
        XCTAssertEqual(PodcastAction.toggleInboxExclude.label(for: podcast), "Include in Inbox")
    }

    func testDefaultPodcastActionsIncludeFolderActions() {
        XCTAssertTrue(defaultPodcastActions.contains(.addToFolder))
        XCTAssertTrue(defaultPodcastActions.contains(.moveToFolder))
    }
}
