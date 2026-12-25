import Foundation
import Observation

enum OPMLImportCoordinatorFailure: Error, Equatable, Sendable {
    case noPendingImport
    case storageUnavailable
    case damagedPendingImport
    case unsupportedPendingImport
}

enum OPMLImportCoordinatorState: Equatable, Sendable {
    case idle
    case restoring
    case staging
    case readyToImport(PendingOPMLImport)
    case replacementRequested(existing: PendingOPMLImport, candidate: OPMLImportCandidate)
    case unreadableReplacementRequested(candidate: OPMLImportCandidate, reason: OPMLImportCoordinatorFailure)
    case pending(PendingOPMLImport)
    case importing(PendingOPMLImport)
    case completed(OPMLImportResultCounts)
    case failed(pending: PendingOPMLImport?, reason: OPMLImportCoordinatorFailure)
}

struct OPMLImportCandidate: Equatable, Sendable {
    let data: Data
    let displayName: String
    let createdAt: Date
}

/// The preview is transient. Only a confirmed subset ever enters the durable
/// continuation state machine, including when replacing a previous import.
@MainActor
@Observable
final class OPMLImportCoordinator {
    private(set) var state: OPMLImportCoordinatorState = .idle
    private let store: PendingOPMLImportStore
    private let loadStagedDocument: @Sendable () async throws -> StagedOPMLImport?
    private let stageDocument: @Sendable (Data, String, Date) async throws -> PendingOPMLImport
    private var stageRequestInProgress = false
    private(set) var preview: OPMLImportPreview?

    func previewFile(at url: URL) async {
        switch state {
        case .importing, .readyToImport, .replacementRequested, .unreadableReplacementRequested:
            Announcer.announce("Finish the current import first.")
            return
        default: break
        }
        guard preview == nil, !stageRequestInProgress else {
            Announcer.announce("Finish the current import first.")
            return
        }
        let review = OPMLImportPreview(displayName: url.lastPathComponent)
        preview = review
        let result = await Task.detached(priority: .userInitiated) {
            guard url.isFileURL else { return OPMLImportPreview.Result.unreadable }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let document = try? String(contentsOf: url, encoding: .utf8) else {
                return OPMLImportPreview.Result.unreadable
            }
            guard let entries = OPMLDocument.validatedEntries(from: document) else { return .invalid }
            return .ready(entries)
        }.value
        guard preview === review else { return }
        review.load(result)
    }

    /// Run after sheet dismissal so progress or replacement confirmation
    /// never competes with the preview for the same presentation.
    func finishPreview(_ review: OPMLImportPreview) async {
        guard preview === review else { return }
        guard review.confirmed else {
            preview = nil
            return
        }
        let entries = review.entries
        let selected = review.selected
        let bytes = await Task.detached(priority: .userInitiated) {
            OPMLDocument.selectedDocument(entries, ids: selected)
        }.value
        guard preview === review else { return }
        preview = nil
        guard let bytes else { return }
        do {
            try await requestStage(bytes, displayName: review.displayName)
        } catch {
            Announcer.announce("Couldn't save that OPML file for import", assertive: true)
        }
    }

    init(
        store: PendingOPMLImportStore,
        loadStagedDocument: (@Sendable () async throws -> StagedOPMLImport?)? = nil,
        stageDocument: (@Sendable (Data, String, Date) async throws -> PendingOPMLImport)? = nil
    ) {
        self.store = store
        self.loadStagedDocument = loadStagedDocument ?? { try await store.load() }
        self.stageDocument = stageDocument ?? { data, name, date in
            try await store.stage(data, displayName: name, createdAt: date)
        }
    }

    var pendingImport: PendingOPMLImport? {
        switch state {
        case let .pending(metadata), let .readyToImport(metadata), let .importing(metadata):
            metadata
        case let .replacementRequested(existing, _):
            existing
        case let .failed(metadata, _):
            metadata
        case .idle, .restoring, .staging, .completed, .unreadableReplacementRequested:
            nil
        }
    }

    /// Accepts bytes from every picker/share entry point. A second document never
    /// silently destroys retryable work: it waits for an explicit replacement.
    func requestStage(
        _ data: Data,
        displayName: String,
        createdAt: Date = .now
    ) async throws {
        let candidate = OPMLImportCandidate(
            data: data,
            displayName: displayName,
            createdAt: createdAt
        )
        // Only one incoming document may inspect or stage the durable pending
        // import at a time. Otherwise a second request can observe `.staging`
        // as empty and replace the first one without confirmation.
        guard !stageRequestInProgress else {
            throw OPMLImportCoordinatorFailure.storageUnavailable
        }
        // A visible confirmation refers to its original candidate. Do not let
        // a later Open In request silently change the file it would import.
        switch state {
        case .replacementRequested, .unreadableReplacementRequested:
            throw OPMLImportCoordinatorFailure.storageUnavailable
        default:
            break
        }
        // Replacing the durable document while an import is running can make
        // that import's completion discard or update the wrong document.
        if case .importing = state {
            throw OPMLImportCoordinatorFailure.storageUnavailable
        }
        stageRequestInProgress = true
        defer { stageRequestInProgress = false }
        // Revalidate the durable document even if launch already restored its
        // metadata: it may have changed or become inaccessible since then.
        let previous = pendingImport
        state = .staging
        do {
            if let existing = try await store.load() {
                state = .replacementRequested(existing: existing.metadata, candidate: candidate)
            } else if previous != nil {
                state = .unreadableReplacementRequested(candidate: candidate, reason: .damagedPendingImport)
            } else {
                _ = try await stageCandidate(candidate)
            }
        } catch {
            let reason = Self.failure(for: error)
            if reason == .damagedPendingImport || reason == .unsupportedPendingImport {
                state = .unreadableReplacementRequested(candidate: candidate, reason: reason)
            } else {
                state = .failed(pending: previous, reason: reason)
                throw error
            }
        }
    }

    func confirmReplacement() async throws {
        let candidate: OPMLImportCandidate
        let preserveUnreadable: Bool
        switch state {
        case let .replacementRequested(_, value):
            candidate = value
            preserveUnreadable = false
        case let .unreadableReplacementRequested(value, _):
            candidate = value
            preserveUnreadable = true
        default:
            return
        }
        guard !stageRequestInProgress else {
            throw OPMLImportCoordinatorFailure.storageUnavailable
        }
        stageRequestInProgress = true
        defer { stageRequestInProgress = false }
        if preserveUnreadable {
            do {
                try await store.preserveUnreadableImport()
            } catch {
                state = .failed(pending: nil, reason: .storageUnavailable)
                throw error
            }
        }
        _ = try await stageCandidate(candidate)
    }

    func cancelReplacement() {
        switch state {
        case let .replacementRequested(existing, _):
            state = .pending(existing)
        case let .unreadableReplacementRequested(_, reason):
            state = .failed(pending: nil, reason: reason)
        default:
            break
        }
    }

    func prepareContinuation() {
        guard preview == nil else { return }
        if case .importing = state { return }
        guard !stageRequestInProgress else { return }
        guard let pending = pendingImport else { return }
        state = .readyToImport(pending)
    }

    /// Restores only metadata at launch. Document bytes stay lazy until the user
    /// chooses to continue, avoiding needless OPML copies and parsing on startup.
    func restorePendingImport() async {
        guard state == .idle else { return }
        state = .restoring
        do {
            let metadata = try await store.loadMetadata()
            guard state == .restoring else { return }
            state = if let metadata {
                .pending(metadata)
            } else {
                .idle
            }
        } catch {
            guard state == .restoring else { return }
            state = .failed(pending: nil, reason: Self.failure(for: error))
        }
    }

    private static func failure(for error: Error) -> OPMLImportCoordinatorFailure {
        if let storeError = error as? PendingOPMLImportStoreError,
           case .unsupportedFormat = storeError {
            return .unsupportedPendingImport
        }
        if error is PendingOPMLImportStoreError || error is DecodingError {
            return .damagedPendingImport
        }
        return .storageUnavailable
    }

    /// Copies bytes while the caller still owns any security-scoped file access.
    /// Staging another document atomically replaces the previous pending import.
    @discardableResult
    func stage(
        _ data: Data,
        displayName: String,
        createdAt: Date = .now
    ) async throws -> PendingOPMLImport {
        let previous = pendingImport
        state = .staging
        do {
            let metadata = try await stageDocument(data, displayName, createdAt)
            state = .pending(metadata)
            return metadata
        } catch {
            state = .failed(pending: previous, reason: .storageUnavailable)
            throw error
        }
    }


    private func stageCandidate(_ candidate: OPMLImportCandidate) async throws -> PendingOPMLImport {
        let metadata = try await stage(
            candidate.data,
            displayName: candidate.displayName,
            createdAt: candidate.createdAt
        )
        state = .readyToImport(metadata)
        return metadata
    }

    /// Loads and verifies the staged bytes immediately before an import attempt.
    func beginContinuation() async throws -> StagedOPMLImport {
        guard !stageRequestInProgress else { throw OPMLImportCoordinatorFailure.storageUnavailable }
        if case .importing = state { throw OPMLImportCoordinatorFailure.storageUnavailable }
        guard let pending = pendingImport else { throw OPMLImportCoordinatorFailure.noPendingImport }
        // Claim the pending document before suspending for file I/O. A second
        // request must not replace or discard it while this import owns it.
        state = .importing(pending)
        do {
            guard let staged = try await loadStagedDocument() else {
                state = .idle
                throw OPMLImportCoordinatorFailure.noPendingImport
            }
            guard staged.metadata.id == pending.id else {
                state = .failed(pending: pending, reason: .storageUnavailable)
                throw OPMLImportCoordinatorFailure.storageUnavailable
            }
            state = .importing(staged.metadata)
            return staged
        } catch let error as OPMLImportCoordinatorFailure {
            throw error
        } catch {
            state = .failed(pending: pendingImport, reason: Self.failure(for: error))
            throw error
        }
    }

    /// Persists a retryable stop caused by the cap, cancellation, or failure.
    func keepPending(
        result: OPMLImportResultCounts,
        reason: OPMLImportStopReason
    ) async throws {
        guard !stageRequestInProgress, case .importing = state else {
            throw OPMLImportCoordinatorFailure.storageUnavailable
        }
        stageRequestInProgress = true
        defer { stageRequestInProgress = false }
        let previous = pendingImport
        do {
            let metadata = try await store.record(result, stopReason: reason)
            state = .pending(metadata)
        } catch {
            state = .failed(pending: previous, reason: .storageUnavailable)
            throw error
        }
    }

    /// Completion commits by removing the manifest first; any leftover content is
    /// an unreferenced cache file and is cleaned without resurrecting old work.
    func complete(result: OPMLImportResultCounts) async throws {
        guard !stageRequestInProgress, case .importing = state else {
            throw OPMLImportCoordinatorFailure.storageUnavailable
        }
        stageRequestInProgress = true
        defer { stageRequestInProgress = false }
        let previous = pendingImport
        do {
            try await store.discard()
            state = .completed(result)
        } catch {
            state = .failed(pending: previous, reason: .storageUnavailable)
            throw error
        }
    }

    func discardPendingImport() async throws {
        guard !stageRequestInProgress else { throw OPMLImportCoordinatorFailure.storageUnavailable }
        if case .importing = state { throw OPMLImportCoordinatorFailure.storageUnavailable }
        stageRequestInProgress = true
        defer { stageRequestInProgress = false }
        let previous = pendingImport
        do {
            try await store.discard()
            state = .idle
        } catch {
            state = .failed(pending: previous, reason: .storageUnavailable)
            throw error
        }
    }
}

@MainActor
@Observable
final class OPMLImportPreview: Identifiable {
    enum Result: Sendable {
        case loading, unreadable, invalid, ready([OPMLDocument.Entry])
    }
    let id = UUID()
    let displayName: String
    private(set) var result: Result = .loading
    private(set) var entries: [OPMLDocument.Entry] = []
    private(set) var matches: [OPMLDocument.Entry] = []
    private(set) var selected = Set<String>()
    private(set) var confirmed = false
    private(set) var filtered = false
    var query = "" { didSet { filter() } }

    init(displayName: String) { self.displayName = displayName }

    func load(_ result: Result) {
        self.result = result
        if case let .ready(entries) = result {
            self.entries = entries
            filter()
        }
    }

    private func filter() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        filtered = !term.isEmpty
        matches = filtered ? entries.filter { $0.title.localizedStandardContains(term) } : entries
    }

    var countText: String {
        String(localized: "\(selected.count) of \(entries.count) selected")
    }

    func toggle(_ entry: OPMLDocument.Entry) {
        guard !confirmed else { return }
        if !selected.insert(entry.id).inserted { selected.remove(entry.id) }
    }

    func select(_ enabled: Bool, matchingOnly: Bool) {
        guard !confirmed else { return }
        let scope = matchingOnly ? matches : entries
        if enabled { selected.formUnion(scope.lazy.map(\.id)) }
        else { selected.subtract(scope.lazy.map(\.id)) }
    }

    func confirm() -> Bool {
        guard !selected.isEmpty, !confirmed else { return false }
        confirmed = true
        return true
    }
}
