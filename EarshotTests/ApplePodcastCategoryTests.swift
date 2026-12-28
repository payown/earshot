import UIKit
import XCTest
@testable import Earshot

final class ApplePodcastCategoryTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    func testReturnTargetTracksPodcastAcrossReorderAndRespectsNewFocus() {
        func row(_ id: String, _ feed: String, title: String = "Same title") -> PodcastSearchResult {
            PodcastSearchResult(id: id, title: title, author: nil, artworkURL: nil, feedURL: feed)
        }
        let other = row("a", "https://a.invalid")
        let target = DirectoryReturnTarget(row("b", "https://b.invalid"))
        let updated = row("b", "https://b.invalid", title: "Renamed")
        XCTAssertEqual(target.resolve(in: [updated, other], focused: nil), "b")
        XCTAssertNil(target.resolve(in: [other, updated], focused: "a"))
        XCTAssertNil(target.resolve(in: [other], focused: nil))
        XCTAssertNil(target.resolve(in: [row("b", "https://different.invalid")], focused: nil))
    }

    @MainActor
    func testChartHandoffRequiresSameRelabeledButtonAndLiveOriginalRow() throws {
        let row = UIButton(frame: CGRect(x: 10, y: 100, width: 250, height: 44))
        row.accessibilityTraits = .button
        row.accessibilityFrame = row.frame
        row.accessibilityLabel = "Show"
        let back = UIButton()
        back.accessibilityTraits = .button
        back.accessibilityLabel = "Arts"
        XCTAssertNil(ChartFocusHandoff(row: row, expectedLabel: "Different show"))
        let handoff = try XCTUnwrap(ChartFocusHandoff(row: row, expectedLabel: "Show"))
        XCTAssertNil(handoff.returnRow(current: back))
        handoff.captureOutgoingButton(back)
        XCTAssertNil(handoff.returnRow(current: back))
        back.accessibilityLabel = "Browse categories"
        XCTAssertTrue(handoff.returnRow(current: back) === row)
        XCTAssertNil(handoff.returnRow(current: UIButton()))
        XCTAssertNil(handoff.returnRow(current: nil))
        row.accessibilityLabel = "Reused"
        XCTAssertNil(handoff.returnRow(current: back))
    }

    @MainActor
    func testChartHandoffDoesNotRetainRemovedRowOrRedirectHeadingReturn() throws {
        var row: UIButton? = UIButton(frame: CGRect(x: 10, y: 100, width: 250, height: 44))
        row?.accessibilityTraits = .button
        row?.accessibilityFrame = CGRect(x: 10, y: 100, width: 250, height: 44)
        row?.accessibilityLabel = "Show"
        let handoff = try XCTUnwrap(ChartFocusHandoff(row: row, expectedLabel: "Show"))
        let heading = UILabel()
        heading.accessibilityLabel = "Detail"
        handoff.captureOutgoingButton(heading)
        heading.accessibilityLabel = "Chart"
        XCTAssertNil(handoff.returnRow(current: heading))
        let back = UIButton()
        back.accessibilityTraits = .button
        back.accessibilityLabel = "Fiction"
        handoff.captureOutgoingButton(back)
        weak var original = row
        row = nil
        back.accessibilityLabel = "Browse categories"
        XCTAssertNil(original)
        XCTAssertNil(handoff.returnRow(current: back))
    }

    func testTaxonomyHasUniqueIDsAndNames() {
        let categories = ApplePodcastCategories.all
        let flattened = categories + categories.flatMap(\.subcategories)

        XCTAssertEqual(categories.count, 19)
        XCTAssertEqual(Set(flattened.map(\.id)).count, flattened.count)
        XCTAssertEqual(Set(flattened.map(\.name)).count, flattened.count)
    }

    func testTaxonomyContainsExpectedParentAndSubcategories() throws {
        let fiction = try XCTUnwrap(ApplePodcastCategories.all.first { $0.name == "Fiction" })
        XCTAssertEqual(fiction.id, "1483")
        XCTAssertEqual(
            fiction.subcategories.map(\.name),
            ["Comedy Fiction", "Drama", "Science Fiction"]
        )

        let sports = try XCTUnwrap(ApplePodcastCategories.all.first { $0.name == "Sports" })
        XCTAssertEqual(sports.subcategories.count, 15)
        XCTAssertTrue(sports.subcategories.contains { $0.id == "1547" && $0.name == "American Football" })
    }

    func testStorefrontUsesTwoLetterRegionAndFallsBackForInvalidValues() {
        XCTAssertEqual(ApplePodcastCategoryService.sanitizedStorefront("SE"), "se")
        XCTAssertEqual(ApplePodcastCategoryService.sanitizedStorefront("USA"), "us")
        XCTAssertEqual(ApplePodcastCategoryService.sanitizedStorefront("1!"), "us")
    }

    func testCategoryLoadPreservesChartOrderAndMapsLookupFields() async throws {
        let chart = Data("""
        {"feed":{"entry":[
          {"id":{"attributes":{"im:id":"20"}}},
          {"id":{"attributes":{"im:id":"10"}}}
        ]}}
        """.utf8)
        // Lookup deliberately returns the opposite order. The chart ranking wins.
        let lookup = Data("""
        {"results":[
          {"collectionId":10,"collectionName":"Second","artistName":"B",
           "feedUrl":"https://second.example/feed","artworkUrl100":"https://img/second"},
          {"collectionId":20,"collectionName":"First","artistName":"A",
           "feedUrl":"https://first.example/feed","artworkUrl600":"https://img/first"}
        ]}
        """.utf8)
        MockURLProtocol.setOutcomes([
            .response(statusCode: 200, data: chart),
            .response(statusCode: 200, data: lookup),
        ])

        let outcome = await ApplePodcastCategoryService(
            session: MockURLProtocol.makeSession(), cache: ApplePodcastCategoryCache()
        ).topPodcasts(categoryID: "1483", storefront: "se", limit: 100)

        guard case let .results(results) = outcome else {
            return XCTFail("Expected category results")
        }
        XCTAssertEqual(results.map(\.title), ["First", "Second"])
        XCTAssertEqual(results.map(\.author), ["A", "B"])
        XCTAssertEqual(results.map(\.feedURL), [
            "https://first.example/feed", "https://second.example/feed",
        ])
        XCTAssertEqual(results.first?.artworkURL, "https://img/first")

        let requests = MockURLProtocol.requestedURLs
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].host, "itunes.apple.com")
        XCTAssertEqual(requests[0].path, "/se/rss/toppodcasts/limit=100/genre=1483/json")
        let lookupItems = URLComponents(
            url: requests[1], resolvingAgainstBaseURL: false
        )?.queryItems
        XCTAssertEqual(lookupItems?.first { $0.name == "id" }?.value, "20,10")
        XCTAssertEqual(lookupItems?.first { $0.name == "country" }?.value, "se")
        XCTAssertEqual(lookupItems?.first { $0.name == "entity" }?.value, "podcast")
    }

    func testMissingFeedAndCanonicalDuplicateAreDropped() async {
        let chart = Data("""
        {"feed":{"entry":[
          {"id":{"attributes":{"im:id":"1"}}},
          {"id":{"attributes":{"im:id":"2"}}},
          {"id":{"attributes":{"im:id":"3"}}}
        ]}}
        """.utf8)
        let lookup = Data("""
        {"results":[
          {"collectionId":1,"collectionName":"First","feedUrl":"HTTPS://Example.COM:443/feed#top"},
          {"collectionId":2,"collectionName":"No Feed"},
          {"collectionId":3,"collectionName":"Duplicate","feedUrl":"https://example.com/feed"}
        ]}
        """.utf8)
        MockURLProtocol.setOutcomes([
            .response(statusCode: 200, data: chart),
            .response(statusCode: 200, data: lookup),
        ])

        let outcome = await ApplePodcastCategoryService(
            session: MockURLProtocol.makeSession(), cache: ApplePodcastCategoryCache()
        ).topPodcasts(categoryID: "1301", storefront: "us", limit: 25)

        guard case let .results(results) = outcome else {
            return XCTFail("Expected category results")
        }
        XCTAssertEqual(results.map(\.title), ["First"])
    }

    func testEmptyChartReturnsEmptyWithoutLookupRequest() async {
        MockURLProtocol.setOutcomes([
            .response(statusCode: 200, data: Data(#"{"feed":{}}"#.utf8)),
        ])

        let outcome = await ApplePodcastCategoryService(
            session: MockURLProtocol.makeSession(), cache: ApplePodcastCategoryCache()
        ).topPodcasts(categoryID: "1511", storefront: "us", limit: 25)

        XCTAssertEqual(outcome, .results([]))
        XCTAssertEqual(MockURLProtocol.requestedURLs.count, 1)
    }

    func testMalformedChartAndLookupFailuresReturnFailure() async {
        MockURLProtocol.setOutcomes([
            .response(statusCode: 200, data: Data("bad chart".utf8)),
        ])
        let service = ApplePodcastCategoryService(
            session: MockURLProtocol.makeSession(), cache: ApplePodcastCategoryCache()
        )
        let malformedOutcome = await service.topPodcasts(
            categoryID: "1483", storefront: "us", limit: 25
        )
        XCTAssertEqual(malformedOutcome, .failure)

        MockURLProtocol.reset()
        let chart = Data(#"{"feed":{"entry":[{"id":{"attributes":{"im:id":"1"}}}]}}"#.utf8)
        MockURLProtocol.setOutcomes([
            .response(statusCode: 200, data: chart),
            .failure(URLError(.notConnectedToInternet)),
        ])
        let networkOutcome = await service.topPodcasts(
            categoryID: "1483", storefront: "us", limit: 25
        )
        XCTAssertEqual(networkOutcome, .failure)
    }

    func testCategoryDiagnosticOmitsTransportErrorText() async {
        let capture = NetworkLogCapture()
        let error = URLError(.timedOut, userInfo: [NSLocalizedDescriptionKey: "category-secret https://private.example/?token=secret"])
        MockURLProtocol.setOutcomes([.failure(error)])
        let service = ApplePodcastCategoryService(session: MockURLProtocol.makeSession(),
                                                  cache: ApplePodcastCategoryCache(),
                                                  log: { _, message in capture.append(message) })
        let outcome = await service.topPodcasts(categoryID: "1483", storefront: "us")
        XCTAssertEqual(outcome, .failure)
        XCTAssertEqual(capture.messages, ["Apple podcast category load failed for genre 1483: URL error -1001"])
        let log = capture.messages.joined(separator: " ")
        for secret in ["category-secret", "private.example", "token=secret"] {
            XCTAssertFalse(log.contains(secret))
        }
    }

    func testInvalidCategoryShortCircuitsWithoutNetwork() async {
        let outcome = await ApplePodcastCategoryService(
            session: MockURLProtocol.makeSession(), cache: ApplePodcastCategoryCache()
        ).topPodcasts(categoryID: "1483&limit=999", storefront: "us", limit: 999)

        XCTAssertEqual(outcome, .failure)
        XCTAssertTrue(MockURLProtocol.requestedURLs.isEmpty)
    }

    func testLimitIsClampedToOneThroughOneHundred() async {
        let empty = Data(#"{"feed":{}}"#.utf8)
        MockURLProtocol.setOutcomes([
            .response(statusCode: 200, data: empty),
            .response(statusCode: 200, data: empty),
        ])
        let service = ApplePodcastCategoryService(
            session: MockURLProtocol.makeSession(), cache: ApplePodcastCategoryCache()
        )

        _ = await service.topPodcasts(categoryID: "1483", storefront: "us", limit: 0)
        _ = await service.topPodcasts(categoryID: "1483", storefront: "us", limit: 999)

        XCTAssertEqual(MockURLProtocol.requestedURLs.map(\.path), [
            "/us/rss/toppodcasts/limit=1/genre=1483/json",
            "/us/rss/toppodcasts/limit=100/genre=1483/json",
        ])
    }

    func testPagingAdvancesByTwentyFiveAndCapsAtTotal() {
        XCTAssertEqual(CategoryResultPaging.nextVisibleCount(current: 25, total: 100), 50)
        XCTAssertEqual(CategoryResultPaging.nextVisibleCount(current: 75, total: 88), 88)
        XCTAssertEqual(CategoryResultPaging.nextVisibleCount(current: 88, total: 88), 88)
        XCTAssertEqual(
            CategoryResultPaging.loadedAnnouncement(previous: 25, current: 50),
            "25 more results loaded, 50 results available"
        )
        XCTAssertEqual(
            CategoryResultPaging.loadedAnnouncement(previous: 75, current: 88),
            "13 more results loaded, 88 results available"
        )
        XCTAssertEqual(
            CategoryResultPaging.initialAnnouncement(
                visible: 25, total: 100, categoryName: "Fiction"
            ),
            "25 of 100 top shows loaded in Fiction"
        )
        XCTAssertEqual(
            CategoryResultPaging.initialAnnouncement(
                visible: 1, total: 1, categoryName: "History"
            ),
            "1 top show loaded in History"
        )
    }

    func testSuccessfulCategoryResultIsCachedForTheSession() async {
        let chart = Data(#"{"feed":{"entry":[{"id":{"attributes":{"im:id":"1"}}}]}}"#.utf8)
        let lookup = Data(#"{"results":[{"collectionId":1,"collectionName":"One","feedUrl":"https://one.example/feed"}]}"#.utf8)
        MockURLProtocol.setOutcomes([
            .response(statusCode: 200, data: chart),
            .response(statusCode: 200, data: lookup),
        ])
        let cache = ApplePodcastCategoryCache()
        let service = ApplePodcastCategoryService(
            session: MockURLProtocol.makeSession(), cache: cache
        )

        let first = await service.topPodcasts(
            categoryID: "1483", storefront: "us", limit: 25
        )
        let second = await service.topPodcasts(
            categoryID: "1483", storefront: "us", limit: 25
        )

        XCTAssertEqual(first, second)
        XCTAssertEqual(MockURLProtocol.requestedURLs.count, 2)
    }

    @MainActor
    func testResultsModelPublishesLoadedAndFailedStates() async {
        let result = PodcastSearchResult(
            id: "https://example.com/feed",
            title: "Example",
            author: nil,
            artworkURL: nil,
            feedURL: "https://example.com/feed"
        )
        let loadedModel = PodcastCategoryResultsModel(
            service: StubApplePodcastCategoryService(outcome: .results([result])),
            storefront: "se"
        )
        await loadedModel.load(categoryID: "1483")
        XCTAssertEqual(loadedModel.state, .loaded([result]))

        let failedModel = PodcastCategoryResultsModel(
            service: StubApplePodcastCategoryService(outcome: .failure),
            storefront: "se"
        )
        await failedModel.load(categoryID: "1483")
        XCTAssertEqual(failedModel.state, .failed)
    }

    @MainActor
    func testResultsModelKeepsLoadedPageOnReturnWithoutRefetching() async {
        let results = (0..<50).map { number in
            PodcastSearchResult(
                id: "https://example.com/feed/\(number)", title: "Example \(number)",
                author: nil, artworkURL: nil, feedURL: "https://example.com/feed/\(number)"
            )
        }
        let service = CountingCategoryService(outcome: .results(results))
        let model = PodcastCategoryResultsModel(service: service, storefront: "us")

        await model.load(categoryID: "1483")
        await model.load(categoryID: "1483") // SwiftUI's task can run again after Back.

        XCTAssertEqual(model.state, .loaded(results))
        let requestCount = await service.requestCount
        XCTAssertEqual(requestCount, 1)

        await model.load(categoryID: "1484")
        let newCategoryRequestCount = await service.requestCount
        XCTAssertEqual(newCategoryRequestCount, 2)
    }

    @MainActor
    func testResultsModelRetriesFailure() async {
        let service = CountingCategoryService(outcome: .failure)
        let model = PodcastCategoryResultsModel(service: service, storefront: "us")
        await model.load(categoryID: "1483")
        await model.load(categoryID: "1483")
        XCTAssertEqual(model.state, .failed)
        let requestCount = await service.requestCount
        XCTAssertEqual(requestCount, 2)
    }
}

private actor CountingCategoryService: ApplePodcastCategoryFetching {
    let outcome: DirectorySearchOutcome
    private(set) var requestCount = 0

    init(outcome: DirectorySearchOutcome) { self.outcome = outcome }

    func topPodcasts(categoryID: String, storefront: String, limit: Int) async -> DirectorySearchOutcome {
        requestCount += 1
        return outcome
    }
}

private struct StubApplePodcastCategoryService: ApplePodcastCategoryFetching {
    let outcome: DirectorySearchOutcome

    func topPodcasts(
        categoryID: String,
        storefront: String,
        limit: Int
    ) async -> DirectorySearchOutcome {
        outcome
    }
}
