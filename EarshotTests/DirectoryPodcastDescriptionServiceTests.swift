import XCTest
@testable import Earshot

final class DirectoryPodcastDescriptionServiceTests: XCTestCase {
    func testPolicyRequiresVoiceOverAndAnEnabledDescriptionMode() {
        XCTAssertFalse(DirectoryPodcastDescriptionPolicy.shouldLoad(
            voiceOverEnabled: false, mode: .brief
        ))
        XCTAssertFalse(DirectoryPodcastDescriptionPolicy.shouldLoad(
            voiceOverEnabled: true, mode: .off
        ))
        XCTAssertTrue(DirectoryPodcastDescriptionPolicy.shouldLoad(
            voiceOverEnabled: true, mode: .brief
        ))
        XCTAssertTrue(DirectoryPodcastDescriptionPolicy.shouldLoad(
            voiceOverEnabled: true, mode: .full
        ))
    }

    func testLoadsDescriptionsAndCachesMissingValues() async {
        let feed = DirectoryDescriptionFeedStub(descriptions: [
            "https://one.example/feed": "First description",
        ])
        let service = DirectoryPodcastDescriptionService(feed: feed)

        let first = await service.descriptions(for: [
            "https://one.example/feed", "https://two.example/feed",
        ])
        let second = await service.descriptions(for: [
            "https://one.example/feed", "https://two.example/feed",
        ])

        XCTAssertEqual(first, ["https://one.example/feed": "First description"])
        XCTAssertEqual(second, first)
        let counts = await feed.requestCounts
        XCTAssertEqual(counts["https://one.example/feed"], 1)
        XCTAssertEqual(counts["https://two.example/feed"], 1)
        let fullFetches = await feed.fullFeedRequestCount
        XCTAssertEqual(fullFetches, 0,
                       "Directory speech must not request full episode catalogs")
    }

    func testDeduplicatesCanonicalFeedURLs() async {
        let feed = DirectoryDescriptionFeedStub(descriptions: [
            "https://example.com/feed": "Description",
        ])
        let service = DirectoryPodcastDescriptionService(feed: feed)

        let descriptions = await service.descriptions(for: [
            "HTTPS://Example.COM:443/feed#top", "https://example.com/feed",
        ])

        XCTAssertEqual(descriptions, ["https://example.com/feed": "Description"])
        let counts = await feed.requestCounts
        XCTAssertEqual(counts["https://example.com/feed"], 1)
    }

    func testTransientFailuresAreRetriedInsteadOfCachedAsMissing() async {
        let feed = DirectoryDescriptionFeedStub(
            descriptions: [:],
            failingURLs: ["https://offline.example/feed"]
        )
        let service = DirectoryPodcastDescriptionService(feed: feed)

        _ = await service.descriptions(for: ["https://offline.example/feed"])
        _ = await service.descriptions(for: ["https://offline.example/feed"])

        let counts = await feed.requestCounts
        XCTAssertEqual(counts["https://offline.example/feed"], 2)
    }

    func testFeedDownloadsRespectConcurrencyLimit() async {
        let urls = (1...8).map { "https://\($0).example/feed" }
        let feed = DirectoryDescriptionFeedStub(
            descriptions: Dictionary(uniqueKeysWithValues: urls.map { ($0, "Description") }),
            delayNanoseconds: 20_000_000
        )
        let service = DirectoryPodcastDescriptionService(feed: feed)

        _ = await service.descriptions(for: urls, maximumConcurrent: 3)

        let maximum = await feed.maximumActiveRequests
        XCTAssertEqual(maximum, 3)
    }

    func testDefaultConcurrencyIsConservativeForInteractiveSearch() async {
        let urls = (1...6).map { "https://\($0).example/feed" }
        let feed = DirectoryDescriptionFeedStub(
            descriptions: Dictionary(uniqueKeysWithValues: urls.map { ($0, "Description") }),
            delayNanoseconds: 20_000_000
        )
        let service = DirectoryPodcastDescriptionService(feed: feed)

        _ = await service.descriptions(for: urls)

        let maximum = await feed.maximumActiveRequests
        XCTAssertEqual(maximum, 2)
    }

    func testPageExtensionKeepsExistingSpokenDescriptionsUntilNewPageCompletes() {
        let firstPage = (1...25).map { "https://\($0).example/feed" }
        let secondPage = firstPage + (26...50).map { "https://\($0).example/feed" }
        let existing = Dictionary(uniqueKeysWithValues: firstPage.map { ($0, "Description \($0)") })
        let prioritized = [firstPage[0]: "Updated first description"]

        let partial = DirectoryPodcastDescriptionSnapshot.merging(
            existing: existing, incoming: prioritized, visibleFeedURLs: secondPage
        )
        XCTAssertEqual(partial.count, 25)
        XCTAssertEqual(partial[firstPage[0]], "Updated first description")
        XCTAssertEqual(partial[firstPage[24]], existing[firstPage[24]])

        let newPage = Dictionary(uniqueKeysWithValues: secondPage.map { ($0, "New \($0)") })
        let complete = DirectoryPodcastDescriptionSnapshot.merging(
            existing: partial, incoming: newPage, visibleFeedURLs: secondPage
        )
        XCTAssertEqual(complete.count, 50)
        XCTAssertEqual(complete[firstPage[24]], newPage[firstPage[24]])
    }

    func testNewResultsPruneDescriptionsForRowsNoLongerVisible() {
        let snapshot = DirectoryPodcastDescriptionSnapshot.merging(
            existing: ["https://old.example/feed": "Old", "https://new.example/feed": "Saved"],
            incoming: ["https://new.example/feed": "Current"],
            visibleFeedURLs: ["HTTPS://NEW.EXAMPLE:443/feed#top"]
        )
        XCTAssertEqual(snapshot, ["https://new.example/feed": "Current"])
    }

}

private actor DirectoryDescriptionFeedStub: FeedFetching {
    let descriptions: [String: String]
    let failingURLs: Set<String>
    let delayNanoseconds: UInt64
    private(set) var requestCounts: [String: Int] = [:]
    private(set) var fullFeedRequestCount = 0
    private(set) var maximumActiveRequests = 0
    private var activeRequests = 0

    init(
        descriptions: [String: String],
        failingURLs: Set<String> = [],
        delayNanoseconds: UInt64 = 0
    ) {
        self.descriptions = descriptions
        self.failingURLs = failingURLs
        self.delayNanoseconds = delayNanoseconds
    }

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        fullFeedRequestCount += 1
        let description = try await fetchDescription(urlString)
        return ParsedFeed(
            title: "Show",
            artworkURL: nil,
            description: description,
            author: nil,
            websiteURL: nil,
            language: nil,
            category: nil,
            episodes: []
        )
    }

    func fetchDescription(_ urlString: String) async throws -> String? {
        requestCounts[urlString, default: 0] += 1
        activeRequests += 1
        maximumActiveRequests = max(maximumActiveRequests, activeRequests)
        defer { activeRequests -= 1 }
        if delayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: delayNanoseconds)
        }
        if failingURLs.contains(urlString) { throw URLError(.notConnectedToInternet) }
        return descriptions[urlString]
    }
}
