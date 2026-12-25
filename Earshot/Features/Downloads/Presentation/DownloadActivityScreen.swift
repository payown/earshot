import Observation
import SwiftData
import SwiftUI

/// Only device-local download metadata is observed. Episode titles are resolved
/// for the displayed page, never by loading the subscriber's entire library.
struct DownloadActivityRecord: Identifiable, Equatable, Sendable {
    let id: EpisodeLocalKey
    let status: DownloadStatus

    static func records(from rows: [LocalEpisodeState]) -> [Self] {
        var seen: Set<EpisodeLocalKey> = []
        return rows.compactMap { row in
            let key = EpisodeLocalKey(feedURL: row.podcastFeedURL, guid: row.episodeGUID)
            guard row.downloadStatus != .none, seen.insert(key).inserted else { return nil }
            // Match Downloads: a completed status without a destination cannot
            // count as offline audio. Launch reconciliation repairs stale files.
            guard row.downloadStatus != .downloaded || !(row.downloadPath?.isEmpty ?? true) else { return nil }
            return Self(id: key, status: row.downloadStatus)
        }
    }
}

/// Conservative admission budget for a user-requested catalog transfer. RSS
/// gives duration rather than byte length, so reserve several times a 128 kbps
/// estimate, with a floor for missing or implausibly small durations. The live
/// loop also checks free space while a group transfers.
struct PodcastDownloadStorageBudget {
    static let reserveBytes: Int64 = 512 * 1024 * 1024
    static let minimumEpisodeBytes: Int64 = 256 * 1024 * 1024
    static let unknownEpisodeBytes: Int64 = 512 * 1024 * 1024

    static func allowance(availableBytes: Int64, activeCount: Int, durations: [Int?]) -> Int {
        let activeReservation = Int64(min(max(0, activeCount), Int(Int64.max / unknownEpisodeBytes)))
            * unknownEpisodeBytes
        guard availableBytes > reserveBytes else { return 0 }
        let afterReserve = availableBytes - reserveBytes
        guard afterReserve > activeReservation else { return 0 }
        var remaining = afterReserve - activeReservation
        var accepted = 0
        for duration in durations {
            let cost: Int64
            if let duration, duration > 0 {
                let estimated = Int64(min(duration, Int(Int64.max / 64_000))) * 64_000
                cost = max(minimumEpisodeBytes, estimated)
            } else {
                cost = unknownEpisodeBytes
            }
            guard remaining >= cost else { break }
            remaining -= cost
            accepted += 1
        }
        return accepted
    }
}

enum PodcastDownloadDurationTotal {
    static func adding(_ seconds: Int, to total: Int64) -> Int64 {
        guard seconds > 0 else { return total }
        let (sum, overflow) = total.addingReportingOverflow(Int64(seconds))
        return overflow ? .max : sum
    }
}

struct PodcastDownloadBatchProgress: Equatable {
    let completed: Int
    let failed: Int

    static func current(
        statuses: [DownloadStatus], completedBeforeBatch: Int, failedBeforeBatch: Int
    ) -> Self {
        Self(
            completed: completedBeforeBatch + statuses.filter { $0 == .downloaded }.count,
            failed: failedBeforeBatch + statuses.filter { $0 == .failed || $0 == .none }.count
        )
    }
}

/// Snapshot at scan time. A pending request still needs Wi-Fi.
struct PodcastDownloadInventory {
    private(set) var offline = 0
    private(set) var active = 0
    private(set) var waiting = 0

    mutating func record(_ status: DownloadStatus) {
        switch status {
        case .downloaded: offline += 1
        case .downloading: active += 1
        case .pending: waiting += 1
        case .none, .failed: break
        }
    }

    var summary: String {
        "Available offline \(offline). Queued or downloading \(active). Waiting for Wi-Fi \(waiting)."
    }

    func confirmation(keep: Bool) -> String {
        guard offline + active + waiting > 0 else {
            return keep ? "These downloads will be kept until you remove them." : "Normal automatic cleanup will apply."
        }
        let retention = keep
            ? "Earshot will keep new and existing downloads, including pending transfers, until you remove them."
            : "Existing retention settings stay unchanged. Normal cleanup applies to new downloads."
        return summary + " Existing files and transfers won’t be requested again. " + retention
    }
}

/// Explicit offline preparation for one show's known catalog. A single pass
/// enrolls at most 50 transfers, then waits for that group to settle before
/// requesting more. The user can stop future groups without deleting files.
struct PodcastDownloadAllView: View {
    let podcast: Podcast

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(DownloadManager.self) private var downloads
    @Environment(EntitlementStore.self) private var entitlements

    @State private var isScanning = true
    @State private var scanError: String?
    @State private var eligibleIDs: [PersistentIdentifier] = []
    @State private var alreadySavedOrActiveIDs: [PersistentIdentifier] = []
    @State private var inventory = PodcastDownloadInventory()
    private var alreadySavedOrActive: Int { alreadySavedOrActiveIDs.count }
    @State private var unavailable = 0
    @State private var knownDurationSeconds: Int64 = 0
    @State private var durationKnownCount = 0
    @State private var keepUntilRemoved = false
    @State private var showingConfirmation = false
    @State private var isRunning = false
    @State private var requested = 0
    @State private var completed = 0
    @State private var waitingForWifi = 0
    @State private var failed = 0
    @State private var outcome: String?
    @State private var enrollmentTask: Task<Void, Never>?

    private var approximateSize: String {
        guard durationKnownCount > 0 else { return "Size unavailable" }
        // Feeds store duration but not enclosure byte length. 128 kbps is a
        // clearly-labelled planning estimate, never a storage guarantee.
        let bytes = min(knownDurationSeconds, Int64.max / 16_000) * 16_000
        return "About \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) at 128 kbps for \(durationKnownCount) \(durationKnownCount == 1 ? "episode" : "episodes"). Actual size may differ"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isScanning {
                        ProgressView("Counting known episodes")
                    } else if let scanError {
                        Text(scanError)
                    } else {
                        Text(eligibleIDs.count == 1 ? "1 episode to download" : "\(eligibleIDs.count) episodes to download")
                        Text(inventory.summary)
                        if unavailable > 0 { Text("Missing audio URL: \(unavailable)") }
                        Text(approximateSize)
                    }
                } header: {
                    Text(podcast.displayName).accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Only episodes currently known to Earshot are included. Older publisher episodes not in this catalog may be unavailable. Audio stays on this device and does not sync.")
                }

                Section {
                    Toggle("Keep this batch until I remove it", isOn: $keepUntilRemoved)
                        .disabled(isRunning)
                    Text(keepUntilRemoved
                         ? "Automatic cleanup will leave these downloads in place. Remove them manually in Downloads when the trip is over."
                         : "Normal cleanup applies. If Delete downloads when done is on, finishing, marking played, or removing an episode from Inbox or Queue may remove its file.")
                } header: {
                    Text("Retention").accessibilityAddTraits(.isHeader)
                }

                Section {
                    if isRunning {
                        Text("Queued or downloading \(max(0, requested - completed - waitingForWifi - failed)); available offline \(completed); waiting for Wi-Fi \(waitingForWifi); failed \(failed); requested \(requested) of \(eligibleIDs.count)")
                        Button("Cancel remaining downloads") {
                            enrollmentTask?.cancel()
                        }
                    } else {
                        if let outcome { Text(outcome) }
                        Button(eligibleIDs.isEmpty ? "Keep existing downloads" : "Download all episodes") {
                            showingConfirmation = true
                        }
                        .accessibilityIdentifier("catalog.confirmDownloads")
                        .disabled(isScanning || scanError != nil
                                  || (eligibleIDs.isEmpty && !(keepUntilRemoved && alreadySavedOrActive > 0)))
                    }
                    NavigationLink("Download activity") { DownloadActivityScreen() }
                } footer: {
                    Text("Requests are made in groups of up to 50. Earshot checks for at least 512 MB of free storage before each group and while this screen is active; actual file sizes can differ from estimates. Keep this screen open while preparing the catalog; if iOS pauses the app, run this action again to continue. Cancel stops future requests; completed files and active transfers remain. Open Download activity for current transfers and retries.")
                }
            }
            .navigationTitle("Download all episodes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isRunning ? "Stop and close" : "Done") {
                        enrollmentTask?.cancel()
                        dismiss()
                    }
                }
            }
            .interactiveDismissDisabled(isRunning)
            .confirmationDialog(
                eligibleIDs.isEmpty
                    ? "Keep \(alreadySavedOrActive) existing downloads from \(podcast.displayName)?"
                    : "Download \(eligibleIDs.count) known \(eligibleIDs.count == 1 ? "episode" : "episodes") from \(podcast.displayName)?",
                isPresented: $showingConfirmation,
                titleVisibility: .visible
            ) {
                Button(eligibleIDs.isEmpty ? "Keep downloads" : "Start downloads") { start() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(approximateSize). \(inventory.confirmation(keep: keepUntilRemoved))")
            }
            .task(id: podcast.persistentModelID) {
                if isScanning { await scan() }
            }
        }
    }

    private func scan() async {
        isScanning = true
        scanError = nil
        do {
            guard try canDownloadThisShow() else {
                scanError = "This podcast is read-only under your current library limit."
                isScanning = false
                return
            }
            await downloads.reconcileDownloadPaths()
            let source = EpisodeListDataSource(
                context: context, podcastID: podcast.persistentModelID,
                podcastTitle: podcast.displayName
            )
            let ids = try await source.matchingEpisodeIDs(filter: .all, searchText: "")
            var eligible: [PersistentIdentifier] = []
            var savedOrActive: [PersistentIdentifier] = []
            var scanned = PodcastDownloadInventory()
            var missing = 0
            var duration: Int64 = 0
            var durationCount = 0
            for (index, id) in ids.enumerated() {
                try Task.checkCancellation()
                guard let episode = context.model(for: id) as? Episode,
                      !episode.isDeleted else { continue }
                guard !episode.audioURL.isEmpty else { missing += 1; continue }
                switch episode.downloadStatus {
                case .downloaded, .pending, .downloading:
                    scanned.record(episode.downloadStatus)
                    savedOrActive.append(id)
                case .none, .failed:
                    eligible.append(id)
                    if let seconds = episode.durationSeconds, seconds > 0 {
                        duration = PodcastDownloadDurationTotal.adding(seconds, to: duration)
                        durationCount += 1
                    }
                }
                if (index + 1).isMultiple(of: 100) { await Task.yield() }
            }
            eligibleIDs = eligible
            alreadySavedOrActiveIDs = savedOrActive
            inventory = scanned
            unavailable = missing
            knownDurationSeconds = duration
            durationKnownCount = durationCount
        } catch is CancellationError {
            return
        } catch {
            scanError = "Could not count this show's episodes. Try again."
        }
        isScanning = false
    }

    private func start() {
        showingConfirmation = false
        requested = 0
        completed = 0
        waitingForWifi = 0
        failed = 0
        outcome = nil
        isRunning = true
        let ids = eligibleIDs
        let existingIDs = alreadySavedOrActiveIDs
        let keep = keepUntilRemoved
        enrollmentTask = Task { @MainActor in
            await enroll(ids, existingIDs: existingIDs, keep: keep)
            isRunning = false
            enrollmentTask = nil
            Announcer.announce(outcome ?? "Download request finished. Open Download activity for progress.")
            // Enrollment may have changed statuses. Use a fresh task so the
            // user's cancellation of enrollment cannot cancel this recount.
            Task { await scan() }
        }
    }

    private func enroll(_ ids: [PersistentIdentifier], existingIDs: [PersistentIdentifier], keep: Bool) async {
        if keep {
            for start in stride(from: 0, to: existingIDs.count, by: 50) {
                if Task.isCancelled {
                    outcome = "Stopped before requesting more downloads."
                    return
                }
                let batch = existingIDs[start..<min(start + 50, existingIDs.count)]
                    .compactMap { context.model(for: $0) as? Episode }
                guard protect(batch) else { return }
                await Task.yield()
            }
        }
        if ids.isEmpty {
            outcome = "Kept \(existingIDs.count) existing downloads until you remove them."
            return
        }
        var index = 0
        while index < ids.count {
            if Task.isCancelled {
                outcome = "Stopped after requesting \(requested) episodes. Active transfers continue."
                return
            }
            do {
                guard try canDownloadThisShow() else {
                    outcome = "Stopped because this podcast is read-only under your current library limit."
                    return
                }
            } catch {
                outcome = "Could not verify this podcast's download access. No further requests were made."
                return
            }
            let available: Int64
            do {
                let directory = try DownloadPaths.downloadsDirectory()
                available = try MigrationBackupManager.availableBytes(at: directory)
            } catch {
                outcome = "Could not check free storage. No further downloads were requested."
                return
            }

            let storage = await downloads.storageSnapshot()
            if Task.isCancelled {
                outcome = "Stopped after requesting \(requested) episodes. Active transfers continue."
                return
            }
            guard let snapshot = storage else {
                outcome = "Could not check active downloads. No further requests were made."
                return
            }
            let room = max(0, ManualDownloadBatchPlan.maximumEpisodeCount - snapshot.counts.activeCount)
            guard room > 0 else {
                outcome = "Paused with \(snapshot.counts.activeCount) active downloads. Retry after some finish."
                return
            }

            let candidates = ids[index..<min(index + room, ids.count)]
                .compactMap { context.model(for: $0) as? Episode }
                .filter { !$0.isDeleted && !$0.audioURL.isEmpty }
            let allowed = PodcastDownloadStorageBudget.allowance(
                availableBytes: available,
                activeCount: snapshot.counts.activeCount,
                durations: candidates.map(\.durationSeconds)
            )
            guard allowed > 0 else {
                outcome = "Paused for low storage after requesting \(requested) episodes. Free space and retry."
                return
            }
            let next = min(index + allowed, ids.count)
            let batch = ids[index..<next].compactMap { context.model(for: $0) as? Episode }
                .filter { !$0.isDeleted && !$0.audioURL.isEmpty }
            index = next
            if keep && !protect(batch) { return }
            if Task.isCancelled {
                outcome = "Stopped after requesting \(requested) episodes. Active transfers continue."
                return
            }

            let report = await downloads.downloadAll(batch)
            requested += report.accepted + report.failed
            waitingForWifi += report.waitingForWifi
            if report.wasCancelled || Task.isCancelled {
                outcome = "Stopped after requesting \(requested) episodes. Active transfers continue."
                return
            }
            if report.waitingForWifi > 0 {
                outcome = "Waiting for Wi-Fi: \(waitingForWifi) requests; \(ids.count - index) episodes have not been requested yet."
                return
            }

            // Wait for this bounded group before asking for another. A healthy
            // slow transfer is not a stall; cancellation remains explicit.
            let completedBeforeBatch = completed
            let failedBeforeBatch = failed
            func updateBatchProgress() {
                let progress = PodcastDownloadBatchProgress.current(
                    statuses: batch.map(\.downloadStatus),
                    completedBeforeBatch: completedBeforeBatch,
                    failedBeforeBatch: failedBeforeBatch
                )
                completed = progress.completed
                failed = progress.failed
            }
            while batch.contains(where: { $0.downloadStatus == .downloading }) {
                updateBatchProgress()
                if Task.isCancelled {
                    outcome = "Stopped after requesting \(requested) episodes. Active transfers continue."
                    return
                }
                do {
                    let directory = try DownloadPaths.downloadsDirectory()
                    let free = try MigrationBackupManager.availableBytes(at: directory)
                    if free <= PodcastDownloadStorageBudget.reserveBytes {
                        for episode in batch where episode.downloadStatus == .downloading {
                            DownloadManager.cancelDownload(
                                identityKey: DownloadTaskKey.key(
                                    feedURL: episode.podcast?.feedURL, guid: episode.guid
                                ), attemptID: episode.downloadAttemptID
                            )
                        }
                        outcome = "Stopped active batch for low storage. Free space and retry."
                        return
                    }
                } catch {
                    outcome = "Could not recheck free storage. Active transfers continue; no further requests were made."
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
            updateBatchProgress()
            await Task.yield()
        }
        outcome = "Requested all known eligible episodes. \(completed) available offline; \(failed) failed. Open Download activity to retry failures."
    }

    private func canDownloadThisShow() throws -> Bool {
        guard !podcast.isDeleted else { return false }
        guard !entitlements.isEntitled else { return true }
        let all = try context.fetch(FetchDescriptor<Podcast>())
        let grandfathered = AppSettingsStore(context: context).grandfatheredPodcastCount()
        return !PodcastCapPolicy.readOnlyPodcastIDs(
            in: all, isEntitled: false, grandfatheredCount: grandfathered
        ).contains(podcast.persistentModelID)
    }

    private func protect(_ episodes: [Episode]) -> Bool {
        do {
            for episode in episodes {
                guard let feedURL = episode.podcast?.feedURL else { continue }
                try LocalAppSettingIdentity.setValue(
                    "true", for: SettingsKey.keepDownloadUntilRemoved(
                        feedURL: feedURL, guid: episode.guid
                    ), in: context
                )
            }
            try context.save()
            return true
        } catch {
            context.rollback()
            outcome = "Could not save the keep-until-removed choice. No further downloads were requested."
            return false
        }
    }
}

struct DownloadActivitySummary: Equatable, Sendable {
    var downloading = 0
    var waiting = 0
    var failed = 0
    var completed = 0

    init(records: [DownloadActivityRecord]) {
        for record in records {
            switch record.status {
            case .downloading: downloading += 1
            case .pending: waiting += 1
            case .failed: failed += 1
            case .downloaded: completed += 1
            case .none: break
            }
        }
    }

    var text: String {
        "Downloading \(downloading), waiting for Wi-Fi \(waiting), failed \(failed), downloaded \(completed)."
    }
}

/// All SwiftData models stay in this fresh worker context. The screen receives
/// only values, so opening or refreshing Activity never fetches its library on
/// the main actor. A cancelled or superseded request cannot publish a result.
struct DownloadActivityEntry: Identifiable, Equatable, Sendable {
    let id: EpisodeLocalKey
    let title: String
    let podcast: String
    let status: DownloadStatus
}

struct DownloadActivitySnapshot: Equatable, Sendable {
    let summary: DownloadActivitySummary
    let entries: [DownloadActivityEntry]
    let failedKeys: [EpisodeLocalKey]
    let visibleCount: Int
    let executedStoreWorkOnMainThread: Bool
}

enum DownloadActivitySnapshotLoader {
    @concurrent
    static func load(
        container: ModelContainer, showCompleted: Bool, limit: Int,
        podcastNames: [String: String]
    ) async throws -> DownloadActivitySnapshot {
        try loadSynchronously(container: container, showCompleted: showCompleted,
                              limit: limit, podcastNames: podcastNames)
    }

    private static func loadSynchronously(
        container: ModelContainer, showCompleted: Bool, limit: Int,
        podcastNames: [String: String]
    ) throws -> DownloadActivitySnapshot {
        try Task.checkCancellation()
        let context = ModelContext(container)
        let onMain = Thread.isMainThread
        let rows = try context.fetch(FetchDescriptor<LocalEpisodeState>(
            predicate: #Predicate { $0.downloadStatusRaw != "none" },
            sortBy: [SortDescriptor(\LocalEpisodeState.podcastFeedURL),
                     SortDescriptor(\LocalEpisodeState.episodeGUID)]
        ))
        var seen: Set<EpisodeLocalKey> = []
        var records: [DownloadActivityRecord] = []
        for row in rows {
            try Task.checkCancellation()
            let key = EpisodeLocalKey(feedURL: row.podcastFeedURL, guid: row.episodeGUID)
            let status = row.downloadStatus
            guard status != .none, seen.insert(key).inserted else { continue }
            guard status != .downloaded || !(row.downloadPath?.isEmpty ?? true) else { continue }
            records.append(DownloadActivityRecord(id: key, status: status))
        }
        let summary = DownloadActivitySummary(records: records)
        let failed = Array(records.lazy.filter { $0.status == .failed }
            .prefix(ManualDownloadBatchPlan.maximumEpisodeCount).map(\.id))
        let visible = records.filter { showCompleted || $0.status != .downloaded }
        let page = Array(visible.prefix(limit))
        try Task.checkCancellation()
        let matches = try LocalStateStore.episodes(matching: page.map(\.id), in: context)
        let entries = page.compactMap { record -> DownloadActivityEntry? in
            guard let episode = matches[record.id] else { return nil }
            let podcast = episode.podcast
            let name: String
            if let podcast {
                name = podcast.isFollowed ? (podcastNames[record.id.feedURL] ?? podcast.title) : podcast.title
            } else {
                name = "Podcast"
            }
            return DownloadActivityEntry(id: record.id, title: episode.title,
                                         podcast: name, status: record.status)
        }
        try Task.checkCancellation()
        return DownloadActivitySnapshot(summary: summary, entries: entries, failedKeys: failed,
                                        visibleCount: visible.count,
                                        executedStoreWorkOnMainThread: onMain || Thread.isMainThread)
    }

    /// Ignore unrelated saves, especially frequent playback-position writes.
    static func downloadsChanged(_ notification: Notification) -> Bool {
        AppIconBadgeCount.downloadsChanged(notification)
    }
}

@MainActor
@Observable
final class DownloadActivityLoadController {
    typealias Load = @Sendable (ModelContainer, Bool, Int, [String: String]) async throws -> DownloadActivitySnapshot
    private(set) var snapshot: DownloadActivitySnapshot?
    private(set) var loadError: String?
    private struct Request {
        let container: ModelContainer
        let showCompleted: Bool
        let limit: Int
        let names: [String: String]
    }
    @ObservationIgnored private let load: Load
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var latestRequest: Request?
    @ObservationIgnored private var dirty = false

    init(load: @escaping Load = { container, completed, limit, names in
        try await DownloadActivitySnapshotLoader.load(container: container, showCompleted: completed,
                                                      limit: limit, podcastNames: names)
    }) {
        self.load = load
    }

    func schedule(container: ModelContainer, showCompleted: Bool, limit: Int,
                  names: [String: String], immediate: Bool = false) {
        latestRequest = Request(container: container, showCompleted: showCompleted,
                                limit: limit, names: names)
        if !immediate, task != nil {
            // Complete the current read even during a continuous stream of
            // saves, then read once more with the latest request.
            dirty = true
            return
        }
        generation += 1
        let requested = generation
        task?.cancel()
        dirty = false
        task = Task { @MainActor in
            if !immediate {
                do { try await Task.sleep(for: .milliseconds(100)) }
                catch { return }
            }
            while generation == requested, let request = latestRequest {
                dirty = false
                do {
                    let result = try await load(request.container, request.showCompleted,
                                                request.limit, request.names)
                    try Task.checkCancellation()
                    guard generation == requested else { return }
                    snapshot = result
                    loadError = nil
                } catch is CancellationError {
                    return
                } catch {
                    guard generation == requested else { return }
                    // Stale retry buttons must not remain actionable after a
                    // failed read. Keep the existing error wording.
                    snapshot = nil
                    loadError = "Could not load download details. Reopen Download activity to try again."
                }
                guard generation == requested else { return }
                if !dirty {
                    task = nil
                    return
                }
            }
        }
    }

    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
        latestRequest = nil
        dirty = false
    }

    func waitUntilIdle() async { await task?.value }
    func currentTaskForTesting() -> Task<Void, Never>? { task }
}

struct DownloadActivityScreen: View {
    @Environment(\.modelContext) private var context
    @Environment(DownloadManager.self) private var downloads
    @Environment(\.scenePhase) private var scenePhase
    @State private var showCompleted = false
    @State private var limit = 50
    @State private var loader = DownloadActivityLoadController()
    @State private var retryRequest: [EpisodeLocalKey]?
    @State private var isRetrying = false

    var body: some View {
        let snapshot = loader.snapshot
        List {
            Section("Status across all podcasts") {
                Text("This screen tracks episode audio downloads. To retry a failed check for new episodes, open Settings, Feed Refresh.")
                if let snapshot {
                    Text(snapshot.summary.text)
                        .accessibilityIdentifier("downloadActivitySummary")
                }
                Toggle("Include completed downloads", isOn: $showCompleted)
                Button("Retry failed downloads") {
                    retryRequest = snapshot?.failedKeys
                }
                .disabled(snapshot == nil || snapshot?.summary.failed == 0 || isRetrying)
            }
            Section {
                if let loadError = loader.loadError {
                    Text(loadError)
                } else if let snapshot, snapshot.visibleCount == 0 {
                    Text(showCompleted ? "No download requests." : "No waiting, downloading, or failed episodes.")
                }
                ForEach(snapshot?.entries ?? []) { entry in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(entry.title).font(.headline)
                        Text(entry.podcast).font(.subheadline)
                        Text(EpisodeRowLabel.spokenDownloadState(entry.status))
                        Button("Retry download") { retry([entry.id]) }
                            .disabled(entry.status != .failed || isRetrying)
                            .accessibilityLabel("Retry download for \(entry.title)")
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("downloadActivityEpisode")
                }
                if let snapshot, snapshot.visibleCount > limit {
                    Button("Show more download requests") { limit += 50 }
                }
            } header: {
                Text("Download requests")
            } footer: {
                Text("Status updates here without interrupting speech. Downloading means a transfer has been requested from iOS; it may still be connecting. Failed episodes remain available to retry. Completed files are also in Downloads.")
            }
            Section {
                NavigationLink("Inbox, Queue, and Downloads guide") { ListeningWorkflowGuide() }
            }
        }
        .navigationTitle("Download activity")
        .onAppear { scheduleLoad(immediate: true) }
        .onDisappear { loader.cancel() }
        .onChange(of: showCompleted) { _, _ in scheduleLoad(immediate: true) }
        .onChange(of: limit) { _, _ in scheduleLoad(immediate: true) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { scheduleLoad() }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)
            .receive(on: DispatchQueue.main)) { notification in
            if DownloadActivitySnapshotLoader.downloadsChanged(notification) { scheduleLoad() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .earshotSubscriptionsDidChange)
            .merge(with: NotificationCenter.default.publisher(for: .earshotCloudProjectionDidApply))
            .merge(with: NotificationCenter.default.publisher(for: .earshotInboxDidChange))
            .merge(with: NotificationCenter.default.publisher(for: .earshotPodcastNamesDidChange))
            .receive(on: DispatchQueue.main)) { _ in scheduleLoad() }
        .confirmationDialog("Retry failed downloads?", isPresented: Binding(
            get: { retryRequest != nil },
            set: { if !$0 { retryRequest = nil } }
        ), titleVisibility: .visible) {
            if let keys = retryRequest {
                Button("Retry \(keys.count) downloads") { retryRequest = nil; retry(keys) }
            }
            Button("Cancel", role: .cancel) { retryRequest = nil }
        } message: {
            Text("Retries up to 50 failed episodes across all podcasts. Wi-Fi-only still applies. Any additional failures remain available for another batch.")
        }
    }

    private func scheduleLoad(immediate: Bool = false) {
        loader.schedule(container: context.container, showCompleted: showCompleted, limit: limit,
                        names: PodcastDisplayNames.shared.names, immediate: immediate)
    }

    private func retry(_ keys: [EpisodeLocalKey]) {
        guard !isRetrying else { return }
        isRetrying = true
        Task { @MainActor in
            defer { isRetrying = false }
            do {
                let matches = try LocalStateStore.episodes(matching: keys, in: context)
                let episodes = keys.compactMap { matches[$0] }.filter { $0.downloadStatus == .failed }
                let report = await downloads.downloadAll(episodes)
                Announcer.announce(report.announcement)
            } catch {
                Announcer.announce("Could not retry downloads. Please try again.")
            }
        }
    }
}
