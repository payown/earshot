import Foundation
import SwiftData

struct MediaTransportSnapshot: Codable, Equatable, Sendable {
    enum Trigger: String, Codable, Sendable {
        case fullRefresh = "full-refresh"
        case bulkImport = "bulk-import"
    }

    let recordedAt: Date
    let trigger: Trigger
    let totalEpisodes: Int
    let cleartextHTTPEpisodes: Int
    let secureHTTPSEpisodes: Int

    var otherEpisodes: Int {
        max(0, totalEpisodes - cleartextHTTPEpisodes - secureHTTPSEpisodes)
    }
}

/// Bounded, telemetry-free evidence for removing the ATS media exception.
/// Records aggregate scheme counts only: never a URL, host, podcast, or episode.
struct MediaTransportDiagnosticStore: Sendable {
    static let defaultURL = URL.applicationSupportDirectory
        .appending(path: "media-transport-diagnostics.json")
    static let defaultRecordLimit = 40

    let url: URL
    let recordLimit: Int

    init(
        url: URL = Self.defaultURL,
        recordLimit: Int = Self.defaultRecordLimit
    ) {
        self.url = url
        self.recordLimit = max(1, recordLimit)
    }

    func record(_ snapshot: MediaTransportSnapshot) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var snapshots = (try? load()) ?? []
        snapshots.append(snapshot)
        if snapshots.count > recordLimit {
            snapshots.removeFirst(snapshots.count - recordLimit)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(snapshots).write(to: url, options: .atomic)
    }

    func load() throws -> [MediaTransportSnapshot] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode(
            [MediaTransportSnapshot].self,
            from: Data(contentsOf: url)
        )
    }
}

@ModelActor
actor MediaTransportDiagnostics {
    // Refresh and OPML append to the same bounded file. Serialize the entire
    // read/modify/write sequence, preserving trigger order across containers.
    @MainActor private static var pending: Task<Void, Never>?

    @MainActor
    static func schedule(
        in container: ModelContainer,
        trigger: MediaTransportSnapshot.Trigger,
        at date: Date = Date(),
        store: MediaTransportDiagnosticStore = MediaTransportDiagnosticStore()
    ) {
        let previous = pending
        pending = Task.detached(priority: .utility) {
            await previous?.value
            // Construct here so the fresh context uses a background executor.
            // Sample only committed data. Never retain the caller's context.
            let worker = MediaTransportDiagnostics(modelContainer: container)
            do {
                try await worker.capture(trigger: trigger, at: date, store: store)
            } catch {
                AppLog.networking.error(
                    "Media transport sample failed: \(NetworkDiagnostic.reason(error), privacy: .public) (#709)"
                )
            }
        }
    }

    /// Join outstanding reads before releasing the store for file replacement.
    @MainActor
    static func waitForPendingSamples() async {
        await pending?.value
    }

    private func capture(
        trigger: MediaTransportSnapshot.Trigger,
        at date: Date,
        store: MediaTransportDiagnosticStore
    ) throws {
        assert(!Thread.isMainThread)
        let cleartext = FetchDescriptor<Episode>(
            predicate: #Predicate { $0.audioURL.starts(with: "http://") }
        )
        let secure = FetchDescriptor<Episode>(
            predicate: #Predicate { $0.audioURL.starts(with: "https://") }
        )
        let snapshot = try MediaTransportSnapshot(
            recordedAt: date,
            trigger: trigger,
            totalEpisodes: modelContext.fetchCount(FetchDescriptor<Episode>()),
            cleartextHTTPEpisodes: modelContext.fetchCount(cleartext),
            secureHTTPSEpisodes: modelContext.fetchCount(secure)
        )
        try store.record(snapshot)
        AppLog.networking.notice(
            "Media transport sample trigger=\(trigger.rawValue, privacy: .public) totalEpisodes=\(snapshot.totalEpisodes) cleartextHTTPEpisodes=\(snapshot.cleartextHTTPEpisodes) secureHTTPSEpisodes=\(snapshot.secureHTTPSEpisodes) otherEpisodes=\(snapshot.otherEpisodes) (#709)"
        )
    }
}
