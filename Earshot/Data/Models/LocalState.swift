import Foundation
import SwiftData
import Observation
/// Process-local projection of device-store scalars for refaulted mirrored models.
final class LocalRuntimeState: Observable, @unchecked Sendable {
    static let shared = LocalRuntimeState()
    private let statusChanges = ObservationRegistrar()

    // Only individual Queue rows opt in. Bulk scans of episode.downloadStatus
    // must not subscribe the entire list to every transfer.
    subscript(queueStatus id: PersistentIdentifier) -> DownloadStatus? {
        statusChanges.access(self, keyPath: \.[queueStatus: id])
        return episode(id)?.0
    }

    // Invalidate after unlocking so observers can safely read the new status.
    private func invalidateStatus(_ id: PersistentIdentifier) {
        statusChanges.withMutation(of: self, keyPath: \.[queueStatus: id]) {}
    }

    private let lock = NSLock()
    private var episodes: [String: (DownloadStatus, String?, String?)] = [:]
    private var podcasts: [String: Date?] = [:]
    func episode(_ id: PersistentIdentifier) -> (DownloadStatus, String?, String?)? {
        lock.withLock { episodes[String(describing: id)] }
    }
    func setEpisode(
        _ id: PersistentIdentifier, status: DownloadStatus, path: String?, downloadAttemptID: String?
    ) {
        let changed = lock.withLock {
            let key = String(describing: id)
            let previous = episodes.updateValue((status, path, downloadAttemptID), forKey: key)
            return (previous?.0 ?? .none) != status
        }
        if changed { invalidateStatus(id) }
    }
    /// Publish only after the feed save and never replace a newer live transfer.
    func commitMediaCorrection(_ id: PersistentIdentifier, from previous: String?, to replacement: String) {
        let changed = lock.withLock {
            let key = String(describing: id)
            guard episodes[key] == nil || episodes[key]?.2 == previous else { return false }
            let old = episodes.updateValue((.none, nil, replacement), forKey: key)
            return (old?.0 ?? .none) != .none
        }
        if changed { invalidateStatus(id) }
    }
    func removeEpisode(_ id: PersistentIdentifier) {
        if lock.withLock({ episodes.removeValue(forKey: String(describing: id)) }) != nil { invalidateStatus(id) }
    }
    func refreshedAt(feedURL: String) -> Date? {
        lock.withLock { podcasts[FeedURLIdentity.canonical(feedURL)] ?? nil }
    }
    func setRefreshedAt(_ date: Date?, feedURL: String) {
        lock.withLock { podcasts[FeedURLIdentity.canonical(feedURL)] = date }
    }

    func clear() {
        lock.withLock {
            episodes.removeAll(keepingCapacity: true)
            podcasts.removeAll(keepingCapacity: true)
        }
    }
}

/// Per-device feed refresh bookkeeping without a cross-store relationship.
@Model
final class LocalPodcastState {
    var feedURL: String = ""
    var refreshedAt: Date?

    init(feedURL: String, refreshedAt: Date? = nil) {
        self.feedURL = FeedURLIdentity.canonical(feedURL)
        self.refreshedAt = refreshedAt
    }
}

/// Download state keyed by canonical podcast feed URL plus episode GUID.
@Model
final class LocalEpisodeState {
    var podcastFeedURL: String = ""
    var episodeGUID: String = ""
    var downloadStatusRaw: String = DownloadStatus.none.rawValue
    var downloadPath: String?
    /// The unique owner of the most recent transfer. Retained through terminal
    /// state so a journal replay can be idempotent, cleared when intent is reset.
    var downloadAttemptID: String? = nil
    /// `nil` follows the global setting; a raw `off` explicitly disables boost
    /// for this episode even when the global setting is enabled.
    var volumeBoostRaw: String?

    var downloadStatus: DownloadStatus {
        get { DownloadStatus(rawValue: downloadStatusRaw) ?? .none }
        set { downloadStatusRaw = newValue.rawValue }
    }

    init(
        podcastFeedURL: String,
        episodeGUID: String,
        downloadStatus: DownloadStatus = .none,
        downloadPath: String? = nil,
        volumeBoost: VolumeBoostLevel? = nil,
        downloadAttemptID: String? = nil
    ) {
        self.podcastFeedURL = FeedURLIdentity.canonical(podcastFeedURL)
        self.episodeGUID = episodeGUID
        self.downloadStatusRaw = downloadStatus.rawValue
        self.downloadPath = downloadPath
        self.volumeBoostRaw = volumeBoost?.rawValue
        self.downloadAttemptID = downloadAttemptID
    }

    var volumeBoost: VolumeBoostLevel? {
        get { volumeBoostRaw.flatMap(VolumeBoostLevel.init(rawValue:)) }
        set { volumeBoostRaw = newValue?.rawValue }
    }
}

/// Device-lifecycle and verified-entitlement settings that must never mirror.
@Model
final class LocalAppSetting {
    var key: String = ""
    var value: String = ""

    init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}
