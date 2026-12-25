import Foundation
import SwiftData

/// The result of ``OPMLImportService/importOPML(_:onResolveTotal:onProgress:)``:
/// how many feeds were actually imported, plus how many were skipped because of
/// the free-tier podcast cap (#635; 0 for Plus users or when already under cap).
struct OPMLImportOutcome {
    let addedCount: Int
    let alreadyPresentCount: Int
    var importedCount: Int { addedCount + alreadyPresentCount }
    /// How many requested feeds were skipped because of the free-tier cap
    /// (0 for Plus users). #635.
    let skippedForCapCount: Int
    let failedCount: Int
    let cancelled: Bool
    /// Podcast subscriptions may already be durable even if folder assignments failed.
    let folderPersistenceFailed: Bool
    let invalidDocument: Bool
    let unresolvedCount: Int

    init(
        importedCount: Int,
        skippedForCapCount: Int,
        failedCount: Int = 0,
        cancelled: Bool = false,
        folderPersistenceFailed: Bool = false,
        invalidDocument: Bool = false,
        unresolvedCount: Int = 0
    ) {
        self.addedCount = importedCount
        self.alreadyPresentCount = 0
        self.skippedForCapCount = skippedForCapCount
        self.failedCount = failedCount
        self.cancelled = cancelled
        self.folderPersistenceFailed = folderPersistenceFailed
        self.invalidDocument = invalidDocument
        self.unresolvedCount = unresolvedCount
    }

    init(
        addedCount: Int,
        alreadyPresentCount: Int,
        skippedForCapCount: Int,
        failedCount: Int,
        cancelled: Bool,
        folderPersistenceFailed: Bool = false,
        invalidDocument: Bool = false,
        unresolvedCount: Int = 0
    ) {
        self.addedCount = addedCount
        self.alreadyPresentCount = alreadyPresentCount
        self.skippedForCapCount = skippedForCapCount
        self.failedCount = failedCount
        self.cancelled = cancelled
        self.folderPersistenceFailed = folderPersistenceFailed
        self.invalidDocument = invalidDocument
        self.unresolvedCount = unresolvedCount
    }
}

/// Imports an OPML document: subscribes to each feed and recreates folder groups
/// (nested outlines) as ``PodcastFolder``s with memberships. Already-subscribed
/// feeds are reused (subscribe is idempotent). Returns an ``OPMLImportOutcome``
/// with the number of feeds successfully imported and how many were skipped
/// because of the free-tier podcast cap (#635).
@MainActor
final class OPMLImportService {
    enum FolderPersistenceOperation: CaseIterable, Equatable {
        case fetchFolders, fetchMemberships, save
    }
    private let context: ModelContext
    private let subscriptions: SubscriptionRepository
    private let beforeFolderOperation: ((FolderPersistenceOperation) throws -> Void)?
    private struct FolderKey: Hashable {
        let parent: PersistentIdentifier?
        let name: String
    }
    private var folderCache: [FolderKey: PodcastFolder] = [:]
    private struct MembershipKey: Hashable {
        let folderID: PersistentIdentifier
        let feedURL: String
    }
    private var membershipCache: Set<MembershipKey> = []

    /// `downloader` is threaded through to the underlying ``SubscriptionRepository``
    /// so the end-of-import auto-download pass below (`autoDownloadRecent`) actually
    /// has something to download with — previously every real call site left this
    /// `nil`, so OPML import auto-download was a no-op in practice (#639).
    /// `isEntitled` is threaded through for free-tier podcast cap enforcement
    /// (#635); `nil` (the default) means the cap isn't enforced.
    init(context: ModelContext, downloader: EpisodeDownloading? = nil, isEntitled: Bool? = nil) {
        self.context = context
        #if DEBUG
        if ScreenshotHarness.isOPMLTest {
            self.subscriptions = SubscriptionRepository(context: context, feed: OPMLTestFeed(), isEntitled: isEntitled)
            self.beforeFolderOperation = nil
            return
        }
        #endif
        self.subscriptions = SubscriptionRepository(context: context, downloader: downloader, isEntitled: isEntitled)
        self.beforeFolderOperation = nil
    }

    /// Test seam: inject a pre-built ``SubscriptionRepository`` (e.g. one with an
    /// `onMerge` spy) so tests can assert the bulk path reconciles the main context
    /// ONCE per import. The `context` is still used for folder/membership writes.
    init(
        context: ModelContext,
        subscriptions: SubscriptionRepository,
        beforeFolderOperation: ((FolderPersistenceOperation) throws -> Void)? = nil
    ) {
        self.context = context
        self.subscriptions = subscriptions
        self.beforeFolderOperation = beforeFolderOperation
    }

    /// Imports an OPML document. Subscribes to ALL feeds in one bulk pass on the
    /// background actor (reconciling the main context ONCE, not per feed), then
    /// creates folders + memberships on the main context for the resolved podcasts,
    /// and finally runs auto-download once at the end. Returns the number of feeds
    /// successfully imported.
    ///
    /// The per-feed `subscribe()` loop this replaced merged the entire Podcast +
    /// Episode tables on the main context once per feed; with the Library tab
    /// visible, the `@Query`-driven list and its VoiceOver tree rebuilt on every one
    /// of those merges, starving VoiceOver during a large import (#440). The bulk
    /// path does the heavy work off the main actor and merges once.
    ///
    /// `onResolveTotal` fires once on the main actor with the de-duplicated feed
    /// count BEFORE any network work, so the progress screen (and its on-appear
    /// "Importing N podcasts" announcement) sees the real total instead of a 0
    /// placeholder. It's the single source of truth for the count the user hears —
    /// driven off the same `orderedURLs` the import actually processes, so it can't
    /// drift from a raw, un-deduped parse.
    ///
    /// `onProgress` fires on the main actor after each feed with `(completed, total,
    /// currentTitle)`. It is intentionally lightweight (two ints + an optional
    /// String) so it can't reintroduce a per-feed main-thread stall. Existing call
    /// sites pass `nil` (no behavior change) until the progress UI wires it up.
    ///
    /// Free-tier cap (#635): if the file would exceed the cap, only however many
    /// free slots remain are imported; ``OPMLImportOutcome/skippedForCapCount``
    /// reports how many requested feeds were skipped so the caller can tell the
    /// user how many were skipped and why, with an upgrade option.
    @discardableResult
    func importOPML(
        _ opml: String,
        onResolveTotal: (@MainActor @Sendable (_ total: Int) -> Void)? = nil,
        onProgress: (@MainActor @Sendable (_ completed: Int, _ total: Int, _ currentTitle: String?) -> Void)? = nil
    ) async -> OPMLImportOutcome {
        let wholeImport = PerformanceSignposts.signposter.beginInterval("WholeOPMLImport")
        defer {
            PerformanceSignposts.signposter.endInterval("WholeOPMLImport", wholeImport)
        }
        let parseInterval = PerformanceSignposts.signposter.beginInterval("OPMLParse")
        let parsedEntries = await Task.detached(priority: .userInitiated) {
            OPMLDocument.validatedEntries(from: opml)
        }.value
        PerformanceSignposts.signposter.endInterval(
            "OPMLParse",
            parseInterval,
            "feedCount=\(parsedEntries?.count ?? 0)"
        )
        guard let entries = parsedEntries else {
            return OPMLImportOutcome(importedCount: 0, skippedForCapCount: 0, invalidDocument: true)
        }
        // Flatten to an ordered list of feed URLs and a trimmed-URL -> folder-name
        // map. A URL keeps its FIRST folder if it somehow appears twice (mirrors the
        // old loop, which created the membership on first encounter).
        let moved = (try? FeedRepair.movedAddresses(in: context)) ?? [:]
        var seen = Set<String>()
        let resolved = entries.map { (moved[$0.id] ?? $0.id, $0.path) }.filter { seen.insert($0.0).inserted }
        let orderedURLs = resolved.map(\.0)
        let folderForURL = Dictionary(uniqueKeysWithValues: resolved.filter { !$0.1.isEmpty })
        guard !orderedURLs.isEmpty else { return OPMLImportOutcome(importedCount: 0, skippedForCapCount: 0) }

        // Report the resolved (de-duped) total up front so the progress screen
        // presents with the correct count and its on-appear announcement speaks the
        // real number, not the 0 placeholder `start()` was seeded with.
        onResolveTotal?(orderedURLs.count)

        // One bulk subscribe pass: fetch/parse/insert/save off the main actor,
        // reconcile the main context ONCE afterward. The free-tier cap (#635) may
        // trim the requested URLs before the pass even starts.
        let result = await subscriptions.subscribeAll(
            feedURLs: orderedURLs,
            titles: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.title) }),
            onProgress: onProgress
        )

        var folderPersistenceFailed = false
        let folderInterval = PerformanceSignposts.signposter.beginInterval(
            "OPMLFolderPass",
            "outcomeCount=\(result.outcomes.count)"
        )
        do {
            try applyFolderAssignments(result.outcomes, folderForURL: folderForURL)
        } catch {
            folderPersistenceFailed = true
            AppLog.subscriptions.error("OPML folder assignments failed: \(error.localizedDescription, privacy: .public)")
        }
        PerformanceSignposts.signposter.endInterval("OPMLFolderPass", folderInterval)

        // Auto-download once at the end (no-op unless a downloader was injected,
        // which preserves the OPML path's existing behavior).
        await subscriptions.autoDownloadRecent(episodeIDsPerPodcast: result.outcomes.map(\.episodeIDs))

        return OPMLImportOutcome(
            addedCount: result.outcomes.count { !$0.alreadySubscribed },
            alreadyPresentCount: result.outcomes.count { $0.alreadySubscribed },
            skippedForCapCount: result.skippedForCap,
            failedCount: result.failed,
            cancelled: result.cancelled,
            folderPersistenceFailed: folderPersistenceFailed,
            unresolvedCount: result.unresolved
        )
    }

    private func applyFolderAssignments(
        _ outcomes: [SubscriptionRepository.BulkSubscribeOutcome],
        folderForURL: [String: [String]]
    ) throws {
        guard outcomes.contains(where: { folderForURL[FeedURLIdentity.canonical($0.feedURL)] != nil }) else { return }
        // Users can edit folders while feeds are being fetched. Build these
        // caches only after that suspension, immediately before the folder pass.
        folderCache = [:]
        try beforeFolderOperation?(.fetchFolders)
        let folders = try context.fetch(FetchDescriptor<PodcastFolder>()).sorted {
            if ($0.parent == nil) != ($1.parent == nil) { return $0.parent == nil }
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return String(describing: $0.persistentModelID) < String(describing: $1.persistentModelID)
        }
        for folder in folders {
            let key = FolderKey(parent: folder.parent?.persistentModelID, name: folder.name)
            if folderCache[key] == nil { folderCache[key] = folder }
        }
        try beforeFolderOperation?(.fetchMemberships)
        membershipCache = Set(
            try context.fetch(FetchDescriptor<FolderMembership>()).compactMap {
                guard let folder = $0.folder, let podcast = $0.podcast else { return nil }
                return membershipKey(folder: folder, feedURL: podcast.feedURL)
            }
        )

        var insertedFolders: [PodcastFolder] = []
        var insertedMemberships: [FolderMembership] = []
        // No suspension or save occurs during this pass, so temporary identifiers
        // remain stable while the caches are used. The next import rebuilds them.
        for outcome in outcomes {
            guard let path = folderForURL[FeedURLIdentity.canonical(outcome.feedURL)] else { continue }
            var parent: PodcastFolder?
            for name in path {
                let key = FolderKey(parent: parent?.persistentModelID, name: name)
                if let existing = folderCache[key] {
                    parent = existing
                } else {
                    let folder = PodcastFolder(name: name)
                    folder.parent = parent
                    context.insert(folder)
                    insertedFolders.append(folder)
                    folderCache[key] = folder
                    parent = folder
                }
            }
            if let parent { addMembership(outcome.podcast, to: parent, inserted: &insertedMemberships) }
        }
        do {
            if context.hasChanges {
                try beforeFolderOperation?(.save)
                try context.save()
            }
        } catch {
            // Remove only objects created by this pass; never roll back unrelated
            // user edits or already committed background subscriptions.
            for membership in insertedMemberships { context.delete(membership) }
            for folder in insertedFolders { context.delete(folder) }
            folderCache = [:]
            membershipCache = []
            throw error
        }
    }

    private func addMembership(_ podcast: Podcast, to folder: PodcastFolder, inserted: inout [FolderMembership]) {
        let key = membershipKey(folder: folder, feedURL: podcast.feedURL)
        guard membershipCache.insert(key).inserted else { return }
        let membership = FolderMembership(folder: folder, podcast: podcast)
        context.insert(membership)
        inserted.append(membership)
    }

    private func membershipKey(folder: PodcastFolder, feedURL: String) -> MembershipKey {
        MembershipKey(folderID: folder.persistentModelID, feedURL: FeedURLIdentity.canonical(feedURL))
    }

}
