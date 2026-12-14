import Foundation

/// OPML import/export for podcast subscriptions. Export builds an OPML 2.0
/// document from podcasts; ``feedURLs(from:)`` extracts `xmlUrl`s from an
/// imported document (used by F10 import).
enum OPMLDocument {

    /// An OPML 2.0 document listing each podcast's feed URL.
    static func export(_ podcasts: [(title: String, feedURL: String)]) -> String {
        let outlines = podcasts.map { podcast in
            let title = escape(podcast.title)
            return "    <outline type=\"rss\" text=\"\(title)\" title=\"\(title)\" xmlUrl=\"\(escape(podcast.feedURL))\"/>"
        }.joined(separator: "\n")
        return document(body: outlines)
    }

    /// A single podcast feed in the export tree. Value type so export stays free
    /// of SwiftData; the data layer maps its `Podcast`s onto these.
    struct OPMLFeed: Equatable, Sendable {
        let title: String
        let feedURL: String
    }

    /// A folder in the export tree: its display name, the feeds filed **directly**
    /// in it (not in a subfolder), and its nested subfolders. Recursive so an
    /// arbitrarily deep folder hierarchy round-trips through nested `<outline>`
    /// groups. New in folders phase 3 (#764).
    struct OPMLFolderNode: Equatable, Sendable {
        let name: String
        let feeds: [OPMLFeed]
        let children: [OPMLFolderNode]
    }

    /// An OPML 2.0 document that preserves the user's folder hierarchy: each folder
    /// becomes a group `<outline text="Folder">` containing its own feeds and then
    /// its subfolders (recursively), and the `unfiled` podcasts are written as a
    /// flat list at the top level. This is the export the app wires to "Export
    /// podcasts (OPML)" so a user's structure round-trips (import → export → import
    /// is stable). Empty folders emit an empty group and simply drop out on
    /// re-import, since ``groups(from:)`` only surfaces folders that hold feeds.
    static func export(folders: [OPMLFolderNode], unfiled: [OPMLFeed]) -> String {
        var lines: [String] = []
        for folder in folders {
            lines.append(contentsOf: outlineLines(for: folder, depth: 1))
        }
        for feed in unfiled {
            lines.append(feedLine(for: feed, depth: 1))
        }
        return document(body: lines.joined(separator: "\n"))
    }

    /// Wraps a pre-rendered `<body>` in the shared OPML 2.0 envelope so the flat and
    /// nested exports produce byte-identical heads and framing.
    private static func document(body: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head>
            <title>Earshot Podcasts</title>
          </head>
          <body>
        \(body)
          </body>
        </opml>
        """
    }

    /// Renders a folder group and everything nested inside it. `depth` is measured
    /// in two-space indent steps below `<body>` (top-level folders sit at depth 1,
    /// i.e. four spaces, matching the flat export's outline indentation).
    private static func outlineLines(for folder: OPMLFolderNode, depth: Int) -> [String] {
        let pad = String(repeating: "  ", count: depth + 1)
        let name = escape(folder.name)
        var lines = ["\(pad)<outline text=\"\(name)\" title=\"\(name)\">"]
        for feed in folder.feeds {
            lines.append(feedLine(for: feed, depth: depth + 1))
        }
        for child in folder.children {
            lines.append(contentsOf: outlineLines(for: child, depth: depth + 1))
        }
        lines.append("\(pad)</outline>")
        return lines
    }

    /// Renders one feed outline at the given `depth`.
    private static func feedLine(for feed: OPMLFeed, depth: Int) -> String {
        let pad = String(repeating: "  ", count: depth + 1)
        let title = escape(feed.title)
        return "\(pad)<outline type=\"rss\" text=\"\(title)\" title=\"\(title)\" xmlUrl=\"\(escape(feed.feedURL))\"/>"
    }

    /// Extracts feed URLs (`xmlUrl=`) from an OPML document. Order-preserving and
    /// de-duplicated. Lenient: works on any OPML regardless of nesting.
    static func feedURLs(from opml: String) -> [String] {
        var urls: [String] = []
        var seen = Set<String>()
        // Match xmlUrl="..." (single or double quotes).
        let pattern = #"xmlUrl\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return []
        }
        let range = NSRange(opml.startIndex..., in: opml)
        for match in regex.matches(in: opml, range: range) {
            guard let r = Range(match.range(at: 1), in: opml) else { continue }
            let url = unescape(String(opml[r])).trimmingCharacters(in: .whitespacesAndNewlines)
            if !url.isEmpty, seen.insert(url).inserted {
                urls.append(url)
            }
        }
        return urls
    }

    /// A feed group from an imported OPML: feeds nested inside a folder outline
    /// carry that folder's name; top-level feeds are ungrouped (`folder == nil`).
    struct OPMLGroup: Equatable, Sendable {
        let folder: String?
        let feedURLs: [String]
    }

    /// Parses OPML into folder groups, mapping a nested outline (one with child
    /// outlines and no `xmlUrl`) to a folder. Falls back gracefully on malformed
    /// input. Used by F10 import.
    static func groups(from opml: String) -> [OPMLGroup] {
        validatedGroups(from: opml) ?? []
    }

    /// Returns nil for an incomplete document or a non-OPML XML document.
    /// A valid OPML body with no outlines returns an empty array.
    static func validatedGroups(from opml: String) -> [OPMLGroup]? {
        guard let entries = validatedEntries(from: opml) else { return nil }
        var order: [String?] = []
        var grouped: [String?: [String]] = [:]
        for entry in entries {
            let folder = entry.path.last
            if grouped[folder] == nil { order.append(folder) }
            grouped[folder, default: []].append(entry.sourceURL)
        }
        return order.map { OPMLGroup(folder: $0, feedURLs: grouped[$0] ?? []) }
    }

    /// A canonical feed URL is the identity used by the bulk subscriber.
    /// Do not display private feed URLs or use them as accessibility labels.
    struct Entry: Identifiable, Equatable, Sendable {
        let id: String
        let sourceURL: String
        let title: String
        var path: [String]
    }

    static func validatedEntries(from opml: String) -> [Entry]? {
        let parser = XMLParser(data: Data(opml.utf8))
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        let delegate = OPMLGroupParser()
        parser.delegate = delegate
        guard parser.parse(), delegate.hasOPMLRoot, delegate.hasBody else { return nil }
        return delegate.entries
    }

    /// Produce a complete, retryable document containing only confirmed rows.
    /// Adjacent paths share their prefix. Reopened paths keep file order.
    static func selectedDocument(_ entries: [Entry], ids: Set<String>) -> Data? {
        var lines: [String] = []
        var open: [String] = []
        for entry in entries where ids.contains(entry.id) {
            let common = zip(open, entry.path).prefix { $0 == $1 }.count
            lines += Array(repeating: "</outline>", count: open.count - common)
            for component in entry.path.dropFirst(common) {
                lines.append("<outline text=\"\(escape(component))\">")
            }
            open = entry.path
            lines.append(feedLine(for: OPMLFeed(title: entry.title, feedURL: entry.sourceURL), depth: 0))
        }
        guard !lines.isEmpty else { return nil }
        lines += Array(repeating: "</outline>", count: open.count)
        return Data(document(body: lines.joined(separator: "\n")).utf8)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }
}

/// Builds folder groups from OPML outline nesting. A feed (`xmlUrl`) is assigned
/// to the nearest enclosing named container outline, or ungrouped at top level.
private final class OPMLGroupParser: NSObject, XMLParserDelegate {
    private var folderStack: [String] = []
    private var elementIsFolder: [Bool] = []
    private(set) var entries: [OPMLDocument.Entry] = []
    private var positions: [String: Int] = [:]
    /// Only the body and its nested outlines may contain importable outlines.
    private var importableParents: [Bool] = []
    private(set) var hasOPMLRoot = false
    private(set) var hasBody = false

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = elementName.lowercased()
        if importableParents.isEmpty { hasOPMLRoot = name == "opml" }
        let isBody = importableParents.count == 1 && hasOPMLRoot && name == "body"
        if isBody { hasBody = true }
        let isOutline = name == "outline" && importableParents.last == true
        importableParents.append(isBody || isOutline)
        guard isOutline else { return }
        let url = (attributeDict["xmlUrl"] ?? attributeDict["xmlurl"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let outlineName = [attributeDict["text"], attributeDict["title"]]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        if let url, !url.isEmpty {
            elementIsFolder.append(false)
            let id = FeedURLIdentity.canonical(url)
            guard !id.isEmpty else { return }
            if let index = positions[id] {
                // As before, the first named folder wins, even if an earlier
                // occurrence of this feed was unfiled.
                if entries[index].path.isEmpty { entries[index].path = folderStack }
                return
            }
            positions[id] = entries.count
            let fallback = URLComponents(string: id)?.host ?? "Untitled podcast"
            entries.append(.init(id: id, sourceURL: url, title: outlineName ?? fallback, path: folderStack))
        } else {
            if let outlineName { folderStack.append(outlineName) }
            elementIsFolder.append(outlineName != nil)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let isImportable = importableParents.popLast() ?? false
        guard elementName.lowercased() == "outline", isImportable else { return }
        if elementIsFolder.popLast() == true, !folderStack.isEmpty {
            folderStack.removeLast()
        }
    }
}
