import Foundation
import CryptoKit

struct PlacesOptions: Codable, Equatable, Sendable {
    var enabled = false
    var folders = false
    var speeds = false
    var titles = false
    var deviceLabel = false
    var automaticFollows = false
    var automaticUnfollows = false
    var reviewed = false
    // A previous publication may still need withdrawing while review is pending.
    var pendingExpansion: Bool?
}

/// Only the typed projection can cross back into a shared file.
struct PlacesRow: Codable, Equatable, Identifiable, Sendable {
    struct Preferences: Codable, Equatable { let speed: Double? }
    struct Cast: Codable, Equatable { let is_favorite: Bool }
    var id: String
    var updated_at: String
    var kind: String?
    var deleted: Bool?
    var name: String?
    var parent: String?
    var sortOrder: Int?
    var feed_url: String?
    var alt_urls: [String]?
    var title: String?
    var artwork_url: String?
    var `private`: Bool?
    var subscribed_at: String?
    var folders: [String]?
    var prefs: Preferences?
    var app_private: [String: Cast]?
    // Local representation only. These keys are flattened on publication.
    var reviewedNumbers: [String: Int]?
    var folder: Bool { id.hasPrefix("folder:") }
    var removed: Bool { deleted == true }
    var time: Date { Self.date(updated_at) ?? .distantPast }

    static func date(_ value: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
            ?? (try? Date.ISO8601FormatStyle().parse(value))
    }

    static func stamp(_ date: Date) -> String {
        date.ISO8601Format(.init(includingFractionalSeconds: true))
    }

    static func validFolder(_ id: String) -> Bool {
        id.wholeMatch(of: /folder:(?:[a-f0-9]{8}|[a-f0-9]{16})/) != nil
    }

    static func safeURL(_ raw: String) -> Bool {
        guard raw.utf8.count <= 4096, !ListeningPlacesSubscriptionIdentity.isPrivate(raw),
              let url = URLComponents(string: raw), url.scheme?.lowercased() == "https",
              url.query == nil, url.fragment == nil, let host = url.host,
              host.contains("."), !host.hasSuffix(".local"), !host.hasSuffix(".internal"),
              host.contains(where: \.isLetter) else { return false }
        return true
    }

    static func clean(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= 512, !text.contains("://"),
              !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }
        return text
    }

    static func decode(_ value: Any, now: Date, written: Date) -> Self? {
        guard var raw = value as? [String: Any], let id = raw["id"] as? String,
              validFolder(id) || id.wholeMatch(of: /sub:[a-f0-9]{16}/) != nil else { return nil }
        raw.removeValue(forKey: "reviewedNumbers")
        let bag = raw.removeValue(forKey: "app_private") as? [String: Any]
        guard let bytes = try? JSONSerialization.data(withJSONObject: raw),
              var row = try? JSONDecoder().decode(Self.self, from: bytes),
              let at = date(row.updated_at), at >= Date(timeIntervalSince1970: 0),
              row.kind == nil || row.kind == (row.folder ? "folder" : "subscription"),
              row.private != true else { return nil }
        if at > now.addingTimeInterval(86400) {
            guard written <= now.addingTimeInterval(86400) else { return nil }
            row.updated_at = stamp(written)
        }
        if row.removed { return Self(id: id, updated_at: row.updated_at, deleted: true) }
        if row.folder {
            guard let name = clean(row.name), row.parent.map(validFolder) ?? true,
                  row.parent != id else { return nil }
            return Self(id: id, updated_at: row.updated_at, kind: "folder", name: name,
                        parent: row.parent, sortOrder: row.sortOrder)
        }
        guard row.private == false, let url = row.feed_url, safeURL(url),
              ListeningPlacesSubscriptionIdentity.shareableID(url) == id,
              (row.alt_urls ?? []).count <= 100, (row.alt_urls ?? []).allSatisfy(safeURL),
              (row.folders ?? []).count <= 100, (row.folders ?? []).allSatisfy(validFolder),
              row.prefs?.speed.map({ (0.5...4).contains($0) }) ?? true else { return nil }
        if let stamp = row.subscribed_at, date(stamp) == nil { return nil }
        if let cast = bag?["quill-cast"] as? [String: Any],
           let bytes = try? JSONSerialization.data(withJSONObject: cast),
           let known = try? JSONDecoder().decode(Cast.self, from: bytes) {
            row.app_private = ["quill-cast": known]
        }
        // Only human-reviewable ordering metadata may cross the boundary.
        // Never relay arbitrary bags, URLs, credentials or text from peers.
        var extras = [String: Int]()
        for (key, value) in raw where key.wholeMatch(of: /[a-z]{2,14}_(?:order|rank|index)/) != nil {
            guard !["token", "user", "private", "secret", "auth", "password", "key", "account"].contains(where: key.contains),
                  let bytes = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed),
                  let number = try? JSONDecoder().decode(Int.self, from: bytes),
                  (0...9999).contains(number) else { continue }
            extras[key] = number
        }
        if !extras.isEmpty && extras.count <= 4 { row.reviewedNumbers = extras }
        row.title = clean(row.title)
        row.artwork_url = row.artwork_url.flatMap { safeURL($0) ? $0 : nil }
        return row
    }
}

struct PlacesEvent: Codable, Equatable, Identifiable, Sendable {
    var row: PlacesRow
    var source: String
    var singleFolder: Bool? = nil
    var id: String { row.id }
    var rank: String { (row.removed ? "1" : "0") + source }
    func beats(_ old: Self?) -> Bool {
        guard let old else { return true }
        if row.time != old.row.time { return row.time > old.row.time }
        return rank > old.rank
    }

    static func read(_ files: [ListeningPlacesOtherDeviceRead.File], own: String, now: Date) -> [Self] {
        scan(files, own: own, now: now).events
    }

    struct Scan: Sendable {
        var events = [PlacesEvent]()
        var stale = 0
        var invalid = 0
        var conflicts = 0
    }

    static func scan(_ files: [ListeningPlacesOtherDeviceRead.File], own: String, now: Date) -> Scan {
        var result = Scan()
        var winners = [String: Self]()
        var uncertain = Set<String>()
        for file in files {
            let peer = String(file.fileName.dropLast(5))
            guard peer != own, peer.wholeMatch(of: /[a-f0-9]{8}/) != nil,
                  file.fileName == peer + ".json",
                  let parsed = try? ListeningPlacesInboundParser.parse(data: file.data, now: now),
                  parsed.deviceID == peer,
                  let root = try? JSONSerialization.jsonObject(with: file.data) as? [String: Any],
                  let records = root["records"] as? [Any], records.count <= 1000 else {
                result.invalid += 1
                continue
            }
            guard !parsed.isStale else { result.stale += 1; continue }
            var events = [PlacesRow]()
            var incomplete = false
            for record in records {
                guard let fields = record as? [String: Any] else { continue }
                let kind = fields["kind"] as? String
                let id = fields["id"] as? String ?? ""
                guard id.hasPrefix("sub:") || id.hasPrefix("folder:")
                    || kind == "subscription" || kind == "folder" else { continue }
                guard let row = PlacesRow.decode(record, now: now, written: parsed.writtenAt) else {
                    // A rejected follow can be newer than another writer's removal.
                    // Never choose an older event by default, even in reverse file order.
                    uncertain.insert(id)
                    incomplete = true
                    continue
                }
                events.append(row)
            }
            if incomplete { result.invalid += 1 }
            for (id, rows) in Dictionary(grouping: events, by: \.id) {
                guard let newest = rows.max(by: { $0.time < $1.time }),
                      !rows.contains(where: { $0.time == newest.time && $0 != newest }) else {
                    uncertain.insert(id)
                    result.conflicts += 1
                    continue
                }
                let event = Self(row: newest, source: peer, singleFolder: parsed.app.hasPrefix("quill-cast/"))
                if event.beats(winners[id]) { winners[id] = event }
            }
        }
        result.events = winners.values.filter { !uncertain.contains($0.id) }.sorted { $0.id < $1.id }
        return result
    }
}

enum PlacesPublication {
    static func digest(_ data: Data) -> String {
        Data(SHA256.hash(data: data)).base64EncodedString()
    }

    // Stable Cast creates roots first, then processes descendants in file order.
    // Walk each ancestry once. Missing parents and cycles cannot stall output.
    private static func publicationOrder(_ records: [[String: Any]]) -> [[String: Any]] {
        let ordered = records.sorted { ($0["id"] as? String ?? "") < ($1["id"] as? String ?? "") }
        var folders = [String: Int]()
        for (index, row) in ordered.enumerated() {
            if let id = row["id"] as? String, id.hasPrefix("folder:") { folders[id] = index }
        }
        guard !folders.isEmpty else { return ordered }
        var visited = Set<Int>()
        var result = [[String: Any]]()
        for start in ordered.indices where !visited.contains(start) {
            var chain = [Int]()
            var index = start
            while visited.insert(index).inserted {
                chain.append(index)
                guard let parent = ordered[index]["parent"] as? String,
                      let next = folders[parent] else { break }
                index = next
            }
            for item in chain.reversed() { result.append(ordered[item]) }
        }
        return result
    }

    static func compose(_ episodes: Data, rows: [PlacesRow], label: Bool, prior: Data?) throws -> Data? {
        guard var file = try JSONSerialization.jsonObject(with: episodes) as? [String: Any],
              var records = file["records"] as? [[String: Any]] else { throw ListeningPlacesFileError.unrecognizedDeviceFile }
        if label { file["device_label"] = "Earshot iOS" }
        guard let library = try JSONSerialization.jsonObject(with: JSONEncoder().encode(rows)) as? [[String: Any]]
        else { throw ListeningPlacesInboundParseError.invalidFile }
        for var row in library {
            if let fields = row.removeValue(forKey: "reviewedNumbers") as? [String: Int] {
                for (key, number) in fields where row[key] == nil { row[key] = number }
            }
            records.append(row)
        }
        if records.count > 1000 {
            let times = records.map { PlacesRow.date($0["updated_at"] as? String ?? "") ?? .distantPast }
            records = records.indices.sorted {
                if times[$0] != times[$1] { return times[$0] > times[$1] }
                return (records[$0]["id"] as? String ?? "") < (records[$1]["id"] as? String ?? "")
            }.prefix(1000).map { records[$0] }
        }
        file["records"] = publicationOrder(records)
        if let prior, var old = try JSONSerialization.jsonObject(with: prior) as? [String: Any] {
            old["written_at"] = file["written_at"]
            if NSDictionary(dictionary: old).isEqual(to: file) { return nil }
        }
        let result = try JSONSerialization.data(withJSONObject: file, options: [.sortedKeys, .withoutEscapingSlashes])
        guard result.count <= ListeningPlacesInboundParser.maximumFileBytes else { throw ListeningPlacesInboundParseError.tooLarge }
        return result
    }
}

/// JSONSerialization otherwise silently picks one of two conflicting consent,
/// timestamp or identity fields. Decode escaped keys before comparing them.
enum PlacesJSONKeys {
    static func unambiguous(_ data: Data) -> Bool {
        let bytes = Array(data)
        var objects = [Set<String>]()
        var i = 0
        var depth = 0
        while i < bytes.count {
            switch bytes[i] {
            case 123, 91:
                depth += 1
                guard depth <= 32 else { return false }
                if bytes[i] == 123 { objects.append([]) }
            case 125, 93:
                depth -= 1
                if bytes[i] == 125, objects.popLast() == nil { return false }
            case 34:
                let start = i
                i += 1
                while i < bytes.count && bytes[i] != 34 {
                    if bytes[i] == 92 { i += 1 }
                    i += 1
                }
                guard i < bytes.count else { return false }
                var j = i + 1
                while j < bytes.count && [9, 10, 13, 32].contains(bytes[j]) { j += 1 }
                if j < bytes.count && bytes[j] == 58 {
                    guard !objects.isEmpty,
                          let key = try? JSONDecoder().decode(String.self, from: Data(bytes[start...i])),
                          objects[objects.count - 1].insert(key).inserted else { return false }
                }
            default: break
            }
            i += 1
        }
        return depth == 0 && objects.isEmpty
    }
}
