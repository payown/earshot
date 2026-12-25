import SwiftData
import XCTest
@testable import Earshot

@MainActor
final class FeedRepairTests: XCTestCase {
    private let old = "https://old.example/feed"
    private let new = "https://new.example/feed"
    private let site = "https://studio.example/"
    private let date = Date(timeIntervalSince1970: 1_710_000_000)

    private actor Fetcher: FeedFetching {
        let response: Result<ParsedFeed, HTTPError>
        private(set) var calls: [String] = []
        init(_ response: Result<ParsedFeed, HTTPError>) { self.response = response }
        func fetch(_ urlString: String) async throws -> ParsedFeed {
            calls.append(urlString)
            return try response.get()
        }
    }

    private func feed(_ name: String = "River Stories") -> ParsedFeed {
        let episode = ParsedEpisode(guid: "remote", title: "Waves", audioURL: "https://new.example/a.mp3", pubDate: date)
        return ParsedFeed(title: name, author: "Studio", websiteURL: site, episodes: [episode], podcastGUID: "river")
    }

    private func search(_ feed: ParsedFeed, playable: Bool = true) -> FeedRepair.Search {
        FeedRepair.Search(directory: { [new, old] _, _ in [.init(address: old), .init(address: new, appleID: 7)] },
                          advertised: { _ in [] }, fetch: { _ in feed }, playable: { _ in playable })
    }

    func testNestedImportRecoveryAndNoAutomaticReplacement() async throws {
        let ctx = TestStore.freshContext()
        let gone = Fetcher(.failure(.server(status: 410)))
        let repo = SubscriptionRepository(context: ctx, feed: gone)
        let result = await OPMLImportService(context: ctx, subscriptions: repo).importOPML("""
        <opml><body><outline text="Region"><outline text="Rivers">
        <outline text="River Stories" xmlUrl="\(old)"/></outline></outline></body></opml>
        """)
        XCTAssertEqual(result.addedCount, 1)
        let show = try XCTUnwrap(ctx.fetch(PodcastQuery.followedDescriptor()).first)
        XCTAssertEqual(show.title, "River Stories")
        let folder = try XCTUnwrap(ctx.fetch(FetchDescriptor<FolderMembership>()).first?.folder)
        XCTAssertEqual(folder.name, "Rivers")
        XCTAssertEqual(folder.parent?.name, "Region")
        let record = FeedRepair.get(old, in: ctx)
        XCTAssertTrue(record.needsSearch && record.visible)
        _ = await repo.refreshAll()
        let requests = await gone.calls
        XCTAssertEqual(requests, [old])
        let actions = FeedRepairActions(context: ctx, search: search(feed()))
        XCTAssertFalse(FeedRepair.automatic(in: ctx))
        try LocalAppSettingIdentity.setValue("on", for: FeedRepair.automaticKey, in: ctx)
        try ctx.save()
        try await actions.find(show, automatic: true)
        let item = FeedRepair.get(old, in: ctx)
        XCTAssertTrue(item.candidates.isEmpty && item.notFound)
        XCTAssertNil(item.destination)
        try await actions.find(show, title: "River Stories")
        let manual = try XCTUnwrap(FeedRepair.get(old, in: ctx).candidates.first)
        XCTAssertFalse(manual.bulkEligible)
        do { try await actions.update(show, candidate: manual, bulk: true); XCTFail() } catch {}
        try await actions.update(show, candidate: manual, bulk: false)
        let healthy = Fetcher(.success(feed()))
        let fresh = SubscriptionRepository(context: ctx, feed: healthy)
        _ = try await fresh.refresh(show)
        let request = await healthy.calls
        XCTAssertEqual(request, [new])
        let again = try await fresh.subscribe(feedURL: new)
        XCTAssertTrue(again === show)
        let export = FolderRepository(context: ctx).opmlExportString()
        XCTAssertEqual(OPMLDocument.feedURLs(from: export), [new])
        let repeated = await OPMLImportService(context: ctx, subscriptions: fresh).importOPML(export)
        XCTAssertEqual(repeated.alreadyPresentCount, 1)
        let finalRequests = await healthy.calls
        XCTAssertEqual(finalRequests, [new])
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Podcast>()), 1)
        XCTAssertEqual(show.episodes?.count, 1)
        XCTAssertEqual(folder.parent?.name, "Region")
    }

    func testDisabledSearchAndDeviceOnlyMove() async throws {
        let ctx = TestStore.freshContext()
        let show = Podcast(feedURL: old, title: "River Stories", websiteURL: site)
        ctx.insert(show)
        var value = FeedRepair()
        value.failed(404, new: true)
        try value.stage(old, in: ctx)
        try ctx.save()
        var service = search(feed())
        service.directory = { _, _ in XCTFail("Disabled directory lookup"); return [] }
        service.advertised = { _ in XCTFail("Disabled site lookup"); return [] }
        let actions = FeedRepairActions(context: ctx, search: service)
        try await actions.find(show, automatic: true)
        XCTAssertEqual(FeedRepair.get(old, in: ctx), value)
        try ListeningPlacesFeedPrivacy.stageDeviceOnly(feedURL: old, in: ctx)
        try LocalAppSettingIdentity.setValue("on", for: FeedRepair.automaticKey, in: ctx)
        try ctx.save()
        try await actions.find(show, automatic: true)
        XCTAssertEqual(FeedRepair.get(old, in: ctx), value)
        try await actions.find(show, manual: new)
        let candidate = try XCTUnwrap(FeedRepair.get(old, in: ctx).candidates.first)
        XCTAssertTrue(candidate.privateSwitch)
        try await actions.update(show, candidate: candidate, bulk: false)
        XCTAssertTrue(try ListeningPlacesFeedPrivacy.isDeviceOnly(feedURL: show.feedURL, in: ctx))
        XCTAssertFalse(try ListeningPlacesFeedPrivacy.mayShare(feedURL: show.feedURL, in: ctx))
        let current = FeedRepair.get(old, in: ctx)
        try actions.change(show, expected: current) { try $0.undoMove(show, in: ctx) }
        XCTAssertTrue(try ListeningPlacesFeedPrivacy.isDeviceOnly(feedURL: show.feedURL, in: ctx))
        XCTAssertNil(FeedRepair.get(old, in: ctx).destination)
    }

    func testRecoveryAndRetry() async throws {
        let ctx = TestStore.freshContext()
        let gone = Fetcher(.failure(.server(status: 404)))
        let show = try await SubscriptionRepository(context: ctx, feed: gone).subscribe(feedURL: old)
        XCTAssertTrue(FeedRepair.get(old, in: ctx).pending)
        let broken = Fetcher(.failure(.server(status: 503)))
        do { _ = try await SubscriptionRepository(context: ctx, feed: broken).subscribe(feedURL: new); XCTFail() } catch {}
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Podcast>()), 1)
        let working = Fetcher(.success(feed()))
        _ = try await SubscriptionRepository(context: ctx, feed: working).refresh(show)
        XCTAssertFalse(FeedRepair.get(old, in: ModelContext(ctx.container)).pending)
        _ = await SubscriptionRepository(context: ctx, feed: working).refreshAll()
        let calls = await working.calls
        XCTAssertEqual(calls, [old, old])
    }

    func testIdentityPrecedenceAndAmbiguity() throws {
        let a = Episode(guid: "a", title: "Part One", audioURL: old + "/1", pubDate: date)
        let b = Episode(guid: "b", title: "Part Two", audioURL: old + "/2", pubDate: date)
        let c = Episode(guid: "c", title: "Part Three", audioURL: old + "/3", pubDate: date)
        let incoming = [
            ParsedEpisode(guid: "other", title: "Part Three", audioURL: a.audioURL, pubDate: date),
            ParsedEpisode(guid: "a", title: "Part Two", audioURL: b.audioURL, pubDate: date),
            ParsedEpisode(guid: "changed", title: "New title", audioURL: b.audioURL)
        ]
        XCTAssertEqual(FeedRepair.matches([a,b,c].map(FeedRepair.EpisodeInfo.init), incoming),
                       ["a": "a", "changed": "b", "other": "c"])
        let duplicate = Episode(guid: "d", title: "Part Three", audioURL: old + "/4", pubDate: date)
        XCTAssertTrue(FeedRepair.matches([c,duplicate].map(FeedRepair.EpisodeInfo.init), [incoming[0]]).isEmpty)
    }

    func testThresholdAndSnooze() {
        var item = FeedRepair()
        for code in [401, 403, 408, 429, 500, 503] {
            XCTAssertNil(FeedRepair.permanent(HTTPError.server(status: code)))
        }
        item.failed(410, now: date)
        item.failed(404, now: date)
        item.failed(nil, now: date)
        item.failed(410, now: date)
        item.failed(404, now: date.addingTimeInterval(6 * 86400))
        item.failed(410, now: date.addingTimeInterval(6 * 86400))
        XCTAssertFalse(item.pending)
        item.failed(410, now: date.addingTimeInterval(7 * 86400))
        XCTAssertTrue(item.pending && item.needsSearch)
        item.lastSearch = date
        item.snoozedUntil = .distantFuture
        XCTAssertFalse(item.visible)
        item.failed(410, now: date.addingTimeInterval(29 * 86400))
        XCTAssertFalse(item.needsSearch)
        item.failed(410, now: date.addingTimeInterval(30 * 86400))
        XCTAssertTrue(item.needsSearch)
        item.keep(until: .distantFuture)
        for _ in 0..<4 { item.failed(404, new: true) }
        XCTAssertFalse(item.pending)
    }

    func testEvidenceAndPrivacy() async throws {
        let show = Podcast(feedURL: old, title: "River Stories")
        var item = FeedRepair()
        item.failed(410, new: true)
        func info() -> FeedRepair.Input { .init(show, repair: item, deviceOnly: false) }
        let titleOnly = try await search(feed()).find(info())
        XCTAssertTrue(titleOnly.isEmpty)
        item.appleID = 7
        let possible = try await search(feed("Different")).find(info())
        XCTAssertEqual(possible.first?.confidence, .possible)
        XCTAssertFalse(try XCTUnwrap(possible.first).bulkEligible)
        let suggested = try await search(feed()).find(info())
        XCTAssertEqual(suggested.count, 1)
        XCTAssertTrue(try XCTUnwrap(suggested.first).bulkEligible)
        do { _ = try await search(feed(), playable: false).find(info()); XCTFail() } catch {}
        var empty = feed()
        empty.episodes = []
        do { _ = try await search(empty).find(info()); XCTFail() } catch {}
        var service = search(feed())
        service.directory = { _, _ in XCTFail("Unexpected directory call"); return [] }
        service.advertised = { _ in XCTFail("Unexpected publisher call"); return [] }
        for url in ["https://a:b@old.example/rss", old + "?token=shh", old + "/private/shh", old] {
            let secret = Podcast(feedURL: url, title: "shh", websiteURL: site)
            let input = FeedRepair.Input(secret, repair: item, deviceOnly: url == old)
            XCTAssertTrue(input.isPrivate)
            do { _ = try await service.find(input); XCTFail() } catch {}
            let checked = try await service.validate(.init(address: new, appleID: 7), for: input, manual: true)
            XCTAssertTrue(checked.candidate.privateSwitch)
            item.candidates = [checked.candidate]
            XCTAssertNil(item.suggested)
            XCTAssertFalse(item.report(index: 1).contains("shh"))
            XCTAssertFalse(item.report(index: 1).contains("example"))
        }
    }

    func testRefreshKeepsDownloadedFileWhenNewHostDeclaresDifferentLength() async throws {
        let ctx = TestStore.freshContext()
        let show = Podcast(feedURL: old, title: "River Stories", websiteURL: site)
        ctx.insert(show)
        let item = Episode(guid: "local", title: "Waves", audioURL: old + "/old.mp3", pubDate: date)
        ctx.insert(item)
        item.podcast = show
        let file = try DownloadPaths.downloadsDirectory().appending(path: UUID().uuidString + ".mp3")
        let bytes = Data(repeating: 37, count: 128)
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        LocalStateStore.setDownloadStatus(.downloading, on: item, in: ctx)
        try ctx.save()
        var changed = feed()
        changed.episodes[0].enclosureByteLength = 456
        let actions = FeedRepairActions(context: ctx, search: search(changed))
        try await actions.find(show)
        let candidate = try XCTUnwrap(FeedRepair.get(old, in: ctx).suggested)
        do {
            try await actions.update(show, candidate: candidate, bulk: true)
            XCTFail("A transfer in progress must keep its original source")
        } catch FeedRepair.Problem.transferring {}
        XCTAssertEqual(item.audioURL, old + "/old.mp3")
        LocalStateStore.setDownloadPath(file.lastPathComponent, on: item, in: ctx)
        LocalStateStore.setDownloadStatus(.downloaded, on: item, in: ctx)
        try ctx.save()
        try await actions.update(show, candidate: candidate, bulk: false)
        let repo = SubscriptionRepository(context: ctx, feed: Fetcher(.success(changed)))
        _ = try await repo.refresh(show)
        let key = EpisodeLocalKey(feedURL: old, guid: "local")
        let row = try XCTUnwrap(LocalStateStore.episodeRows(for: key, in: ModelContext(ctx.container)).first)
        XCTAssertEqual(row.downloadPath, file.lastPathComponent)
        XCTAssertEqual(row.downloadStatus, .downloaded)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testMoveAndUndoAcrossDiskReopen() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func open() throws -> ModelContainer {
            let schema = TestStore.container.schema
            let config = ModelConfiguration(schema: schema, url: root.appending(path: "library.store"), cloudKitDatabase: .none)
            return try ModelContainer(for: schema, configurations: [config])
        }
        let key = EpisodeLocalKey(feedURL: old, guid: "local")
        do {
            let container = try open()
            let ctx = container.mainContext
            let show = Podcast(feedURL: old, title: "River Stories", author: "Original", websiteURL: site)
            ctx.insert(show)
            let episode = Episode(guid: key.guid, title: "Waves", audioURL: old + "/old.mp3", pubDate: date)
            ctx.insert(episode)
            episode.podcast = show
            episode.positionSeconds = 19
            ctx.insert(Bookmark(episode: episode, positionSeconds: 15))
            let retained = Episode(guid: "extra", title: "Bonus", audioURL: old + "/extra.mp3")
            ctx.insert(retained)
            retained.podcast = show
            retained.isPlayed = true
            LocalStateStore.setDownloadPath("saved.mp3", on: episode, in: ctx)
            LocalStateStore.setDownloadStatus(.downloaded, on: episode, in: ctx)
            QueueLineupStore(context: ctx).save([episode])
            var record = FeedRepair()
            record.failed(410, new: true)
            record.aliases = ["older": key.guid]
            try record.stage(old, in: ctx)
            try ctx.save()
            let actions = FeedRepairActions(context: ctx, search: search(feed()))
            try await actions.find(show)
            let suggestion = try XCTUnwrap(FeedRepair.get(old, in: ctx).suggested)
            XCTAssertEqual(suggestion.matches, 1)
            try await actions.update(show, candidate: suggestion, bulk: true)
        }
        for moved in [true, false] {
            let container = try open()
            let ctx = container.mainContext
            let episode = try XCTUnwrap(LocalStateStore.episode(matching: key, in: ctx))
            let show = try XCTUnwrap(episode.podcast)
            let record = FeedRepair.get(old, in: ctx)
            XCTAssertEqual(record.destination, moved ? new : nil)
            XCTAssertEqual(record.aliases, [moved ? "remote" : "older": key.guid])
            XCTAssertEqual(show.author, moved ? "Studio" : "Original")
            XCTAssertEqual(episode.audioURL, moved ? "https://new.example/a.mp3" : old + "/old.mp3")
            XCTAssertEqual(episode.positionSeconds, 19)
            XCTAssertEqual(episode.bookmarks?.first?.positionSeconds, 15)
            XCTAssertEqual(show.episodes?.first { $0.guid == "extra" }?.isPlayed, true)
            XCTAssertEqual(LocalStateStore.episodeRows(for: key, in: ctx).first?.downloadPath, "saved.mp3")
            let report = QueueLineupStore(context: ctx).apply(to: QueueRepository(context: ctx))
            XCTAssertEqual(report.appliedCount, 1)
            if moved {
                XCTAssertEqual(record.mapped(feed()).episodes.first?.guid, key.guid)
                try FeedRepairActions(context: ctx).change(show, expected: record) { try $0.undoMove(show, in: ctx) }
            }
        }
    }
}

extension FeedRepairTests {
    func testAmbiguousReplacementsLeaveHistoryAndDownloadUntouchedThroughUndo() async throws {
        for ids in [["one", "two"], ["two", "one"]] {
            let store = try ModelContainerFactory.makeInMemory()
            let context = store.mainContext
            let show = Podcast(feedURL: old, title: "River Stories", websiteURL: site)
            context.insert(show)
            let original = old + "/initial.mp3"
            let episode = Episode(guid: "local", title: "Waves", audioURL: original, pubDate: date)
            context.insert(episode)
            episode.podcast = show
            episode.positionSeconds = 19
            context.insert(Bookmark(episode: episode, positionSeconds: 15))
            LocalStateStore.setDownloadPath("offline.mp3", on: episode, in: context)
            LocalStateStore.setDownloadStatus(.downloaded, on: episode, in: context)
            var record = FeedRepair()
            record.failed(410, new: true)
            try record.stage(old, in: context)
            try context.save()
            QueueRepository(context: context).add([episode])
            let incoming = ids.map {
                ParsedEpisode(guid: $0, title: "Waves", audioURL: new + "/\($0).mp3", pubDate: date)
            }
            let parsed = ParsedFeed(title: "River Stories", author: "Studio", websiteURL: site,
                                    episodes: incoming, podcastGUID: "river")
            let actions = FeedRepairActions(context: context, search: search(parsed))
            try await actions.find(show)
            let candidate = try XCTUnwrap(FeedRepair.get(old, in: context).suggested)
            XCTAssertEqual(candidate.matches, 0)
            try await actions.update(show, candidate: candidate, bulk: true)
            for moved in [true, false] {
                let reader = ModelContext(store)
                let saved = try XCTUnwrap(reader.fetch(FetchDescriptor<Episode>()).first)
                XCTAssertEqual(saved.audioURL, original)
                XCTAssertEqual(saved.positionSeconds, 19)
                XCTAssertEqual(saved.bookmarks?.first?.positionSeconds, 15)
                XCTAssertEqual(saved.queueItem?.episode?.guid, "local")
                let local = try XCTUnwrap(reader.fetch(FetchDescriptor<LocalEpisodeState>()).first)
                XCTAssertEqual(local.episodeGUID, "local")
                XCTAssertEqual(local.downloadPath, "offline.mp3")
                let current = FeedRepair.get(old, in: reader)
                XCTAssertEqual(current.destination, moved ? new : nil)
                XCTAssertTrue(current.aliases.isEmpty)
                XCTAssertEqual(current.mapped(parsed).episodes.map(\.guid), ids)
                if moved {
                    try actions.change(show, expected: current) { try $0.undoMove(show, in: context) }
                }
            }
        }
    }

    func testRepairRequiresUniqueRemainingMediaAndGUIDs() {
        let a = Episode(guid: "a", title: "Waves", audioURL: old + "/one")
        let b = Episode(guid: "b", title: "Sky", audioURL: old + "/two", pubDate: date)
        let local = [a, b].map(FeedRepair.EpisodeInfo.init)
        let first = ParsedEpisode(guid: "1", title: "One", audioURL: a.audioURL)
        let second = ParsedEpisode(guid: "2", title: "Two", audioURL: a.audioURL)
        let exact = ParsedEpisode(guid: "b", title: "Sky", audioURL: a.audioURL, pubDate: date)
        let duplicate = ParsedEpisode(guid: "1", title: "Other", audioURL: b.audioURL)
        for input in [[first, second], [second, first], [first, duplicate], [duplicate, first]] {
            XCTAssertTrue(FeedRepair.matches(local, input).isEmpty)
        }
        for input in [[first, exact], [exact, first]] {
            XCTAssertEqual(FeedRepair.matches(local, input), ["b": "b", "1": "a"])
        }
    }
}
