import XCTest
import SwiftData
import Synchronization
@testable import Earshot

/// The inbox tab badge count must NOT be computed by materializing the whole
/// non-dismissed library and filtering `status` in Swift. On a large library
/// that re-runs on every 5-second playback-position save and saturates the main
/// thread, and iOS force-terminates the app under its `cpu_resource_fatal` limit
/// (~93% CPU over 60s). The fix restricts the store fetch to unplayed,
/// non-dismissed episodes (`InboxQuery.unplayedPredicate`) — excluding the
/// played-history bucket that grows without bound because finished episodes are
/// never dismissed — then applies the exact `.newEpisode` membership check in
/// memory over that small set. See `RootView.InboxTabBadge` and
/// `InboxRepository.inboxCount(optInOnly:)`.
@MainActor
final class InboxBadgeCountTests: XCTestCase {

    func testResolutionAcrossBatchesPreservesOrderAndRevalidatesChanges() async throws {
        let context = TestStore.freshContext()
        let show = podcast(context, "Batches")
        let rows = (0...InboxLogic.displayBatchSize).map { episode(context, String($0), podcast: show) }
        try context.save()
        let ids = rows.reversed().map(\.persistentModelID)
        let fresh = ModelContext(context.container)
        let resolved = try await resolveInboxEpisodes(ids, in: fresh)
        XCTAssertEqual(resolved.map(\.persistentModelID), ids)
        resolved.first?.inboxDismissed = true
        fresh.delete(try XCTUnwrap(resolved.last))
        try fresh.save()
        let current = InboxRepository.currentEpisodes(resolved, in: fresh)
        XCTAssertEqual(current.map(\.persistentModelID), Array(ids.dropFirst().dropLast()))
    }

    func testResolutionSkipsDeletedSnapshotIDAndKeepsPendingLocalEdits() async throws {
        let writer = TestStore.freshContext()
        let show = podcast(writer, "Race")
        let rows = (0...InboxLogic.displayBatchSize).map { episode(writer, String($0), podcast: show) }
        try writer.save()
        let ids = rows.map(\.persistentModelID)
        let reader = ModelContext(writer.container)
        reader.autosaveEnabled = false
        let held = try XCTUnwrap(reader.model(for: ids[1]) as? Episode)
        held.inboxDismissed = true
        writer.delete(rows[0])
        try writer.save()

        let resolved = try await resolveInboxEpisodes(ids, in: reader)
        XCTAssertEqual(resolved.map(\.persistentModelID), Array(ids.dropFirst()))
        XCTAssertTrue(resolved.first === held)
        XCTAssertTrue(held.inboxDismissed)
        XCTAssertTrue(reader.hasChanges)
        XCTAssertEqual(InboxRepository.currentEpisodes(resolved, in: reader).map(\.persistentModelID),
                       Array(ids.dropFirst(2)))
    }

    func testWarmSnapshotReusesOnlyLiveRequestedRowsAndMergesNewIDsInOrder() async throws {
        let context = TestStore.freshContext()
        let show = podcast(context, "Warm")
        let rows = (0..<5).map { episode(context, String($0), podcast: show) }
        try context.save()
        let ids = rows.map(\.persistentModelID)
        let previous = try await resolveInboxEpisodes(Array(ids.prefix(4)), in: context)
        context.delete(rows[0])
        try context.save()
        let next = try await resolveInboxEpisodes(
            [ids[3], ids[4], ids[1]], in: context, reusing: previous
        )
        XCTAssertEqual(next.map(\.persistentModelID), [ids[3], ids[4], ids[1]])
        XCTAssertTrue(next.first === rows[3])
    }

    func testCancelledInboxResolutionCannotPublish() async throws {
        let context = TestStore.freshContext()
        let item = episode(context, "cancel", podcast: podcast(context, "Cancelled"))
        try context.save()
        let task = Task { @MainActor in
            _ = try await resolveInboxEpisodes([item.persistentModelID], in: context)
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancelled resolution returned a snapshot")
        } catch is CancellationError {}
    }

    private func podcast(_ ctx: ModelContext, _ title: String) -> Podcast {
        let p = Podcast(feedURL: "https://x/\(title).xml", title: title)
        ctx.insert(p)
        return p
    }

    func testCurrentEpisodesDropsPlayedItemFromCachedGlobalSnapshot() throws {
        let ctx = TestStore.freshContext()
        let show = podcast(ctx, "Cached")
        let item = episode(ctx, "cached-new", podcast: show)
        try ctx.save()

        let cached = InboxRepository(context: ctx).inboxEpisodes()
        XCTAssertEqual(cached.map(\.guid), ["cached-new"])

        InboxRepository(context: ctx).markPlayed(item)

        XCTAssertTrue(item.isPlayed, "precondition: the durable action succeeded")
        XCTAssertEqual(cached.map(\.guid), ["cached-new"], "the retained array itself is stale")
        XCTAssertTrue(
            InboxRepository.currentEpisodes(cached, in: ctx).isEmpty,
            "render-time revalidation must not show a played item from a stale snapshot"
        )
    }

    func testCurrentEpisodesDropsBulkPlayedItemFromCachedFolderSnapshot() async throws {
        let ctx = TestStore.freshContext()
        let show = podcast(ctx, "Folder Cached")
        let item = episode(ctx, "folder-cached-new", podcast: show)
        let folder = FolderRepository(context: ctx).createFolder(name: "News")
        FolderRepository(context: ctx).add(show, to: folder)
        try ctx.save()

        let cached = InboxRepository(context: ctx).inboxEpisodes(in: folder)
        XCTAssertEqual(cached.map(\.guid), ["folder-cached-new"])

        let changed = await EpisodeRepository(context: ctx).markAllPlayed(in: show)
        XCTAssertEqual(changed, 1)

        XCTAssertTrue(item.isPlayed, "precondition: bulk mark played succeeded")
        XCTAssertEqual(cached.map(\.guid), ["folder-cached-new"], "the retained folder array is stale")
        XCTAssertTrue(
            InboxRepository.currentEpisodes(cached, in: ctx).isEmpty,
            "a bulk-played item must not linger under the folder's New episodes heading"
        )
    }

    @discardableResult
    private func episode(_ ctx: ModelContext, _ guid: String, podcast: Podcast,
                         status: EpisodeStatus = .newEpisode, dismissed: Bool = false,
                         played: Bool = false) -> Episode {
        let e = Episode(guid: guid, title: "Ep \(guid)", audioURL: "https://x/\(guid).mp3",
                        pubDate: nil, status: status, inboxDismissed: dismissed)
        e.podcast = podcast
        // Route played episodes through the real setter so `playedAt` is set the
        // same way production does (this is exactly what the fix's predicate keys
        // off). A played episode's `playedAt` must be non-nil.
        if played { e.isPlayed = true }
        ctx.insert(e)
        return e
    }

    /// Only `.newEpisode`, undismissed episodes from non-excluded podcasts count.
    /// Played, in-queue, dismissed, and excluded-podcast episodes must not.
    func testInboxCountCountsOnlyNewUndismissedFromIncludedPodcasts() {
        let ctx = TestStore.freshContext()
        let a = podcast(ctx, "A")
        let excluded = podcast(ctx, "B")
        excluded.inboxExcluded = true

        episode(ctx, "a-new1", podcast: a)
        episode(ctx, "a-new2", podcast: a)
        episode(ctx, "a-dismissed", podcast: a, dismissed: true)   // dismissed → out
        episode(ctx, "a-played", podcast: a, played: true)         // played → out
        episode(ctx, "a-inqueue", podcast: a, status: .inQueue)    // in queue → out
        episode(ctx, "b-new-excluded", podcast: excluded)          // excluded show → out
        try? ctx.save()

        let repo = InboxRepository(context: ctx)
        XCTAssertEqual(repo.inboxCount(optInOnly: false), 2)
    }

    /// The badge count must equal the materialized inbox count for the same
    /// (normal) mode, so the badge never drifts from the Inbox screen's list.
    func testInboxCountMatchesMaterializedInboxEpisodes() {
        let ctx = TestStore.freshContext()
        let a = podcast(ctx, "A")
        let b = podcast(ctx, "B")
        episode(ctx, "a-new", podcast: a)
        episode(ctx, "b-new", podcast: b)
        episode(ctx, "b-played", podcast: b, played: true)
        episode(ctx, "b-dismissed", podcast: b, dismissed: true)
        try? ctx.save()

        let repo = InboxRepository(context: ctx)
        XCTAssertEqual(repo.inboxCount(optInOnly: false), repo.inboxEpisodes().count)
    }

    func testBackgroundBadgeLoaderPreservesExactInboxCount() async throws {
        let ctx = TestStore.freshContext()
        let included = podcast(ctx, "Included")
        let catalog = podcast(ctx, "Catalog")
        catalog.subscriptionStateRaw = PodcastSubscriptionState.catalogOnly.rawValue
        episode(ctx, "included-new", podcast: included)
        episode(ctx, "included-queued", podcast: included, status: .inQueue)
        episode(ctx, "catalog-new", podcast: catalog)
        try ctx.save()

        let expected = InboxRepository(context: ctx).inboxCount(optInOnly: false)
        let snapshot = await TabBadgeSnapshotLoader.inboxCount(
            modelContainer: ctx.container,
            optInOnly: false
        )

        XCTAssertEqual(snapshot.count, expected)
        XCTAssertFalse(snapshot.executedStoreWorkOnMainThread)
    }

    func testBackgroundInboxSnapshotPreservesGlobalMembershipOffMain() async throws {
        let ctx = TestStore.freshContext()
        let included = podcast(ctx, "Included Snapshot")
        let excluded = podcast(ctx, "Excluded Snapshot")
        excluded.inboxExcluded = true
        episode(ctx, "snapshot-new", podcast: included)
        episode(ctx, "snapshot-queued", podcast: included, status: .inQueue)
        episode(ctx, "snapshot-excluded", podcast: excluded)
        try ctx.save()

        let expected = Set(InboxRepository(context: ctx).inboxEpisodes().map(\.persistentModelID))
        let snapshot = try await InboxSnapshotLoader.all(
            modelContainer: ctx.container,
            optInOnly: false
        )

        XCTAssertFalse(snapshot.executedStoreWorkOnMainThread)
        XCTAssertEqual(Set(snapshot.ids), expected)
    }

    func testBackgroundInboxSnapshotExcludesPlayedLegacyHistoryAtTheStoreBoundary() async throws {
        let ctx = TestStore.freshContext()
        let included = podcast(ctx, "Bounded Snapshot")
        episode(ctx, "current-new", podcast: included)
        let legacyPlayed = episode(ctx, "legacy-played", podcast: included, played: true)
        legacyPlayed.inboxDismissed = false
        try ctx.save()

        let snapshot = try await InboxSnapshotLoader.all(
            modelContainer: ctx.container,
            optInOnly: false
        )

        XCTAssertEqual(snapshot.inspectedCount, 1)
        XCTAssertEqual(snapshot.ids.count, 1)
        XCTAssertFalse(snapshot.ids.contains(legacyPlayed.persistentModelID))
    }

    func testCancelledInboxSnapshotStopsBeforeStoreWork() async throws {
        let ctx = TestStore.freshContext()
        let gate = InboxSnapshotCancellationGate()
        let task = Task {
            await gate.wait()
            return try await InboxSnapshotLoader.all(
                modelContainer: ctx.container,
                optInOnly: false
            )
        }

        while !(await gate.isWaiting) { await Task.yield() }
        task.cancel()
        await gate.open()

        do {
            _ = try await task.value
            XCTFail("A cancelled Inbox load must not continue into SwiftData")
        } catch is CancellationError {
            // Expected: @concurrent preserves the owning task's cancellation.
        }
    }

    func testBackgroundInboxSnapshotPreservesFolderSubtreeScopeOffMain() async throws {
        let ctx = TestStore.freshContext()
        let inside = podcast(ctx, "Inside Snapshot")
        let outside = podcast(ctx, "Outside Snapshot")
        episode(ctx, "inside-snapshot", podcast: inside)
        episode(ctx, "outside-snapshot", podcast: outside)
        let folders = FolderRepository(context: ctx)
        let root = folders.createFolder(name: "Snapshot Root")
        let child = folders.createSubfolder(named: "Snapshot Child", under: root)
        folders.add(inside, to: child)
        try ctx.save()

        let expected = InboxRepository(context: ctx).inboxEpisodes(in: root)
            .map(\.persistentModelID)
        let snapshot = try await InboxSnapshotLoader.folder(
            modelContainer: ctx.container,
            id: root.persistentModelID,
            optInOnly: false
        )

        XCTAssertFalse(snapshot.executedStoreWorkOnMainThread)
        XCTAssertEqual(snapshot.ids, expected)
    }

    /// In opt-in-only mode, only podcasts explicitly opted in contribute.
    func testInboxCountOptInOnlyCountsOnlyIncludedPodcasts() {
        let ctx = TestStore.freshContext()
        let optedIn = podcast(ctx, "A")
        optedIn.inboxIncluded = true
        let normal = podcast(ctx, "B") // not opted in

        episode(ctx, "a-new", podcast: optedIn)
        episode(ctx, "b-new", podcast: normal)
        try? ctx.save()

        let repo = InboxRepository(context: ctx)
        XCTAssertEqual(repo.inboxCount(optInOnly: true), 1)
    }

    /// Bulk Clear Queue must match the per-episode Remove from queue action: the
    /// episode becomes unplayed but remains dismissed, so it cannot unexpectedly
    /// return to Inbox (#David-2026-08-18).
    func testClearedQueueKeepsEpisodeOutOfInbox() {
        let ctx = TestStore.freshContext()
        let p = podcast(ctx, "A")
        let e = episode(ctx, "played-then-queued", podcast: p, played: true)
        try? ctx.save()

        let queue = QueueRepository(context: ctx)
        queue.add(e)
        queue.clear()

        let repo = InboxRepository(context: ctx)
        XCTAssertFalse(e.isPlayed)
        XCTAssertNil(e.playedAt)
        XCTAssertTrue(e.inboxDismissed)
        XCTAssertEqual(repo.inboxCount(optInOnly: false), 0)
    }

    /// The performance guard: the store fetch that backs the badge must EXCLUDE
    /// played episodes, because that bucket grows without bound over listening
    /// history and materializing it on every playback-position save is what
    /// triggered the CPU-limit termination. If a future change lets played
    /// episodes back into `unplayedPredicate`, this fails.
    func testUnplayedFetchExcludesPlayedEpisodes() {
        let ctx = TestStore.freshContext()
        let a = podcast(ctx, "A")
        episode(ctx, "new", podcast: a)
        episode(ctx, "played-1", podcast: a, played: true)
        episode(ctx, "played-2", podcast: a, played: true)
        try? ctx.save()

        let fetched = (try? ctx.fetch(
            FetchDescriptor<Episode>(predicate: InboxQuery.unplayedPredicate(optInOnly: false))
        )) ?? []
        let guids = Set(fetched.map(\.guid))
        XCTAssertTrue(guids.contains("new"))
        XCTAssertFalse(guids.contains("played-1"))
        XCTAssertFalse(guids.contains("played-2"))
    }

    /// #763: a folder-filtered Inbox must push podcast membership into the store
    /// query. Only the supplied podcast matches; the usual played/dismissed/excluded
    /// rules remain intact.
    func testFolderUnplayedPredicateScopesInStoreAndKeepsInboxRules() throws {
        let ctx = TestStore.freshContext()
        let inside = podcast(ctx, "Inside")
        let outside = podcast(ctx, "Outside")
        let excluded = podcast(ctx, "Excluded")
        excluded.inboxExcluded = true

        episode(ctx, "inside-new", podcast: inside)
        episode(ctx, "inside-played", podcast: inside, played: true)
        episode(ctx, "outside-new", podcast: outside)
        episode(ctx, "excluded-new", podcast: excluded)
        try ctx.save()

        let predicate = InboxQuery.folderUnplayedPredicate(podcastID: inside.persistentModelID)
        let fetched = try ctx.fetch(FetchDescriptor<Episode>(predicate: predicate))
        let inbox = InboxRepository(context: ctx).inbox(from: fetched)

        XCTAssertEqual(inbox.map(\.guid), ["inside-new"])
    }

    func testFolderInboxEmptySubtreeMatchesNothing() throws {
        let ctx = TestStore.freshContext()
        let show = podcast(ctx, "Show")
        episode(ctx, "new", podcast: show)
        let folder = FolderRepository(context: ctx).createFolder(name: "Empty")
        try ctx.save()

        XCTAssertTrue(InboxRepository(context: ctx).inboxEpisodes(in: folder).isEmpty)
    }

    func testFolderInboxIsSubtreeAwareAndHonorsOptInOnly() throws {
        let ctx = TestStore.freshContext()
        let included = podcast(ctx, "Included")
        included.inboxIncluded = true
        let normal = podcast(ctx, "Normal")
        let outside = podcast(ctx, "Outside")
        episode(ctx, "included-new", podcast: included)
        episode(ctx, "normal-new", podcast: normal)
        episode(ctx, "outside-new", podcast: outside)
        let folders = FolderRepository(context: ctx)
        let root = folders.createFolder(name: "Root")
        let child = folders.createSubfolder(named: "Child", under: root)
        folders.add(included, to: child)
        folders.add(normal, to: root)
        try ctx.save()

        AppSettingsStore(context: ctx).setBool(true, for: SettingsKey.inboxOptInOnly)
        let inbox = InboxRepository(context: ctx).inboxEpisodes(in: root)

        XCTAssertEqual(inbox.map(\.guid), ["included-new"])
    }

    func testFailedScopedClearRestoresRetainedRowsAndRetryPostsOnlyAfterCommit() throws {
        let ctx = TestStore.freshContext()
        AppSettingsStore(context: ctx).setBool(false, for: SettingsKey.deleteDownloadAfterPlayed)
        let show = podcast(ctx, "Inside")
        let rows = (0..<501).map { episode(ctx, "row-\($0)", podcast: show) }
        let hidden = episode(ctx, "hidden", podcast: show)
        hidden.inboxDismissed = true
        let outside = episode(ctx, "outside", podcast: podcast(ctx, "Outside"))
        try ctx.save()

        let posted = Mutex(0)
        let token = NotificationCenter.default.addObserver(
            forName: .earshotInboxDidChange, object: nil, queue: nil
        ) { _ in posted.withLock { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(token) }

        let inbox = InboxRepository(context: ctx)
        inbox.beforeSave = { throw CocoaError(.fileWriteUnknown) }
        XCTAssertFalse(inbox.clearInbox(rows + [hidden]))
        XCTAssertEqual(posted.withLock { $0 }, 0)
        XCTAssertFalse(ctx.hasChanges)
        XCTAssertEqual(InboxRepository.currentEpisodes(rows, in: ctx).count, rows.count)
        XCTAssertTrue(hidden.inboxDismissed)
        XCTAssertFalse(outside.inboxDismissed)

        XCTAssertTrue(InboxRepository(context: ctx).clearInbox(rows))
        XCTAssertEqual(posted.withLock { $0 }, 1)
        XCTAssertTrue(rows.allSatisfy { $0.inboxDismissed && !$0.isPlayed })
        XCTAssertFalse(outside.inboxDismissed)
        let reader = ModelContext(ctx.container)
        XCTAssertEqual(InboxRepository(context: reader).inboxEpisodes().map(\.guid), ["outside"])
    }

    func testClearScopedInboxLeavesEpisodesOutsideScopeVisible() {
        let ctx = TestStore.freshContext()
        let inside = podcast(ctx, "Inside")
        let outside = podcast(ctx, "Outside")
        let insideEpisode = episode(ctx, "inside", podcast: inside)
        let outsideEpisode = episode(ctx, "outside", podcast: outside)
        try? ctx.save()

        InboxRepository(context: ctx).clearInbox([insideEpisode])

        XCTAssertTrue(insideEpisode.inboxDismissed)
        XCTAssertFalse(outsideEpisode.inboxDismissed)
        XCTAssertEqual(InboxRepository(context: ctx).inboxEpisodes().map(\.guid), ["outside"])
    }

    /// #736: the badge no longer polls the store on every save — it recomputes
    /// only when it receives `.earshotInboxDidChange`. So the inbox-mutating
    /// operations must post it. Clearing the inbox is one such operation.
    func testClearInboxPostsInboxDidChange() {
        let ctx = TestStore.freshContext()
        let a = podcast(ctx, "A")
        episode(ctx, "new1", podcast: a)
        episode(ctx, "new2", podcast: a)
        try? ctx.save()

        let posted = Mutex(0)
        let token = NotificationCenter.default.addObserver(
            forName: .earshotInboxDidChange, object: nil, queue: nil
        ) { _ in posted.withLock { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(token) }

        InboxRepository(context: ctx).clearInbox()

        XCTAssertGreaterThan(
            posted.withLock { $0 }, 0,
            "clearing the inbox must post .earshotInboxDidChange for the badge"
        )
    }

    /// #736: marking episodes played changes the inbox count, so it must post
    /// `.earshotInboxDidChange` too — otherwise the badge would stay stale until
    /// the next foreground.
    func testMarkAllPlayedPostsInboxDidChange() async {
        let ctx = TestStore.freshContext()
        let a = podcast(ctx, "A")
        episode(ctx, "new1", podcast: a)
        episode(ctx, "new2", podcast: a)
        try? ctx.save()

        let posted = Mutex(0)
        let token = NotificationCenter.default.addObserver(
            forName: .earshotInboxDidChange, object: nil, queue: nil
        ) { _ in posted.withLock { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(token) }

        _ = await EpisodeRepository(context: ctx).markAllPlayed(in: a)

        XCTAssertGreaterThan(
            posted.withLock { $0 }, 0,
            "marking played must post .earshotInboxDidChange"
        )
    }
}

private actor InboxSnapshotCancellationGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var isWaiting = false

    func wait() async {
        isWaiting = true
        await withCheckedContinuation { continuation = $0 }
    }

    func open() {
        continuation?.resume()
        continuation = nil
    }
}

extension InboxBadgeCountTests {
    func testAuditSelectionAnnouncementRequiresCommit() throws {
        for allFail in [false, true] {
            let context = TestStore.freshContext()
            context.autosaveEnabled = false
            let show = podcast(context, "Selection")
            let items = (1...3).map { episode(context, "item-\($0)", podcast: show) }
            try context.save()
            let repository = InboxRepository(context: context)
            var attempts = 0
            repository.beforeSave = {
                attempts += 1
                if allFail || attempts == 2 { throw CocoaError(.fileWriteUnknown) }
            }
            show.title = "Unrelated edit"
            let message = InboxScreen.markSelectedPlayed(items, using: repository)
            let reader = ModelContext(context.container)
            let rows = try reader.fetch(FetchDescriptor<Episode>())
            XCTAssertEqual(rows.count, 3)
            XCTAssertEqual(rows.filter { $0.isPlayed && $0.inboxDismissed }.count, allFail ? 0 : 2)
            XCTAssertFalse(try XCTUnwrap(rows.first { $0.guid == "item-2" }).isPlayed)
            XCTAssertEqual(try reader.fetch(FetchDescriptor<Podcast>()).first?.title, "Unrelated edit")
            XCTAssertEqual(message, allFail ? "No episodes were marked as played. Please try again."
                : "Marked 2 of 3 episodes as played. 1 episode could not be saved.")
            repository.beforeSave = nil
            XCTAssertFalse(items[1].isPlayed)
            XCTAssertFalse(items[1].inboxDismissed)
            let retry = InboxScreen.markSelectedPlayed(items.filter { !$0.isPlayed }, using: repository)
            XCTAssertEqual(retry, allFail ? "Marked 3 episodes as played" : "Marked 1 episode as played")
        }
    }
}
