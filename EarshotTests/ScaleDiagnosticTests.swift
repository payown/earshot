import XCTest
import SwiftData
import Darwin
@testable import Earshot

/// Diagnostic-only synthetic-library scale profile (2026-07-02 overnight session).
///
/// Measures how the data-layer operations that back the main screens behave as the
/// library grows to 10, 100, 1_000, 10_000, and 100_000 podcasts. These are
/// data-layer proxies, not full UI timings: true launch/scroll timing needs an
/// XCUITest harness + Instruments on device (there are no UI tests yet, #388). But
/// the fetch/sort work measured here is what dominates the screens' cost at scale,
/// so it's the right signal for where performance work should focus (see
/// claude_work_july_2.md Phase 6).
///
/// Skipped by default so it never slows the normal suite. Run explicitly with:
///   RUN_SCALE_DIAG=1 xcodebuild test ... -only-testing:EarshotTests/ScaleDiagnosticTests
///
/// The library is grown CUMULATIVELY through each checkpoint and a marker row is
/// printed immediately after each measurement, so partial results survive even if
/// a high scale hangs or exhausts memory (which is itself a finding to report).
@MainActor
final class ScaleDiagnosticTests: XCTestCase {

    /// One inbox-eligible episode per podcast (status `.newEpisode`, not dismissed),
    /// so the inbox candidate set grows with the library — a worst case that
    /// exercises the inbox query's ceiling rather than the capped steady state.
    private let checkpoints = [10, 100, 1_000, 10_000, 100_000]

    func test_libraryScaleProfile() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RUN_SCALE_DIAG"] != nil,
            "Set RUN_SCALE_DIAG=1 to run the scale diagnostic (slow; diagnostic only)."
        )

        // Own in-memory container so the shared TestStore isn't polluted and disk
        // I/O doesn't add noise. (In-memory also means a 100k run stresses real RAM
        // — an OOM there is a legitimate finding.)
        let container = try ModelContainerFactory.makeInMemory()
        let context = container.mainContext
        let inbox = InboxRepository(context: context)

        print("SCALEDIAG|header|scale|insertMs|loadSubsMs|loadInboxMs|peakRssMB")

        var inserted = 0
        for scale in checkpoints {
            // Cumulatively insert the delta to reach this scale.
            let insertMs = measureMs {
                autoreleasepool {
                    var sinceSave = 0
                    while inserted < scale {
                        let podcast = Podcast(
                            feedURL: "https://feed.test/\(inserted)/rss.xml",
                            title: Self.title(for: inserted)
                        )
                        context.insert(podcast)
                        let episode = Episode(
                            guid: "ep-\(inserted)",
                            title: "Episode \(inserted)",
                            audioURL: "https://feed.test/\(inserted)/audio.mp3",
                            pubDate: Date(timeIntervalSince1970: TimeInterval(inserted)),
                            status: .newEpisode,
                            inboxDismissed: false
                        )
                        episode.podcast = podcast
                        context.insert(episode)
                        inserted += 1
                        sinceSave += 1
                        // Batch saves so a huge insert doesn't hold everything
                        // un-persisted, mirroring FeedRefreshActor's batching.
                        if sinceSave >= 5_000 {
                            try? context.save()
                            sinceSave = 0
                        }
                    }
                    try? context.save()
                }
            }

            // Subscriptions load proxy: the fetch + in-memory title sort that
            // SubscriptionsView does (@Query(sort: \.title) then LibrarySort).
            var podcastCount = 0
            let loadSubsMs = measureMs {
                autoreleasepool {
                    let descriptor = FetchDescriptor<Podcast>(sortBy: [SortDescriptor(\.title)])
                    let podcasts = (try? context.fetch(descriptor)) ?? []
                    let sorted = podcasts.sorted { LibrarySort.titlesInOrder($0.title, $1.title) }
                    podcastCount = sorted.count
                }
            }

            // Inbox load proxy: InboxRepository.inboxEpisodes() — the exact call the
            // Inbox screen and the RootView badge run.
            var inboxCount = 0
            let loadInboxMs = measureMs {
                autoreleasepool {
                    inboxCount = inbox.inboxEpisodes().count
                }
            }

            let rssMB = Self.residentMemoryMB()
            print(String(
                format: "SCALEDIAG|row|%d|%.1f|%.1f|%.1f|%.1f (podcasts=%d inbox=%d)",
                scale, insertMs, loadSubsMs, loadInboxMs, rssMB, podcastCount, inboxCount
            ))
        }

        // Always passes — this profiles, it doesn't assert a threshold.
        XCTAssertGreaterThan(inserted, 0)
    }

    // MARK: Helpers

    /// Elapsed wall-clock milliseconds for `work`.
    private func measureMs(_ work: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        work()
        let end = DispatchTime.now().uptimeNanoseconds
        return Double(end - start) / 1_000_000
    }

    /// A spread of titles so the title sort does real comparison work rather than
    /// sorting a run of identical strings.
    private static func title(for index: Int) -> String {
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        let a = letters[letters.index(letters.startIndex, offsetBy: index % 26)]
        let b = letters[letters.index(letters.startIndex, offsetBy: (index / 26) % 26)]
        return "\(a)\(b) Podcast \(index)"
    }

    /// Resident set size in MB via mach task info, or -1 if unavailable.
    private static func residentMemoryMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
    }
}

private struct AuditFeed: FeedFetching {
    func fetch(_ urlString: String) async throws -> ParsedFeed {
        ParsedFeed(title: urlString, episodes: (0..<10).map {
            ParsedEpisode(guid: "\(urlString)-\($0)", title: "Story \($0)", audioURL: "\(urlString)/\($0).mp3",
                          pubDate: Date(timeIntervalSince1970: Double(1_700_000_000 + $0)))
        })
    }
}

extension ScaleDiagnosticTests {
    func testImportAndRefreshAudit() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EARSHOT_AUDIT"] == "1")
        for _ in 0..<3 {
            let store = try ModelContainerFactory.makeInMemory()
            let context = store.mainContext
            let repo = SubscriptionRepository(context: context, feed: AuditFeed(), isEntitled: true)
            let service = OPMLImportService(context: context, subscriptions: repo)
            let opml = OPMLDocument.export((0..<50).map { ("Feed \($0)", "https://example.test/\($0)") })
            let start = ProcessInfo.processInfo.systemUptime
            let outcome = await service.importOPML(opml)
            let middle = ProcessInfo.processInfo.systemUptime
            let report = await repo.refreshAllReport()
            let end = ProcessInfo.processInfo.systemUptime
            XCTAssertEqual(outcome.importedCount, 50)
            XCTAssertEqual(report.succeeded, 50)
            XCTAssertEqual(report.failed, 0)
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<Episode>()), 500)
            let batch = try context.fetch(FetchDescriptor<Episode>(sortBy: [SortDescriptor(\.guid)]))
            let queue = QueueRepository(context: context)
            let bulk = measureMs { queue.add(batch) }
            XCTAssertEqual(queue.queue().map(\.guid), batch.map(\.guid))
            print("BULK_AUDIT \(bulk)")
            print("IMPORT_AUDIT import=\((middle-start)*1000) refresh=\((end-middle)*1000)")
        }
    }

    func testMixedHistoryAudit() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EARSHOT_AUDIT"] == "1")
        let store = try ModelContainerFactory.makeInMemory()
        let context = store.mainContext
        context.autosaveEnabled = false
        let legacy = ProcessInfo.processInfo.environment["EARSHOT_LEGACY_SORT"] == "1"
        let folder = PodcastFolder(name: "News")
        context.insert(folder)
        var shows: [Podcast] = []
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        for count in [10, 50, 100, 250, 300, 500, 1000] {
            for i in shows.count..<count {
                let title = Self.title(for: i * 37)
                let podcast = Podcast(feedURL: "https://audit.test/\(i)", title: i % 2 == 0 ? "The " + title : title)
                podcast.createdAt = now.addingTimeInterval(-Double(86400 * (i + 1)))
                context.insert(podcast)
                if i.isMultiple(of: 2) { podcast.refreshedAt = now }
                if i.isMultiple(of: 3) { context.insert(FolderMembership(folder: folder, podcast: podcast)) }
                shows.append(podcast)
                for j in 0..<100 {
                    let date = now.addingTimeInterval(-Double(j * 86400 + i))
                    let status: EpisodeStatus = j == 0 ? .inQueue : j >= 50 ? .played : j >= 40 ? .expired : .newEpisode
                    let episode = Episode(guid: "\(i)-\(j)", title: "Story \(j)", audioURL: "https://audit.test/\(i)/\(j)",
                                          pubDate: date, status: status, downloadStatus: j == 0 ? .downloaded : .none,
                                          positionSeconds: j == 1 ? 20 : 0, playedAt: j >= 50 ? date : nil,
                                          inboxDismissed: j == 0 || j >= 6, createdAt: date)
                    episode.podcast = podcast
                    context.insert(episode)
                    if j == 0 { context.insert(QueueItem(episode: episode, position: i)) }
                    if j == 1 { context.insert(Bookmark(episode: episode, positionSeconds: 10)) }
                    if j == 50 {
                        context.insert(ListeningSession(episode: episode, podcast: podcast, durationSeconds: 1800, date: date))
                    }
                }
                if i % 10 == 9 { try context.save() }
            }
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<Episode>()), count * 100)
            let descriptor = FetchDescriptor<Podcast>(sortBy: [SortDescriptor(\.title)])
            let input = try context.fetch(descriptor)
            XCTAssertEqual(input.count, count)
            let page = EpisodeListDataSource(context: context, podcastID: input[0].persistentModelID,
                                             podcastTitle: input[0].title)
            let queue = QueueRepository(context: context)
            for _ in 0..<5 {
                var sorted: [Podcast] = []
                let sort = measureMs {
                    sorted = legacy
                        ? input.sorted { LibrarySort.titlesInOrder($0.displayName, $1.displayName) }
                        : LibrarySort.alphabetical(input) { $0.displayName }
                }
                XCTAssertEqual(sorted.count, count)
                let start = ProcessInfo.processInfo.systemUptime
                let inbox = try await InboxSnapshotLoader.all(modelContainer: store, optInOnly: false)
                let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
                XCTAssertEqual(inbox.ids.count, count * 5)
                let queueMS = measureMs { XCTAssertEqual(queue.queue().count, count) }
                let episodes = measureMs { page.resetAndLoad(filter: .all, sort: .latestFirst, searchText: "") }
                XCTAssertEqual(page.episodes.count, 100)
                let search = measureMs { page.resetAndLoad(filter: .all, sort: .latestFirst, searchText: "Story 2") }
                XCTAssertEqual(page.episodes.count, 11)
                print("MIXED_AUDIT \(count) \(sort) \(elapsed) \(queueMS) \(episodes) \(search) \(Self.residentMemoryMB())")
            }
        }
    }
}

extension ScaleDiagnosticTests {
    func testLibrarySortMetrics() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EARSHOT_AUDIT"] == "1")
        let shows = (0..<1_000).map {
            Podcast(feedURL: "https://audit.test/\($0)", title: "The " + Self.title(for: $0 * 37))
        }
        let legacy = ProcessInfo.processInfo.environment["EARSHOT_LEGACY_SORT"] == "1"
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric(), XCTStorageMetric()]) {
            let sorted = legacy
                ? shows.sorted { LibrarySort.titlesInOrder($0.displayName, $1.displayName) }
                : LibrarySort.alphabetical(shows) { $0.displayName }
            XCTAssertEqual(sorted.count, shows.count)
        }
    }
}

private struct InterruptedAuditFeed: FeedFetching {
    func fetch(_ urlString: String) async throws -> ParsedFeed {
        throw URLError(urlString.hasSuffix("0") ? .notConnectedToInternet : .networkConnectionLost)
    }
}

extension ScaleDiagnosticTests {
    func testOfflineAndInterruptedRefreshPreserveQueueAndProgress() async throws {
        let store = try ModelContainerFactory.makeInMemory()
        let context = store.mainContext
        for index in 0..<2 {
            let show = Podcast(feedURL: "https://audit.test/\(index)", title: "Show \(index)")
            let item = Episode(guid: "\(index)", title: "Story", audioURL: "https://audit.test/\(index).mp3",
                               status: .inQueue, positionSeconds: 45, inboxDismissed: true)
            context.insert(show)
            item.podcast = show
            context.insert(item)
            context.insert(QueueItem(episode: item, position: index))
        }
        try context.save()
        let repo = SubscriptionRepository(context: context, feed: InterruptedAuditFeed())
        let report = await repo.refreshAllReport()
        XCTAssertEqual(report.failed, 2)
        XCTAssertEqual(report.durableInsertions, 0)
        let reader = ModelContext(store)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Episode>()), 2)
        let queued = QueueRepository(context: reader).queue()
        XCTAssertEqual(queued.map(\.guid), ["0", "1"])
        XCTAssertTrue(queued.allSatisfy { $0.inboxDismissed && $0.positionSeconds == 45 })
    }
}
