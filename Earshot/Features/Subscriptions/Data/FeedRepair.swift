import CryptoKit
import Foundation
import SwiftData

/// Keys for playback, downloads, Queue lineups, folder membership and Listening
/// Places must survive a move. Keep the subscription URL and local episode GUIDs
/// as identity. Resolve the approved transport address at the fetch boundary.
struct FeedRepair: Codable, Sendable, Equatable {
    static let prefix = "feed_repair_v1:"
    static let automaticKey = "feed_repair_automatic_v1"
    var failures = 0
    var status: Int?
    var firstFailure: Date?
    var lastSearch: Date?
    var snoozedUntil: Date?
    var suppressUntil: Date?
    var pending = false
    var needsSearch = false
    var confirmedMissing = false
    var appleID: Int?
    var podcastGUID: String?
    var candidates: [Candidate] = []
    var destination: String?
    var aliases: [String: String] = [:]
    // Only protect the exact local copy retained at approval. A new download
    // has a new file name and follows the usual publisher correction policy.
    var retainedFiles: [String: String]?
    var undo: Snapshot?

    struct Snapshot: Codable, Equatable {
        let destination: String?
        let aliases: [String: String]
        let audio: [String: String]
        let retainedFiles: [String: String]?
        let title: String
        let author: String?
        let website: String?
        let guid: String?
    }

    struct Candidate: Codable, Identifiable, Equatable, Sendable {
        enum Confidence: String, Codable, Sendable {
            case suggested = "Suggested", possible = "Possible Match", manual = "Manual choice"
        }
        let id: String
        let title: String
        let author: String?
        let website: String?
        let recent: [String]
        let media: String
        let confidence: Confidence
        let evidence: String
        let matches: Int
        let total: Int
        let privateSwitch: Bool
        let appleID: Int?
        let podcastGUID: String?
        var bulkEligible: Bool { confidence == .suggested && !privateSwitch }
    }

    static func key(_ source: String) -> String {
        prefix + SHA256.hash(data: Data(FeedURLIdentity.canonical(source).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func get(_ source: String, in context: ModelContext) -> Self {
        guard let value = LocalAppSettingIdentity.value(for: key(source), in: context) else { return Self() }
        return decode(value) ?? Self()
    }

    static func decode(_ value: String) -> Self? {
        try? JSONDecoder().decode(Self.self, from: Data(value.utf8))
    }

    static func all(in context: ModelContext) throws -> [String: Self] {
        let prefix = Self.prefix
        let rows = try context.fetch(FetchDescriptor<LocalAppSetting>(predicate: #Predicate { $0.key.starts(with: prefix) }))
        var result: [String: Self] = [:]
        for row in rows { result[row.key] = decode(row.value) }
        return result
    }

    func stage(_ source: String, in context: ModelContext) throws {
        let data = try JSONEncoder().encode(self)
        try LocalAppSettingIdentity.setValue(String(decoding: data, as: UTF8.self), for: Self.key(source), in: context)
    }

    static func movedAddresses(in context: ModelContext) throws -> [String: String] {
        let records = try all(in: context)
        guard records.values.contains(where: { $0.destination != nil }) else { return [:] }
        var map = [String: String]()
        for show in try context.fetch(PodcastQuery.followedDescriptor()) {
            if let address = records[key(show.feedURL)]?.destination {
                map[FeedURLIdentity.canonical(address)] = FeedURLIdentity.canonical(show.feedURL)
            }
        }
        return map
    }

    static func automatic(in context: ModelContext) -> Bool {
        LocalAppSettingIdentity.value(for: automaticKey, in: context) == "on"
    }

    mutating func failed(_ code: Int?, new: Bool = false, now: Date = .now) {
        guard code == 404 || code == 410 else {
            confirmedMissing = false
            failures = 0
            firstFailure = nil
            return
        }
        status = code
        if firstFailure == nil { firstFailure = now }
        failures += 1
        guard new || (failures >= 3 && now.timeIntervalSince(firstFailure ?? now) >= 7 * 86400),
              (suppressUntil ?? .distantPast) <= now else { return }
        pending = true
        needsSearch = now.timeIntervalSince(lastSearch ?? .distantPast) >= 30 * 86400
    }

    mutating func recovered() {
        failures = 0
        firstFailure = nil
        status = nil
        pending = false
        needsSearch = false
        snoozedUntil = nil
        confirmedMissing = false
        candidates = []
    }

    mutating func keep(until: Date?) {
        recovered()
        suppressUntil = until
    }

    /// Only the typed terminal responses count. Never classify a localized
    /// string, a cancellation, authentication failure or server outage.
    static func permanent(_ error: Error) -> Int? {
        guard case HTTPError.server(let code) = error, code == 404 || code == 410 else { return nil }
        return code
    }

    func mapped(_ feed: ParsedFeed) -> ParsedFeed {
        guard !aliases.isEmpty else { return feed }
        var result = feed
        for index in result.episodes.indices {
            let guid = result.episodes[index].guid
            if let stable = aliases[guid] { result.episodes[index].guid = stable }
        }
        return result
    }

    struct EpisodeInfo: Sendable {
        let guid: String
        let media: String
        let title: String
        let date: Date?
        init(_ episode: Episode) {
            guid = episode.guid
            media = episode.audioURL
            title = episode.title
            date = episode.pubDate
        }
    }

    static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isLetter || $0.isNumber }
    }

    /// Match exact GUIDs first. A weaker key must identify exactly one
    /// remaining episode on each side, independent of feed order.
    static func matches(_ old: [EpisodeInfo], _ incoming: [ParsedEpisode]) -> [String: String] {
        // Aliases and saved URLs are keyed by GUID, so even distinct URLs
        // cannot safely disambiguate two episodes sharing a GUID.
        let oldCounts = Dictionary(grouping: old, by: \.guid).mapValues(\.count)
        let newCounts = Dictionary(grouping: incoming, by: \.guid).mapValues(\.count)
        func usable(_ guid: String) -> Bool {
            !guid.isEmpty && oldCounts[guid, default: 0] <= 1 && newCounts[guid, default: 0] <= 1
        }
        let localEpisodes = old.filter { usable($0.guid) }
        let replacements = incoming.filter { usable($0.guid) }
        var result: [String: String] = [:]
        var claimedLocal = Set<String>()
        var claimedRemote = Set<String>()
        func pass(_ local: (EpisodeInfo) -> String?, _ remote: (ParsedEpisode) -> String?) {
            var index: [String: [String]] = [:]
            for episode in localEpisodes where !claimedLocal.contains(episode.guid) {
                if let key = local(episode), !key.isEmpty { index[key, default: []].append(episode.guid) }
            }
            var candidates: [String: [String]] = [:]
            for episode in replacements where !claimedRemote.contains(episode.guid) {
                guard let key = remote(episode), index[key] != nil else { continue }
                candidates[key, default: []].append(episode.guid)
            }
            for (key, matches) in candidates {
                guard let options = index[key] else { continue }
                // A weaker title match must not break a tie on media identity.
                claimedLocal.formUnion(options)
                claimedRemote.formUnion(matches)
                if matches.count == 1, options.count == 1 { result[matches[0]] = options[0] }
            }
        }
        func dated(_ title: String, _ date: Date?) -> String? {
            guard let date, !normalized(title).isEmpty else { return nil }
            return normalized(title) + "|" + String(Int(floor(date.timeIntervalSince1970 / 86400)))
        }
        pass({ $0.guid }, { $0.guid })
        pass({ FeedURLIdentity.canonical($0.media) }, { FeedURLIdentity.canonical($0.audioURL) })
        pass({ dated($0.title, $0.date) }, { dated($0.title, $0.pubDate) })
        return result
    }

    enum Problem: LocalizedError {
        case unsafe, invalid, changed, conflict, unrelated, incomplete, transferring
        var errorDescription: String? {
            switch self {
            case .transferring: "Wait for this show’s downloads to finish, then try again."
            case .unsafe: "A public address is required for this check."
            case .invalid, .unrelated: "No new address found"
            case .incomplete: "No new address found. Some checks failed. Try again later."
            case .changed: "The feed changed. Check again before updating."
            case .conflict: "This address is already used by another podcast."
            }
        }
    }

    // An in-flight transfer is also bound to its source enclosure URL.
    // Changing the URL would make its completion fail the ownership check.
    private func requireIdleDownloads(_ podcast: Podcast, in context: ModelContext) throws {
        let feed = FeedURLIdentity.canonical(podcast.feedURL)
        let states = try context.fetch(FetchDescriptor<LocalEpisodeState>(
            predicate: #Predicate { $0.podcastFeedURL == feed }
        ))
        if states.contains(where: { ActiveDownloadState($0.downloadStatus) != nil }) ||
            (podcast.episodes ?? []).contains(where: { ActiveDownloadState($0.downloadStatus) != nil }) {
            throw Problem.transferring
        }
    }

    /// Caller saves this transaction with the repair record. No episode,
    /// Queue item or background download is deleted or assigned a new key.
    mutating func apply(_ verified: Verified, to podcast: Podcast, in context: ModelContext) throws {
        try requireIdleDownloads(podcast, in: context)
        let source = podcast.feedURL
        let candidate = verified.candidate
        guard podcast.isFollowed, candidates.contains(candidate), candidate.id != (destination ?? source),
              !FeedURLIdentity.matches(source, candidate.id) else { throw Problem.changed }
        let others = try context.fetch(PodcastQuery.followedDescriptor())
        let records = try Self.all(in: context)
        guard !others.contains(where: {
            $0 !== podcast && (FeedURLIdentity.matches($0.feedURL, candidate.id) ||
                records[Self.key($0.feedURL)]?.destination == candidate.id)
        }) else { throw Problem.conflict }
        let local = podcast.episodes ?? []
        let mapping = Self.matches(local.map(EpisodeInfo.init), verified.feed.episodes)
        var media: [String: String] = [:]
        for item in verified.feed.episodes {
            if let guid = mapping[item.guid], !item.audioURL.isEmpty { media[guid] = item.audioURL }
        }
        var saved: [String: String] = [:]
        for item in local where media[item.guid] != nil { saved[item.guid] = item.audioURL }
        undo = Snapshot(destination: destination, aliases: aliases, audio: saved,
                        retainedFiles: retainedFiles, title: podcast.title,
                        author: podcast.author, website: podcast.websiteURL, guid: podcastGUID)
        try FeedRefreshValidatorStore.remove(feedURL: source, in: context)
        var files = [String: String]()
        for episode in local {
            if let file = episode.downloadPath, episode.downloadStatus == .downloaded {
                files[episode.guid] = file
            }
            if let replacement = media[episode.guid] { episode.audioURL = replacement }
        }
        retainedFiles = files.isEmpty ? nil : files
        podcast.title = verified.feed.title
        podcast.author = verified.feed.author
        podcast.websiteURL = verified.feed.websiteURL
        podcastGUID = verified.feed.podcastGUID
        destination = candidate.id
        aliases = mapping.filter { $0.key != $0.value }
        recovered()
    }

    mutating func undoMove(_ podcast: Podcast, in context: ModelContext) throws {
        guard let snapshot = undo else { throw Problem.changed }
        try requireIdleDownloads(podcast, in: context)
        try FeedRefreshValidatorStore.remove(feedURL: podcast.feedURL, in: context)
        for item in podcast.episodes ?? [] {
            if let original = snapshot.audio[item.guid] { item.audioURL = original }
        }
        podcast.title = snapshot.title
        podcast.author = snapshot.author
        podcast.websiteURL = snapshot.website
        podcastGUID = snapshot.guid
        aliases = snapshot.aliases
        retainedFiles = snapshot.retainedFiles
        destination = snapshot.destination
        undo = nil
        recovered()
    }
}
