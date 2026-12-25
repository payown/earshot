import Foundation
import SwiftData

extension Notification.Name {
    /// Posted when something that can change the Inbox unread count changes —
    /// episodes ingested, played/unplayed, dismissed, cap-hidden, or a podcast
    /// included/excluded. The Inbox tab badge listens for this (plus queue
    /// changes and app-foreground) and recomputes ONLY then, so it never does
    /// store work on the ~5-second playback-position save that heated the phone
    /// on large libraries (#736).
    static let earshotInboxDidChange = Notification.Name("earshotInboxDidChange")
}

/// Store-queryable Inbox membership. Keeping the podcast rules in these
/// predicates is important: reading `episode.podcast` in an in-memory filter
/// faults the Podcast's inverse `episodes` relationship and can enumerate an
/// entire large library on the main actor.
enum InboxQuery {
    static let normal = #Predicate<Episode> { episode in
        episode.inboxDismissed == false &&
        (episode.podcast == nil || episode.podcast?.inboxExcluded == false || episode.podcast?.inboxIncluded == true)
    }

    static let optInOnly = #Predicate<Episode> { episode in
        episode.inboxDismissed == false &&
        episode.podcast?.inboxIncluded == true
    }

    static func predicate(optInOnly: Bool) -> Predicate<Episode> {
        optInOnly ? self.optInOnly : normal
    }

    // The same membership rules, but ALSO restricted to unplayed episodes
    // (`playedAt == nil`). Inbox membership is `status == .newEpisode`, and
    // `status` cannot be expressed in a `#Predicate` — comparing the stored enum
    // to a case degenerates to an unsupported `\.newEpisode` key path, and even
    // when coaxed to compile it silently matches zero rows. So the store cannot
    // filter to `.newEpisode` directly. A played episode always carries a non-nil
    // `playedAt` (see `Episode.isPlayed`'s setter). Current completion paths also
    // dismiss it, while ``InboxHistoryMaintenance`` repairs rows left by older
    // builds. Keeping `playedAt == nil` here remains defense-in-depth during that
    // bounded cleanup and trims played history out of the fetch. The result is a small
    // superset of the inbox — unplayed, non-dismissed episodes — over which the
    // exact `.newEpisode` check is a cheap in-memory pass. This keeps the badge's
    // per-save cost proportional to the (bounded) unplayed set instead of the
    // whole library, which is what the `cpu_resource_fatal` termination needed.
    static let normalUnplayed = #Predicate<Episode> { episode in
        episode.playedAt == nil &&
        episode.inboxDismissed == false &&
        (episode.podcast == nil || episode.podcast?.inboxExcluded == false || episode.podcast?.inboxIncluded == true)
    }

    static let optInOnlyUnplayed = #Predicate<Episode> { episode in
        episode.playedAt == nil &&
        episode.inboxDismissed == false &&
        episode.podcast?.inboxIncluded == true
    }

    static func unplayedPredicate(optInOnly: Bool) -> Predicate<Episode> {
        optInOnly ? optInOnlyUnplayed : normalUnplayed
    }

    /// Store-queryable predicate for one podcast in a folder subtree (#763).
    /// ``InboxRepository/inboxEpisodes(in:)`` executes this once per
    /// de-duplicated subtree podcast and merges the small results. SwiftData's
    /// generated SQL does not support a captured array `contains` across the
    /// optional Episode→Podcast relationship (it raises an Objective-C exception
    /// at fetch time), while scalar relationship equality is fully supported.
    /// This form therefore keeps the global library out of memory safely and
    /// still removes played + dismissed history in the store.
    static func folderUnplayedPredicate(podcastID: PersistentIdentifier) -> Predicate<Episode> {
        return #Predicate<Episode> { episode in
            episode.podcast?.persistentModelID == podcastID &&
            episode.playedAt == nil &&
            episode.inboxDismissed == false
        }
    }
}

struct InboxCandidateSnapshot: Sendable, Equatable {
    let ids: [PersistentIdentifier]
    let inspectedCount: Int
    let executedStoreWorkOnMainThread: Bool
}

/// Loads the complete event-driven Inbox identity snapshot away from the main
/// actor. Presentation still resolves main-context models in cooperative chunks,
/// preserving the existing search and bulk-action scopes byte-for-byte without
/// making VoiceOver wait for the relationship query.
enum InboxSnapshotLoader {
    @concurrent
    static func all(
        modelContainer: ModelContainer,
        optInOnly: Bool
    ) async throws -> InboxCandidateSnapshot {
        try allSynchronously(
            modelContainer: modelContainer,
            optInOnly: optInOnly
        )
    }

    private static func allSynchronously(
        modelContainer: ModelContainer,
        optInOnly: Bool
    ) throws -> InboxCandidateSnapshot {
        try Task.checkCancellation()
        let modelContext = ModelContext(modelContainer)
        // A played episode cannot be in Inbox and always has a non-nil
        // `playedAt`. Apply that durable scalar bound in SQLite so legacy
        // played-but-not-dismissed history never enters the interactive load.
        let descriptor = FetchDescriptor<Episode>(
            predicate: InboxQuery.unplayedPredicate(optInOnly: optInOnly),
            sortBy: [SortDescriptor(\Episode.pubDate, order: .reverse)]
        )
        let candidates = try modelContext.fetch(descriptor)
        try Task.checkCancellation()
        let ids = try candidates.compactMap { episode -> PersistentIdentifier? in
            try Task.checkCancellation()
            return Self.isCurrentInboxEpisode(episode, optInOnly: optInOnly)
                ? episode.persistentModelID : nil
        }
        return InboxCandidateSnapshot(
            ids: ids,
            inspectedCount: candidates.count,
            executedStoreWorkOnMainThread: Thread.isMainThread
        )
    }

    @concurrent
    static func folder(
        modelContainer: ModelContainer,
        id folderID: PersistentIdentifier,
        optInOnly: Bool
    ) async throws -> InboxCandidateSnapshot {
        try folderSynchronously(
            modelContainer: modelContainer,
            id: folderID,
            optInOnly: optInOnly
        )
    }

    private static func folderSynchronously(
        modelContainer: ModelContainer,
        id folderID: PersistentIdentifier,
        optInOnly: Bool
    ) throws -> InboxCandidateSnapshot {
        try Task.checkCancellation()
        let modelContext = ModelContext(modelContainer)
        var folderDescriptor = FetchDescriptor<PodcastFolder>(
            predicate: #Predicate { $0.persistentModelID == folderID }
        )
        folderDescriptor.fetchLimit = 1
        guard let folder = try modelContext.fetch(folderDescriptor).first else {
            return InboxCandidateSnapshot(
                ids: [], inspectedCount: 0,
                executedStoreWorkOnMainThread: Thread.isMainThread
            )
        }

        let podcasts = FolderRepository(context: modelContext).subtreeSubscriptions(of: folder)
        var seen = Set<PersistentIdentifier>()
        var candidates: [Episode] = []
        var inspectedCount = 0
        for podcast in podcasts {
            try Task.checkCancellation()
            let descriptor = FetchDescriptor<Episode>(
                predicate: InboxQuery.folderUnplayedPredicate(
                    podcastID: podcast.persistentModelID
                ),
                sortBy: [SortDescriptor(\Episode.pubDate, order: .reverse)]
            )
            let fetched = try modelContext.fetch(descriptor)
            inspectedCount += fetched.count
            for episode in fetched
            where seen.insert(episode.persistentModelID).inserted
                && Self.isCurrentInboxEpisode(episode, optInOnly: optInOnly) {
                candidates.append(episode)
            }
        }
        candidates.sort { lhs, rhs in
            if lhs.pubDate != rhs.pubDate {
                return FolderLogic.byPubDateDescending(lhs.pubDate, rhs.pubDate)
            }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.guid < rhs.guid
        }
        return InboxCandidateSnapshot(
            ids: candidates.map(\.persistentModelID),
            inspectedCount: inspectedCount,
            executedStoreWorkOnMainThread: Thread.isMainThread
        )
    }

    private static func isCurrentInboxEpisode(
        _ episode: Episode,
        optInOnly: Bool
    ) -> Bool {
        guard episode.status == .newEpisode,
              !episode.inboxDismissed,
              episode.podcast?.isCatalogOnly != true else { return false }
        guard let podcast = episode.podcast else { return !optInOnly }
        if optInOnly { return podcast.inboxIncluded }
        return !InboxLogic.isExcluded(
            inboxExcluded: podcast.inboxExcluded,
            inboxIncluded: podcast.inboxIncluded
        )
    }
}

/// The inbox is a view over episodes: `status == .newEpisode && !inboxDismissed`
/// from non-excluded podcasts. Per-podcast caps (count / age) hide overflow by
/// setting `inboxDismissed` — one-directional, so caps never fight Clear Inbox
/// or an include/exclude restore. Rules live in ``InboxLogic``.
@MainActor
final class InboxRepository {
    private let context: ModelContext
    private let settings: AppSettingsStore

    init(context: ModelContext) {
        self.context = context
        self.settings = AppSettingsStore(context: context)
    }

    /// Removes models that SwiftData invalidated after an event-driven Inbox
    /// snapshot was fetched. Refresh identity repair and CloudKit projection can
    /// delete an Episode before the matching Inbox notification replaces the
    /// view's cached array. Persisted-property access on that stale model traps
    /// inside SwiftData, so callers must perform this backing-data-only guard
    /// before reading status, title, or any relationship.
    static func liveEpisodes(_ candidates: [Episode], in context: ModelContext) -> [Episode] {
        candidates.filter { !$0.isDeleted && $0.modelContext == context }
    }

    /// Revalidates an event-driven Inbox snapshot against mutable episode state.
    ///
    /// A snapshot can remain alive while a navigation destination covers its
    /// view. If an episode is marked played from that destination, the cached
    /// array can miss the notification even though its `Episode` reference now
    /// exposes the saved played state. Filtering immediately before rendering
    /// prevents that stale reference from lingering under "New episodes."
    /// Podcast inclusion/exclusion remains store-filtered when the snapshot is
    /// loaded; this cheap pass owns only the episode-local membership fields.
    static func currentEpisodes(_ candidates: [Episode], in context: ModelContext) -> [Episode] {
        liveEpisodes(candidates, in: context).filter {
            $0.status == .newEpisode && !$0.inboxDismissed
                && $0.podcast?.isCatalogOnly != true
        }
    }

    /// Inbox episodes, newest first.
    ///
    /// Relationship-based membership rules are translated to SQL. In
    /// particular, podcast inclusion must not be evaluated by faulting
    /// `Episode.podcast` in Swift: SwiftData can then populate the inverse
    /// `Podcast.episodes` relationship, turning a 2,000-row Inbox into hundreds
    /// of thousands of relationship rows. The Codable status enum remains a
    /// bounded scalar check after the fetch.
    func inboxEpisodes() -> [Episode] {
        let optInOnly = settings.bool(SettingsKey.inboxOptInOnly, default: SettingsDefault.inboxOptInOnly)
        let descriptor = FetchDescriptor<Episode>(
            predicate: InboxQuery.unplayedPredicate(optInOnly: optInOnly),
            sortBy: [SortDescriptor(\.pubDate, order: .reverse)]
        )
        return ((try? context.fetch(descriptor)) ?? []).filter {
            $0.status == .newEpisode && $0.podcast?.isCatalogOnly != true
        }
    }

    /// The folder's own Inbox, subtree-aware and newest first (#763). Each
    /// de-duplicated podcast is fetched through
    /// ``InboxQuery/folderUnplayedPredicate(podcastID:)`` so the store applies
    /// relationship scope + played/dismissed bounds without materializing the
    /// global library or faulting a podcast's full inverse episode collection.
    /// The normal/opt-in inclusion policy and exact status check are then applied
    /// over the already-bounded candidate set.
    func inboxEpisodes(in folder: PodcastFolder) -> [Episode] {
        let podcasts = FolderRepository(context: context).subtreeSubscriptions(of: folder)
        var seen = Set<PersistentIdentifier>()
        var candidates: [Episode] = []
        for podcast in podcasts {
            let descriptor = FetchDescriptor<Episode>(
                predicate: InboxQuery.folderUnplayedPredicate(
                    podcastID: podcast.persistentModelID
                ),
                sortBy: [SortDescriptor(\.pubDate, order: .reverse)]
            )
            for episode in (try? context.fetch(descriptor)) ?? []
            where seen.insert(episode.persistentModelID).inserted {
                candidates.append(episode)
            }
        }
        return inbox(from: candidates).sorted { lhs, rhs in
            if lhs.pubDate != rhs.pubDate {
                return FolderLogic.byPubDateDescending(lhs.pubDate, rhs.pubDate)
            }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.guid < rhs.guid
        }
    }

    /// The inbox membership COUNT, backing the always-mounted tab badge
    /// (`RootView.InboxTabBadge`).
    ///
    /// The badge previously counted by materializing the *whole* non-dismissed
    /// library and filtering `status` in Swift. That re-runs on every `Episode`
    /// save — including the 5-second playback-position save — and on a large
    /// library each pass costs hundreds of ms to seconds (measured: ~320ms at
    /// 10k rows, ~3s at 100k) when older builds left finished episodes
    /// non-dismissed and the set grew without bound over listening history. Once
    /// that per-save cost exceeds the save cadence the main thread saturates and
    /// iOS force-terminates the app under `cpu_resource_fatal` (~93% CPU / 60s).
    ///
    /// Fetching ``InboxQuery/unplayedPredicate(optInOnly:)`` restricts the store
    /// work to unplayed, non-dismissed episodes — a bounded superset of the
    /// inbox that excludes the unbounded played-history bucket — and the exact
    /// `.newEpisode` check is then a cheap in-memory pass. `status` can't be
    /// pushed into the predicate (SwiftData silently matches zero rows for a
    /// stored-enum comparison), so this in-memory filter stays authoritative.
    func inboxCount(optInOnly: Bool) -> Int {
        let descriptor = FetchDescriptor<Episode>(predicate: InboxQuery.unplayedPredicate(optInOnly: optInOnly))
        let candidates = (try? context.fetch(descriptor)) ?? []
        return candidates.filter {
            $0.status == .newEpisode && $0.podcast?.isCatalogOnly != true
        }.count
    }


    /// Applies the in-memory inbox membership rules (status + per-podcast
    /// exclusion) to an already-fetched, already-sorted candidate set — the
    /// non-dismissed episodes, newest first.
    ///
    /// This lets a view drive its list and counts off a predicate-filtered
    /// `@Query` (whose result SwiftData maintains and keeps current) and pay only
    /// this cheap in-memory pass per render, instead of a fresh `context.fetch`
    /// on every body evaluation. Previously every `Episode` save — including the
    /// 5-second playback-position save — re-rendered RootView and InboxScreen,
    /// and each re-ran `inboxEpisodes()` (InboxScreen ~6x per body), so the
    /// per-position save fanned out into repeated synchronous fetches on the main
    /// thread that starved VoiceOver. Order is preserved (`filter` keeps the
    /// candidate sort), so contents and ordering are identical to
    /// `inboxEpisodes()`.
    func inbox(from candidates: [Episode]) -> [Episode] {
        let optInOnly = settings.bool(SettingsKey.inboxOptInOnly, default: SettingsDefault.inboxOptInOnly)
        return candidates.filter {
            $0.status == .newEpisode &&
            !$0.inboxDismissed &&
            $0.podcast?.isCatalogOnly != true &&
            !isExcluded($0.podcast, optInOnly: optInOnly)
        }
    }

    /// Applies per-podcast age + count caps across all included podcasts. Safe to
    /// call after a refresh or an include/exclude change.
    func applyLimits(now: Date = .now) {
        let optInOnly = settings.bool(SettingsKey.inboxOptInOnly, default: SettingsDefault.inboxOptInOnly)
        let podcasts = (try? context.fetch(PodcastQuery.followedDescriptor())) ?? []
        for podcast in podcasts where !isExcluded(podcast, optInOnly: optInOnly) {
            applyForPodcast(podcast, now: now)
        }
        save()
    }

    /// Hides every current inbox episode.
    @discardableResult
    func clearInbox() -> Bool {
        clearInbox(inboxEpisodes())
    }

    /// Hides exactly `episodes`, used by a folder-filtered Inbox so "Clear
    /// inbox" never dismisses episodes outside the visible scope (#763).
    @discardableResult
    func clearInbox(_ episodes: [Episode]) -> Bool {
        for episode in episodes { episode.inboxDismissed = true }
        return save(changedEpisodes: episodes, inboxDismissedChangedExplicitly: true, removingDownloads: true)
    }

    /// Removes one episode from Inbox without changing played state. This is an
    /// explicit user-authored dismissal, so it receives its own projection clock
    /// and remains independent from played-state synchronization (#824).
    @discardableResult
    func dismiss(_ episode: Episode) -> Bool {
        guard !episode.inboxDismissed else { return false }
        episode.inboxDismissed = true
        return save(changedEpisodes: [episode], inboxDismissedChangedExplicitly: true, removingDownloads: true)
    }

    /// Marks `episode` played and dismisses it from the inbox durably (#546).
    /// Backs the inbox "Mark as played" swipe: setting `.played` alone already
    /// drops it from the membership filter, but also setting `inboxDismissed`
    /// makes the removal sticky, so later marking it unplayed can't resurface a
    /// finished episode. Idempotent.
    @discardableResult
    func markPlayed(_ episode: Episode) -> Bool {
        guard episode.modelContext === context, !episode.isDeleted else { return false }
        let queue = QueueRepository(context: context)
        let queueChanged: Bool
        // A failed selection write must never roll back unrelated pending edits.
        // Establish a clean boundary before touching Queue or Played state.
        if context.hasChanges {
            do {
                try ListeningPlacesEventJournal.stageCurrentLocalMutationsBeforeSave(in: context)
                try context.save()
            } catch {
                AppLog.data.error("Could not save pending edits before marking played")
                return false
            }
        }
        guard episode.modelContext === context, !episode.isDeleted else { return false }
        do {
            queueChanged = try queue.stageManualPlayedQueuePolicy(for: [episode])
        } catch {
            if context.hasChanges { context.rollback() }
            AppLog.data.error("Could not inspect Queue before marking played: \(error.localizedDescription, privacy: .public)")
            return false
        }
        let id = episode.persistentModelID
        let attempt = episode.downloadAttemptID
        let path = episode.downloadPath
        let status = episode.downloadStatus
        episode.isPlayed = true
        episode.inboxDismissed = true
        guard save(
            changedEpisodes: [episode],
            playedChangedExplicitly: true,
            inboxDismissedChangedExplicitly: true
        ) else {
            // iOS 26 can leave stale Played values on a retained model after
            // rollback. Refetch just this row so retry sees the durable state.
            let descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.persistentModelID == id })
            _ = try? context.fetch(descriptor)
            return false
        }
        if queueChanged { queue.postCommittedCatalogQueueChange() }
        if status != .none || path != nil {
            cleanupPlayedDownload(episode, attempt: attempt, status: status, path: path)
        }
        return true
    }

    private func cleanupPlayedDownload(_ episode: Episode, attempt: String?, status: DownloadStatus, path: String?) {
        guard episode.modelContext === context, !episode.isDeleted, episode.isPlayed,
              episode.downloadAttemptID == attempt, episode.downloadStatus == status, episode.downloadPath == path,
              DownloadCleanup.deleteAfterPlayedEnabled(context) else { return }
        let local = ModelContext(context.container)
        local.autosaveEnabled = false
        do {
            // An absent or empty feed would cancel by bare GUID alone.
            if status == .downloading, attempt == nil, episode.podcast?.feedURL.isEmpty != false { return }
            if let feed = episode.podcast?.feedURL {
                let setting = SettingsKey.keepDownloadUntilRemoved(feedURL: feed, guid: episode.guid)
                let kept = try LocalAppSettingIdentity.rows(for: setting, in: local).first?.value
                    ?? AppSettingIdentity.valueThrowing(for: setting, in: local)
                guard !(kept.map { ($0 as NSString).boolValue } ?? false) else { return }
            }
            if let key = LocalStateStore.key(for: episode) {
                let rows = try LocalStateStore.episodeRowsThrowing(for: key, in: local)
                guard !rows.isEmpty, rows.allSatisfy({
                    $0.downloadAttemptID == attempt && $0.downloadPath == path && $0.downloadStatus == status
                }) else { return }
                for row in rows {
                    if row.volumeBoost == nil { local.delete(row) }
                    else {
                        row.downloadPath = nil
                        row.downloadStatus = .none
                        row.downloadAttemptID = nil
                    }
                }
                try local.save()
            }
            if status == .downloading {
                let identity = DownloadTaskKey.key(feedURL: episode.podcast?.feedURL, guid: episode.guid)
                DownloadManager.cancelDownload(identityKey: identity, attemptID: attempt)
            }
            episode.downloadAttemptID = nil
            episode.downloadPath = nil
            episode.downloadStatus = .none
            try DownloadPaths.removeIfUnshared(storedValue: path, excluding: [], in: ModelContext(context.container))
        } catch {
            AppLog.data.error("Could not finish post-commit Inbox download cleanup")
        }
    }

    #if DEBUG
    var beforeSave: (() throws -> Void)?
    #endif

    // MARK: Internals

    private func applyForPodcast(_ podcast: Podcast, now: Date) {
        let candidates = (podcast.episodes ?? [])
            .filter { $0.status == .newEpisode && !$0.inboxDismissed }
            .sorted { ($0.pubDate ?? .distantPast) > ($1.pubDate ?? .distantPast) }

        if let ageHours = podcast.inboxAgeLimitHours {
            let items = candidates.map {
                (id: $0.persistentModelID, pubDate: $0.pubDate, positionSeconds: $0.positionSeconds)
            }
            let dismiss = Set(InboxLogic.idsToDismissForAge(items, ageLimitHours: ageHours, now: now))
            for episode in candidates where dismiss.contains(episode.persistentModelID) {
                episode.inboxDismissed = true
            }
        }

        if let cap = podcast.inboxMaxEpisodes {
            let remaining = candidates.filter { !$0.inboxDismissed }
            // A started episode keeps its Inbox place, just as it does under
            // the age limit. It does not consume one of the untouched slots.
            let untouched = remaining.filter { $0.positionSeconds == 0 }
            let dismiss = Set(InboxLogic.idsToDismissForCount(untouched.map(\.persistentModelID), cap: cap))
            for episode in remaining where dismiss.contains(episode.persistentModelID) {
                episode.inboxDismissed = true
            }
        }
    }

    private func isExcluded(_ podcast: Podcast?, optInOnly: Bool) -> Bool {
        guard let podcast else { return false }
        if optInOnly { return !podcast.inboxIncluded }
        return InboxLogic.isExcluded(inboxExcluded: podcast.inboxExcluded, inboxIncluded: podcast.inboxIncluded)
    }

    @discardableResult
    private func save(
        changedEpisodes: [Episode] = [],
        playedChangedExplicitly: Bool = false,
        inboxDismissedChangedExplicitly: Bool = false,
        removingDownloads: Bool = false
    ) -> Bool {
        guard context.hasChanges else { return false }
        if playedChangedExplicitly {
            PendingCloudPlayedMutation.stage(changedEpisodes, in: context)
        }
        do {
            let removal = try DownloadCleanup.Removal(removingDownloads ? changedEpisodes : [], in: context)
            try ListeningPlacesEventJournal.stageCurrentLocalMutationsBeforeSave(in: context)
            #if DEBUG
            try beforeSave?()
            #endif
            try context.save()
            removal.committed()
            // Inbox membership changed (dismiss / clear / caps) — refresh the
            // tab badge without it having to poll on every save (#736).
            NotificationCenter.default.post(name: .earshotInboxDidChange, object: nil)
            postEpisodeUserStateChanges(
                changedEpisodes,
                playedChangedExplicitly: playedChangedExplicitly,
                inboxDismissedChangedExplicitly: inboxDismissedChangedExplicitly
            )
            return true
        } catch {
            if playedChangedExplicitly { context.processPendingChanges() }
            let dismissalIDs = removingDownloads ? changedEpisodes.map(\.persistentModelID) : []
            context.rollback()
            // Dismiss and Clear can leave retained rows dismissed on iOS 26
            // after rollback. Reload only those rows so the same list can retry.
            for start in stride(from: 0, to: dismissalIDs.count, by: 500) {
                let batch = Array(dismissalIDs[start..<min(start + 500, dismissalIDs.count)])
                _ = try? context.fetch(FetchDescriptor<Episode>(
                    predicate: #Predicate { batch.contains($0.persistentModelID) }
                ))
            }
            AppLog.data.error("Inbox save failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
