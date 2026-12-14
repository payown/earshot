import Foundation

extension FeedRepair {
    struct Verified: Sendable {
        let candidate: Candidate
        let feed: ParsedFeed
    }

    struct Input: Sendable {
        let source: String
        let title: String
        let website: String?
        let episodes: [EpisodeInfo]
        let repair: FeedRepair
        let deviceOnly: Bool

        init(_ show: Podcast, repair: FeedRepair, deviceOnly: Bool) {
            source = show.feedURL
            title = show.title
            website = show.websiteURL
            episodes = (show.episodes ?? []).map(EpisodeInfo.init)
            self.repair = repair
            self.deviceOnly = deviceOnly
        }

        var current: String { repair.destination ?? source }
        var isPrivate: Bool {
            deviceOnly || !Search.publicURL(source) || !Search.publicURL(current)
        }
    }

    /// No identifiers, feed addresses, raw HTTP errors or private titles in
    /// shareable text. On-device details are presented separately.
    func report(index: Int) -> String {
        let summary = candidates.map {
            "\($0.confidence.rawValue). \($0.evidence). \($0.matches) of \($0.total) episodes matched." +
            ($0.privateSwitch ? " Private to public. Review before updating." : "")
        }
        return (["Podcast \(index)", status.map { "HTTP \($0)" } ?? "Listener requested a check"] +
                (summary.isEmpty ? ["No new address found"] : summary)).joined(separator: "\n")
    }

    struct Search: Sendable {
        struct Source: Sendable {
            let address: String
            var appleID: Int?
        }
        var directory: @Sendable (String, Int?) async throws -> [Source] = directoryFeeds
        var advertised: @Sendable (String) async -> [Source] = siteFeeds
        var fetch: @Sendable (String) async throws -> ParsedFeed = loadFeed
        var playable: @Sendable (String) async -> Bool = checkMedia

        static func publicURL(_ raw: String) -> Bool {
            guard !ListeningPlacesSubscriptionIdentity.isPrivate(raw),
                  let url = URLComponents(string: raw), let host = url.host?.lowercased(),
                  host.contains("."), host.contains(where: \.isLetter),
                  !host.hasSuffix(".local"), !host.hasSuffix(".internal"),
                  ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  url.query == nil, url.fragment == nil, url.port == nil else { return false }
            let path = url.path.lowercased()
            guard !["token", "auth", "secret", "private", "password", "subscriber", "access_key"]
                .contains(where: path.contains) else { return false }
            return !path.split(separator: "/").contains {
                $0.count >= 24 && $0.contains(where: \.isNumber) && $0.contains(where: \.isLetter)
            }
        }

        static func safeTitle(_ title: String) -> Bool {
            !title.isEmpty && title.count <= 140 &&
            title.range(of: #"[:/@?=&]|[A-Za-z0-9_-]{24,}"#, options: .regularExpression) == nil
        }

        func find(_ input: Input, manualTitle: String? = nil) async throws -> [Candidate] {
            let title = manualTitle ?? input.title
            guard !input.isPrivate, Self.safeTitle(title), title != "Untitled podcast",
                  title != URL(string: input.current)?.host else { throw Problem.unsafe }
            var incomplete = false
            var sources: [Source] = []
            do { sources = try await directory(title, input.repair.appleID) }
            catch { incomplete = true }
            if let site = input.website, Self.publicURL(site) {
                let linked = await advertised(site)
                let fixed = sources.filter { $0.appleID != nil && $0.appleID == input.repair.appleID }
                sources = Array(fixed.prefix(1)) + Array(linked.prefix(3)) + sources
            }
            var seen: Set<String> = []
            var result: [Candidate] = []
            for source in sources.prefix(10) {
                if Task.isCancelled { return [] }
                guard !FeedURLIdentity.matches(input.current, source.address),
                      !FeedURLIdentity.matches(input.source, source.address),
                      seen.insert(FeedURLIdentity.canonical(source.address)).inserted else { continue }
                do {
                    let verified = try await validate(source, for: input, manual: manualTitle != nil)
                    result.append(verified.candidate)
                } catch Problem.unrelated { continue }
                catch { incomplete = true }
                if result.count == 5 { break }
            }
            if result.isEmpty && incomplete { throw Problem.incomplete }
            return result.sorted { $0.bulkEligible && !$1.bulkEligible }
        }

        func validate(_ source: Source, for input: Input, manual: Bool) async throws -> Verified {
            let url = FeedURLIdentity.canonical(source.address)
            guard Self.publicURL(url), !FeedURLIdentity.matches(input.current, url),
                  !FeedURLIdentity.matches(input.source, url), manual || !input.isPrivate else { throw Problem.unsafe }
            let parsed = try await fetch(url)
            try Task.checkCancellation()
            let title = normalized(parsed.title)
            let previous = normalized(input.title)
            let site = parsed.websiteURL.flatMap { URL(string: $0)?.host?.lowercased() }
            let sameSite = site != nil && site == input.website.flatMap { URL(string: $0)?.host?.lowercased() } &&
                parsed.websiteURL.flatMap { URL(string: $0)?.path } == input.website.flatMap { URL(string: $0)?.path }
            let sameID = source.appleID != nil && source.appleID == input.repair.appleID
            let sameGUID = parsed.podcastGUID?.isEmpty == false && parsed.podcastGUID == input.repair.podcastGUID
            let closeTitle = !title.isEmpty && !previous.isEmpty && (title == previous ||
                (min(title.count, previous.count) >= 12 && (title.hasPrefix(previous) || previous.hasPrefix(title)) &&
                 Double(min(title.count, previous.count)) / Double(max(title.count, previous.count)) >= 0.8))
            let confidence: Candidate.Confidence
            let evidence: String
            if !input.isPrivate && (sameGUID || sameID) {
                confidence = closeTitle ? .suggested : .possible
                evidence = (sameGUID ? "Same podcast GUID" : "Same Apple Podcasts ID") +
                    (closeTitle ? " and similar title" : " with a changed title")
            } else if !input.isPrivate && sameSite && closeTitle {
                confidence = .suggested
                evidence = "Similar title and the same publisher website"
            } else if manual {
                confidence = .manual
                evidence = "Listener choice without corroborating identity"
            } else { throw Problem.unrelated }
            let recent = parsed.episodes.sorted { ($0.pubDate ?? .distantPast) > ($1.pubDate ?? .distantPast) }.prefix(3)
            guard let episode = recent.first, await playable(episode.audioURL) else { throw Problem.invalid }
            try Task.checkCancellation()
            let count = matches(input.episodes, parsed.episodes).count
            let candidate = Candidate(
                id: url, title: parsed.title, author: parsed.author, website: parsed.websiteURL,
                recent: recent.map(\.title), media: episode.audioURL, confidence: confidence,
                evidence: evidence, matches: count, total: input.episodes.count,
                privateSwitch: input.isPrivate, appleID: source.appleID, podcastGUID: parsed.podcastGUID
            )
            return Verified(candidate: candidate, feed: parsed)
        }

        private static func directoryFeeds(_ title: String, _ id: Int?) async throws -> [Source] {
            struct Response: Decodable {
                struct Row: Decodable { let collectionId: Int?; let feedUrl: String? }
                let results: [Row]
            }
            var result: [Source] = []
            if let id, let data = try? await read("https://itunes.apple.com/lookup?id=\(id)", limit: 512_000),
               let rows = try? JSONDecoder().decode(Response.self, from: data).results {
                result = rows.compactMap { row in row.feedUrl.map { Source(address: $0, appleID: row.collectionId) } }
            }
            guard case let .results(rows) = await ITunesSearchService().search(title) else {
                if result.isEmpty { throw Problem.incomplete }
                return result
            }
            result += rows.map { Source(address: $0.feedURL, appleID: $0.appleID) }
            return result
        }

        private static func siteFeeds(_ site: String) async -> [Source] {
            guard let base = URL(string: site), let data = try? await read(site, limit: 1_000_000),
                  let html = String(data: data, encoding: .utf8),
                  let pattern = try? NSRegularExpression(pattern: #"(?i)<link\b[^>]*>"#),
                  let href = try? NSRegularExpression(pattern: #"(?i)\bhref\s*=\s*['"]([^'"]+)['"]"#) else { return [] }
            return pattern.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
                let tag = (html as NSString).substring(with: match.range)
                guard tag.localizedCaseInsensitiveContains("alternate"),
                      tag.localizedCaseInsensitiveContains("rss+xml") || tag.localizedCaseInsensitiveContains("atom+xml"),
                      let value = href.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
                      let url = URL(string: (tag as NSString).substring(with: value.range(at: 1)), relativeTo: base)
                else { return nil }
                return Source(address: url.absoluteURL.absoluteString)
            }
        }

        private static func loadFeed(_ address: String) async throws -> ParsedFeed {
            let data = try await read(address, limit: 12_000_000)
            guard let parsed = RSSParser().parse(data), !parsed.episodes.isEmpty else { throw Problem.invalid }
            return parsed
        }

        private static func checkMedia(_ address: String) async -> Bool {
            guard let bytes = try? await read(address, limit: 512, media: true) else { return false }
            return !bytes.isEmpty
        }

        /// Anonymous, bounded probes. Do not follow a candidate to another
        /// host or log a response body, challenge, or redirected location.
        private static func read(_ address: String, limit: Int, media: Bool = false) async throws -> Data {
            guard let url = URL(string: address), url.scheme == "https", url.user == nil, url.password == nil,
                  let host = url.host, publicURL("https://\(host)/") else { throw Problem.unsafe }
            let session = AnonymousVerifiedDirectoryFeed.makeSession()
            defer { session.invalidateAndCancel() }
            var request = URLRequest(url: url, timeoutInterval: 8)
            if media { request.setValue("bytes=0-511", forHTTPHeaderField: "Range") }
            let proof = NoRedirectNetworkProof()
            let (bytes, response) = try await session.bytes(for: request, delegate: proof)
            defer { bytes.task.cancel() }
            guard !proof.wasDiverted, let http = response as? HTTPURLResponse,
                  [200, 206].contains(http.statusCode) else { throw Problem.invalid }
            if media {
                let mime = response.mimeType ?? ""
                guard mime.hasPrefix("audio/") || mime.hasPrefix("video/") || mime == "application/octet-stream" else {
                    throw Problem.invalid
                }
            }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count == limit {
                    if media { break }
                    throw Problem.invalid
                }
            }
            return data
        }
    }
}
