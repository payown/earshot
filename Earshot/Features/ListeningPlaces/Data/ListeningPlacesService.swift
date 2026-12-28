import Foundation
import Observation
import SwiftData
import UIKit

struct ListeningPlaceRecordSignature: Equatable, Sendable {
    let positionMilliseconds: Int
    let durationMilliseconds: Int
    let played: Bool
    let label: String?
}

struct ListeningPlacesPreparedSnapshot: Sendable {
    let records: [ListeningPlaceRecord]
    let signatures: [String: ListeningPlaceRecordSignature]
    let updatedAtByID: [String: Date]
    let data: Data?
    let writtenAt: Date
    let inspectedCount: Int
}

struct ListeningPlacesRestoredSnapshot: Sendable {
    let records: [ListeningPlaceRecord]
    let signatures: [String: ListeningPlaceRecordSignature]
    let updatedAtByID: [String: Date]
    let fileFormat: String
    let fileDevice: String
    let fileApp: String

    /// Metadata is self-reported, but a mismatch proves this is not our file.
    func matchesDeviceFile(deviceID: String) -> Bool {
        fileFormat == ListeningPlacesFormat.identifier
            && fileDevice == deviceID
            && fileApp.hasPrefix("earshot/")
            && Self.marketingVersion(String(fileApp.dropFirst("earshot/".count))) != nil
    }

    /// This classifies self-reported metadata, not file authorship.
    func isOlderEarshotFile(deviceID: String, currentVersion: String) -> Bool {
        guard matchesDeviceFile(deviceID: deviceID),
              let fileVersion = Self.marketingVersion(String(fileApp.dropFirst("earshot/".count))),
              let current = Self.marketingVersion(currentVersion) else { return false }
        return fileVersion.lexicographicallyPrecedes(current)
    }

    private static func marketingVersion(_ value: String) -> [Int]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty,
                  !(part.count > 1 && part.first == "0"),
                  part.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                  let number = Int(part) else { return nil }
            numbers.append(number)
        }
        return numbers
    }
}

/// Builds the complete Listening Places payload on a private SwiftData executor.
/// Only immutable values cross this boundary; `Episode` and `Podcast` remain in
/// the actor's context so a large listening history never occupies the actor
/// VoiceOver and SwiftUI use for interaction.
@ModelActor
actor ListeningPlacesSnapshotLoader {
    nonisolated static func makeBackground(
        modelContainer: ModelContainer
    ) async -> ListeningPlacesSnapshotLoader {
        await Task.detached(priority: .utility) {
            ListeningPlacesSnapshotLoader(modelContainer: modelContainer)
        }.value
    }

    func restore(data: Data) throws -> ListeningPlacesRestoredSnapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard data.count <= ListeningPlacesInboundParser.maximumFileBytes, PlacesJSONKeys.unambiguous(data),
              var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["records"] as? [[String: Any]] else { throw ListeningPlacesFileError.unrecognizedDeviceFile }
        root["records"] = rows.filter { row in
            guard let id = row["id"] as? String else { return true }
            return !id.hasPrefix("sub:") && !id.hasPrefix("folder:")
        }
        let file = try decoder.decode(ListeningPlacesDeviceFile.self, from: JSONSerialization.data(withJSONObject: root))
        var signatures: [String: ListeningPlaceRecordSignature] = [:]
        var updatedAtByID: [String: Date] = [:]
        for record in file.records where record.deleted != true {
            updatedAtByID[record.id] = record.updatedAt
            signatures[record.id] = ListeningPlaceRecordSignature(
                positionMilliseconds: record.positionMilliseconds ?? 0,
                durationMilliseconds: record.durationMilliseconds ?? 0,
                played: record.played ?? false,
                label: record.label
            )
        }
        return ListeningPlacesRestoredSnapshot(
            records: ListeningPlacesFormat.normalizedRecords(file.records),
            signatures: signatures,
            updatedAtByID: updatedAtByID,
            fileFormat: file.format,
            fileDevice: file.device,
            fileApp: file.app
        )
    }

    func prepare(
        pendingZeroSnapshots: [EpisodeUserStateSnapshot],
        includeLabels: Bool,
        previousRecords: [ListeningPlaceRecord],
        previousSignatures: [String: ListeningPlaceRecordSignature],
        previousUpdatedAtByID: [String: Date],
        deviceID: String,
        appVersion: String,
        requirePublicApproval: Bool = false,
        verifyLegacyRecordAttribution: Bool = true,
        now: Date = .now
    ) throws -> ListeningPlacesPreparedSnapshot {
        var signatures = previousSignatures
        var updatedAtByID = previousUpdatedAtByID
        var recordsByID: [String: ListeningPlaceRecord] = [:]
        let journalValues = try ListeningPlacesEventJournal.snapshotRawValues(in: modelContext)
        let excludedPodcastIDs = try excludedPodcasts(requirePublicApproval: requirePublicApproval)
        // Old owned files carry hashed episode IDs without feed provenance.
        // Retain a historical row only when the current catalog positively
        // attributes it to a shareable show. Unknown rows cannot safely be
        // re-exported; removing them rewrites only our file, never the local
        // episode/history store or a peer file. A private match wins over a
        // public match if two local episodes share the same record identity.
        let priorIDs = Set(previousRecords.map(\.id))
        // Preserve attributable historical records until a known local state
        // replaces them. A reset made while sharing was off has unknown event
        // time and must not be fabricated at export time.
        for record in previousRecords where record.deleted != true {
            if record.feed != nil || (!includeLabels && record.label != nil) {
                let updatedAt = record.updatedAt
                let label = includeLabels ? record.label : nil
                let sanitized = ListeningPlaceRecord(
                    id: record.id, kind: record.kind,
                    positionMilliseconds: record.positionMilliseconds,
                    durationMilliseconds: record.durationMilliseconds,
                    played: record.played, updatedAt: updatedAt,
                    label: label, feed: nil, deleted: record.deleted
                )
                recordsByID[record.id] = sanitized
                updatedAtByID[record.id] = updatedAt
                signatures[record.id] = ListeningPlaceRecordSignature(
                    positionMilliseconds: record.positionMilliseconds ?? 0,
                    durationMilliseconds: record.durationMilliseconds ?? 0,
                    played: record.played ?? false, label: label
                )
            } else {
                recordsByID[record.id] = record
            }
        }

        var processedEpisodeIDs = Set<PersistentIdentifier>()
        var inspectedCount = 0
        var offset = 0
        let batchSize = 256
        while true {
            try Task.checkCancellation()
            var descriptor = FetchDescriptor<Episode>(
                predicate: #Predicate { $0.positionSeconds > 0 || $0.playedAt != nil }
            )
            descriptor.fetchOffset = offset
            descriptor.fetchLimit = batchSize
            let batch = try modelContext.fetch(descriptor)
            guard !batch.isEmpty else { break }
            inspectedCount += batch.count
            for episode in batch {
                try Task.checkCancellation()
                processedEpisodeIDs.insert(episode.persistentModelID)
                guard let podcast = episode.podcast,
                      !excludedPodcastIDs.contains(podcast.persistentModelID) else { continue }
                addRecord(
                    for: episode,
                    deviceID: deviceID,
                    journalValues: journalValues,
                    includeLabels: includeLabels,
                    now: now,
                    signatures: &signatures,
                    updatedAtByID: &updatedAtByID,
                    recordsByID: &recordsByID
                )
            }
            if batch.count < batchSize { break }
            offset += batch.count
        }

        for snapshot in pendingZeroSnapshots {
            try Task.checkCancellation()
            let guid = snapshot.guid
            let matches = try modelContext.fetch(FetchDescriptor<Episode>(
                predicate: #Predicate { $0.guid == guid }
            ))
            guard let episode = matches.first(where: {
                $0.podcast.map { FeedURLIdentity.canonical($0.feedURL) } == snapshot.feedURL
            }), processedEpisodeIDs.insert(episode.persistentModelID).inserted,
                  let podcast = episode.podcast,
                  !excludedPodcastIDs.contains(podcast.persistentModelID) else { continue }
            inspectedCount += 1
            addRecord(
                for: episode,
                deviceID: deviceID,
                journalValues: journalValues,
                includeLabels: includeLabels,
                now: now,
                signatures: &signatures,
                updatedAtByID: &updatedAtByID,
                recordsByID: &recordsByID
            )
        }

        // Check the union once, before capping or encoding. A GUID can be
        // shared by public and device-only episodes. Checking prior IDs alone
        // lets a newly generated collision reappear on every other export.
        if !priorIDs.isEmpty || !recordsByID.isEmpty {
            let candidates = priorIDs.union(recordsByID.keys)
            let shareable = try attributableRecordIDs(
                matching: candidates, excludedPodcastIDs: excludedPodcastIDs, journal: journalValues
            )
            for id in candidates.subtracting(shareable) {
                recordsByID.removeValue(forKey: id)
                signatures.removeValue(forKey: id)
                updatedAtByID.removeValue(forKey: id)
            }
        }
        let records = ListeningPlacesFormat.normalizedRecords(Array(recordsByID.values))
        // A restored file has second precision, even when the original
        // journal event contained fractions. Compare what the encoder emits.
        let same = records.elementsEqual(previousRecords) { a, b in
            a.id == b.id && a.kind == b.kind && a.played == b.played && a.deleted == b.deleted
                && a.positionMilliseconds == b.positionMilliseconds && a.durationMilliseconds == b.durationMilliseconds
                && a.label == b.label && a.feed == b.feed
                && floor(a.updatedAt.timeIntervalSince1970) == floor(b.updatedAt.timeIntervalSince1970)
        }
        let data = same ? nil : try ListeningPlacesFormat.encodedDeviceFile(
            deviceID: deviceID,
            appVersion: appVersion,
            writtenAt: now,
            records: records
        )
        return ListeningPlacesPreparedSnapshot(
            records: records,
            signatures: signatures,
            updatedAtByID: updatedAtByID,
            data: data,
            writtenAt: now,
            inspectedCount: inspectedCount
        )
    }

    private func excludedPodcasts(requirePublicApproval: Bool) throws -> Set<PersistentIdentifier> {
        let podcasts = try modelContext.fetch(FetchDescriptor<Podcast>())
        let deviceOnlyKeys = try ListeningPlacesFeedPrivacy.deviceOnlyKeys(in: modelContext)
        let approved = requirePublicApproval
            ? try ListeningPlacesPublicFeedApproval.approvedKeys(in: modelContext) : nil
        var excluded = Set<PersistentIdentifier>()
        for podcast in podcasts {
            try Task.checkCancellation()
            let approvedForStaging = approved?.contains(
                ListeningPlacesPublicFeedApproval.key(podcast.feedURL)
            ) ?? true
            if !ListeningPlacesFeedPrivacy.mayShare(
                feedURL: podcast.feedURL, deviceOnlyKeys: deviceOnlyKeys
            ) || !approvedForStaging {
                excluded.insert(podcast.persistentModelID)
            }
        }
        return excluded
    }

    private func attributableRecordIDs(
        matching candidateIDs: Set<String>, excludedPodcastIDs: Set<PersistentIdentifier>, journal: [String: String]
    ) throws -> Set<String> {
        guard !candidateIDs.isEmpty else { return [] }
        var shareable = Set<String>()
        var privateMatches = Set<String>()
        var offset = 0
        while true {
            try Task.checkCancellation()
            var descriptor = FetchDescriptor<Episode>()
            descriptor.fetchOffset = offset
            descriptor.fetchLimit = 256
            let episodes = try modelContext.fetch(descriptor)
            guard !episodes.isEmpty else { break }
            for episode in episodes {
                try Task.checkCancellation()
                let id = ListeningPlacesFormat.episodeID(
                    guid: episode.guid, enclosureURL: episode.audioURL
                )
                guard candidateIDs.contains(id), let podcast = episode.podcast else { continue }
                if excludedPodcastIDs.contains(podcast.persistentModelID) {
                    privateMatches.insert(id)
                } else if case .event(let event) = ListeningPlacesEventJournal.read(
                    for: episode, snapshotRawValues: journal
                ), event.isReset {
                    // Zero-valued rows are outside the active playback fetch.
                    // A peer removal also retires the former owned place.
                    privateMatches.insert(id)
                } else if !shareable.insert(id).inserted {
                    privateMatches.insert(id)
                }
            }
            if episodes.count < 256 { break }
            offset += episodes.count
        }
        return shareable.subtracting(privateMatches)
    }

    private func excludedEpisodeRecordIDs(
        podcastIDs: Set<PersistentIdentifier>, matching priorIDs: Set<String>
    ) throws -> Set<String> {
        guard !priorIDs.isEmpty, !podcastIDs.isEmpty else { return [] }
        var excluded = Set<String>()
        for podcastID in podcastIDs {
            var offset = 0
            while true {
                try Task.checkCancellation()
                var descriptor = FetchDescriptor<Episode>(predicate: #Predicate {
                    $0.podcast?.persistentModelID == podcastID
                })
                descriptor.fetchOffset = offset
                descriptor.fetchLimit = 256
                let episodes = try modelContext.fetch(descriptor)
                for episode in episodes {
                    let id = ListeningPlacesFormat.episodeID(
                        guid: episode.guid, enclosureURL: episode.audioURL
                    )
                    if priorIDs.contains(id) { excluded.insert(id) }
                }
                if episodes.count < 256 { break }
                offset += episodes.count
            }
            if excluded.count == priorIDs.count { break }
        }
        return excluded
    }

    private func addRecord(
        for episode: Episode,
        deviceID: String,
        journalValues: [String: String],
        includeLabels: Bool,
        now: Date,
        signatures: inout [String: ListeningPlaceRecordSignature],
        updatedAtByID: inout [String: Date],
        recordsByID: inout [String: ListeningPlaceRecord]
    ) {
        let id = ListeningPlacesFormat.episodeID(
            guid: episode.guid,
            enclosureURL: episode.audioURL
        )
        guard !id.isEmpty else { return }
        let readableLabel = includeLabels
            ? [episode.podcast?.title, episode.title]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: ": ")
            : ""
        let label = includeLabels && !readableLabel.isEmpty ? readableLabel : nil
        let candidate = ListeningPlaceRecordSignature(
            positionMilliseconds: ListeningPlacesFormat.milliseconds(episode.positionSeconds),
            durationMilliseconds: ListeningPlacesFormat.milliseconds(episode.durationSeconds),
            played: episode.isPlayed,
            label: label
        )
        let updatedAt: Date
        switch ListeningPlacesEventJournal.read(
            for: episode, snapshotRawValues: journalValues
        ) {
        case .event(let event):
            // A peer-imported place is never republished as a new local
            // event. An existing owned row stays intact for older clients;
            // the peer's own file already carries the newer fact.
            guard event.sourceDeviceID == deviceID else { return }
            // An older one-way file may have been stamped later than this
            // durable event. Do not invent a still-later clock or replace
            // that legacy row with an event that cannot outrank it safely.
            if let previous = recordsByID[id], previous.updatedAt > event.updatedAt {
                return
            }
            updatedAt = event.updatedAt
        case .knownNoEvent:
            return
        case .unknownLegacy:
            // The playback age is unknown. Preserve any existing owned record
            // above, but do not promote this local value into a fresh event.
            return
        }
        signatures[id] = candidate
        updatedAtByID[id] = updatedAt
        recordsByID[id] = .episode(
            guid: episode.guid,
            enclosureURL: episode.audioURL,
            positionSeconds: episode.positionSeconds,
            durationSeconds: episode.durationSeconds,
            played: episode.isPlayed,
            updatedAt: updatedAt,
            label: label
        )
    }

#if DEBUG
    func isExecutingOnMainThreadForTesting() -> Bool { Thread.isMainThread }
#endif
}

@MainActor
@Observable
final class ListeningPlacesService {
    private struct OlderFileObservation {
        let bookmark: Data
        let deviceID: String
        let bindingID: UUID
        let contents: Data
        var announcedFailure = false
    }
    private struct ConfirmationCandidate: Sendable {
        let generation: Int
        let bookmark: Data
        let deviceID: String
        let bindingID: UUID
        let contents: Data
    }
    private static let maximumConfirmationBytes = 1_048_576
    enum Status: Equatable {
        case notConfigured
        case off
        case ready
        case writing
        case lastWritten(Date)
        case failed(String)
    }

    private(set) var library = PlacesOptions()
    private(set) var review = [PlacesReview]()
    private(set) var preview = [PlacesRow]()
    private(set) var hasLibraryPreview = false
    private(set) var libraryStatus = "Subscription exchange is off."
    private(set) var syncingLibrary = false
    private var publishing: Bool { enabled || sharingLibrary || withdrawing }
    private var sharingLibrary: Bool { library.enabled && library.reviewed }
    private(set) var withdrawing = false
    // Increment only when the guarded writer (or a verified, unchanged
    // snapshot) confirms a file without the withdrawn library tier.
    @ObservationIgnored private var completedWithdrawals = 0
    private static let withdrawalKey = PlacesLedger.key + "_withdraw"
    @ObservationIgnored private var libraryObservers = [NSObjectProtocol]()
    @ObservationIgnored private var policyGeneration = UUID()
    @ObservationIgnored var entitled: @MainActor () -> Bool = { false }
    private static let digestKey = PlacesLedger.key + "_digest"
    nonisolated fileprivate static let statusKey = PlacesLedger.key + "_status"
    private(set) var enabled = false
    private(set) var includeLabels = false
    private(set) var folderName: String?
    private(set) var status: Status = .notConfigured
    private(set) var receivePlaybackEnabled = false
    private(set) var isReceivingPlayback = false
    private(set) var receivePlaybackStatus = "Receiving is off."

    @ObservationIgnored private let transport: ListeningPlacesFileTransport
    @ObservationIgnored private let readOtherDeviceFiles:
        @Sendable (Data, String) async throws -> ListeningPlacesOtherDeviceRead
    @ObservationIgnored private let prepareFolder: @Sendable (Data) async throws -> Void
    @ObservationIgnored private let readObservedDeviceFile: @Sendable (Data, String) async throws -> Data?
    @ObservationIgnored private let writeDeviceFile: @Sendable (Data, String, Data) async throws -> Void
    @ObservationIgnored private let replaceDeviceFile: (@Sendable (Data, String, Data?, Data) async throws -> Void)?
    @ObservationIgnored private let removeDeviceFile: @Sendable (Data, String) async throws -> Void
    @ObservationIgnored private let removeObservedDeviceFile: (@Sendable (Data, String, Data?) async throws -> Void)?
    @ObservationIgnored private let canAnnounce: @MainActor () -> Bool
    @ObservationIgnored private let announceOlderFileFailure: @MainActor (String) -> Void
    @ObservationIgnored private let confirmOlderFile: @Sendable (Data, String, Data) async throws -> Bool
    @ObservationIgnored private let refersToSameFolder: @Sendable (Data, Data) async throws -> Bool
    @ObservationIgnored private var bindingID = UUID()
    @ObservationIgnored private var olderFileObservation: OlderFileObservation?
    // Keep the slot until the provider really returns, including across rebinds.
    @ObservationIgnored private var olderConfirmationInFlight: UUID?
    @ObservationIgnored private var pendingOlderFileConfirmation: ConfirmationCandidate?
    @ObservationIgnored private var inFlightFileWrite: Task<Void, Error>?
    @ObservationIgnored private var inFlightFileWriteID: UUID?
    @ObservationIgnored private var diskMayDifferFromKnownSnapshot = false
    @ObservationIgnored private var removingDeviceFile = false
    @ObservationIgnored private var hasVerifiedPriorRecordAttribution = false
    @ObservationIgnored private var cachedPeers = [(deviceID: String, file: ListeningPlacesInboundFile)]()
    @ObservationIgnored private var receiveConsentGeneration = 0 {
        didSet { cachedPeers.removeAll() }
    }
    @ObservationIgnored private var receiveOperationID: UUID?
    // A switch-off is not acknowledged until the already-started owned-file
    // replacement returns. No new snapshot may start while this is true.
    @ObservationIgnored private var sharingStopPending = false
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var store: AppSettingsStore?
    @ObservationIgnored private var bookmarkData: Data?
    @ObservationIgnored private var deviceID = ""
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var signatures: [String: ListeningPlaceRecordSignature] = [:]
    @ObservationIgnored private var updatedAtByID: [String: Date] = [:]
    @ObservationIgnored private var lastWrittenRecords: [ListeningPlaceRecord]?
    @ObservationIgnored private var pendingWriteTask: Task<Void, Never>?
    @ObservationIgnored private var pendingZeroSnapshots: [String: EpisodeUserStateSnapshot] = [:]
    @ObservationIgnored private var writeGeneration = 0
    @ObservationIgnored private var hasRestoredExisting = false
    @ObservationIgnored private var observedDeviceFile: Data?
    @ObservationIgnored private var hasObservedDeviceFile = false
    @ObservationIgnored private var announcedDeviceFileConflict = false

    init(
        removeDeviceFile: (@Sendable (Data, String) async throws -> Void)? = nil,
        removeObservedDeviceFile: (@Sendable (Data, String, Data?) async throws -> Void)? = nil,
        writeDeviceFile: (@Sendable (Data, String, Data) async throws -> Void)? = nil,
        replaceObservedDeviceFile: (@Sendable (Data, String, Data?, Data) async throws -> Void)? = nil,
        readObservedDeviceFile: (@Sendable (Data, String) async throws -> Data?)? = nil,
        readOtherDeviceFiles: (@Sendable (Data, String) async throws -> ListeningPlacesOtherDeviceRead)? = nil,
        canAnnounce: (@MainActor () -> Bool)? = nil,
        announceOlderFileFailure: (@MainActor (String) -> Void)? = nil,
        confirmOlderFile: (@Sendable (Data, String, Data) async throws -> Bool)? = nil,
        refersToSameFolder: (@Sendable (Data, Data) async throws -> Bool)? = nil,
        prepareFolder: (@Sendable (Data) async throws -> Void)? = nil
    ) {
        let transport = ListeningPlacesFileTransport()
        let confirmationTransport = ListeningPlacesFileTransport()
        self.transport = transport
        self.readOtherDeviceFiles = readOtherDeviceFiles ?? { bookmark, deviceID in
            try await transport.readOtherDeviceFiles(
                bookmarkData: bookmark, excludingDeviceID: deviceID
            )
        }
        self.prepareFolder = prepareFolder ?? { bookmark in
            try await transport.prepareFolder(bookmarkData: bookmark)
        }
        self.readObservedDeviceFile = readObservedDeviceFile ?? { bookmark, deviceID in
            try await transport.readDeviceFile(bookmarkData: bookmark, deviceID: deviceID)
        }
        self.canAnnounce = canAnnounce ?? { UIApplication.shared.applicationState == .active && UIAccessibility.isVoiceOverRunning }
        self.announceOlderFileFailure = announceOlderFileFailure ?? { Announcer.announce($0) }
        self.confirmOlderFile = confirmOlderFile ?? { bookmark, deviceID, contents in
            try await confirmationTransport.confirmsDeviceFile(bookmarkData: bookmark, deviceID: deviceID, expected: contents)
        }
        self.refersToSameFolder = refersToSameFolder ?? { first, second in
            try await transport.refersToSameFolder(first, as: second)
        }
        self.removeDeviceFile = removeDeviceFile ?? { bookmark, deviceID in
            try await transport.removeDeviceFile(bookmarkData: bookmark, deviceID: deviceID)
        }
        if let removeObservedDeviceFile {
            self.removeObservedDeviceFile = removeObservedDeviceFile
        } else if removeDeviceFile == nil {
            self.removeObservedDeviceFile = { bookmark, deviceID, expected in
                try await transport.removeDeviceFileIfUnchanged(bookmarkData: bookmark, deviceID: deviceID, expected: expected)
            }
        } else {
            self.removeObservedDeviceFile = nil
        }
        self.writeDeviceFile = writeDeviceFile ?? { bookmark, deviceID, data in
            try await transport.writeDeviceFile(bookmarkData: bookmark, deviceID: deviceID, data: data)
        }
        if let replaceObservedDeviceFile {
            self.replaceDeviceFile = replaceObservedDeviceFile
        } else if writeDeviceFile == nil {
            self.replaceDeviceFile = { bookmark, deviceID, expected, data in
                try await transport.replaceDeviceFile(bookmarkData: bookmark, deviceID: deviceID, expected: expected, with: data)
            }
        } else {
            self.replaceDeviceFile = nil
        }
    }

    func configure(context: ModelContext) {
        guard self.context == nil else { return }
        bindingID = UUID()
        olderFileObservation = nil
        pendingOlderFileConfirmation = nil
        self.context = context
        library = (try? PlacesLedger.load(PlacesOptions.self, key: PlacesLedger.config, in: context)) ?? PlacesOptions()
        libraryStatus = LocalAppSettingIdentity.value(for: Self.statusKey, in: context) ?? "Choose Sync Now to check for changes."
        withdrawing = LocalAppSettingIdentity.value(for: Self.withdrawalKey, in: context) == "1"
        for name in [Notification.Name.earshotFoldersDidChange, .earshotSubscriptionsDidChange] {
            libraryObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if self?.sharingLibrary == true { self?.scheduleWrite() }
                }
            })
        }
        receiveConsentGeneration += 1
        receiveOperationID = nil
        receivePlaybackEnabled = ListeningPlacesPlaybackReceiveConsent.isEnabled(in: context)
        receivePlaybackStatus = receivePlaybackEnabled
            ? "Ready to read playback places when you choose Sync Playback Now."
            : "Receiving is off."
        sharingStopPending = false
        hasVerifiedPriorRecordAttribution = false
        let store = AppSettingsStore(context: context)
        self.store = store
        enabled = store.bool(SettingsKey.listeningPlacesEnabled, default: false)
        includeLabels = store.bool(SettingsKey.listeningPlacesIncludeLabels, default: false)
        if let savedFolderName = store.rawValue(SettingsKey.listeningPlacesFolderName),
           !savedFolderName.isEmpty {
            folderName = savedFolderName
        }
        if let encodedBookmark = store.rawValue(SettingsKey.listeningPlacesBookmark),
           !encodedBookmark.isEmpty,
           let decodedBookmark = Data(base64Encoded: encodedBookmark),
           !decodedBookmark.isEmpty {
            bookmarkData = decodedBookmark
        }
        let savedDeviceID = store.rawValue(SettingsKey.listeningPlacesDeviceID) ?? ""
        deviceID = Self.isValidDeviceID(savedDeviceID) ? savedDeviceID : Self.makeDeviceID()
        store.setRawValue(deviceID, for: SettingsKey.listeningPlacesDeviceID)
        status = bookmarkData == nil ? .notConfigured : (enabled ? .ready : .off)

        observer = NotificationCenter.default.addObserver(
            forName: .earshotEpisodeUserStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let snapshots = notification.object as? [EpisodeUserStateSnapshot] else { return }
            MainActor.assumeIsolated {
                guard let self, self.enabled else { return }
                for snapshot in snapshots where snapshot.positionSeconds == 0 && !snapshot.isPlayed {
                    self.pendingZeroSnapshots[Self.snapshotKey(snapshot)] = snapshot
                }
                self.scheduleWrite()
            }
        }

        if enabled && !sharingLibrary, bookmarkData != nil {
            Task { @MainActor [weak self] in await self?.restoreExistingAndWrite() }
        }
    }

    func releasePersistence() {
        libraryObservers.forEach(NotificationCenter.default.removeObserver)
        libraryObservers = []
        library = PlacesOptions()
        policyGeneration = UUID()
        review = []
        preview = []
        hasLibraryPreview = false
        withdrawing = false
        receiveConsentGeneration += 1
        bindingID = UUID()
        olderFileObservation = nil
        pendingOlderFileConfirmation = nil
        writeGeneration += 1
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        context = nil
        store = nil
        signatures = [:]
        updatedAtByID = [:]
        lastWrittenRecords = nil
        hasRestoredExisting = false
        observedDeviceFile = nil
        hasObservedDeviceFile = false
        announcedDeviceFileConflict = false
        pendingWriteTask?.cancel()
        pendingWriteTask = nil
        pendingZeroSnapshots = [:]
        sharingStopPending = false
        hasVerifiedPriorRecordAttribution = false
        status = .notConfigured
        receivePlaybackEnabled = false
        isReceivingPlayback = false
        receiveOperationID = nil
        receivePlaybackStatus = "Receiving is off."
    }

    func chooseFolder(_ url: URL, enableSharing: Bool = true) async {
        pendingOlderFileConfirmation = nil
        if sharingStopPending {
            await waitForInFlightFileWrites()
            if sharingStopPending {
                enabled = false
                sharingStopPending = false
                store?.setBool(false, for: SettingsKey.listeningPlacesEnabled)
                status = .off
            }
        }
        writeGeneration += 1
        let generation = writeGeneration
        let accessed = url.startAccessingSecurityScopedResource()
        if !accessed {
            AppLog.data.warning("Listening Places selected folder did not start security-scoped access")
        }
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        do {
            // macOS gives the iOS app a scoped picker URL. A minimal bookmark
            // cannot preserve that scope and fails before folder preparation.
            let bookmark = try url.bookmarkData(
                options: Self.bookmarkOptions(isIOSAppOnMac: ProcessInfo.processInfo.isiOSAppOnMac),
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            try await prepareFolder(bookmark)
            let sameFolder: Bool
            if let previous = bookmarkData, let context,
               try PlacesLedger.load(PlacesLedger.self, key: PlacesLedger.key, in: ModelContext(context.container)) != nil {
                sameFolder = (try? await refersToSameFolder(previous, bookmark)) == true
            } else {
                sameFolder = false
            }
            guard generation == writeGeneration else { return }
            receiveConsentGeneration += 1
            if let context {
                try ListeningPlacesPlaybackReceiveConsent.setEnabled(false, in: context)
                try resetLibrary(in: context, keepLedger: sameFolder)
            }
            bindingID = UUID()
            olderFileObservation = nil
            pendingOlderFileConfirmation = nil
            bookmarkData = bookmark
            folderName = url.lastPathComponent
            sharingStopPending = false
            // The normal Settings screen chooses a folder before asking for
            // sharing consent. Existing programmatic callers retain their
            // established enable-on-selection behavior.
            enabled = enableSharing
            store?.setRawValue(bookmark.base64EncodedString(), for: SettingsKey.listeningPlacesBookmark)
            store?.setRawValue(url.lastPathComponent, for: SettingsKey.listeningPlacesFolderName)
            store?.setBool(enableSharing, for: SettingsKey.listeningPlacesEnabled)
            receivePlaybackEnabled = false
            receiveOperationID = nil
            isReceivingPlayback = false
            receivePlaybackStatus = "Receiving is off."
            signatures = [:]
            updatedAtByID = [:]
            lastWrittenRecords = nil
            hasRestoredExisting = false
            observedDeviceFile = nil
            hasObservedDeviceFile = false
            announcedDeviceFileConflict = false
            pendingZeroSnapshots = [:]
            hasVerifiedPriorRecordAttribution = false
            if enableSharing {
                await restoreExistingAndWrite()
            } else {
                status = .off
            }
        } catch {
            if generation == writeGeneration { fail(error) }
        }
    }

    static func bookmarkOptions(isIOSAppOnMac: Bool) -> URL.BookmarkCreationOptions {
        isIOSAppOnMac ? [] : .minimalBookmark
    }

    func setEnabled(_ value: Bool) async {
        pendingOlderFileConfirmation = nil
        guard bookmarkData != nil else {
            enabled = false
            sharingStopPending = false
            olderFileObservation = nil
            status = .notConfigured
            return
        }
        // Both directions supersede a pending snapshot. Keep the visible switch
        // on while a prior coordinated write is still in flight; its completion
        // linearizes before turning sharing off. This await does not block UI.
        writeGeneration += 1
        let generation = writeGeneration
        if !value {
            sharingStopPending = true
            pendingWriteTask?.cancel()
            pendingWriteTask = nil
            // Persist the stop intent before waiting on a slow provider. A
            // relaunch must not resume sharing if the app exits mid-wait.
            do {
                guard let context else {
                    enabled = false
                    sharingStopPending = false
                    status = .notConfigured
                    return
                }
                try LocalAppSettingIdentity.setValue(
                    "false", for: SettingsKey.listeningPlacesEnabled, in: context
                )
                try context.save()
            } catch {
                fail(error)
                return // Fail closed: pending remains true and blocks writes.
            }
            await waitForInFlightFileWrites()
            guard generation == writeGeneration, sharingStopPending else { return }
            enabled = false
            sharingStopPending = false
            status = .off
            if sharingLibrary { await writeSnapshot() }
            return
        }
        sharingStopPending = false
        enabled = true
        store?.setBool(value, for: SettingsKey.listeningPlacesEnabled)
        status = .ready
        await writeSnapshot()
    }

    func setReceivePlaybackEnabled(_ value: Bool) {
        receiveConsentGeneration += 1
        guard let context, bookmarkData != nil else {
            receivePlaybackEnabled = false
            receivePlaybackStatus = "Choose a folder before receiving playback places."
            return
        }
        do {
            try ListeningPlacesPlaybackReceiveConsent.setEnabled(value, in: context)
            receivePlaybackEnabled = value
            receivePlaybackStatus = value
                ? "Ready to read playback places when you choose Sync Playback Now."
                : "Receiving is off."
        } catch {
            receivePlaybackStatus = "Could not save the receiving choice. Try again."
        }
    }

    func syncPlaybackNow(
        loadedEpisodeID: @MainActor () -> PersistentIdentifier?
    ) async {
        guard !isReceivingPlayback, receivePlaybackEnabled,
              let context, let bookmarkData else { return }
        let operationID = UUID()
        receiveOperationID = operationID
        isReceivingPlayback = true
        receivePlaybackStatus = "Reading playback places."
        let capturedBinding = bindingID
        let capturedDeviceID = deviceID
        let capturedConsentGeneration = receiveConsentGeneration
        defer {
            if receiveOperationID == operationID {
                receiveOperationID = nil
                isReceivingPlayback = false
            }
        }
        do {
            let peerRead = try await readOtherDeviceFiles(bookmarkData, capturedDeviceID)
            guard bindingID == capturedBinding,
                  receiveConsentGeneration == capturedConsentGeneration,
                  self.bookmarkData == bookmarkData,
                  self.context === context,
                  receivePlaybackEnabled,
                  ListeningPlacesPlaybackReceiveConsent.isEnabled(in: context)
            else {
                return
            }
            if peerRead.files.isEmpty && peerRead.skipped.contains(where: { $0.reason == .unavailable }) {
                cachedPeers = []
                receivePlaybackStatus = "Could not read playback places. Check the folder in Files, download unavailable files and try again."
                return
            }
            let files = peerRead.files.map { file in
                (deviceID: String(file.fileName.dropLast(5)), data: file.data)
            }
            let parsed = await Task.detached(priority: .utility) {
                ListeningPlacesPlaybackReceiver.parsePeerFiles(
                    files, ownDeviceID: capturedDeviceID, now: .now
                )
            }.value
            let recordIDs = Set(parsed.flatMap { $0.file.entries.map(\.record.id) })
            let matcher = await ListeningPlacesCatalogMatcher.makeBackground(
                modelContainer: context.container
            )
            let matchingGUIDs = try await matcher.matchingGUIDs(for: recordIDs)
            guard !Task.isCancelled,
                  bindingID == capturedBinding,
                  receiveConsentGeneration == capturedConsentGeneration,
                  self.bookmarkData == bookmarkData,
                  self.context === context,
                  receivePlaybackEnabled,
                  ListeningPlacesPlaybackReceiveConsent.isEnabled(in: context)
            else { return }
            let result = try ListeningPlacesPlaybackReceiver.applyParsed(
                parsed, in: context, ownDeviceID: capturedDeviceID,
                loadedEpisodeID: loadedEpisodeID,
                matchingGUIDs: matchingGUIDs
            )
            cachedPeers = result.deferredLoaded > 0 ? parsed : []
            let skipped = peerRead.skipped.count + files.count - parsed.count
            receivePlaybackStatus = "Read \(parsed.count) available device files. "
                + "Skipped \(skipped) unavailable, invalid, stale or unsupported files. "
                + "Applied \(result.applied) places; \(result.deferredLoaded) wait while loaded; "
                + "\(result.deferred) could not be applied. "
                + (result.disagreements > 0 ? "\(result.disagreements) places differed by at least five minutes. Kept the newer positions. " : "")
                + "Your folder provider may need time to download newer files."
            if result.retiredPlaces > 0 && enabled { await writeNow() }
        } catch {
            if bindingID == capturedBinding,
               receiveConsentGeneration == capturedConsentGeneration,
               self.context === context,
               receivePlaybackEnabled {
                receivePlaybackStatus = "Could not read playback places. Check the selected folder and try again."
            }
        }
    }

    /// Retry a deferred place from the last consented read. Auto-advance
    /// must never initiate a provider read or wait for a download.
    func syncUpcomingQueueEpisode(
        _ episode: Episode,
        stillUpcoming: @MainActor () -> Bool,
        loadedEpisodeID: @MainActor () -> PersistentIdentifier?
    ) async {
        guard receivePlaybackEnabled, !cachedPeers.isEmpty, let context, bookmarkData != nil,
              !context.hasChanges, !episode.isDeleted, episode.modelContext === context,
              loadedEpisodeID() != episode.persistentModelID, stillUpcoming(), !Task.isCancelled else { return }
        let cutoff = Date.now.addingTimeInterval(-180 * 86400)
        let eligible = cachedPeers.filter { $0.file.writtenAt >= cutoff }
        _ = try? ListeningPlacesPlaybackReceiver.applyParsed(
            eligible, in: context, ownDeviceID: deviceID, loadedEpisodeID: loadedEpisodeID,
            targetEpisode: episode
        )
    }

    func setIncludeLabels(_ value: Bool) async {
        pendingOlderFileConfirmation = nil
        if sharingStopPending {
            includeLabels = value
            store?.setBool(value, for: SettingsKey.listeningPlacesIncludeLabels)
            return
        }
        writeGeneration += 1
        includeLabels = value
        store?.setBool(value, for: SettingsKey.listeningPlacesIncludeLabels)
        if enabled { await writeSnapshot() }
    }

    func writeNow() async {
        pendingWriteTask?.cancel()
        pendingWriteTask = nil
        let generation = policyGeneration
        let previous = completedWithdrawals
        await writeSnapshot()
        guard generation == policyGeneration, withdrawing, let context,
              completedWithdrawals != previous else { return }
        switch status {
        case .ready, .lastWritten:
            do {
                let local = ModelContext(context.container)
                let message = library.enabled
                    ? "Previous subscription details withdrawn. Choose Sync Now to review sharing."
                    : "Subscription exchange is off."
                try LocalAppSettingIdentity.setValue("0", for: Self.withdrawalKey, in: local)
                try LocalAppSettingIdentity.setValue(message, for: Self.statusKey, in: local)
                try local.save()
                withdrawing = false
                libraryStatus = message
            } catch { libraryStatus = "Retry Write Now to confirm removal." }
        default: break
        }
    }

    func stopSharingAndRemoveDeviceFile() async {
        guard let bookmarkData, !removingDeviceFile else { return }
        guard let configuredContext = context else { return }
        guard !configuredContext.hasChanges else {
            fail(ListeningPlacesPlaybackReceiveConsent.ConsentError.unsavedChanges)
            return
        }
        // Revoke receiving before waiting on the folder provider. A failure
        // to save consent must not occur after its owned file was removed.
        receiveConsentGeneration += 1
        do {
            if receivePlaybackEnabled
                || ListeningPlacesPlaybackReceiveConsent.isEnabled(in: configuredContext) {
                try ListeningPlacesPlaybackReceiveConsent.setEnabled(false, in: configuredContext)
            }
            try resetLibrary(in: configuredContext)
            receivePlaybackEnabled = false
            receivePlaybackStatus = "Receiving is off."
        } catch {
            fail(error)
            return
        }
        pendingOlderFileConfirmation = nil
        removingDeviceFile = true
        var retryCurrentSnapshotAfterRemoval = false
        defer {
            removingDeviceFile = false
            if retryCurrentSnapshotAfterRemoval {
                Task { @MainActor [weak self] in await self?.writeSnapshot() }
            }
        }
        writeGeneration += 1
        let generation = writeGeneration
        let capturedDeviceID = deviceID
        let capturedBindingID = bindingID
        do {
            pendingWriteTask?.cancel()
            pendingWriteTask = nil
            await waitForInFlightFileWrites()
            guard generation == writeGeneration,
                  self.bookmarkData == bookmarkData,
                  deviceID == capturedDeviceID,
                  bindingID == capturedBindingID,
                  let context else {
                Task { @MainActor [weak self] in await self?.writeSnapshot() }
                return
            }
            if !hasObservedDeviceFile {
                let reader = readObservedDeviceFile
                let observed = try await reader(bookmarkData, capturedDeviceID)
                guard generation == writeGeneration,
                      self.bookmarkData == bookmarkData,
                      deviceID == capturedDeviceID,
                      bindingID == capturedBindingID,
                      self.context === context else {
                    retryCurrentSnapshotAfterRemoval = enabled
                    return
                }
                if let observed {
                    let loader = await ListeningPlacesSnapshotLoader.makeBackground(modelContainer: context.container)
                    try verifyDigest(observed, context: context)
                    let restored = try? await loader.restore(data: observed)
                    guard generation == writeGeneration,
                          self.bookmarkData == bookmarkData,
                          deviceID == capturedDeviceID,
                          bindingID == capturedBindingID,
                          self.context === context else {
                        retryCurrentSnapshotAfterRemoval = enabled
                        return
                    }
                    guard let restored, restored.matchesDeviceFile(deviceID: capturedDeviceID) else {
                        throw ListeningPlacesFileError.unrecognizedDeviceFile
                    }
                }
                observedDeviceFile = observed
                hasObservedDeviceFile = true
            }
            if let removeObservedDeviceFile {
                try await removeObservedDeviceFile(bookmarkData, capturedDeviceID, observedDeviceFile)
            } else {
                try await removeDeviceFile(bookmarkData, capturedDeviceID)
            }
            let currentBookmark = self.bookmarkData
            let comparisonBindingID = bindingID
            let comparisonDeviceID = deviceID
            let samePhysicalFolder: Bool
            if currentBookmark == bookmarkData {
                samePhysicalFolder = true
            } else if let currentBookmark {
                samePhysicalFolder = (try? await refersToSameFolder(bookmarkData, currentBookmark)) ?? false
            } else {
                samePhysicalFolder = false
            }
            // Identity resolution suspends this MainActor method. A folder
            // switch during that await must not let the old removal rebase the
            // newly selected folder's baseline.
            let comparisonStillOwnsSelection = self.bookmarkData == currentBookmark
                && bindingID == comparisonBindingID
                && deviceID == comparisonDeviceID
            let removalStillOwnsFolder = samePhysicalFolder
                && comparisonStillOwnsSelection
                && comparisonDeviceID == capturedDeviceID
            if removalStillOwnsFolder {
                // A binding can be renewed with a different bookmark (such as
                // a symlink alias) while removal is suspended. Rebase only if
                // both bookmarks resolve to the same physical folder/device.
                observedDeviceFile = nil
                hasObservedDeviceFile = true
                diskMayDifferFromKnownSnapshot = true
            }
            guard generation == writeGeneration,
                  self.bookmarkData == bookmarkData,
                  deviceID == capturedDeviceID,
                  bindingID == capturedBindingID else {
                retryCurrentSnapshotAfterRemoval = enabled
                return
            }
            enabled = false
            sharingStopPending = false
            includeLabels = false
            folderName = nil
            self.bookmarkData = nil
            olderFileObservation = nil
            pendingOlderFileConfirmation = nil
            store?.setBool(false, for: SettingsKey.listeningPlacesEnabled)
            store?.setBool(false, for: SettingsKey.listeningPlacesIncludeLabels)
            store?.setRawValue("", for: SettingsKey.listeningPlacesBookmark)
            store?.setRawValue("", for: SettingsKey.listeningPlacesFolderName)
            signatures = [:]
            updatedAtByID = [:]
            lastWrittenRecords = nil
            hasRestoredExisting = false
            diskMayDifferFromKnownSnapshot = false
            pendingZeroSnapshots = [:]
            hasVerifiedPriorRecordAttribution = false
            status = .notConfigured
        } catch {
            guard generation == writeGeneration,
                  self.bookmarkData == bookmarkData,
                  deviceID == capturedDeviceID,
                  bindingID == capturedBindingID else {
                retryCurrentSnapshotAfterRemoval = enabled
                return
            }
            fail(error)
            announceDeviceFileConflictIfNeeded(error)
        }
    }

    private func restoreExistingAndWrite() async {
        guard let bookmarkData, let context else { return }
        let generation = writeGeneration
        let capturedBindingID = bindingID
        let capturedDeviceID = deviceID
        func stillOwnsRestoration() -> Bool {
            generation == writeGeneration
                && publishing
                && self.bookmarkData == bookmarkData
                && deviceID == capturedDeviceID
                && bindingID == capturedBindingID
                && self.context === context
        }
        do {
            // Refresh an unmodified legacy README even when the snapshot has
            // not changed and therefore does not need a device-file write.
            // Documentation refresh must not prevent reading an existing device
            // file if a folder provider cannot update the README.
            try? await transport.prepareFolder(bookmarkData: bookmarkData)
            guard !Task.isCancelled, stillOwnsRestoration() else { return }
            let reader = readObservedDeviceFile
            if let data = try await reader(bookmarkData, capturedDeviceID) {
                guard !Task.isCancelled, stillOwnsRestoration() else { return }
                let loader = await ListeningPlacesSnapshotLoader.makeBackground(
                    modelContainer: context.container
                )
                let restored = try? await loader.restore(data: data)
                guard !Task.isCancelled, stillOwnsRestoration() else { return }
                guard let restored, restored.matchesDeviceFile(deviceID: capturedDeviceID) else {
                    throw ListeningPlacesFileError.unrecognizedDeviceFile
                }
                try verifyDigest(data, context: context)
                observedDeviceFile = data
                hasObservedDeviceFile = true
                announcedDeviceFileConflict = false
                if data.count <= Self.maximumConfirmationBytes,
                   restored.isOlderEarshotFile(deviceID: capturedDeviceID, currentVersion: AppInfo.version) {
                    if olderFileObservation?.bookmark != bookmarkData
                        || olderFileObservation?.deviceID != capturedDeviceID
                        || olderFileObservation?.bindingID != capturedBindingID
                        || olderFileObservation?.contents != data {
                        olderFileObservation = OlderFileObservation(bookmark: bookmarkData, deviceID: capturedDeviceID, bindingID: capturedBindingID, contents: data)
                    }
                } else {
                    olderFileObservation = nil
                }
                lastWrittenRecords = restored.records
                updatedAtByID = restored.updatedAtByID
                signatures = restored.signatures
            } else {
                guard !Task.isCancelled, stillOwnsRestoration() else { return }
                observedDeviceFile = nil
                hasObservedDeviceFile = true
                announcedDeviceFileConflict = false
            }
            guard !Task.isCancelled, stillOwnsRestoration() else { return }
            hasRestoredExisting = true
            await writeSnapshot()
        } catch {
            guard !Task.isCancelled, stillOwnsRestoration() else { return }
            logFailureStage("restore snapshot", error)
            fail(error)
        }
    }

    private func writeSnapshot() async {
        guard publishing, !removingDeviceFile, !sharingStopPending else { return }
        // Wait for an older file write before deciding whether this snapshot
        // matches the file. A stale write can still complete after its owner
        // was superseded by a privacy setting change.
        await waitForInFlightFileWrites()
        guard publishing, !removingDeviceFile, !sharingStopPending,
              let context, let bookmarkData else { return }
        if !hasRestoredExisting {
            await restoreExistingAndWrite()
            return
        }
        pendingOlderFileConfirmation = nil
        writeGeneration += 1
        let generation = writeGeneration
        let capturedPendingZeroSnapshots = pendingZeroSnapshots
        let capturedIncludeLabels = includeLabels
        let capturedRecords = lastWrittenRecords ?? []
        let capturedSignatures = signatures
        let capturedUpdatedAtByID = updatedAtByID
        let capturedDeviceID = deviceID
        let capturedBindingID = bindingID
        status = .writing
        var reportedWriteFailure = false
        do {
            let loader = await ListeningPlacesSnapshotLoader.makeBackground(
                modelContainer: context.container
            )
            let exportLibrary = sharingLibrary
            let options = library
            let prior = observedDeviceFile
            let prepared = enabled ? try await loader.prepare(
                pendingZeroSnapshots: Array(capturedPendingZeroSnapshots.values),
                includeLabels: capturedIncludeLabels,
                previousRecords: capturedRecords,
                previousSignatures: capturedSignatures,
                previousUpdatedAtByID: capturedUpdatedAtByID,
                deviceID: capturedDeviceID,
                appVersion: "earshot/\(AppInfo.version)",
                requirePublicApproval: true,
                verifyLegacyRecordAttribution: !hasVerifiedPriorRecordAttribution
            ) : ListeningPlacesPreparedSnapshot(records: [], signatures: [:], updatedAtByID: [:],
                                                data: nil, writtenAt: .now, inspectedCount: 0)
            let mixed = exportLibrary || withdrawing
            let publication = mixed ? try await loader.libraryPublication(
                prepared, options: options, device: capturedDeviceID, prior: prior,
                version: AppInfo.version, includeLibrary: exportLibrary
            ) : nil
            // Another waiter may have started a write while this snapshot was
            // being prepared. Recheck before comparing or replacing the file.
            await waitForInFlightFileWrites()
            try Task.checkCancellation()
            guard generation == writeGeneration, publishing, !sharingStopPending,
                  self.bookmarkData == bookmarkData else {
                return
            }
            signatures = prepared.signatures
            updatedAtByID = prepared.updatedAtByID
            let data = mixed ? publication : try prepared.data ?? (diskMayDifferFromKnownSnapshot
                ? ListeningPlacesFormat.encodedDeviceFile(
                    deviceID: capturedDeviceID,
                    appVersion: "earshot/\(AppInfo.version)",
                    writtenAt: prepared.writtenAt,
                    records: prepared.records
                ) : nil)
            guard let data else {
                if let prior, replaceDeviceFile != nil {
                    let observed = try await readObservedDeviceFile(bookmarkData, capturedDeviceID)
                    guard generation == writeGeneration, bindingID == capturedBindingID else { return }
                    guard observed == prior else { throw ListeningPlacesFileError.deviceFileChanged }
                }
                if withdrawing && !exportLibrary { completedWithdrawals += 1 }
                removeConsumedPendingZeros(capturedPendingZeroSnapshots)
                hasVerifiedPriorRecordAttribution = true
                status = .ready
                return
            }
            guard data.count <= ListeningPlacesInboundParser.maximumFileBytes else {
                throw ListeningPlacesInboundParseError.tooLarge
            }
            diskMayDifferFromKnownSnapshot = true
            let writeID = UUID()
            let writer = writeDeviceFile
            let guardedWriter = replaceDeviceFile
            guard hasObservedDeviceFile else {
                throw ListeningPlacesFileError.deviceFileChanged
            }
            let expectedDeviceFile = observedDeviceFile
            let write = Task { [weak self] in
                if let guardedWriter {
                    try await guardedWriter(bookmarkData, capturedDeviceID, expectedDeviceFile, data)
                } else {
                    try await writer(bookmarkData, capturedDeviceID, data)
                }
                guard let self,
                      self.bookmarkData == bookmarkData,
                      self.deviceID == capturedDeviceID,
                      self.bindingID == capturedBindingID else { return }
                // Publish the successful CAS baseline before this tracked task
                // completes. Waiters can then safely prepare a newer privacy
                // snapshot even if this write's generation was superseded.
                if let context = self.context {
                    let local = ModelContext(context.container)
                    try LocalAppSettingIdentity.setValue(PlacesPublication.digest(data), for: Self.digestKey + capturedDeviceID, in: local)
                    try local.save()
                }
                self.observedDeviceFile = data
                self.hasObservedDeviceFile = true
            }
            inFlightFileWrite = write
            inFlightFileWriteID = writeID
            defer {
                if inFlightFileWriteID == writeID {
                    inFlightFileWrite = nil
                    inFlightFileWriteID = nil
                }
            }
            do {
                try await write.value
            } catch {
                if !(error is CancellationError), generation == writeGeneration, publishing,
                   self.bookmarkData == bookmarkData {
                    logFailureStage("replace device file", error)
                    fail(error)
                    reportedWriteFailure = true
                    announceDeviceFileConflictIfNeeded(error)
                }
                scheduleOlderFileFailureConfirmation(
                    error: error, generation: generation, bookmark: bookmarkData,
                    deviceID: capturedDeviceID, bindingID: capturedBindingID
                )
                throw error
            }
            if let observation = olderFileObservation,
               observation.bookmark == bookmarkData, observation.deviceID == capturedDeviceID,
               observation.bindingID == capturedBindingID, contextIsCurrent(capturedBindingID) {
                olderFileObservation = nil
                pendingOlderFileConfirmation = nil
            }
            guard generation == writeGeneration, publishing, self.bookmarkData == bookmarkData else {
                return
            }
            lastWrittenRecords = prepared.records
            hasVerifiedPriorRecordAttribution = true
            observedDeviceFile = data
            hasObservedDeviceFile = true
            diskMayDifferFromKnownSnapshot = false
            removeConsumedPendingZeros(capturedPendingZeroSnapshots)
            if withdrawing && !exportLibrary { completedWithdrawals += 1 }
            status = .lastWritten(prepared.writtenAt)
        } catch {
            guard generation == writeGeneration,
                  publishing,
                  self.bookmarkData == bookmarkData else { return }
            if error is CancellationError {
                status = .ready
                return
            }
            if !reportedWriteFailure { fail(error) }
        }
    }

    private func fail(_ error: Error) {
        let cocoaError = error as NSError
        if (cocoaError.domain == NSCocoaErrorDomain && [NSFileWriteNoPermissionError, NSFileWriteVolumeReadOnlyError].contains(cocoaError.code))
            || (cocoaError.domain == NSPOSIXErrorDomain && [Int(EROFS), Int(EACCES)].contains(cocoaError.code)) {
            status = .failed("The folder is read-only or access was denied. Check write permission in Files or choose another folder.")
        } else {
            status = .failed(error.localizedDescription)
        }
        AppLog.data.error(
            "Listening Places operation failed [\(cocoaError.domain, privacy: .public) \(cocoaError.code, privacy: .public)]"
        )
    }

    private func logFailureStage(_ stage: String, _ error: Error) {
        let nsError = error as NSError
        AppLog.data.error(
            "Listening Places \(stage, privacy: .public) failed [\(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)]"
        )
    }

    private func announceDeviceFileConflictIfNeeded(_ error: Error) {
        guard case .deviceFileChanged? = error as? ListeningPlacesFileError,
              !announcedDeviceFileConflict,
              canAnnounce() else { return }
        announcedDeviceFileConflict = true
        announceOlderFileFailure(error.localizedDescription)
    }

    private func contextIsCurrent(_ capturedBindingID: UUID) -> Bool {
        context != nil && bindingID == capturedBindingID
    }

    private func scheduleOlderFileFailureConfirmation(error: Error, generation: Int, bookmark: Data, deviceID: String, bindingID: UUID) {
        guard !Self.isCancellation(error), !Task.isCancelled,
              let observed = olderFileObservation else { return }
        let candidate = ConfirmationCandidate(generation: generation, bookmark: bookmark,
                                              deviceID: deviceID, bindingID: bindingID,
                                              contents: observed.contents)
        guard isEligibleOlderConfirmation(candidate) else { return }
        if olderConfirmationInFlight != nil {
            // Keep only the latest eligible failure. The prior provider owns its
            // slot until it actually returns, even if its binding is released.
            pendingOlderFileConfirmation = candidate
            return
        }
        startOlderFileConfirmation(candidate)
    }

    private func isEligibleOlderConfirmation(_ candidate: ConfirmationCandidate) -> Bool {
        guard candidate.generation == writeGeneration, enabled,
              contextIsCurrent(candidate.bindingID), bookmarkData == candidate.bookmark,
              deviceID == candidate.deviceID,
              let observed = olderFileObservation, observed.bookmark == candidate.bookmark,
              observed.deviceID == candidate.deviceID, observed.bindingID == candidate.bindingID,
              observed.contents == candidate.contents, !observed.announcedFailure,
              case .failed = status, canAnnounce() else { return false }
        return true
    }

    private func startOlderFileConfirmation(_ candidate: ConfirmationCandidate) {
        let confirm = confirmOlderFile
        let confirmationID = UUID()
        olderConfirmationInFlight = confirmationID
        Task.detached(priority: .utility) { [weak self] in
            let matches = (try? await confirm(candidate.bookmark, candidate.deviceID, candidate.contents)) == true
            await self?.finishOlderFileFailureConfirmation(candidate, confirmationID: confirmationID, matches: matches)
        }
    }

    private func finishOlderFileFailureConfirmation(_ candidate: ConfirmationCandidate, confirmationID: UUID, matches: Bool) {
        guard olderConfirmationInFlight == confirmationID else { return }
#if DEBUG
        defer { olderConfirmationDeliveriesForTesting += 1 }
#endif
        olderConfirmationInFlight = nil
        if matches, isEligibleOlderConfirmation(candidate), var current = olderFileObservation {
            current.announcedFailure = true
            olderFileObservation = current
            announceOlderFileFailure("Could not write listening places.")
        }
        let pending = pendingOlderFileConfirmation
        pendingOlderFileConfirmation = nil
        if let pending, isEligibleOlderConfirmation(pending) {
            startOlderFileConfirmation(pending)
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        var candidate: NSError? = error as NSError
        for _ in 0..<8 {
            guard let current = candidate else { return false }
            if (current.domain == NSCocoaErrorDomain && current.code == NSUserCancelledError)
                || (current.domain == NSURLErrorDomain && current.code == NSURLErrorCancelled) { return true }
            candidate = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    private func waitForInFlightFileWrites() async {
        while let write = inFlightFileWrite {
            let writeID = inFlightFileWriteID
            _ = try? await write.value
            if inFlightFileWriteID == writeID {
                inFlightFileWrite = nil
                inFlightFileWriteID = nil
            }
        }
    }

    private func removeConsumedPendingZeros(
        _ consumed: [String: EpisodeUserStateSnapshot]
    ) {
        for (key, snapshot) in consumed where pendingZeroSnapshots[key] == snapshot {
            pendingZeroSnapshots.removeValue(forKey: key)
        }
    }

    private func scheduleWrite() {
        pendingWriteTask?.cancel()
        pendingWriteTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(60)) }
            catch { return }
            guard let self else { return }
            self.pendingWriteTask = nil
            await self.writeSnapshot()
        }
    }

    private static func makeDeviceID() -> String {
        (0..<4).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    }

    private static func isValidDeviceID(_ value: String) -> Bool {
        value.count == 8 && value.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    private static func snapshotKey(_ snapshot: EpisodeUserStateSnapshot) -> String {
        snapshot.feedURL + "\u{0}" + snapshot.guid
    }

#if DEBUG
    var isRemovingDeviceFileForTesting: Bool { removingDeviceFile }
    var isSharingStopPendingForTesting: Bool { sharingStopPending }
    var isOlderConfirmationInFlightForTesting: Bool { olderConfirmationInFlight != nil }
    @ObservationIgnored private(set) var olderConfirmationDeliveriesForTesting = 0
#endif
}

extension ListeningPlacesSnapshotLoader {
    struct LibraryOutcome: Sendable {
        let options: PlacesOptions
        let status: String
        let preview: [PlacesRow]
        let pending: [PlacesReview]
        let changed: Bool
    }

    func planLibrary(options: PlacesOptions, own: String, scan: PlacesEvent.Scan, accepting: [PlacesEvent],
                     declining: [PlacesEvent], limit: Int, finish: Bool, reviewedRows: [PlacesRow]?, skipped: Int) throws -> LibraryOutcome {
        modelContext.autosaveEnabled = false
        let graph = try PlacesLibraryStore(modelContext, options: options, own: own)
        // A missing newer follow can turn an older tombstone into a false winner.
        // Keep valid non-destructive rows from otherwise readable peer files.
        let holdRemovals = scan.invalid > 0 || scan.conflicts > 0
        let events = scan.events.filter { !holdRemovals || !$0.row.removed }
        for event in declining where events.contains(event) { graph.ledger.dismissed[event.id] = event }
        try graph.merge(events, accepting: accepting, limit: limit)
        let rows = try graph.snapshot()
        var next = options
        let ordered = rows.sorted { $0.id < $1.id }
        let changedDuringReview = finish && reviewedRows != ordered
        if finish && !changedDuringReview && graph.pending.isEmpty && skipped == 0 && !holdRemovals {
            next.reviewed = true
            next.pendingExpansion = nil
        }
        let summary = "\(rows.count) eligible records. \(graph.excludedCount) shows excluded. \(graph.applied.count) applied. \(graph.pending.count) for review. \(graph.deferred) deferred. \(skipped) files unavailable or skipped."
            + (changedDuringReview ? " The sharing list changed. Check the new list before finishing." : "")
            + (skipped > 0 ? " Check access and download unavailable files in Files, then retry." : "")
            + (holdRemovals ? " Removals and first sharing are paused. Correct the affected files and retry Sync Now." : "")
            + (scan.stale > 0 ? " Ignored \(scan.stale) stale files." : "")
            + (scan.invalid > 0 ? " Ignored \(scan.invalid) invalid or unsupported files. Check the other app’s export." : "")
            + (scan.conflicts > 0 ? " Held \(scan.conflicts) conflicting records. Resolve duplicates on the other device." : "")
            + (rows.count > 1000 ? " Only the newest 1,000 combined records fit." : "")
            + (graph.deferred > 0 ? " Check private sync changes, free plan capacity, duplicate feeds and folder memberships." : "")
            + (graph.applied.isEmpty ? "" : " " + graph.applied.prefix(5).joined(separator: ". "))
        try LocalAppSettingIdentity.setValue(summary, for: ListeningPlacesService.statusKey, in: modelContext)
        return LibraryOutcome(options: next, status: summary, preview: next.reviewed ? [] : ordered,
                              pending: graph.pending, changed: !graph.applied.isEmpty)
    }

    func commitLibrary() throws {
        try Task.checkCancellation()
        try modelContext.save()
    }

    func libraryPublication(_ prepared: ListeningPlacesPreparedSnapshot, options: PlacesOptions,
                            device: String, prior: Data?, version: String, includeLibrary: Bool) throws -> Data? {
        var rows = [PlacesRow]()
        if includeLibrary {
            let library = try PlacesLibraryStore(modelContext, options: options, own: device)
            rows = try library.snapshot()
            try Task.checkCancellation()
            if modelContext.hasChanges { try modelContext.save() }
        }
        let data = try ListeningPlacesFormat.encodedDeviceFile(deviceID: device, appVersion: "earshot/" + version,
            writtenAt: prepared.writtenAt, records: prepared.records)
        return try PlacesPublication.compose(data, rows: rows, label: includeLibrary && options.deviceLabel, prior: prior)
    }
}

extension ListeningPlacesService {
    private func verifyDigest(_ data: Data, context: ModelContext) throws {
        guard replaceDeviceFile != nil else { return }
        let local = ModelContext(context.container)
        let saved = try LocalAppSettingIdentity.rows(for: Self.digestKey + deviceID, in: local)
        guard saved.count == 1 && saved.first?.value == PlacesPublication.digest(data)
        else { throw ListeningPlacesFileError.deviceFileChanged }
    }

    private func resetLibrary(in context: ModelContext, keepLedger: Bool = true) throws {
        policyGeneration = UUID()
        let local = ModelContext(context.container)
        if !keepLedger { try PlacesLedger.retire(in: local) }
        try PlacesLedger.save(PlacesOptions(), key: PlacesLedger.config, in: local)
        try LocalAppSettingIdentity.setValue("0", for: Self.withdrawalKey, in: local)
        try LocalAppSettingIdentity.setValue("Subscription exchange is off.", for: Self.statusKey, in: local)
        try local.save()
        library = PlacesOptions()
        withdrawing = false
        review = []
        preview = []
        hasLibraryPreview = false
        libraryStatus = "Subscription exchange is off."
    }

    func changeLibrary(_ key: WritableKeyPath<PlacesOptions, Bool>, to value: Bool) async {
        guard let context, bookmarkData != nil, !removingDeviceFile else { return }
        var next = library
        next[keyPath: key] = value
        if library.reviewed && ((next.folders && !library.folders) || (next.titles && !library.titles)
            || (next.speeds && !library.speeds) || (next.deviceLabel && !library.deviceLabel)) {
            next.reviewed = false
            next.pendingExpansion = true
        }
        if !next.enabled { next = PlacesOptions() }
        let generation = UUID()
        policyGeneration = generation
        writeGeneration += 1
        let wasSharing = sharingLibrary || library.pendingExpansion == true
        do {
            let local = ModelContext(context.container)
            try PlacesLedger.save(next, key: PlacesLedger.config, in: local)
            // A pending preview has no permission to publish the new fields.
            // On revocation, withdraw the old library tier instead of rewriting
            // it with that preview. Playback retains its own consent.
            let narrowed = (library.folders && !next.folders) || (library.speeds && !next.speeds)
                || (library.titles && !next.titles) || (library.deviceLabel && !next.deviceLabel)
            let withdraw = withdrawing || (wasSharing && !next.enabled)
                || (library.pendingExpansion == true && narrowed)
            let message = withdraw ? "Previous subscription details may still be readable. Retry Write Now."
                : (next.enabled ? "Choose Sync Now to review changes." : "Subscription exchange is off.")
            try LocalAppSettingIdentity.setValue(withdraw ? "1" : "0", for: Self.withdrawalKey, in: local)
            try LocalAppSettingIdentity.setValue(message, for: Self.statusKey, in: local)
            try local.save()
            library = next
            review = []
            preview = []
            hasLibraryPreview = false
            libraryStatus = message
            withdrawing = withdraw
            await waitForInFlightFileWrites()
            guard generation == policyGeneration else { return }
            if withdrawing || sharingLibrary { await writeNow() }
        } catch {
            libraryStatus = "Could not save the sharing choice. Try again."
        }
    }

    func receiveAtLaunch(loaded: @MainActor () -> PersistentIdentifier?) async {
        let binding = bindingID
        if library.enabled { await syncLibrary() }
        else if withdrawing { await writeNow() }
        guard bindingID == binding else { return }
        if receivePlaybackEnabled { await syncPlaybackNow(loadedEpisodeID: loaded) }
    }

    func syncLibrary(accepting: [PlacesEvent] = [], finishReview: Bool = false,
                     declining: [PlacesEvent] = []) async {
        guard library.enabled, !syncingLibrary, let context, let bookmarkData, !removingDeviceFile else { return }
        syncingLibrary = true
        writeGeneration += 1
        pendingWriteTask?.cancel()
        defer { syncingLibrary = false }
        let generation = policyGeneration
        let binding = bindingID
        let own = deviceID
        if withdrawing {
            await writeNow()
            guard !withdrawing, generation == policyGeneration, binding == bindingID else { return }
        }
        libraryStatus = "Checking shared subscriptions."
        do {
            let result = try await readOtherDeviceFiles(bookmarkData, own)
            guard generation == policyGeneration, binding == bindingID, library.enabled else { return }
            guard result.skipped.isEmpty else {
                // Do not apply a partial view or rewrite the owned file on a provider failure.
                hasLibraryPreview = false
                preview = []
                review = []
                libraryStatus = "Subscription sync paused. Could not read all device files. Check access, download unavailable files in Files and retry Sync Now."
                let local = ModelContext(context.container)
                try LocalAppSettingIdentity.setValue(libraryStatus, for: Self.statusKey, in: local)
                try local.save()
                return
            }
            let scan = await Task.detached(priority: .utility) {
                PlacesEvent.scan(result.files, own: own, now: .now)
            }.value
            let urls = scan.events.flatMap { [$0.row.feed_url].compactMap { $0 } + ($0.row.alt_urls ?? []) }
            await SubscriptionCapacityWriteGate.shared.acquire()
            await PodcastIdentityWriteGate.shared.acquire(feedURLs: urls)
            do {
                try Task.checkCancellation()
                if generation == policyGeneration, binding == bindingID, library.enabled {
                    guard !context.hasChanges else { throw ListeningPlacesPlaybackReceiveConsent.ConsentError.unsavedChanges }
                    let maximum = entitled() ? Int.max : PodcastCapPolicy.effectiveFreeLimit(
                        grandfatheredCount: AppSettingsStore(context: context).grandfatheredPodcastCount())
                    let worker = await ListeningPlacesSnapshotLoader.makeBackground(modelContainer: context.container)
                    let outcome = try await worker.planLibrary(
                        options: library, own: own, scan: scan, accepting: accepting, declining: declining,
                        limit: maximum, finish: finishReview, reviewedRows: hasLibraryPreview ? preview : nil,
                        skipped: result.skipped.count)
                    guard generation == policyGeneration, binding == bindingID, library.enabled,
                          !context.hasChanges else { throw CancellationError() }
                    try await worker.commitLibrary()
                    guard generation == policyGeneration, binding == bindingID else { throw CancellationError() }
                    if outcome.options != library {
                        let local = ModelContext(context.container)
                        try PlacesLedger.save(outcome.options, key: PlacesLedger.config, in: local)
                        try local.save()
                    }
                    preview = outcome.preview
                    hasLibraryPreview = !outcome.options.reviewed
                    review = outcome.pending
                    library = outcome.options
                    libraryStatus = outcome.status
                    if outcome.changed {
                        NotificationCenter.default.post(name: .earshotSubscriptionsDidChange, object: nil)
                        NotificationCenter.default.post(name: .earshotFoldersDidChange, object: nil)
                        NotificationCenter.default.post(name: .earshotInboxDidChange, object: nil)
                    }
                }
            } catch {
                await PodcastIdentityWriteGate.shared.release(feedURLs: urls)
                await SubscriptionCapacityWriteGate.shared.release()
                throw error
            }
            await PodcastIdentityWriteGate.shared.release(feedURLs: urls)
            await SubscriptionCapacityWriteGate.shared.release()
            if generation == policyGeneration, binding == bindingID, sharingLibrary { await writeNow() }
        } catch {
            guard generation == policyGeneration, binding == bindingID else { return }
            libraryStatus = (error as? ListeningPlacesFileError)?.localizedDescription
                ?? "Could not sync subscriptions. Let changes finish saving, download the folder in Files or choose it again, then retry."
            let local = ModelContext(context.container)
            try? LocalAppSettingIdentity.setValue(libraryStatus, for: Self.statusKey, in: local)
            try? local.save()
        }
    }

    func deviceOnly(_ feed: String, enabled: Bool) async {
        guard let context else { return }
        let local = ModelContext(context.container)
        do {
            if enabled { try ListeningPlacesFeedPrivacy.stageDeviceOnly(feedURL: feed, in: local) }
            else { try ListeningPlacesFeedPrivacy.clearForExplicitSharing(feedURL: feed, in: local) }
            let withdraw = enabled && library.pendingExpansion == true
            let message = "Previous subscription details may still be readable. Retry Write Now."
            if withdraw {
                try LocalAppSettingIdentity.setValue("1", for: Self.withdrawalKey, in: local)
                try LocalAppSettingIdentity.setValue(message, for: Self.statusKey, in: local)
            }
            try local.save()
            if withdraw {
                withdrawing = true
                libraryStatus = message
            }
            policyGeneration = UUID()
            writeGeneration += 1
            review = []
            preview = []
            hasLibraryPreview = false
            hasVerifiedPriorRecordAttribution = false
            if publishing { await writeNow() }
        } catch { libraryStatus = "Could not save the device-only choice. Try again." }
    }
}

extension ListeningPlacesService {
    func verify(feed: String, term: String) async -> Bool {
        let generation = policyGeneration
        guard let context, PlacesRow.safeURL(feed),
              case .results(let results) = await ITunesSearchService().search(term),
              let match = results.first(where: { $0.feedURL == feed }),
              let directory = match.directoryResponseURL, generation == policyGeneration else { return false }
        let verifier = AnonymousVerifiedDirectoryFeed(directoryResponseURL: directory, directoryFeedURL: feed,
                                                      fallback: NoFallback())
        let local = ModelContext(context.container)
        do {
            _ = try await verifier.fetch(feed)
            guard let evidence = await verifier.verifiedEvidence(), generation == policyGeneration,
                  try ListeningPlacesFeedPrivacy.mayShare(feedURL: feed, in: local) else { return false }
            try ListeningPlacesPublicFeedApproval.stageVerifiedDirectoryEvidence(evidence, in: local)
            try local.save()
            if library.enabled { await syncLibrary() }
            return true
        } catch { return false }
    }
}

extension ListeningPlacesService {
    /// An unavailable provider cannot be required to cooperate with revocation.
    /// Retire the old writer without claiming or deleting its file.
    func forgetUnavailableFolder() async {
        guard let context, !removingDeviceFile else { return }
        writeGeneration += 1
        receiveConsentGeneration += 1
        policyGeneration = UUID()
        pendingWriteTask?.cancel()
        sharingStopPending = true
        do {
            let local = ModelContext(context.container)
            let fresh = Self.makeDeviceID()
            try ListeningPlacesPlaybackReceiveConsent.stageEnabled(false, in: local)
            try PlacesLedger.retire(in: local)
            try PlacesLedger.save(PlacesOptions(), key: PlacesLedger.config, in: local)
            try LocalAppSettingIdentity.setValue("0", for: Self.withdrawalKey, in: local)
            for (key, value) in [(SettingsKey.listeningPlacesEnabled, "false"),
                                 (SettingsKey.listeningPlacesBookmark, ""),
                                 (SettingsKey.listeningPlacesFolderName, ""),
                                 (SettingsKey.listeningPlacesDeviceID, fresh),
                                 (SettingsKey.listeningPlacesIncludeLabels, "false"),
                                 (Self.statusKey, "Disconnected. The previous file may still be readable in Files.")] {
                try LocalAppSettingIdentity.setValue(value, for: key, in: local)
            }
            try local.save()
            await waitForInFlightFileWrites()
            guard self.context === context else { return }
            releasePersistence()
            enabled = false
            folderName = nil
            bookmarkData = nil
            includeLabels = false
            deviceID = fresh
            configure(context: context)
        } catch {
            fail(error)
        }
    }
}
