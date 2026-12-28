import Foundation
import SwiftData
import Testing
@testable import Earshot

@Suite(.serialized)
@MainActor
struct PlacesLibraryTests {
    let url = "https://example.org/feed"
    let now = Date(timeIntervalSince1970: 1_798_500_000)
    let own = "abc123ab"
    var options: PlacesOptions {
        PlacesOptions(enabled: true, folders: true, speeds: true, titles: true, deviceLabel: true,
                      automaticFollows: true, automaticUnfollows: true, reviewed: true)
    }

    func fixture(_ name: String) throws -> Data {
        let root = URL(filePath: #filePath).deletingLastPathComponent()
        return try Data(contentsOf: root.appending(path: "Fixtures/ListeningPlaces/\(name)-library.json"))
    }

    func events(_ name: String) throws -> [PlacesEvent] {
        PlacesEvent.read([.init(fileName: name == "android" ? "abcdef12.json" : "1234abcd.json",
                                data: try fixture(name))], own: own, now: now)
    }

    func approve(_ context: ModelContext) throws {
        try ListeningPlacesPublicFeedApproval.stageVerifiedDirectoryEvidence(.init(
            origin: .appleITunesDirectory, directoryResponseURL: "https://itunes.apple.com/search",
            directoryFeedURL: url, requestedFeedURL: url, resolvedFeedURL: url,
            redirectCount: 0, access: .provenAnonymous, hasStoredCredentials: false, deviceOnly: false
        ), in: context)
        try context.save()
    }

    @Test func threeWayReplay() throws {
        let context = TestStore.freshContext()
        try approve(context)
        for name in ["android", "cast", "android", "cast"] {
            let store = try PlacesLibraryStore(context, options: options, own: own, now: now)
            let changes = try events(name)
            #expect(changes.count == 3)
            try store.merge(changes, limit: 10)
            let rows = try store.snapshot()
            try context.save()
            #expect(rows.count == 3)
            let show = try #require(context.fetch(PodcastQuery.followedDescriptor()).first)
            #expect(try PodcastQuery.followedCount(in: context) == 1)
            #expect(show.speedOverride == 1.5)
            #expect(show.folderMemberships?.count == 2)
            #expect(show.folderMemberships?.contains { $0.folder?.parent?.name == "Books" } == true)
            #expect(try context.fetchCount(FetchDescriptor<PodcastFolder>()) == 2)
            let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: own, appVersion: "earshot/1.3.2",
                writtenAt: now, records: [.episode(guid: "guid", enclosureURL: "", positionSeconds: 2,
                                                  durationSeconds: 30, played: false, updatedAt: now)])
            let data = try #require(try PlacesPublication.compose(base, rows: rows, label: true, prior: nil))
            #expect(try PlacesPublication.compose(base, rows: rows, label: true, prior: data) == nil)
            #expect(!String(decoding: data, as: UTF8.self).contains("uninterpreted"))
            try data.write(to: URL.documentsDirectory.appending(path: "places-synthetic.json"), options: .atomic)
        }
    }

    @Test func tombstoneAndResubscribeRetainCatalog() throws {
        let context = TestStore.freshContext()
        try approve(context)
        let first = try PlacesLibraryStore(context, options: options, own: own, now: now)
        let changes = try events("android")
        try first.merge(changes, limit: 10)
        _ = try first.snapshot()
        try context.save()
        let show = try #require(context.fetch(PodcastQuery.followedDescriptor()).first)
        let episode = Episode(guid: "guid", title: "Test", audioURL: "https://example.org/test", positionSeconds: 42)
        episode.podcast = show
        context.insert(episode)
        context.insert(QueueItem(episode: episode, position: 0))
        context.insert(ListeningSession(episode: episode, podcast: show, durationSeconds: 42))
        try context.save()
        let id = "sub:09157359a856586c"
        let tombstone = PlacesEvent(row: PlacesRow(id: id, updated_at: PlacesRow.stamp(now), deleted: true), source: "1234abcd")
        let second = try PlacesLibraryStore(context, options: options, own: own, now: now)
        try second.merge([tombstone], limit: 10)
        _ = try second.snapshot()
        try context.save()
        #expect(!show.isFollowed)
        #expect(episode.positionSeconds == 42)
        #expect(try context.fetchCount(FetchDescriptor<QueueItem>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<ListeningSession>()) == 1)
        var newer = try #require(changes.first { $0.id == id })
        newer.row.updated_at = PlacesRow.stamp(now.addingTimeInterval(5))
        let third = try PlacesLibraryStore(context, options: options, own: own, now: now.addingTimeInterval(6))
        try third.merge([tombstone, newer], limit: 10)
        #expect(show.isFollowed)
        #expect(try context.fetchCount(FetchDescriptor<Podcast>()) == 1)
    }

    @Test func privateAndMalformed() throws {
        let context = TestStore.freshContext()
        try approve(context)
        context.insert(Podcast(feedURL: url, title: "Excluded"))
        try ListeningPlacesFeedPrivacy.stageDeviceOnly(feedURL: url, in: context)
        try context.save()
        let graph = try PlacesLibraryStore(context, options: options, own: own)
        try graph.merge(try events("android").filter { !$0.row.folder }, limit: 10)
        #expect(try graph.snapshot().isEmpty)
        #expect(graph.pending.isEmpty)
        for bad in ["https://person:pass@example.org/feed", url + "?token=secret", url + "?x-amz-signature=x"] {
            #expect(!PlacesRow.safeURL(bad))
        }
        let data = try fixture("android")
        #expect(PlacesEvent.read([.init(fileName: "01234567.json", data: data)], own: own, now: now).isEmpty)
        #expect(PlacesEvent.read([.init(fileName: "abcdef12.json", data: data)], own: own, now: .distantFuture).isEmpty)
    }

    @Test func realServiceFirstReviewRestartAndWithdrawal() async throws {
        let context = TestStore.freshContext()
        try approve(context)
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = ListeningPlacesService()
        service.configure(context: context)
        await service.chooseFolder(root, enableSharing: false)
        let folder = root.appending(path: "Listening Places/devices")
        let foreign = folder.appending(path: "abcdef12.json")
        var document = try #require(JSONSerialization.jsonObject(with: fixture("android")) as? [String: Any])
        document["written_at"] = PlacesRow.stamp(.now)
        let peer = try JSONSerialization.data(withJSONObject: document)
        try peer.write(to: foreign)
        #expect(!service.library.enabled)
        await service.changeLibrary(\.enabled, to: true)
        await service.changeLibrary(\.folders, to: true)
        await service.changeLibrary(\.speeds, to: true)
        await service.syncLibrary()
        #expect(service.review.count == 3)
        #expect(try PodcastQuery.followedCount(in: context) == 0)
        await service.syncLibrary(accepting: service.review.map(\.event), finishReview: true)
        #expect(!service.library.reviewed)
        #expect(service.libraryStatus.contains("sharing list changed"))
        await service.syncLibrary(finishReview: true)
        #expect(service.library.reviewed)
        #expect(!service.enabled)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let mine = try #require(files.first { $0.lastPathComponent != foreign.lastPathComponent })
        let before = try Data(contentsOf: mine)
        #expect(String(decoding: before, as: UTF8.self).contains("sub:09157359a856586c"))
        service.releasePersistence()
        let next = ListeningPlacesService()
        next.configure(context: context)
        await next.receiveAtLaunch { nil }
        #expect(next.library.enabled)
        #expect(try Data(contentsOf: mine) == before)
        await next.changeLibrary(\.enabled, to: false)
        #expect(try Data(contentsOf: foreign) == peer)
        #expect(try !String(decoding: Data(contentsOf: mine), as: UTF8.self).contains("sub:"))
        #expect(try PodcastQuery.followedCount(in: context) == 1)
        next.releasePersistence()
    }
}

private actor PlacesHeldRefresh: FeedFetching {
    var started = false
    var released = false
    func resume() { released = true }
    func fetch(_ urlString: String) async throws -> ParsedFeed {
        started = true
        while !released { try await Task.sleep(for: .milliseconds(20)) }
        return ParsedFeed(title: "Synthetic", episodes: [
            ParsedEpisode(guid: urlString + "-new", title: "New", audioURL: "https://example.invalid/new")
        ])
    }
}

extension PlacesLibraryTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLACES_SCALE"] == "1"))
    func largeLibraryDuringRefresh() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try ModelContainer(for: Schema(versionedSchema: EarshotSchemaV14.self),
            configurations: ModelConfiguration("FutureMirrored", schema: Schema(EarshotSchemaV14.mirroredModels),
                url: root.appending(path: "application.store"), cloudKitDatabase: .none),
            ModelConfiguration("DeviceLocal", schema: Schema(EarshotSchemaV14.localModels),
                url: root.appending(path: "local.store"), cloudKitDatabase: .none))
        try await Task.detached(priority: .utility) {
            var count = 0
            for group in 0..<666 {
                try autoreleasepool {
                    let context = ModelContext(container)
                    let feed = "https://example.invalid/\(group)"
                    let show = Podcast(feedURL: feed, title: "Synthetic \(group)")
                    context.insert(show)
                    try ListeningPlacesPublicFeedApproval.stageSyntheticDirectoryFixture(for: feed, in: context)
                    for _ in 0..<(363 + (group < 411 ? 1 : 0)) {
                        let episode = Episode(guid: "example-\(count)", title: "Synthetic", audioURL: feed + "/sample")
                        episode.podcast = show
                        context.insert(episode)
                        if count < 835 { context.insert(QueueItem(episode: episode, position: count)) }
                        count += 1
                    }
                    try context.save()
                }
            }
        }.value
        let context = container.mainContext
        #expect(try context.fetchCount(FetchDescriptor<Episode>()) == 242_169)
        let held = PlacesHeldRefresh()
        let refresh = Task.detached(priority: .utility) {
            await FeedRefreshActor(modelContainer: container).refreshAll(feed: held, autoQueueEnabled: false,
                isCancelled: { false }, onProgress: { _, _ in })
        }
        for _ in 0..<500 {
            if await held.started { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(await held.started)
        let service = ListeningPlacesService()
        service.configure(context: context)
        await service.chooseFolder(root, enableSharing: false)
        await service.changeLibrary(\.enabled, to: true)
        let start = ContinuousClock.now
        await service.syncLibrary()
        await service.syncLibrary(finishReview: true)
        print("Places scale write while refreshing:", start.duration(to: .now))
        await held.resume()
        _ = await refresh.value
        #expect(service.library.reviewed)
        #expect(try context.fetchCount(FetchDescriptor<QueueItem>()) == 835)
        #expect(try PodcastQuery.followedCount(in: context) == 666)
        service.releasePersistence()
    }
}

extension PlacesLibraryTests {
    @Test func localEditsAndExplicitUnfollow() throws {
        let context = TestStore.freshContext()
        try approve(context)
        try PlacesLedger.save(options, key: PlacesLedger.config, in: context)
        let show = Podcast(feedURL: url, title: "Synthetic", speedOverride: 1.25, createdAt: now.addingTimeInterval(-200))
        let folder = PodcastFolder(name: "First", createdAt: now.addingTimeInterval(-180))
        let episode = Episode(guid: "retained", title: "Synthetic", audioURL: "https://example.invalid/audio",
                              downloadStatus: .downloaded, downloadPath: "synthetic", positionSeconds: 22)
        episode.podcast = show
        context.insert(show)
        context.insert(folder)
        context.insert(episode)
        context.insert(QueueItem(episode: episode, position: 3))
        context.insert(FolderMembership(folder: folder, podcast: show))
        try context.save()
        episode.downloadPath = "synthetic"
        ActiveDownload.setDownloadStatus(.downloaded, on: episode, in: context)
        try context.save()
        func snapshot(_ offset: TimeInterval) throws -> [PlacesRow] {
            let local = ModelContext(context.container)
            let graph = try PlacesLibraryStore(local, options: options, own: own, now: now.addingTimeInterval(offset))
            let rows = try graph.snapshot()
            try local.save()
            return rows
        }
        let original = try snapshot(0)
        let id = try #require(original.first(where: \.folder)?.id)
        #expect(id.count == 15)
        #expect(original.first { !$0.folder }?.folders == [id])
        folder.name = "Second"
        show.speedOverride = 1.75
        try context.save()
        let edited = try snapshot(2)
        #expect(edited.first { $0.id == id }?.name == "Second")
        #expect(edited.first { !$0.folder }?.prefs?.speed == 1.75)
        try PlacesLedger.stageDeletion(folder, in: context)
        context.delete(folder)
        try context.save()
        let deleted = try snapshot(4)
        #expect(deleted.first { $0.id == id }?.removed == true)
        #expect(deleted.first { !$0.folder }?.folders == [])
        #expect(SubscriptionRepository(context: context).unsubscribe(show))
        let after = try snapshot(6)
        #expect(after.first { !$0.folder }?.removed == true)
        let check = ModelContext(context.container)
        #expect(try check.fetchCount(FetchDescriptor<QueueItem>()) == 1)
        #expect(try check.fetch(FetchDescriptor<Episode>()).first?.positionSeconds == 22)
        let stored = try #require(check.fetch(FetchDescriptor<LocalEpisodeState>()).first)
        #expect(stored.downloadPath == "synthetic")
        #expect(stored.downloadStatus == .downloaded)
        #expect(episode.downloadPath == "synthetic")
        #expect(episode.downloadStatus == .downloaded)
        #expect(try PodcastQuery.followedCount(in: check) == 0)
    }

    @Test func aliasesAndCapacity() throws {
        let context = TestStore.freshContext()
        try approve(context)
        let changes = try events("android")
        var event = try #require(changes.first { !$0.row.folder })
        let blocked = try PlacesLibraryStore(context, options: options, own: own, now: now)
        try blocked.merge([event], limit: 0)
        #expect(blocked.deferred == 1)
        #expect(try PodcastQuery.followedCount(in: context) == 0)
        let show = Podcast(feedURL: url, title: "Same", createdAt: now.addingTimeInterval(-9_000_000))
        context.insert(show)
        try context.save()
        let next = "https://example.org/new"
        try ListeningPlacesPublicFeedApproval.stageVerifiedDirectoryEvidence(.init(
            origin: .appleITunesDirectory, directoryResponseURL: "https://itunes.apple.com/search",
            directoryFeedURL: next, requestedFeedURL: next, resolvedFeedURL: next,
            redirectCount: 0, access: .provenAnonymous, hasStoredCredentials: false, deviceOnly: false
        ), in: context)
        event.row.id = try #require(ListeningPlacesSubscriptionIdentity.shareableID(next))
        event.row.feed_url = next
        event.row.alt_urls = [url]
        event.row.folders = nil
        let graph = try PlacesLibraryStore(context, options: options, own: own, now: now)
        try graph.merge([event, event], limit: 10)
        #expect(try PodcastQuery.followedCount(in: context) == 1)
        #expect(show.feedURL == url)
        #expect(show.speedOverride == 1.5)
        let output = try graph.snapshot()
        #expect(output.first?.feed_url == url)
        #expect(!output.contains { $0.feed_url == next })
    }

    @Test func unsafeFolderDeletionAndCycles() throws {
        let context = TestStore.freshContext()
        var rows = try events("android").filter(\.row.folder)
        rows[0].row.parent = rows[1].id
        rows[1].row.parent = rows[0].id
        let store = try PlacesLibraryStore(context, options: options, own: own, now: now)
        try store.merge(rows, limit: 10)
        _ = try store.snapshot()
        try context.save()
        let folders = try context.fetch(FetchDescriptor<PodcastFolder>())
        #expect(folders.filter { $0.parent == nil }.count == 1)
        let local = Podcast(feedURL: "https://example.invalid/local", title: "Only local")
        context.insert(local)
        for folder in folders { context.insert(FolderMembership(folder: folder, podcast: local)) }
        try context.save()
        let deletion = PlacesEvent(row: PlacesRow(id: rows[0].id, updated_at: PlacesRow.stamp(now), deleted: true),
                                   source: "abcdef12")
        let second = try PlacesLibraryStore(context, options: options, own: own, now: now)
        try second.merge([deletion], accepting: [deletion], limit: 10)
        #expect(second.deferred == 1)
        #expect(try context.fetchCount(FetchDescriptor<PodcastFolder>()) == 2)
    }

    @Test func conflictAndRecovery() async throws {
        let context = TestStore.freshContext()
        try approve(context)
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        context.insert(Podcast(feedURL: url, title: "Synthetic"))
        try context.save()
        let first = ListeningPlacesService()
        first.configure(context: context)
        await first.chooseFolder(root, enableSharing: false)
        await first.changeLibrary(\.enabled, to: true)
        await first.syncLibrary()
        await first.syncLibrary(finishReview: true)
        first.releasePersistence()
        let folder = root.appending(path: "Listening Places/devices")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let file = try #require(files.first)
        let altered = try Data(contentsOf: file) + Data(" ".utf8)
        try altered.write(to: file)
        let next = ListeningPlacesService()
        next.configure(context: context)
        await next.writeNow()
        if case .failed = next.status {} else { Issue.record("Missed digest mismatch") }
        await next.forgetUnavailableFolder()
        #expect(next.folderName == nil)
        #expect(!next.library.enabled)
        #expect(try Data(contentsOf: file) == altered)
        #expect(try PodcastQuery.followedCount(in: context) == 1)
        next.releasePersistence()
    }
}

extension PlacesLibraryTests {
    @Test func castLifecycleReplay() throws {
        let context = TestStore.freshContext()
        try approve(context)
        let time = try #require(PlacesRow.date("2026-12-30T12:00:00Z"))
        for step in [1, 2, 3, 4, 5, 5] {
            let root = URL(filePath: #filePath).deletingLastPathComponent()
            let data = try Data(contentsOf: root.appending(path: "Fixtures/ListeningPlaces/cast-\(step).json"))
            let changes = PlacesEvent.read([.init(fileName: "1234abcd.json", data: data)], own: own, now: time)
            let graph = try PlacesLibraryStore(context, options: options, own: own, now: time)
            try graph.merge(changes, limit: 10)
            let output = try graph.snapshot()
            try context.save()
            let show = try #require(try context.fetch(FetchDescriptor<Podcast>()).first)
            #expect(show.isFollowed == (step != 2))
            #expect(try context.fetchCount(FetchDescriptor<Podcast>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<PodcastFolder>()) == (step >= 4 ? 3 : 2))
            if step == 1 {
                #expect(show.speedOverride == 1.75)
                #expect(output.first { !$0.folder }?.folders == ["folder:6e317bcd6839e887", "folder:259aa8ef98a8b91d"])
                #expect(output.first { !$0.folder }?.app_private?["quill-cast"]?.is_favorite == false)
                #expect(output.contains { $0.name == "Archives" })
            }
        }
    }

    @Test func stableClockAndLimits() throws {
        let raw = try fixture("android")
        let source = String(decoding: raw, as: UTF8.self)
        let future = Data(source.replacingOccurrences(of: "2026-11-20", with: "2030-11-20").utf8)
        let file = ListeningPlacesOtherDeviceRead.File(fileName: "abcdef12.json", data: future)
        let first = PlacesEvent.read([file], own: own, now: now)
        #expect(first.count == 3)
        #expect(first == PlacesEvent.read([file], own: own, now: now.addingTimeInterval(99)))
        #expect(!PlacesJSONKeys.unambiguous(Data(#"{"private":false,"priv\u0061te":true}"#.utf8)))
        let episodes = (0..<1000).map {
            ListeningPlaceRecord.episode(guid: "episode-\($0)", enclosureURL: "", positionSeconds: 1,
                                         durationSeconds: 5, played: false, updatedAt: .init(timeIntervalSince1970: 500))
        }
        let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: own, appVersion: "earshot/1.3.2",
                                                              writtenAt: now, records: episodes)
        let payload = try #require(try PlacesPublication.compose(base, rows: first.map(\.row), label: false, prior: nil))
        let document = try JSONSerialization.jsonObject(with: payload) as? [String: Any]
        #expect((document?["records"] as? [Any])?.count == 1000)
        #expect(document?["device_label"] == nil)
        #expect(try ListeningPlacesInboundParser.parse(data: payload).entries.count == 997)
    }
}

extension PlacesLibraryTests {
    @Test func stableCastThreeLevelsThroughSwiftData() throws {
        let context = TestStore.freshContext()
        try approve(context)
        let source = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/ListeningPlaces/cast-tree.json")
        let data = try Data(contentsOf: source)
        let file = ListeningPlacesOtherDeviceRead.File(fileName: "1234abcd.json", data: data)
        let changes = PlacesEvent.read([file], own: own, now: now)
        #expect(changes.count == 4)
        let store = try PlacesLibraryStore(context, options: options, own: own, now: now)
        try store.merge(changes, limit: 10)
        _ = try store.snapshot()
        try context.save()
        let folders = try context.fetch(FetchDescriptor<PodcastFolder>())
        let leaf = try #require(folders.first { $0.name == "Early" })
        #expect(leaf.parent?.name == "Talk")
        #expect(leaf.parent?.parent?.name == "Radio")
        #expect(leaf.memberships?.count == 1)
        leaf.name = "Late"
        try context.save()
        let next = try PlacesLibraryStore(context, options: options, own: own, now: now)
        try next.merge(changes, limit: 10)
        let rows = try next.snapshot()
        try context.save()
        #expect(rows.first { $0.id == "folder:9f91161f" }?.name == "Late")
        #expect(rows.first { !$0.folder }?.folders == ["folder:9f91161f", "folder:4813494d"])
        let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: own, appVersion: "earshot/1.3.2",
                                                              writtenAt: now, records: [])
        let result = try #require(try PlacesPublication.compose(base, rows: rows, label: false, prior: nil))
        try result.write(to: URL.documentsDirectory.appending(path: "places-tree.json"), options: .atomic)
        let replay = try PlacesLibraryStore(context, options: options, own: own, now: now.addingTimeInterval(5))
        try replay.merge(changes, limit: 10)
        #expect(try PlacesPublication.compose(base, rows: replay.snapshot(), label: false, prior: result) == nil)
        let removal = PlacesEvent(row: PlacesRow(id: "folder:9f91161f",
            updated_at: PlacesRow.stamp(now.addingTimeInterval(12)), deleted: true), source: "1234abcd")
        try replay.merge([removal], accepting: [removal], limit: 10)
        _ = try replay.snapshot()
        try context.save()
        #expect(try PodcastQuery.followedCount(in: context) == 1)
        #expect(try context.fetchCount(FetchDescriptor<PodcastFolder>()) == 2)
        #expect(try context.fetchCount(FetchDescriptor<FolderMembership>()) == 1)
    }
}

extension PlacesLibraryTests {
    @Test func disclosureChangeDoesNotSupersedeAnUnfollow() throws {
        let context = TestStore.freshContext()
        try approve(context)
        let graph = try PlacesLibraryStore(context, options: options, own: own, now: now)
        try graph.merge(events("android"), limit: 10)
        let original = try #require(try graph.snapshot().first { !$0.folder })
        try context.save()
        var redacted = options
        redacted.titles = false
        redacted.speeds = false
        redacted.folders = false
        let next = try PlacesLibraryStore(context, options: redacted, own: own, now: now.addingTimeInterval(20))
        let record = try #require(try next.snapshot().first)
        #expect(record.updated_at == original.updated_at)
        #expect(record.title == nil && record.folders == nil && record.prefs == nil)
        let incoming = PlacesEvent(row: PlacesRow(id: record.id, updated_at: PlacesRow.stamp(now), deleted: true),
                                   source: "abcdef12")
        try next.merge([incoming], limit: 10)
        #expect(try next.snapshot().first?.removed == true)
        try context.save()
        try ListeningPlacesFeedPrivacy.stageDeviceOnly(feedURL: url, in: context)
        try context.save()
        let privateGraph = try PlacesLibraryStore(context, options: redacted, own: own)
        #expect(try privateGraph.snapshot().isEmpty)
    }

    @Test func singleFolderPeerAndReorderedReview() throws {
        let context = TestStore.freshContext()
        try approve(context)
        var manual = options
        manual.automaticFollows = false
        let changes = try events("android")
        let sub = try #require(changes.first { !$0.row.folder })
        for event in [sub] + changes.filter(\.row.folder) {
            let local = ModelContext(context.container)
            let graph = try PlacesLibraryStore(local, options: manual, own: own, now: now)
            try graph.merge(changes, accepting: [event], limit: 10)
            _ = try graph.snapshot()
            try local.save()
        }
        let member = try #require(try context.fetch(FetchDescriptor<FolderMembership>()).first)
        member.sortOrder = 87
        try context.save()
        var peer = sub
        peer.singleFolder = true
        peer.row.updated_at = PlacesRow.stamp(now.addingTimeInterval(2))
        peer.row.folders = sub.row.folders.map { Array($0.prefix(1)) }
        let fresh = ModelContext(context.container)
        let graph = try PlacesLibraryStore(fresh, options: options, own: own, now: now.addingTimeInterval(3))
        try graph.merge([peer], limit: 10)
        #expect(try graph.snapshot().first { !$0.folder }?.folders == sub.row.folders)
        try fresh.save()
        #expect(try fresh.fetchCount(FetchDescriptor<FolderMembership>()) == 2)
        #expect(try fresh.fetch(FetchDescriptor<FolderMembership>()).contains { $0.sortOrder == 87 })
        #expect(try fresh.fetch(FetchDescriptor<PodcastFolder>()).first { $0.name == "History" }?.parent?.name == "Books")
    }

    @Test func isolatedStoreUpgradeAndRollback() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func openV14() throws -> ModelContainer {
            try ModelContainer(for: Schema(versionedSchema: EarshotSchemaV14.self),
                configurations: ModelConfiguration("FutureMirrored", schema: Schema(EarshotSchemaV14.mirroredModels),
                    url: root.appending(path: "application.store"), cloudKitDatabase: .none),
                ModelConfiguration("DeviceLocal", schema: Schema(EarshotSchemaV14.localModels),
                    url: root.appending(path: "local.store"), cloudKitDatabase: .none))
        }
        try autoreleasepool {
            let container = try openV14()
            defer { withExtendedLifetime(container) {} }
            let c = container.mainContext
            let show = Podcast(feedURL: url, title: "Preserve", speedOverride: 1.25)
            let episode = Episode(guid: "original", title: "Original", audioURL: url + "/sample", positionSeconds: 65)
            episode.podcast = show
            c.insert(show)
            c.insert(episode)
            c.insert(QueueItem(episode: episode, position: 0))
            c.insert(ListeningSession(episode: episode, podcast: show, durationSeconds: 65))
            let folder = PodcastFolder(name: "Preserve folder")
            c.insert(folder)
            c.insert(FolderMembership(folder: folder, podcast: show))
            try approve(c)
            try LocalStateStore.setTerminalDownloadState(.downloaded, path: "original.wav", on: episode, in: c)
            try c.save()
            let settings = AppSettingsStore(context: c)
            settings.setRawValue("1.5", for: SettingsKey.globalSpeed)
            settings.setBool(true, for: SettingsKey.listeningPlacesIncludeLabels)
            settings.setRawValue("d00dbeef", for: SettingsKey.listeningPlacesDeviceID)
            try ListeningPlacesPlaybackReceiveConsent.setEnabled(true, in: c)
        }
        try autoreleasepool {
            let container = try openV14()
            defer { withExtendedLifetime(container) {} }
            let c = container.mainContext
            #expect(try PlacesLedger.load(PlacesOptions.self, key: PlacesLedger.config, in: c) == nil)
            let upgraded = ListeningPlacesService()
            upgraded.configure(context: c)
            #expect(upgraded.library == PlacesOptions())
            #expect(upgraded.receivePlaybackEnabled && !upgraded.enabled && upgraded.includeLabels)
            upgraded.releasePersistence()
            try PlacesLedger.save(options, key: PlacesLedger.config, in: c)
            let graph = try PlacesLibraryStore(c, options: options, own: own, now: now)
            #expect(try graph.snapshot().count == 2)
            try c.save()
            try PlacesLedger.save(PlacesOptions(), key: PlacesLedger.config, in: c)
            try c.save()
        }
        let reopened = try openV14()
        defer { withExtendedLifetime(reopened) {} }
        let check = reopened.mainContext
        #expect(try PodcastQuery.followedCount(in: check) == 1)
        #expect(try check.fetch(FetchDescriptor<Episode>()).first?.positionSeconds == 65)
        #expect(try check.fetchCount(FetchDescriptor<QueueItem>()) == 1)
        #expect(try PlacesLedger.load(PlacesOptions.self, key: PlacesLedger.config, in: check)?.enabled == false)
        let restored = AppSettingsStore(context: check)
        #expect(restored.rawValue(SettingsKey.globalSpeed) == "1.5")
        #expect(restored.rawValue(SettingsKey.listeningPlacesDeviceID) == "d00dbeef")
        #expect(ListeningPlacesPlaybackReceiveConsent.isEnabled(in: check))
        try LocalStateStore.hydrate(in: check, repairing: false)
        let episode = try #require(check.fetch(FetchDescriptor<Episode>()).first)
        #expect(episode.downloadStatus == .downloaded && episode.downloadPath == "original.wav")
        #expect(episode.podcast?.speedOverride == 1.25)
        #expect(episode.podcast?.folderMemberships?.first?.folder?.name == "Preserve folder")
        #expect(try check.fetchCount(FetchDescriptor<ListeningSession>()) == 1)
        for key in [PlacesLedger.config, PlacesLedger.key, SettingsKey.listeningPlacesDeviceID,
                    SettingsKey.listeningPlacesBookmark, SettingsKey.listeningPlacesEnabled,
                    SettingsKey.listeningPlacesIncludeLabels, "listening_places_receive_playback_v1"] {
            #expect(AppSettingScope.isLocal(key))
        }
    }
}

extension PlacesLibraryTests {
    @Test func castNeedsParentBeforeLeaf() throws {
        let stamp = PlacesRow.stamp(now)
        let root = PlacesRow(id: "folder:ffffffff", updated_at: stamp, kind: "folder", name: "Root")
        let middle = PlacesRow(id: "folder:bbbbbbbb", updated_at: stamp, kind: "folder",
                               name: "Middle", parent: root.id)
        var leaf = PlacesRow(id: "folder:aaaaaaaa", updated_at: stamp, kind: "folder",
                             name: "Leaf", parent: middle.id)
        let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: own, appVersion: "test",
                                                               writtenAt: now, records: [])
        let data = try #require(try PlacesPublication.compose(base, rows: [leaf, root, middle], label: false, prior: nil))
        struct File: Decodable { let records: [PlacesRow] }
        let rows = try JSONDecoder().decode(File.self, from: data).records
        #expect(rows == [root, middle, leaf])
        #expect(try PlacesPublication.compose(base, rows: [middle, leaf, root], label: false, prior: data) == nil)
        leaf.parent = leaf.id
        let partial = try #require(try PlacesPublication.compose(base, rows: [middle, leaf], label: false, prior: nil))
        #expect(try JSONDecoder().decode(File.self, from: partial).records == [leaf, middle])
    }
}

extension PlacesLibraryTests {
    @Test func incompleteProviderCannotUnfollowOrPublish() async throws {
        let context = TestStore.freshContext()
        try approve(context)
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let show = Podcast(feedURL: url, title: "Synthetic", createdAt: Date.now.addingTimeInterval(-300))
        context.insert(show)
        let episode = Episode(guid: "retain-me", title: "Synthetic", audioURL: url + "/sample", positionSeconds: 65)
        episode.podcast = show
        context.insert(episode)
        context.insert(QueueItem(episode: episode, position: 0))
        try context.save()
        let service = ListeningPlacesService()
        service.configure(context: context)
        defer { service.releasePersistence() }
        await service.chooseFolder(root, enableSharing: false)
        await service.changeLibrary(\.enabled, to: true)
        await service.changeLibrary(\.automaticUnfollows, to: true)
        await service.syncLibrary()
        await service.syncLibrary(finishReview: true)
        let devices = root.appending(path: "Listening Places/devices")
        let files = try FileManager.default.contentsOfDirectory(at: devices, includingPropertiesForKeys: nil)
        let mine = try #require(files.first)
        let original = try Data(contentsOf: mine)
        let peer = devices.appending(path: "1234abcd.json")
        let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: "1234abcd", appVersion: "test",
                                                               writtenAt: .now, records: [])
        let removal = PlacesRow(id: "sub:09157359a856586c", updated_at: PlacesRow.stamp(.now), deleted: true)
        let wire = try #require(try PlacesPublication.compose(base, rows: [removal], label: false, prior: nil))
        try wire.write(to: peer)
        let unreadable = devices.appending(path: "9999aaaa.json")
        try FileManager.default.createDirectory(at: unreadable, withIntermediateDirectories: false)
        await service.receiveAtLaunch { nil }
        #expect(service.libraryStatus.contains("sync paused"))
        #expect(try Data(contentsOf: mine) == original)
        #expect(try PodcastQuery.followedCount(in: ModelContext(context.container)) == 1)
        try FileManager.default.removeItem(at: unreadable)
        try Data("{".utf8).write(to: unreadable)
        await service.syncLibrary()
        #expect(service.libraryStatus.contains("Removals and first sharing are paused"))
        #expect(try PodcastQuery.followedCount(in: ModelContext(context.container)) == 1)
        try FileManager.default.removeItem(at: unreadable)
        await service.syncLibrary()
        let retained = ModelContext(context.container)
        #expect(try PodcastQuery.followedCount(in: retained) == 0)
        #expect(try retained.fetchCount(FetchDescriptor<QueueItem>()) == 1)
        #expect(try retained.fetch(FetchDescriptor<Episode>()).first?.positionSeconds == 65)
        #expect(try Data(contentsOf: peer) == wire)
    }
}

extension PlacesLibraryTests {
    @Test func twoIndependentPhoneStoresRequireConsentAndKeepTheirWriters() async throws {
        let scratch = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        func phoneStore(_ name: String) throws -> ModelContainer {
            try ModelContainer(for: Schema(versionedSchema: EarshotSchemaV14.self),
                configurations: ModelConfiguration("FutureMirrored", schema: Schema(EarshotSchemaV14.mirroredModels),
                    url: scratch.appending(path: name + ".store"), cloudKitDatabase: .none),
                ModelConfiguration("DeviceLocal", schema: Schema(EarshotSchemaV14.localModels),
                    url: scratch.appending(path: name + "-local.store"), cloudKitDatabase: .none))
        }
        let phoneA = try phoneStore("first")
        let phoneB = try phoneStore("second")
        defer { withExtendedLifetime((phoneA, phoneB)) {} }
        let a = phoneA.mainContext
        let b = phoneB.mainContext
        try approve(a)
        try approve(b)
        let show = Podcast(feedURL: url, title: "Synthetic public", speedOverride: 1.25)
        a.insert(show)
        let root = PodcastFolder(name: "Top", createdAt: now.addingTimeInterval(-10))
        let leaf = PodcastFolder(name: "Leaf", createdAt: now.addingTimeInterval(-5))
        a.insert(root)
        a.insert(leaf)
        leaf.parent = root
        a.insert(FolderMembership(folder: root, podcast: show))
        a.insert(FolderMembership(folder: leaf, podcast: show))
        a.insert(Podcast(feedURL: "https://private.invalid/feed?token=exclude", title: "Exclude secret"))
        try a.save()
        let parent = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let devices = parent.appending(path: "Listening Places/devices")
        let first = ListeningPlacesService()
        let second = ListeningPlacesService()
        first.configure(context: a)
        second.configure(context: b)
        defer { first.releasePersistence(); second.releasePersistence() }
        let idA = try #require(AppSettingsStore(context: a).rawValue(SettingsKey.listeningPlacesDeviceID))
        let idB = try #require(AppSettingsStore(context: b).rawValue(SettingsKey.listeningPlacesDeviceID))
        #expect(idA != idB)
        let fileA = devices.appending(path: idA + ".json")
        let fileB = devices.appending(path: idB + ".json")
        for phone in [first, second] {
            await phone.chooseFolder(parent, enableSharing: false)
            #expect(phone.library == PlacesOptions())
            #expect(!phone.enabled && !phone.receivePlaybackEnabled)
            await phone.changeLibrary(\.enabled, to: true)
            await phone.changeLibrary(\.folders, to: true)
            await phone.changeLibrary(\.speeds, to: true)
        }
        await first.syncLibrary()
        #expect(!FileManager.default.fileExists(atPath: fileA.path))
        await first.syncLibrary(finishReview: true)
        let original = try Data(contentsOf: fileA)
        let wire = String(decoding: original, as: UTF8.self)
        #expect(!wire.contains("private.invalid") && !wire.contains("Exclude secret"))
        #expect(!wire.contains("Synthetic public"))
        await second.receiveAtLaunch { nil }
        #expect(second.review.count == 3)
        #expect(try PodcastQuery.followedCount(in: b) == 0)
        #expect(!FileManager.default.fileExists(atPath: fileB.path))
        await second.syncLibrary(accepting: second.review.map(\.event))
        await second.syncLibrary(finishReview: true)
        let local = ModelContext(b.container)
        let imported = try #require(local.fetch(PodcastQuery.followedDescriptor()).first)
        #expect(imported.speedOverride == 1.25)
        #expect(imported.folderMemberships?.count == 2)
        #expect(imported.folderMemberships?.contains { $0.folder?.parent?.name == "Top" } == true)
        #expect(try Data(contentsOf: fileA) == original)
        let reply = try Data(contentsOf: fileB)
        await second.syncLibrary()
        #expect(try Data(contentsOf: fileB) == reply)
        await second.forgetUnavailableFolder()
        #expect(try PodcastQuery.followedCount(in: ModelContext(b.container)) == 1)
        #expect(try Data(contentsOf: fileA) == original)
        #expect(first.library.reviewed && !second.library.enabled)
    }
}

extension PlacesLibraryTests {
    private func reviewedPhone(_ context: ModelContext, root: URL) async throws -> ListeningPlacesService {
        try approve(context)
        let show = Podcast(feedURL: url, title: "Synthetic", createdAt: Date.now.addingTimeInterval(-600))
        context.insert(show)
        let episode = Episode(guid: "local", title: "Local", audioURL: url + "/sample", positionSeconds: 65)
        episode.podcast = show
        context.insert(episode)
        context.insert(QueueItem(episode: episode, position: 0))
        context.insert(Bookmark(episode: episode, positionSeconds: 17))
        context.insert(ListeningSession(episode: episode, podcast: show, durationSeconds: 65))
        try context.save()
        episode.downloadPath = "synthetic"
        ActiveDownload.setDownloadStatus(.downloaded, on: episode, in: context)
        try context.save()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let service = ListeningPlacesService()
        service.configure(context: context)
        await service.chooseFolder(root, enableSharing: false)
        await service.changeLibrary(\.enabled, to: true)
        await service.changeLibrary(\.automaticUnfollows, to: true)
        await service.syncLibrary()
        await service.syncLibrary(finishReview: true)
        try #require(service.library.reviewed)
        return service
    }

    private func checkLocalState(_ context: ModelContext, followed: Bool) throws {
        let read = ModelContext(context.container)
        #expect(try PodcastQuery.followedCount(in: read) == (followed ? 1 : 0))
        let item = try #require(read.fetch(FetchDescriptor<QueueItem>()).first)
        #expect(item.position == 0)
        #expect(item.episode?.positionSeconds == 65)
        #expect(item.episode?.bookmarks?.first?.positionSeconds == 17)
        #expect(try read.fetchCount(FetchDescriptor<ListeningSession>()) == 1)
        let state = try #require(read.fetch(FetchDescriptor<LocalEpisodeState>()).first)
        #expect(state.downloadPath == "synthetic")
        #expect(state.downloadStatus == .downloaded)
    }

    @Test func invalidFollowCannotExposeOlderRemoval() async throws {
        let context = TestStore.freshContext()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = try await reviewedPhone(context, root: root)
        defer { service.releasePersistence() }
        let devices = root.appending(path: "Listening Places/devices")
        let id = "sub:09157359a856586c"
        let at = Date.now
        func file(_ writer: String, _ row: [String: Any]) throws -> ListeningPlacesOtherDeviceRead.File {
            let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: writer, appVersion: "test",
                                                                  writtenAt: at, records: [])
            var doc = try #require(JSONSerialization.jsonObject(with: base) as? [String: Any])
            doc["records"] = [row]
            return .init(fileName: writer + ".json", data: try JSONSerialization.data(withJSONObject: doc))
        }
        let older = try file("aa112233", ["id": id, "deleted": true, "updated_at": PlacesRow.stamp(at.addingTimeInterval(-120))])
        var follow: [String: Any] = ["id": id, "kind": "subscription", "private": false, "feed_url": url,
                                      "updated_at": PlacesRow.stamp(at.addingTimeInterval(-60))]
        try older.data.write(to: devices.appending(path: older.fileName))
        for field in ["prefs", "updated_at", "feed_url"] {
            var broken = follow
            if field == "prefs" { broken[field] = ["speed": 4.5] }
            else { broken[field] = field == "updated_at" ? "bad-date" : "https://invalid.test/feed?token=secret" }
            let newer = try file("bb112233", broken)
            for files in [[older, newer], [newer, older]] {
                let scan = PlacesEvent.scan(files, own: own, now: at)
                #expect(scan.invalid > 0)
                #expect(!scan.events.contains { $0.id == id })
            }
            try newer.data.write(to: devices.appending(path: newer.fileName))
            await service.receiveAtLaunch { nil }
            try checkLocalState(context, followed: true)
            await service.syncLibrary()
            #expect(service.libraryStatus.contains("Removals and first sharing are paused"))
            #expect(!service.review.contains { $0.event.row.removed })
            try checkLocalState(context, followed: true)
        }
        follow["prefs"] = ["speed": 1.25]
        let repaired = try file("bb112233", follow)
        try repaired.data.write(to: devices.appending(path: repaired.fileName))
        let scan = PlacesEvent.scan([older, repaired], own: own, now: at)
        #expect(scan.invalid == 0 && scan.events.first?.row.prefs?.speed == 1.25)
        await service.syncLibrary()
        #expect(!service.libraryStatus.contains("paused"))
        try checkLocalState(context, followed: true)
    }

    @Test func disconnectCannotExportAnEarlierRemoval() async throws {
        let context = TestStore.freshContext()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = try await reviewedPhone(context, root: root.appending(path: "A"))
        defer { service.releasePersistence() }
        let current = ModelContext(context.container)
        let show = try #require(current.fetch(FetchDescriptor<Podcast>()).first)
        try #require(SubscriptionRepository(context: current).unsubscribe(show))
        await service.syncLibrary()
        let a = root.appending(path: "A/Listening Places/devices")
        let file = try #require(FileManager.default.contentsOfDirectory(at: a, includingPropertiesForKeys: nil).first)
        let previous = try Data(contentsOf: file)
        try #require(String(decoding: previous, as: UTF8.self).contains("deleted"))
        await service.forgetUnavailableFolder()
        let other = root.appending(path: "B")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        await service.chooseFolder(other, enableSharing: false)
        await service.changeLibrary(\.enabled, to: true)
        await service.syncLibrary()
        #expect(service.preview.isEmpty)
        await service.syncLibrary(finishReview: true)
        #expect(service.library.reviewed)
        let b = other.appending(path: "Listening Places/devices")
        for next in try FileManager.default.contentsOfDirectory(at: b, includingPropertiesForKeys: nil) {
            #expect(next.lastPathComponent != file.lastPathComponent)
            #expect(try !String(decoding: Data(contentsOf: next), as: UTF8.self).contains("sub:"))
        }
        #expect(try PlacesLedger.keptAfterUnfollow(url, in: ModelContext(context.container)))
        #expect(try Data(contentsOf: file) == previous)
        try checkLocalState(context, followed: false)
    }

    @Test func addedFolderConsentRequiresFreshReview() async throws {
        let context = TestStore.freshContext()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = try await reviewedPhone(context, root: root)
        defer { service.releasePersistence() }
        let folder = PodcastFolder(name: "Private shelf")
        let excluded = Podcast(feedURL: "https://private.invalid/feed?token=exclude", title: "Never export")
        excluded.subscriptionStateRaw = PodcastSubscriptionState.catalogOnly.rawValue
        context.insert(folder)
        context.insert(excluded)
        context.insert(FolderMembership(folder: folder, podcast: excluded))
        try context.save()
        let devices = root.appending(path: "Listening Places/devices")
        let mine = try #require(FileManager.default.contentsOfDirectory(at: devices, includingPropertiesForKeys: nil).first)
        let before = try Data(contentsOf: mine)
        await service.changeLibrary(\.folders, to: true)
        #expect(!service.library.reviewed)
        #expect(try Data(contentsOf: mine) == before)
        await service.receiveAtLaunch { nil }
        #expect(service.preview.contains { $0.name == "Private shelf" })
        #expect(try Data(contentsOf: mine) == before)
        await service.syncLibrary(finishReview: true)
        #expect(service.library.reviewed)
        let after = try String(decoding: Data(contentsOf: mine), as: UTF8.self)
        #expect(after.contains("Private shelf"))
        #expect(!after.contains("private.invalid") && !after.contains("Never export"))
        try checkLocalState(context, followed: true)
    }
}

extension PlacesLibraryTests {
    @Test func reselectSameFolderKeepsRemovalButSwitchingQuarantinesIt() async throws {
        let context = TestStore.freshContext()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let first = root.appending(path: "A")
        defer { try? FileManager.default.removeItem(at: root) }
        let service = try await reviewedPhone(context, root: first)
        defer { service.releasePersistence() }
        let local = ModelContext(context.container)
        let show = try #require(local.fetch(FetchDescriptor<Podcast>()).first)
        try #require(SubscriptionRepository(context: local).unsubscribe(show))
        await service.syncLibrary()
        await service.chooseFolder(first, enableSharing: false)
        await service.changeLibrary(\.enabled, to: true)
        await service.syncLibrary()
        #expect(service.preview.contains { $0.removed })
        let other = root.appending(path: "B")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        await service.chooseFolder(other, enableSharing: false)
        await service.changeLibrary(\.enabled, to: true)
        await service.syncLibrary()
        #expect(service.preview.isEmpty)
        #expect(try PlacesLedger.keptAfterUnfollow(url, in: ModelContext(context.container)))
        try checkLocalState(context, followed: false)
    }

    @Test func expandingReviewSurvivesRelaunchAndCanBeWithdrawn() async throws {
        let context = TestStore.freshContext()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = try await reviewedPhone(context, root: root)
        let devices = root.appending(path: "Listening Places/devices")
        let mine = try #require(FileManager.default.contentsOfDirectory(at: devices, includingPropertiesForKeys: nil).first)
        let before = try Data(contentsOf: mine)
        await service.changeLibrary(\.titles, to: true)
        service.releasePersistence()
        let restarted = ListeningPlacesService()
        let fresh = ModelContext(context.container)
        restarted.configure(context: fresh)
        defer { restarted.releasePersistence() }
        await restarted.receiveAtLaunch { nil }
        #expect(!restarted.library.reviewed)
        #expect(restarted.preview.contains { $0.title == "Synthetic" })
        #expect(try Data(contentsOf: mine) == before)
        await restarted.syncLibrary(finishReview: true)
        #expect(restarted.library.reviewed)
        await restarted.changeLibrary(\.speeds, to: true)
        #expect(!restarted.library.reviewed)
        await restarted.syncLibrary()
        await restarted.syncLibrary(finishReview: true)
        #expect(restarted.library.reviewed)
        await restarted.changeLibrary(\.deviceLabel, to: true)
        #expect(!restarted.library.reviewed)
        await restarted.changeLibrary(\.enabled, to: false)
        #expect(try !String(decoding: Data(contentsOf: mine), as: UTF8.self).contains("sub:"))
        try checkLocalState(context, followed: true)
    }
}

extension PlacesLibraryTests {
    @Test func oldUnboundLedgerDoesNotJoinANewReview() throws {
        let context = TestStore.freshContext()
        try approve(context)
        let id = "sub:09157359a856586c"
        let kept = Podcast(feedURL: url, title: "Kept")
        kept.subscriptionStateRaw = PodcastSubscriptionState.catalogOnly.rawValue
        context.insert(kept)
        let event = PlacesEvent(row: PlacesRow(id: id, updated_at: PlacesRow.stamp(now), deleted: true), source: "1234abcd")
        var legacy = PlacesLedger()
        legacy.events[id] = event
        legacy.lastPolicy = options
        legacy.dismissed[id] = event
        legacy.aliases["sub:0000000000000000"] = id
        legacy.waitingMemberships[id] = ["folder:1234abcd"]
        try PlacesLedger.save(legacy, key: PlacesLedger.key, in: context)
        try LocalAppSettingIdentity.setValue(PlacesRow.stamp(now), for: PlacesLedger.deletion + id, in: context)
        try context.save()
        let graph = try PlacesLibraryStore(context, options: PlacesOptions(enabled: true), own: own)
        #expect(try graph.snapshot().isEmpty)
        try context.save()
        let fresh = ModelContext(context.container)
        let saved = try PlacesLedger.load(PlacesLedger.self, key: PlacesLedger.key, in: fresh)
        let ledger = try #require(saved)
        #expect(ledger.events.isEmpty && ledger.aliases.isEmpty && ledger.dismissed.isEmpty)
        #expect(ledger.waitingMemberships.isEmpty)
        #expect(try PlacesLedger.keptAfterUnfollow(url, in: fresh))
        #expect(try fresh.fetchCount(FetchDescriptor<Podcast>()) == 1)
    }

    @Test func invalidLibraryRowDoesNotHideValidSiblingsOrTreatPlaybackAsAFollow() throws {
        let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: "aa112233", appVersion: "test",
                                                              writtenAt: now, records: [])
        var doc = try #require(JSONSerialization.jsonObject(with: base) as? [String: Any])
        let folder: [String: Any] = ["kind": "folder", "id": "folder:1234abcd", "name": "News",
                                     "updated_at": PlacesRow.stamp(now)]
        let unrelated: [String: Any] = ["kind": "file", "id": "file:test"]
        func scan(_ rows: [[String: Any]]) throws -> PlacesEvent.Scan {
            doc["records"] = rows
            let file = ListeningPlacesOtherDeviceRead.File(fileName: "aa112233.json",
                data: try JSONSerialization.data(withJSONObject: doc))
            return PlacesEvent.scan([file], own: own, now: now)
        }
        #expect(try scan([folder, unrelated]).invalid == 0)
        let result = try scan([folder, unrelated, ["kind": "subscription", "updated_at": "bad"]])
        #expect(result.invalid == 1)
        #expect(result.events.map(\.id) == ["folder:1234abcd"])
    }
}

extension PlacesLibraryTests {
    private func speedAndPendingFolder(_ context: ModelContext, root: URL,
                                       playback: Bool = false) async throws -> (ListeningPlacesService, URL) {
        let service = try await reviewedPhone(context, root: root)
        let local = ModelContext(context.container)
        let episode = try #require(local.fetch(FetchDescriptor<Episode>()).first)
        episode.podcast?.speedOverride = 1.75
        local.insert(PodcastFolder(name: "Not yet approved"))
        let writer = LocalAppSettingIdentity.value(for: SettingsKey.listeningPlacesDeviceID, in: local)
        try ListeningPlacesEventJournal.stageLocalMutation(of: episode, in: local, deviceID: try #require(writer))
        try local.save()
        if playback { await service.setEnabled(true) }
        await service.changeLibrary(\.speeds, to: true)
        await service.syncLibrary()
        await service.syncLibrary(finishReview: true)
        let devices = root.appending(path: "Listening Places/devices")
        let mine = try #require(FileManager.default.contentsOfDirectory(at: devices, includingPropertiesForKeys: nil).first)
        let before = try String(contentsOf: mine, encoding: .utf8)
        try #require(before.contains("sub:") && before.contains("1.75"))
        if playback { try #require(before.contains("65000")) }
        await service.changeLibrary(\.folders, to: true)
        await service.receiveAtLaunch { nil }
        try #require(service.preview.contains { $0.name == "Not yet approved" })
        #expect(try String(contentsOf: mine, encoding: .utf8) == before)
        return (service, mine)
    }

    @Test func deviceOnlyWithdrawsWhileAwaitingReview() async throws {
        let context = TestStore.freshContext()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (service, mine) = try await speedAndPendingFolder(context, root: root)
        defer { service.releasePersistence() }
        await service.deviceOnly(url, enabled: true)
        let result = try String(contentsOf: mine, encoding: .utf8)
        #expect(!result.contains("sub:") && !result.contains("Not yet approved"))
        #expect(!service.library.reviewed && !service.hasLibraryPreview)
        await service.syncLibrary()
        #expect(!service.preview.contains { !$0.folder })
        try checkLocalState(context, followed: true)
    }

    @Test func speedWithdrawalPreservesIndependentPlayback() async throws {
        for playback in [false, true] {
            let context = TestStore.freshContext()
            let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let (service, mine) = try await speedAndPendingFolder(context, root: root, playback: playback)
            defer { service.releasePersistence() }
            await service.changeLibrary(\.speeds, to: false)
            let result = try String(contentsOf: mine, encoding: .utf8)
            #expect(!result.contains("speed") && !result.contains("Not yet approved"))
            #expect(result.contains("65000") == playback)
            #expect(!service.library.reviewed && !service.hasLibraryPreview)
            try checkLocalState(context, followed: true)
        }
    }

    @Test func failedPendingWithdrawalRetriesOnRestartBeforeReview() async throws {
        let context = TestStore.freshContext()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (first, mine) = try await speedAndPendingFolder(context, root: root)
        first.releasePersistence()
        let original = try Data(contentsOf: mine)
        let blocked = ListeningPlacesService(replaceObservedDeviceFile: { _, _, _, _ in
            throw CocoaError(.fileWriteNoPermission)
        })
        let second = ModelContext(context.container)
        blocked.configure(context: second)
        await blocked.changeLibrary(\.speeds, to: false)
        #expect(blocked.withdrawing)
        #expect(!blocked.library.reviewed)
        #expect(try Data(contentsOf: mine) == original)
        await blocked.syncLibrary(finishReview: true)
        #expect(blocked.withdrawing && !blocked.library.reviewed && !blocked.hasLibraryPreview)
        blocked.releasePersistence()
        let restarted = ListeningPlacesService()
        let fresh = ModelContext(context.container)
        restarted.configure(context: fresh)
        defer { restarted.releasePersistence() }
        await restarted.receiveAtLaunch { nil }
        let result = try String(contentsOf: mine, encoding: .utf8)
        #expect(!result.contains("speed") && !result.contains("Not yet approved"))
        #expect(!restarted.withdrawing && !restarted.library.reviewed)
        #expect(restarted.preview.contains { $0.name == "Not yet approved" })
        await restarted.syncLibrary(finishReview: true)
        let approved = try String(contentsOf: mine, encoding: .utf8)
        #expect(!approved.contains("speed") && approved.contains("Not yet approved"))
        try checkLocalState(context, followed: true)
    }
}
