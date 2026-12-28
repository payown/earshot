import Foundation
import SwiftData

struct PlacesLedger: Codable, Sendable {
    static let key = "listening_places_library_v1"
    static let config = key + "_options"
    static let deletion = key + "_deleted_"
    var lastPolicy: PlacesOptions?
    var events = [String: PlacesEvent]()
    var folderIDs = [String: String]()
    var dismissed = [String: PlacesEvent]()
    var aliases = [String: String]()
    var waitingParents = [String: String]()
    var waitingMemberships = [String: [String]]()

    var writer: String?
    // Local Apple sync protection survives a change of sharing folder. These
    // IDs are never converted back into events or included in a publication.
    var retainedCatalog: Set<String>?

    static func retire(in context: ModelContext) throws {
        let old = try load(Self.self, key: key, in: context)
        var retained = old?.retainedCatalog ?? []
        if let old {
            for event in old.events.values where event.row.removed && !event.row.folder {
                retained.insert(event.id)
            }
        }
        let prefix = deletion
        let markers = try context.fetch(FetchDescriptor<LocalAppSetting>(
            predicate: #Predicate { $0.key.starts(with: prefix) }
        ))
        for marker in markers {
            let id = String(marker.key.dropFirst(prefix.count))
            if id.hasPrefix("sub:") { retained.insert(id) }
            context.delete(marker)
        }
        if old != nil || !markers.isEmpty {
            var empty = Self()
            if !retained.isEmpty { empty.retainedCatalog = retained }
            try save(empty, key: key, in: context)
        }
    }

    static func load<T: Decodable>(_ type: T.Type, key: String, in context: ModelContext) throws -> T? {
        let rows = try LocalAppSettingIdentity.rows(for: key, in: context)
        guard rows.count <= 1 else { throw ListeningPlacesFileError.deviceFileChanged }
        guard let value = rows.first?.value else { return nil }
        return try JSONDecoder().decode(type, from: Data(value.utf8))
    }

    static func save<T: Encodable>(_ value: T, key: String, in context: ModelContext) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let raw = String(decoding: try encoder.encode(value), as: UTF8.self)
        if LocalAppSettingIdentity.value(for: key, in: context) != raw {
            try LocalAppSettingIdentity.setValue(raw, for: key, in: context)
        }
    }

    // Stage only explicit user decisions, in the deletion transaction. Absence
    // from a fetch, a partial file or a CloudKit projection is never a delete.
    static func retainSharedCatalog(_ podcast: Podcast, in context: ModelContext) throws -> Bool {
        guard let id = ListeningPlacesSubscriptionIdentity.shareableID(podcast.feedURL),
              try load(PlacesOptions.self, key: config, in: context)?.enabled == true,
              try ListeningPlacesFeedPrivacy.mayShare(feedURL: podcast.feedURL, in: context),
              try ListeningPlacesPublicFeedApproval.approvedKeys(in: context)
                .contains(ListeningPlacesPublicFeedApproval.key(podcast.feedURL)),
              try load(Self.self, key: key, in: context)?.events[id] != nil else { return false }
        podcast.subscriptionStateRaw = PodcastSubscriptionState.catalogOnly.rawValue
        try LocalAppSettingIdentity.setValue(PlacesRow.stamp(.now), for: deletion + id, in: context)
        return true
    }

    static func keptAfterUnfollow(_ url: String, in context: ModelContext) throws -> Bool {
        guard let id = ListeningPlacesSubscriptionIdentity.shareableID(url) else { return false }
        if try !LocalAppSettingIdentity.rows(for: deletion + id, in: context).isEmpty { return true }
        let ledger = try load(Self.self, key: key, in: context)
        return ledger?.events[id]?.row.removed == true || ledger?.retainedCatalog?.contains(id) == true
    }

    static func folderKey(_ folder: PodcastFolder) -> String {
        String(folder.createdAt.timeIntervalSinceReferenceDate.bitPattern)
    }

    static func stageDeletion(_ folder: PodcastFolder, in context: ModelContext) throws {
        guard let policy = try load(PlacesOptions.self, key: config, in: context),
              policy.enabled && policy.folders,
              let id = try load(Self.self, key: key, in: context)?.folderIDs[folderKey(folder)] else { return }
        try LocalAppSettingIdentity.setValue(PlacesRow.stamp(.now), for: deletion + id, in: context)
    }
}

struct PlacesReview: Identifiable, Equatable, Sendable {
    let event: PlacesEvent
    let summary: String
    let needsProof: Bool
    var id: String { event.id }
}

/// Short-lived, context-confined graph. No episode, Queue or download fetch.
final class PlacesLibraryStore {
    let context: ModelContext
    let options: PlacesOptions
    let own: String
    let now: Date
    var ledger: PlacesLedger
    private var folders = [String: PodcastFolder]()
    private var podcasts = [String: Podcast]()
    private var blocked = Set<String>()
    private let approvals: Set<String>
    private let excluded: Set<String>
    private var followed: Int
    private var lastFolderPosition = [String: Int]()
    private var outgoing = Set<String>()
    private(set) var pending = [PlacesReview]()
    private(set) var applied = [String]()
    private(set) var deferred = 0
    private(set) var excludedCount = 0

    init(_ context: ModelContext, options: PlacesOptions, own: String, now: Date = .now) throws {
        self.context = context
        self.options = options
        self.own = own
        self.now = now
        ledger = try PlacesLedger.load(PlacesLedger.self, key: PlacesLedger.key, in: context) ?? PlacesLedger()
        // Build 370 did not record the writer. A fresh opt-in cannot prove
        // an unbound ledger belongs to this connection. A continuing reviewed
        // connection keeps its folder IDs and normal same-folder recovery.
        let foreign = ledger.writer.map { $0 != own } ?? (ledger.lastPolicy != nil && !options.reviewed)
        if foreign {
            try PlacesLedger.retire(in: context)
            ledger = try PlacesLedger.load(PlacesLedger.self, key: PlacesLedger.key, in: context) ?? PlacesLedger()
        }
        ledger.writer = own
        approvals = try ListeningPlacesPublicFeedApproval.approvedKeys(in: context)
        excluded = try ListeningPlacesFeedPrivacy.deviceOnlyKeys(in: context)
        let all = try context.fetch(FetchDescriptor<Podcast>())
        followed = all.filter(\.isFollowed).count
        guard options.enabled else { return }
        for show in all {
            guard let id = ListeningPlacesSubscriptionIdentity.shareableID(show.feedURL) else { continue }
            if podcasts[id] != nil || !allowed(show.feedURL) { blocked.insert(id) }
            podcasts[id] = show
        }
        excludedCount = followed - podcasts.filter { $0.value.isFollowed && !blocked.contains($0.key) }.count
        if options.folders {
            let groups = Dictionary(grouping: try context.fetch(FetchDescriptor<PodcastFolder>()), by: PlacesLedger.folderKey)
            for (key, group) in groups where group.count == 1 {
                guard let folder = group.first, PlacesRow.clean(folder.name) != nil else { continue }
                var id = ledger.folderIDs[key] ?? Self.newID()
                while folders[id] != nil { id = Self.newID() }
                ledger.folderIDs[key] = id
                folders[id] = folder
            }
        }
        for (alias, id) in ledger.aliases where blocked.contains(alias) || blocked.contains(id) {
            blocked.formUnion([alias, id])
        }
        let prefix = PlacesLedger.deletion
        for marker in try context.fetch(FetchDescriptor<LocalAppSetting>(predicate: #Predicate { $0.key.starts(with: prefix) })) {
            let id = String(marker.key.dropFirst(prefix.count))
            if !blocked.contains(id), let old = ledger.events[id],
               old.row.feed_url.map({ ListeningPlacesFeedPrivacy.mayShare(feedURL: $0, deviceOnlyKeys: excluded) }) ?? true {
                guard let stamp = PlacesRow.date(marker.value) else { throw ListeningPlacesFileError.unrecognizedDeviceFile }
                let updated = PlacesRow.stamp(ListeningPlacesFormat.nextStamp(now: stamp, after: old.row.time))
                ledger.events[id] = PlacesEvent(row: PlacesRow(id: id, updated_at: updated, deleted: true), source: own)
            }
            context.delete(marker)
        }
        capture()
    }

    private static func newID() -> String { "folder:" + UUID().uuidString.prefix(8).lowercased() }

    private func allowed(_ url: String) -> Bool {
        PlacesRow.safeURL(url) && approvals.contains(ListeningPlacesPublicFeedApproval.key(url))
            && ListeningPlacesFeedPrivacy.mayShare(feedURL: url, deviceOnlyKeys: excluded)
    }

    private func folderID(_ folder: PodcastFolder) -> String? {
        guard let id = ledger.folderIDs[PlacesLedger.folderKey(folder)], folders[id] === folder else { return nil }
        return id
    }

    private func record(_ row: PlacesRow, origin: PlacesEvent? = nil) {
        outgoing.insert(row.id)
        var next = row
        if let origin {
            next.updated_at = origin.row.updated_at
            ledger.events[row.id] = PlacesEvent(row: next, source: origin.source)
        } else if let old = ledger.events[row.id] {
            next.updated_at = old.row.updated_at
            guard next != old.row else { return }
            // Changing disclosure is not a follow. Only compare fields
            // shared on both passes when deciding whether to advance time.
            if let previous = ledger.lastPolicy, !row.folder, !old.row.removed {
                var comparison = next
                if previous.titles != options.titles {
                    comparison.title = old.row.title
                    comparison.artwork_url = old.row.artwork_url
                }
                if previous.folders != options.folders { comparison.folders = old.row.folders }
                if previous.speeds != options.speeds { comparison.prefs = old.row.prefs }
                if comparison == old.row {
                    ledger.events[row.id] = PlacesEvent(row: next, source: old.source)
                    return
                }
            }
            next.updated_at = PlacesRow.stamp(ListeningPlacesFormat.nextStamp(now: now, after: old.row.time))
            ledger.events[row.id] = PlacesEvent(row: next, source: own)
        } else {
            ledger.events[row.id] = PlacesEvent(row: row, source: own)
        }
    }

    private func capture(origins: [String: PlacesEvent] = [:]) {
        for (id, folder) in folders {
            let prior = ledger.events[id]?.row
            let row = PlacesRow(id: id, updated_at: PlacesRow.stamp(min(now, folder.createdAt)),
                                kind: "folder", name: folder.name, parent: folder.parent.flatMap(folderID) ?? ledger.waitingParents[id],
                                sortOrder: origins[id]?.row.sortOrder ?? prior?.sortOrder)
            record(row, origin: origins[id])
        }
        for (id, show) in podcasts where show.isFollowed && !blocked.contains(id) {
            let prior = origins[id]?.row ?? ledger.events[id]?.row
            var ids = [String]()
            if options.folders {
                let memberships = (show.folderMemberships ?? []).sorted {
                    if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                    return ($0.folder.flatMap(folderID) ?? "") < ($1.folder.flatMap(folderID) ?? "")
                }
                for membership in memberships where !membership.isDeleted {
                    if let key = membership.folder.flatMap(folderID), !ids.contains(key) { ids.append(key) }
                }
                // The wire orders folders within a show. Earshot's join
                // orders shows within a folder. Do not transpose the two.
                var present = Set(ids)
                let preferred = (prior?.folders ?? []) + (ledger.events[id]?.row.folders ?? [])
                let ordered = preferred.filter { present.remove($0) != nil }
                ids = ordered + ids.filter { present.contains($0) }
                for (order, key) in (ledger.waitingMemberships[id] ?? []).enumerated()
                where ledger.events[key]?.row.removed != true && !ids.contains(key) {
                    ids.insert(key, at: min(ids.count, order))
                }
            }
            let first = PlacesRow.stamp(min(now, show.createdAt))
            var row = PlacesRow(id: id, updated_at: first, kind: "subscription", feed_url: show.feedURL,
                                alt_urls: Array(Set(((prior?.alt_urls ?? []) + [prior?.feed_url].compactMap { $0 })
                                    .filter { $0 != show.feedURL && allowed($0) })).sorted(),
                                title: options.titles ? PlacesRow.clean(show.title) : nil,
                                private: false, subscribed_at: prior?.subscribed_at ?? first,
                                folders: options.folders ? ids : nil, app_private: prior?.app_private ?? [:])
            row.reviewedNumbers = prior?.reviewedNumbers ?? ledger.events[id]?.row.reviewedNumbers
            if options.titles, let artwork = show.artworkURL, PlacesRow.safeURL(artwork),
               URLComponents(string: artwork)?.host?.lowercased().hasSuffix(".mzstatic.com") == true {
                row.artwork_url = artwork
            }
            if options.speeds, let speed = show.speedOverride, (0.5...4).contains(speed) {
                row.prefs = .init(speed: speed)
            }
            record(row, origin: origins[id])
        }
    }

    func snapshot() throws -> [PlacesRow] {
        guard options.enabled else { return [] }
        ledger.lastPolicy = options
        try PlacesLedger.save(ledger, key: PlacesLedger.key, in: context)
        return ledger.events.values.compactMap { event in
            let row = event.row
            guard !blocked.contains(row.id), !row.folder || options.folders,
                  outgoing.contains(row.id) || row.removed else { return nil }
            if row.removed && !row.folder {
                // Do not emit an orphan identifier when its public proof or
                // local catalog vanished. No peer may create a removal for us.
                guard let show = podcasts[row.id], allowed(show.feedURL) else { return nil }
            }
            return row
        }
    }

    func merge(_ incoming: [PlacesEvent], accepting: [PlacesEvent] = [], limit: Int) throws {
        guard options.enabled else { return }
        var origins = [String: PlacesEvent]()
        var parents = [String: String]()
        var matched = Set<String>()
        let following = try PendingCloudFollowIntent.feedURLs(in: context)
        let unfollowing = try PendingCloudUnfollowIntent.feedURLs(in: context)
        let sorted = incoming.sorted {
            if $0.row.folder != $1.row.folder { return $0.row.folder }
            return $0.beats($1) || (!$1.beats($0) && $0.id < $1.id)
        }
        for event in sorted {
            let row = event.row
            guard event.beats(ledger.dismissed[row.id]) else { continue }
            if row.folder && !options.folders { continue }
            var id = ledger.aliases[row.id] ?? row.id
            if !row.folder && !row.removed {
                let urls = [row.feed_url].compactMap { $0 } + (row.alt_urls ?? [])
                let keys = Set(urls.compactMap { ListeningPlacesSubscriptionIdentity.shareableID($0) })
                let existing = Set(keys.map { ledger.aliases[$0] ?? $0 }.filter { podcasts[$0] != nil })
                guard keys.isDisjoint(with: blocked), existing.count <= 1,
                      urls.allSatisfy({ ListeningPlacesFeedPrivacy.mayShare(feedURL: $0, deviceOnlyKeys: excluded) })
                else { deferred += 1; continue }
                // An unverified redirect is not authority to edit another
                // verified show merely by listing its URL in alt_urls.
                if let match = existing.first, match != row.id, let url = row.feed_url, !allowed(url) {
                    pending.append(.init(event: event, summary: "Verify redirected feed", needsProof: true))
                    continue
                }
                id = existing.first ?? id
            }
            guard !blocked.contains(id), matched.insert(id).inserted,
                  event.beats(ledger.events[id]), event.beats(ledger.dismissed[id]) else { continue }
            let show = podcasts[id]
            let folder = folders[id]
            if row.removed && show == nil && folder == nil {
                ledger.dismissed[id] = event
                continue
            }
            if row.removed, let show, show.createdAt > row.time { continue }
            if row.removed, let show,
               following.contains(FeedURLIdentity.canonical(show.feedURL)) {
                deferred += 1
                continue
            }
            let needsProof = !row.folder && !row.removed && show == nil && !(row.feed_url.map(allowed) ?? false)
            let action = row.folder ? (row.removed ? "Remove folder" : "Save folder") :
                (row.removed ? "Stop following" : (show?.isFollowed == true ? "Update" : "Follow"))
            let label = row.name ?? folder?.name ?? show?.title ?? row.title ?? row.feed_url ?? "Podcast"
            let summary = "\(action) \(label)"
            let needsReview = row.reviewedNumbers != nil && row.reviewedNumbers != ledger.events[id]?.row.reviewedNumbers
            let auto = options.reviewed && !needsReview && (row.removed ? options.automaticUnfollows && !row.folder : options.automaticFollows)
            guard !needsProof, accepting.contains(event) || auto else {
                pending.append(.init(event: event, summary: summary, needsProof: needsProof))
                continue
            }
            if row.folder {
                if row.removed, let folder {
                    guard (folder.episodeMemberships ?? []).isEmpty,
                          (folder.children ?? []).allSatisfy({ folderID($0) != nil }),
                          (folder.memberships ?? []).allSatisfy({ member in
                              guard let show = member.podcast else { return false }
                              return show.isFollowed && allowed(show.feedURL)
                          }) else { deferred += 1; continue }
                    folders.removeValue(forKey: id)
                    ledger.folderIDs.removeValue(forKey: PlacesLedger.folderKey(folder))
                    context.delete(folder)
                } else if let name = row.name {
                    let target = folder ?? PodcastFolder(name: name)
                    if folder == nil { context.insert(target) }
                    target.name = name
                    folders[id] = target
                    ledger.folderIDs[PlacesLedger.folderKey(target)] = id
                    ledger.waitingParents.removeValue(forKey: id)
                    if let parent = row.parent { parents[id] = parent }
                    else { target.parent = nil }
                }
            } else if row.removed, let show {
                let wasFollowed = show.isFollowed
                show.subscriptionStateRaw = PodcastSubscriptionState.catalogOnly.rawValue
                if wasFollowed { followed -= 1 }
            } else if let url = row.feed_url {
                if show?.isFollowed != true {
                    guard !unfollowing.contains(FeedURLIdentity.canonical(show?.feedURL ?? url))
                    else { deferred += 1; continue }
                    guard followed < limit else { deferred += 1; continue }
                    followed += 1
                }
                let artwork = row.artwork_url.flatMap {
                    URLComponents(string: $0)?.host?.lowercased().hasSuffix(".mzstatic.com") == true ? $0 : nil
                }
                let target = show ?? Podcast(feedURL: url, title: row.title ?? url, artworkURL: artwork,
                    createdAt: min(now, row.subscribed_at.flatMap(PlacesRow.date) ?? row.time))
                if show == nil { context.insert(target) }
                target.subscriptionStateRaw = nil
                podcasts[id] = target
                if options.speeds, let speed = row.prefs?.speed { target.speedOverride = speed }
                if options.folders, var ids = row.folders {
                    if event.singleFolder == true && ids.count == 1 {
                        for extra in (ledger.events[id]?.row.folders ?? []).dropFirst()
                        where !ids.contains(extra) { ids.append(extra) }
                    }
                    try applyMemberships(ids, to: target)
                    ledger.waitingMemberships[id] = ids.contains { folders[$0] == nil } ? ids : nil
                }
                for alias in ([url] + (row.alt_urls ?? [])).filter(allowed) {
                    if let other = ListeningPlacesSubscriptionIdentity.shareableID(alias), other != id {
                        ledger.aliases[other] = id
                    }
                }
            }
            if row.removed {
                ledger.events[id] = PlacesEvent(row: PlacesRow(id: id, updated_at: row.updated_at, deleted: true), source: event.source)
            }
            origins[id] = event
            applied.append(summary)
        }
        for (id, parent) in ledger.waitingParents where parents[id] == nil {
            parents[id] = parent
        }
        for id in parents.keys.sorted() {
            guard let parent = parents[id], let target = folders[id] else { continue }
            guard let destination = folders[parent] else {
                target.parent = nil
                ledger.waitingParents[id] = ledger.events[parent]?.row.removed == true ? nil : parent
                deferred += 1
                continue
            }
            ledger.waitingParents.removeValue(forKey: id)
            var cursor: PodcastFolder? = destination
            var seen: Set<ObjectIdentifier> = [ObjectIdentifier(target)]
            while let node = cursor, seen.insert(ObjectIdentifier(node)).inserted { cursor = node.parent }
            if cursor == nil { target.parent = destination }
            else { deferred += 1 }
        }
        for (id, ids) in ledger.waitingMemberships where !blocked.contains(id) && origins[id] == nil {
            guard let show = podcasts[id], show.isFollowed, ids.allSatisfy({ folders[$0] != nil }) else { continue }
            // Complete a previously accepted relation without removing edits
            // the listener made while waiting for another folder to arrive.
            let linked = Set((show.folderMemberships ?? []).compactMap { $0.folder.flatMap(folderID) })
            for key in ids where !linked.contains(key) {
                appendMembership(key, to: show)
            }
            ledger.waitingMemberships[id] = nil
        }
        capture(origins: origins)
    }

    private func applyMemberships(_ ids: [String], to show: Podcast) throws {
        var remaining = Set(ids)
        for member in show.folderMemberships ?? [] {
            guard let id = member.folder.flatMap(folderID) else { continue }
            if remaining.remove(id) != nil { continue }
            if let key = ListeningPlacesSubscriptionIdentity.shareableID(show.feedURL),
                    ledger.events[key]?.row.folders?.contains(id) == true { context.delete(member) }
        }
        for id in ids where remaining.remove(id) != nil { appendMembership(id, to: show) }
    }

    private func appendMembership(_ id: String, to show: Podcast) {
        guard let folder = folders[id] else { deferred += 1; return }
        let last = lastFolderPosition[id] ?? folder.memberships?.map(\.sortOrder).max() ?? -1
        let position = last == Int.max ? last : last + 1
        lastFolderPosition[id] = position
        context.insert(FolderMembership(folder: folder, podcast: show, sortOrder: position))
    }
}
