import SwiftData
import SwiftUI
import UIKit

/// The shared directory-result renderer used by both typed search and Apple
/// category charts. Keeping navigation and Follow / Unfollow behavior here means
/// category browsing cannot become a reduced copy of the search experience.
struct DirectoryPodcastResults: View {
    let results: [PodcastSearchResult]
    var isCategoryChart = false

    @Environment(\.modelContext) private var context
    @Environment(DownloadManager.self) private var downloads
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(SettingsStore.self) private var settings
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    @Query(filter: PodcastQuery.followed) private var podcasts: [Podcast]
    @Query private var folders: [PodcastFolder]

    @State private var libraryCache = DirectoryLibraryCache()
    @AccessibilityFocusState(for: .voiceOver) private var focusedResult: String?
    @State private var detailOpener: DirectoryReturnTarget?
    @State private var chartHandoff: ChartFocusHandoff?
    @State private var detailVisible = false
    @State private var navigation: DirectoryPodcastNavigation?
    @State private var subscribeFolderPick: FolderPickRequest?
    @State private var showPaywall = false
    @State private var remoteDescriptions: [String: String] = [:]
    @State private var fullDescription: PodcastDescriptionPresentation?

    private var spokenDescriptionMode: SpokenDescriptionMode {
        settings.spokenPodcastDescriptionMode
    }

    private var descriptionLoadKey: String {
        let feeds = results.map { FeedURLIdentity.canonical($0.feedURL) }.joined(separator: "\u{1}")
        return "\(voiceOverEnabled)|\(spokenDescriptionMode.rawValue)|\(feeds)"
    }

    var body: some View {
        let library = libraryCache.index(for: podcasts)
        ForEach(results) { result in
            let followed = library.podcast(forFeedURL: result.feedURL)
            let description = followed == nil
                ? remoteDescriptions[FeedURLIdentity.canonical(result.feedURL)]
                : followed?.podcastDescription
            DirectoryPodcastRow(
                result: result,
                subscribed: followed != nil,
                description: description,
                descriptionMode: spokenDescriptionMode,
                open: { openDetail(result) },
                toggleFollow: { toggleFollow(result) },
                readFullDescription: {
                    fullDescription = PodcastDescriptionPresentation(
                        title: result.title,
                        descriptionHTML: description
                    )
                }
            )
            .accessibilityFocused($focusedResult, equals: result.id)
        }
        .navigationDestination(item: $navigation) { destination in
            Group {
                switch destination {
                case let .preview(result):
                    PodcastPreviewView(result: result)
                case let .subscribed(podcast):
                    EpisodeListView(podcast: podcast)
                }
            }
            .onAppear { detailVisible = true }
            .onDisappear { detailVisible = false }
        }
        .onChange(of: navigation == nil) { _, popping in
            if isCategoryChart, popping, detailVisible, voiceOverEnabled {
                chartHandoff?.captureOutgoingButton(voiceOverElement)
            }
        }
        // The binding can clear before the native pop has finished. Wait for
        // both signals and consume the opener once, without a delayed refocus.
        .onChange(of: navigation == nil && !detailVisible) { _, returned in
            if isCategoryChart && returned { restoreDetailFocus() }
        }
        .task(id: navigation) {
            // Typed search reactivates the keyboard as the preview pops.
            // Keep its existing delay separate from category browsing.
            guard !isCategoryChart, navigation == nil, detailOpener != nil else { return }
            do { try await Task.sleep(for: .milliseconds(650)) }
            catch { return }
            guard navigation == nil else { return }
            restoreDetailFocus()
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .sheet(item: $fullDescription) { PodcastDescriptionView(presentation: $0) }
        .folderPicker($subscribeFolderPick)
        .task(id: descriptionLoadKey, priority: .utility) {
            guard DirectoryPodcastDescriptionPolicy.shouldLoad(
                voiceOverEnabled: voiceOverEnabled,
                mode: spokenDescriptionMode
            ) else {
                remoteDescriptions = [:]
                return
            }
            let feedURLs = results.map(\.feedURL)
            #if DEBUG
            // Offline chart fixture. Deliver the second batch after returning
            // from detail, when VoiceOver is already reading a visible row.
            if ScreenshotHarness.isPreviewPagingTest && CommandLine.arguments.contains("-lateChartDescriptions") {
                guard detailOpener != nil else { return }
                do { try await Task.sleep(for: .milliseconds(2300)) } catch { return }
                let descriptions = Dictionary(uniqueKeysWithValues: feedURLs.map {
                    (FeedURLIdentity.canonical($0), "Late synthetic show notes.")
                })
                publishDescriptions(descriptions, visibleFeedURLs: feedURLs)
                return
            }
            #endif
            let prioritized = await DirectoryPodcastDescriptionService.shared.descriptions(
                for: Array(feedURLs.prefix(4))
            )
            guard !Task.isCancelled else { return }
            publishDescriptions(prioritized, visibleFeedURLs: feedURLs)

            let loaded = await DirectoryPodcastDescriptionService.shared.descriptions(
                for: feedURLs
            )
            guard !Task.isCancelled else { return }
            publishDescriptions(loaded, visibleFeedURLs: feedURLs)
        }
    }

    private func publishDescriptions(_ incoming: [String: String], visibleFeedURLs: [String]) {
        let updated = DirectoryPodcastDescriptionSnapshot.merging(
            existing: remoteDescriptions,
            incoming: incoming,
            visibleFeedURLs: visibleFeedURLs
        )
        if updated != remoteDescriptions { remoteDescriptions = updated }
    }

    private var voiceOverElement: NSObject? {
        UIAccessibility.focusedElement(using: .notificationVoiceOver) as? NSObject
    }

    private func restoreDetailFocus() {
        guard let opener = detailOpener else { return }
        let handoff = chartHandoff
        detailOpener = nil
        chartHandoff = nil
        guard voiceOverEnabled, let id = opener.resolve(in: results, focused: focusedResult) else { return }
        if let row = handoff?.returnRow(current: voiceOverElement) {
            // UIKit can keep the same Back element focused while changing its
            // destination. Give VoiceOver the live row directly, exactly once.
            UIAccessibility.post(notification: .layoutChanged, argument: row)
        } else {
            focusedResult = id
        }
    }

    private func openDetail(_ result: PodcastSearchResult) {
        let existing = podcasts.first { FeedURLIdentity.matches($0.feedURL, result.feedURL) }
        detailOpener = voiceOverEnabled && (isCategoryChart || existing == nil)
            ? DirectoryReturnTarget(result) : nil
        chartHandoff = isCategoryChart && voiceOverEnabled && focusedResult == result.id
            ? ChartFocusHandoff(row: voiceOverElement, expectedLabel: result.directoryRowLabel) : nil
        navigation = existing.map(DirectoryPodcastNavigation.subscribed) ?? .preview(result)
    }

    private func toggleFollow(_ result: PodcastSearchResult) {
        if let existing = podcasts.first(where: {
            FeedURLIdentity.matches($0.feedURL, result.feedURL)
        }) {
            Task {
                if await SubscriptionRepository(context: context).unsubscribeInBackground(existing) {
                    Announcer.announce(FollowToggle.announcement(nowFollowing: false, title: result.title))
                }
            }
        } else {
            subscribe(result)
        }
    }

    private func subscribe(_ result: PodcastSearchResult) {
        Task {
            do {
                let podcast = try await SubscriptionRepository(
                    context: context,
                    downloader: downloads,
                    isEntitled: entitlements.isEntitled
                ).subscribe(directoryResult: result)
                Announcer.announce(FollowToggle.announcement(nowFollowing: true, title: result.title))
                if FolderLogic.shouldOfferSubscribeToFolder(
                    existingFolderCount: folders.count,
                    askWhereToFile: settings.askWhereToFileNewPodcasts
                ) {
                    try? await Task.sleep(for: .milliseconds(600))
                    if !Task.isCancelled && settings.askWhereToFileNewPodcasts {
                        subscribeFolderPick = .podcast(podcast, mode: .add)
                    }
                }
            } catch {
                AppLog.networking.error(
                    "Subscribe from directory failed: \(NetworkDiagnostic.reason(error), privacy: .public)"
                )
                Announcer.announce(
                    "Couldn't follow \(result.title). \(SubscribeErrorMessage.userFacing(error))"
                )
                if case SubscriptionError.podcastCapReached = error {
                    showPaywall = true
                }
            }
        }
    }
}

private extension PodcastSearchResult {
    var directoryRowLabel: String {
        [title, author].compactMap { $0 }.joined(separator: ", ")
    }
}

/// One directory result with the exact two-action interaction used everywhere:
/// Activate opens the show; the named action follows or unfollows it.
private struct DirectoryPodcastRow: View {
    let result: PodcastSearchResult
    let subscribed: Bool
    let description: String?
    let descriptionMode: SpokenDescriptionMode
    let open: () -> Void
    let toggleFollow: () -> Void
    let readFullDescription: () -> Void

    private var toggleLabel: String {
        FollowToggle.actionLabel(subscribed: subscribed)
    }

    private var rotorActions: [DirectoryPodcastRowAction] {
        DirectoryPodcastRowAction.resolved(subscribed: subscribed, description: description)
    }

    var body: some View {
        let spoken = DirectoryPodcastRowSpeech.value(
            subscribed: subscribed, feedURL: result.feedURL, description: description, mode: descriptionMode
        )
        HStack(spacing: Spacing.md) {
            Button(action: open) {
                HStack(spacing: Spacing.md) {
                    PodcastArtwork(urlString: result.artworkURL)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.title).font(.headline).lineLimit(2)
                        if let author = result.author {
                            Text(author).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(toggleLabel, action: toggleFollow)
                .buttonStyle(.bordered)
                .controlSize(.large)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(result.directoryRowLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens this podcast")
        // Keep the same accessibility element when RSS descriptions arrive
        // after Back. Conditional view branches discard the focused row.
        .accessibilityValue(Text(verbatim: spoken ?? ""), isEnabled: spoken?.isEmpty == false)
        .accessibilityAction { open() }
        // Fixed actions still use Earshot's shared rotor-order compensation;
        // declaring raw accessibility actions here would speak them backwards
        // on the iOS releases covered by QuickActionsRotor.
        .stableActionsRotor(rotorActions) { action in
            switch action.id {
            case .toggleFollow: toggleFollow()
            case .readFullDescription: readFullDescription()
            }
        }
    }
}

/// Fixed identities survive description hydration, follow changes, and paging.
/// Only the labels and availability change; the row's primary action stays open.
struct DirectoryPodcastRowAction: StableQuickActionPresentation, Equatable {
    enum ID: Hashable {
        case toggleFollow
        case readFullDescription
    }

    let id: ID
    let label: String
    var isDestructive: Bool { false }

    static func resolved(subscribed: Bool, description: String?) -> [Self] {
        var actions = [Self(
            id: .toggleFollow,
            label: FollowToggle.actionLabel(subscribed: subscribed)
        )]
        if let description,
           !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            actions.append(Self(id: .readFullDescription, label: "Read full description"))
        }
        return actions
    }
}

struct DirectoryReturnTarget {
    private let id: String
    private let feedURL: String

    init(_ result: PodcastSearchResult) {
        id = result.id
        feedURL = result.feedURL
    }

    func resolve(in results: [PodcastSearchResult], focused: String?) -> String? {
        guard focused == nil || focused == id,
              results.contains(where: { $0.id == id && $0.feedURL == feedURL }) else { return nil }
        return id
    }
}

/// Keep only weak references across the push. A recreated or recycled row
/// must fall back to SwiftUI's stable result ID. Never depend on Back's wording.
@MainActor
final class ChartFocusHandoff {
    private weak var row: NSObject?
    private weak var button: NSObject?
    private let rowLabel: String
    private var buttonLabel: String?

    init?(row: NSObject?, expectedLabel: String) {
        guard let row, row.accessibilityTraits.contains(.button),
              let label = row.accessibilityLabel, !label.isEmpty, label == expectedLabel else { return nil }
        self.row = row
        rowLabel = label
    }

    func captureOutgoingButton(_ element: NSObject?) {
        guard let element, element !== row, element.accessibilityTraits.contains(.button) else { return }
        button = element
        buttonLabel = element.accessibilityLabel
    }

    func returnRow(current: NSObject?) -> NSObject? {
        guard let current, current === button, current.accessibilityTraits.contains(.button),
              let buttonLabel, let label = current.accessibilityLabel, label != buttonLabel,
              let row, row.accessibilityLabel == rowLabel, row.accessibilityTraits.contains(.button),
              !row.accessibilityFrame.isEmpty else { return nil }
        return row
    }
}

private enum DirectoryPodcastNavigation: Hashable {
    case preview(PodcastSearchResult)
    case subscribed(Podcast)
}

/// Memoize only within this results view. Reading every raw feed on each
/// render preserves observation of repairs. Order and instance identity matter
/// for duplicate feeds and for a replacement subscription at the same URL.
@MainActor
final class DirectoryLibraryCache {
    private struct Entry: Equatable {
        let instance: ObjectIdentifier
        let feed: String
    }

    private var previous: [Entry] = []
    private var cached: DirectoryPodcastLibraryIndex?

    func index(for podcasts: [Podcast]) -> DirectoryPodcastLibraryIndex {
        let snapshot = podcasts.map { Entry(instance: ObjectIdentifier($0), feed: $0.feedURL) }
        if let cached, snapshot == previous { return cached }
        let index = DirectoryPodcastLibraryIndex(podcasts: podcasts)
        previous = snapshot
        cached = index
        return index
    }
}

/// The first canonical match wins. Metadata stays live on the model.
@MainActor
final class DirectoryPodcastLibraryIndex {
    private var podcastsByFeed: [String: Podcast] = [:]

    init(podcasts: [Podcast]) {
        for podcast in podcasts {
            let key = FeedURLIdentity.canonical(podcast.feedURL)
            if podcastsByFeed[key] == nil {
                podcastsByFeed[key] = podcast
            }
        }
    }

    func podcast(forFeedURL feedURL: String) -> Podcast? {
        podcastsByFeed[FeedURLIdentity.canonical(feedURL)]
    }
}

/// A page extension must not briefly erase descriptions already spoken on
/// visible rows while its first-four cached batch is returned. Prune feeds no
/// longer visible after a new query, and let refreshed incoming values win.
enum DirectoryPodcastDescriptionSnapshot {
    static func merging(
        existing: [String: String],
        incoming: [String: String],
        visibleFeedURLs: [String]
    ) -> [String: String] {
        let visible = Set(visibleFeedURLs.map(FeedURLIdentity.canonical))
        var merged = existing.filter { visible.contains($0.key) }
        for (feed, description) in incoming where visible.contains(feed) {
            merged[feed] = description
        }
        return merged
    }
}
