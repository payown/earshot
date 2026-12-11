import XCTest
@testable import Earshot

/// Covers the pure follow/unfollow toggle text and the podcast-preview view-model
/// logic introduced for #499 (Activate opens a preview; Follow is a real toggle).
@MainActor
final class PodcastPreviewModelTests: XCTestCase {

    private let d1 = Date(timeIntervalSince1970: 1_700_000_000)
    private let d2 = Date(timeIntervalSince1970: 1_700_100_000)
    private let d3 = Date(timeIntervalSince1970: 1_700_200_000)

    private func parsedEpisode(_ guid: String, _ date: Date?, duration: Int? = nil) -> ParsedEpisode {
        ParsedEpisode(
            guid: guid, title: "Ep \(guid)", audioURL: "https://x/\(guid).mp3",
            description: nil, pubDate: date, durationSeconds: duration, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
    }

    private func parsedFeed(_ episodes: [ParsedEpisode], description: String? = nil) -> ParsedFeed {
        ParsedFeed(
            title: "Show", artworkURL: nil, description: description, author: "Host",
            websiteURL: nil, language: nil, category: nil, episodes: episodes
        )
    }

    // MARK: FollowToggle (pure)

    func testActionLabelFollowsCurrentState() {
        XCTAssertEqual(FollowToggle.actionLabel(subscribed: false), "Follow")
        XCTAssertEqual(FollowToggle.actionLabel(subscribed: true), "Unfollow")
    }

    func testAnnouncementDescribesNewState() {
        XCTAssertEqual(
            FollowToggle.announcement(nowFollowing: true, title: "Reply All"),
            "Now following Reply All"
        )
        XCTAssertEqual(
            FollowToggle.announcement(nowFollowing: false, title: "Reply All"),
            "Unfollowed Reply All"
        )
    }

    // MARK: availableEpisodes (pure)

    func testPreviewEpisodeActionsHaveDesignedQueueStateOrder() {
        XCTAssertEqual(
            PreviewEpisodeActions.resolved(audioURL: "https://x/episode.mp3", isQueued: false),
            [.playNow, .addToQueueEnd, .playNext]
        )
        XCTAssertEqual(
            PreviewEpisodeActions.resolved(audioURL: "https://x/episode.mp3", isQueued: true),
            [.playNow, .removeFromQueue, .playNext]
        )
        XCTAssertEqual(
            PreviewEpisodeActions.resolved(audioURL: "https://x/episode.mp3", isQueued: nil),
            [.playNow, .playNext],
            "An unread or failed snapshot must not claim Add or Remove is available"
        )
    }

    func testPreviewEpisodeActionsRequireNonWhitespaceAudio() {
        XCTAssertEqual(PreviewEpisodeActions.resolved(audioURL: "", isQueued: false), [])
        XCTAssertEqual(PreviewEpisodeActions.resolved(audioURL: "  \n", isQueued: true), [])
    }

    func testPreviewEpisodeActionLabelsAndDestructiveRoleAreExact() {
        XCTAssertEqual(PreviewEpisodeAction.playNow.label, "Play now")
        XCTAssertEqual(PreviewEpisodeAction.addToQueueEnd.label, "Add to end of queue")
        XCTAssertEqual(PreviewEpisodeAction.removeFromQueue.label, "Remove from queue")
        XCTAssertEqual(PreviewEpisodeAction.playNext.label, "Play next")
        XCTAssertFalse(PreviewEpisodeAction.playNow.isDestructive)
        XCTAssertFalse(PreviewEpisodeAction.addToQueueEnd.isDestructive)
        XCTAssertTrue(PreviewEpisodeAction.removeFromQueue.isDestructive)
        XCTAssertFalse(PreviewEpisodeAction.playNext.isDestructive)
    }

    func testPreviewEpisodeRotorAndContextOrdersUseCentralPolicies() {
        let actions = PreviewEpisodeActions.resolved(
            audioURL: "https://x/episode.mp3",
            isQueued: false
        )
        XCTAssertEqual(
            QuickActionsRotor.declarationOrder(actions),
            [.playNext, .addToQueueEnd, .playNow]
        )
        XCTAssertEqual(QuickActionsContextMenu.declarationOrder(actions), actions)
    }

    func testPreviewEpisodeAnnouncementsRequireMatchingDurableMutation() {
        XCTAssertEqual(
            PreviewEpisodeActions.announcement(
                for: .addToQueueEnd, outcome: .added, title: "The Episode"
            ),
            "Added The Episode to the end of the queue"
        )
        XCTAssertEqual(
            PreviewEpisodeActions.announcement(
                for: .playNext, outcome: .movedNext, title: "The Episode"
            ),
            "The Episode will play next"
        )
        XCTAssertEqual(
            PreviewEpisodeActions.announcement(
                for: .removeFromQueue, outcome: .removed, title: "The Episode"
            ),
            "Removed The Episode from the queue"
        )
        XCTAssertEqual(
            PreviewEpisodeActions.announcement(
                for: .addToQueueEnd, outcome: .alreadyQueued, title: "The Episode"
            ),
            "The Episode is already in the queue"
        )
        XCTAssertEqual(
            PreviewEpisodeActions.announcement(
                for: .playNext, outcome: .alreadyNext, title: "The Episode"
            ),
            "The Episode is already next"
        )
        XCTAssertEqual(
            PreviewEpisodeActions.announcement(
                for: .removeFromQueue, outcome: .alreadyRemoved, title: "The Episode"
            ),
            "The Episode is not in the queue"
        )
    }

    func testPreviewEpisodeNoOpsReconcileMembershipAndIgnoreMismatchedActions() {
        XCTAssertFalse(PreviewEpisodeActions.needsNoOpMembershipRefresh(after: .added))
        XCTAssertFalse(PreviewEpisodeActions.needsNoOpMembershipRefresh(after: .movedNext))
        XCTAssertFalse(PreviewEpisodeActions.needsNoOpMembershipRefresh(after: .removed))
        XCTAssertTrue(PreviewEpisodeActions.needsNoOpMembershipRefresh(after: .alreadyQueued))
        XCTAssertTrue(PreviewEpisodeActions.needsNoOpMembershipRefresh(after: .alreadyNext))
        XCTAssertTrue(PreviewEpisodeActions.needsNoOpMembershipRefresh(after: .alreadyRemoved))

        for (action, outcome) in [
            (PreviewEpisodeAction.playNext, CatalogEpisodeQueueOutcome.alreadyQueued),
            (.playNext, .alreadyRemoved),
            (.addToQueueEnd, .alreadyNext),
            (.removeFromQueue, .alreadyNext),
        ] {
            XCTAssertNil(PreviewEpisodeActions.announcement(
                for: action,
                outcome: outcome,
                title: "The Episode"
            ))
        }
    }

    func testPreviewEpisodeFailureAnnouncementsAreCuratedAndCancellationIsSilent() {
        XCTAssertEqual(
            PreviewEpisodeActions.failureAnnouncement(
                for: .addToQueueEnd, failure: .persistenceFailed, title: "The Episode"
            ),
            "Couldn't add The Episode to the queue"
        )
        XCTAssertEqual(
            PreviewEpisodeActions.failureAnnouncement(
                for: .playNext, failure: .missingGUID, title: "The Episode"
            ),
            "Couldn't move The Episode to play next"
        )
        XCTAssertEqual(
            PreviewEpisodeActions.failureAnnouncement(
                for: .removeFromQueue, failure: .invalidFeedURL, title: "The Episode"
            ),
            "Couldn't remove The Episode from the queue"
        )
        XCTAssertNil(PreviewEpisodeActions.failureAnnouncement(
            for: .removeFromQueue, failure: .cancelled, title: "The Episode"
        ))
    }

    func testCatalogIdentityUsesCanonicalFeedAndGUIDTogether() {
        let first = PreviewEpisode(
            podcastFeedURL: "HTTPS://Example.com/feed/", podcastTitle: "Show",
            podcastArtworkURL: nil, id: " same-guid ", title: "One", pubDate: nil,
            durationSeconds: nil, audioURL: "https://x/one.mp3", episodeDescription: nil,
            searchableDescription: "", artworkURL: nil, episodeNumber: nil,
            seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
        let second = PreviewEpisode(
            podcastFeedURL: "https://other.example/feed", podcastTitle: "Other",
            podcastArtworkURL: nil, id: "same-guid", title: "Two", pubDate: nil,
            durationSeconds: nil, audioURL: "https://x/two.mp3", episodeDescription: nil,
            searchableDescription: "", artworkURL: nil, episodeNumber: nil,
            seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )

        XCTAssertEqual(first.catalogIdentity?.guid, "same-guid")
        XCTAssertNotEqual(first.catalogIdentity, second.catalogIdentity)
        XCTAssertEqual(Set([first.catalogIdentity, second.catalogIdentity]).count, 2)
    }

    func testAvailableEpisodesAreNewestFirstAndNotCapped() {
        // Deliberately out of order. Every publisher-feed episode is retained.
        let feed = parsedFeed([
            parsedEpisode("a", d1),
            parsedEpisode("c", d3),
            parsedEpisode("b", d2),
        ])

        let available = PodcastPreviewModel.availableEpisodes(from: feed)

        XCTAssertEqual(available.map(\.id), ["c", "b", "a"])
    }

    func testAvailableEpisodesUndatedSortLast() {
        let feed = parsedFeed([
            parsedEpisode("dated", d2),
            parsedEpisode("undated", nil),
        ])

        let available = PodcastPreviewModel.availableEpisodes(from: feed)

        XCTAssertEqual(available.first?.id, "dated", "A dated episode outranks an undated one")
        XCTAssertEqual(available.count, 2)
    }

    func testAvailableEpisodesCarryDurationAndDate() {
        let feed = parsedFeed([parsedEpisode("a", d1, duration: 3600)])
        let available = PodcastPreviewModel.availableEpisodes(from: feed)
        XCTAssertEqual(available.first?.durationSeconds, 3600)
        XCTAssertEqual(available.first?.pubDate, d1)
    }

    func testAvailableEpisodesCarryAudioURLAndStreamFields() {
        // #517: the enclosure URL (plus description, artwork, chapters) must reach
        // the PreviewEpisode so the preview row can stream without subscribing.
        let parsed = ParsedEpisode(
            guid: "g", title: "Ep g", audioURL: "https://x/g.mp3",
            description: "Show notes", pubDate: d1, durationSeconds: 1200,
            artworkURL: "https://x/art.jpg", episodeNumber: 7, seasonNumber: 3,
            chapterURL: "https://x/chapters.json", transcriptURL: "https://x/transcript.vtt"
        )
        let available = PodcastPreviewModel.availableEpisodes(
            from: parsedFeed([parsed]),
            feedURL: "https://x/feed.xml",
            podcastTitle: "Directory Show",
            podcastArtworkURL: "https://x/show.jpg"
        )

        let first = available.first
        XCTAssertEqual(first?.audioURL, "https://x/g.mp3")
        XCTAssertEqual(first?.podcastFeedURL, "https://x/feed.xml")
        XCTAssertEqual(first?.podcastTitle, "Directory Show")
        XCTAssertEqual(first?.podcastArtworkURL, "https://x/show.jpg")
        XCTAssertEqual(first?.episodeDescription, "Show notes")
        XCTAssertEqual(first?.artworkURL, "https://x/art.jpg")
        XCTAssertEqual(first?.episodeNumber, 7)
        XCTAssertEqual(first?.seasonNumber, 3)
        XCTAssertEqual(first?.chapterURL, "https://x/chapters.json")
        XCTAssertEqual(first?.transcriptURL, "https://x/transcript.vtt")
        XCTAssertEqual(first?.searchableDescription, "Show notes")
    }

    func testAvailableEpisodesUseDeterministicTieBreaks() {
        let feed = parsedFeed([
            parsedEpisode("z-guid", d1),
            ParsedEpisode(
                guid: "a-guid", title: "Alpha", audioURL: "https://x/a.mp3",
                description: nil, pubDate: d1, durationSeconds: nil, artworkURL: nil,
                episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
            ),
            ParsedEpisode(
                guid: "b-guid", title: "Alpha", audioURL: "https://x/b.mp3",
                description: nil, pubDate: d1, durationSeconds: nil, artworkURL: nil,
                episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
            ),
        ])

        XCTAssertEqual(
            PodcastPreviewModel.availableEpisodes(from: feed).map(\.id),
            ["a-guid", "b-guid", "z-guid"]
        )
    }

    func testAvailableEpisodesDeduplicateGUIDForStableRowIdentity() {
        let older = ParsedEpisode(
            guid: "duplicate", title: "Older copy", audioURL: "https://x/old.mp3",
            description: nil, pubDate: d1, durationSeconds: nil, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
        let newer = ParsedEpisode(
            guid: "duplicate", title: "Newer copy", audioURL: "https://x/new.mp3",
            description: nil, pubDate: d2, durationSeconds: nil, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )

        let available = PodcastPreviewModel.availableEpisodes(from: parsedFeed([older, newer]))

        XCTAssertEqual(available.count, 1)
        XCTAssertEqual(available.first?.id, "duplicate")
        XCTAssertEqual(available.first?.title, "Newer copy")
    }

    func testAvailableEpisodeDeduplicationIsStableWhenFeedOrderReverses() {
        let first = ParsedEpisode(
            guid: "duplicate", title: "Zulu", audioURL: "https://x/z.mp3",
            description: nil, pubDate: d1, durationSeconds: nil, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )
        let second = ParsedEpisode(
            guid: "duplicate", title: "Alpha", audioURL: "https://x/a.mp3",
            description: nil, pubDate: d1, durationSeconds: nil, artworkURL: nil,
            episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
        )

        let forward = PodcastPreviewModel.availableEpisodes(from: parsedFeed([first, second]))
        let reversed = PodcastPreviewModel.availableEpisodes(from: parsedFeed([second, first]))

        XCTAssertEqual(forward, reversed)
        XCTAssertEqual(forward.first?.title, "Alpha")
    }

    // MARK: Preview sort and search (pure)

    func testOldestFirstSortKeepsUndatedEpisodesLast() {
        let episodes = PodcastPreviewModel.availableEpisodes(from: parsedFeed([
            parsedEpisode("new", d3), parsedEpisode("undated", nil), parsedEpisode("old", d1),
        ]))

        XCTAssertEqual(
            PreviewEpisodeSortOrder.oldestFirst.sorted(episodes).map(\.id),
            ["old", "new", "undated"]
        )
    }

    func testPreviewSearchMatchesTitleCaseAndDiacriticInsensitively() {
        let episodes = PodcastPreviewModel.availableEpisodes(from: parsedFeed([
            ParsedEpisode(
                guid: "one", title: "Café stories", audioURL: "https://x/one.mp3",
                description: nil, pubDate: d1, durationSeconds: nil, artworkURL: nil,
                episodeNumber: nil, seasonNumber: nil, chapterURL: nil, transcriptURL: nil
            ),
        ]))

        XCTAssertEqual(PreviewEpisodeSearchFilter.filter(episodes, query: "  CAFE ").map(\.id), ["one"])
    }

    func testPreviewSearchMatchesPlainTextDescription() {
        let parsed = ParsedEpisode(
            guid: "one", title: "Different title", audioURL: "https://x/one.mp3",
            description: "<p>Investigating <strong>oceanography</strong>.</p>", pubDate: d1,
            durationSeconds: nil, artworkURL: nil, episodeNumber: nil, seasonNumber: nil,
            chapterURL: nil, transcriptURL: nil
        )
        let episodes = PodcastPreviewModel.availableEpisodes(from: parsedFeed([parsed]))

        XCTAssertEqual(PreviewEpisodeSearchFilter.filter(episodes, query: "OCEANOGRAPHY").map(\.id), ["one"])
    }

    func testInactivePreviewSearchPreservesAllEpisodesAndOrder() {
        let episodes = PodcastPreviewModel.availableEpisodes(from: parsedFeed([
            parsedEpisode("new", d3), parsedEpisode("old", d1),
        ]))

        XCTAssertEqual(PreviewEpisodeSearchFilter.filter(episodes, query: "  \n"), episodes)
    }

    func testLargePreviewPagesPreserveBothSortOrdersAndSearchFullFeed() {
        let parsed = (0..<120).map { index in
            parsedEpisode("\(index)", Date(timeIntervalSince1970: TimeInterval(index)))
        }
        let episodes = PodcastPreviewModel.availableEpisodes(from: parsedFeed(parsed))
        let newest = PreviewEpisodeSortOrder.newestFirst.sorted(episodes)
        let oldest = PreviewEpisodeSortOrder.oldestFirst.sorted(episodes)

        XCTAssertEqual(PreviewEpisodePaging.visible(from: newest, count: 50).map(\.id),
                       (70..<120).reversed().map(String.init))
        XCTAssertEqual(PreviewEpisodePaging.visible(from: oldest, count: 50).map(\.id),
                       (0..<50).map(String.init))
        XCTAssertEqual(PreviewEpisodePaging.nextVisibleCount(current: 50, total: 120), 100)
        XCTAssertEqual(PreviewEpisodePaging.nextVisibleCount(current: 100, total: 120), 120)
        XCTAssertEqual(PreviewEpisodePaging.visible(from: newest, count: 120).count, 120)
        XCTAssertEqual(
            PreviewEpisodePaging.requestedCount(current: 120, displayedQuery: "", query: "Ep 105"),
            50,
            "A new search must not briefly rebuild every previously expanded row"
        )

        // Episode 105 lies outside the first 50 in oldest-first order. Searching
        // must match the full feed before the display limit is applied.
        let matches = PreviewEpisodeSearchFilter.filter(oldest, query: "Ep 105")
        XCTAssertEqual(PreviewEpisodePaging.visible(from: matches, count: 50).map(\.id), ["105"])
    }

    // MARK: cleanedDescription (pure)

    func testCleanedDescriptionTrimsAndNilsEmpty() {
        XCTAssertEqual(PodcastPreviewModel.cleanedDescription("  Hello  "), "Hello")
        XCTAssertNil(PodcastPreviewModel.cleanedDescription("   \n  "))
        XCTAssertNil(PodcastPreviewModel.cleanedDescription(nil))
    }

    func testCleanedDescriptionStripsTagsAndEntities() {
        // Raw markup plus a numeric entity (#518): tags removed, entity decoded.
        XCTAssertEqual(
            PodcastPreviewModel.cleanedDescription("<p>Not That &amp; That&#8217;s it</p>"),
            "Not That & That\u{2019}s it"
        )
    }

    func testCleanedDescriptionTagsOnlyYieldsNil() {
        // A description that is only markup/whitespace collapses to nil so the
        // preview "About" section hides cleanly.
        XCTAssertNil(PodcastPreviewModel.cleanedDescription("<p></p>"))
        XCTAssertNil(PodcastPreviewModel.cleanedDescription("<br/> \n <span></span>"))
    }

    // MARK: load() state transitions

    func testLoadPublishesDescriptionAndAvailableEpisodes() async {
        let feed = parsedFeed(
            [parsedEpisode("a", d1), parsedEpisode("b", d2)],
            description: "A great show"
        )
        let model = PodcastPreviewModel(feed: StubFeedFetcher(.success(feed)))

        await model.load(feedURL: "https://x/feed.xml")

        guard case let .loaded(description, episodes) = model.state else {
            return XCTFail("Expected loaded state, got \(model.state)")
        }
        XCTAssertEqual(description, "A great show")
        XCTAssertEqual(episodes.map(\.id), ["b", "a"])
    }

    func testLoadFailureSetsFailedState() async {
        let model = PodcastPreviewModel(feed: StubFeedFetcher(.failure(FeedError.parse)))

        await model.load(feedURL: "https://x/feed.xml")

        XCTAssertEqual(model.state, .failed)
    }
}

@MainActor
final class PreviewQueueMembershipStateTests: XCTestCase {
    private let identity = CatalogEpisodeIdentity(feedURL: "https://example.com/feed", guid: "one")

    func testSnapshotLoadsWithoutBlockingCallerAndEmptyIsKnown() async {
        let state = PreviewQueueMembershipState()
        let gate = SnapshotGate()
        let task = state.refresh { await gate.load() }
        XCTAssertNil(state.identities, "Feed loading can start while the queue actor is busy")
        await gate.resolve([])
        await task.value
        XCTAssertEqual(state.identities, [])
    }

    func testOlderReadCannotOverwriteNewerCommittedSnapshot() async {
        let state = PreviewQueueMembershipState()
        let oldGate = SnapshotGate()
        let newGate = SnapshotGate()
        let oldTask = state.refresh { await oldGate.load() }
        let newTask = state.refresh { await newGate.load() }
        XCTAssertNil(state.identities)
        await newGate.resolve([identity])
        await newTask.value
        XCTAssertEqual(state.identities, [identity])
        await oldGate.resolve([])
        await oldTask.value
        XCTAssertEqual(state.identities, [identity])
    }

    func testFailureAndDismissalNeverPresentStaleMembership() async {
        enum Failure: Error { case injected }
        let state = PreviewQueueMembershipState()
        await state.refresh { [identity] in [identity] }.value
        XCTAssertEqual(state.identities, [identity])
        await state.refresh { throw Failure.injected }.value
        XCTAssertNil(state.identities)

        let gate = SnapshotGate()
        let task = state.refresh { await gate.load() }
        state.cancel()
        await gate.resolve([identity])
        await task.value
        XCTAssertNil(state.identities)
    }
}

private actor SnapshotGate {
    private var continuation: CheckedContinuation<Set<CatalogEpisodeIdentity>, Never>?
    private var pending: Set<CatalogEpisodeIdentity>?

    func load() async -> Set<CatalogEpisodeIdentity> {
        if let pending { return pending }
        return await withCheckedContinuation { continuation = $0 }
    }

    func resolve(_ identities: Set<CatalogEpisodeIdentity>) {
        if let continuation {
            self.continuation = nil
            continuation.resume(returning: identities)
        } else {
            pending = identities
        }
    }
}

/// Returns a fixed feed or throws a fixed error, without any network. `@unchecked
/// Sendable` to satisfy `FeedFetching`'s `Sendable` refinement; it is only read.
private struct StubFeedFetcher: FeedFetching, @unchecked Sendable {
    enum Outcome {
        case success(ParsedFeed)
        case failure(Error)
    }
    let outcome: Outcome
    init(_ outcome: Outcome) { self.outcome = outcome }

    func fetch(_ urlString: String) async throws -> ParsedFeed {
        switch outcome {
        case let .success(feed): return feed
        case let .failure(error): throw error
        }
    }
}
