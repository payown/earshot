import Foundation
import SwiftData

// Compiled only in the disposable project. Never enable any sharing preference.
@MainActor
enum TrialLibrary {
    static func prepare(_ context: ModelContext) throws {
        precondition(Bundle.main.bundleIdentifier == "media.payown.earshot.lp369lab2")
        guard !ScreenshotHarness.isActive else { return }
        let marker = "trial369.seeded"
        let settings = AppSettingsStore(context: context)
        guard !settings.bool(marker, default: false) else { return }
        guard try context.fetchCount(FetchDescriptor<Podcast>()) == 0 else {
            throw CocoaError(.fileWriteFileExists)
        }
        let feed = "https://example.invalid/lp369"
        try ListeningPlacesPublicFeedApproval.stageSyntheticDirectoryFixture(for: feed, in: context)
        try ListeningPlacesPublicFeedApproval.stageSyntheticDirectoryFixture(
            for: "https://example.invalid/cast369", in: context)
        let show = Podcast(feedURL: feed, title: "Trial Beacon", speedOverride: 1.25)
        context.insert(show)
        let root = PodcastFolder(name: "Trial Root")
        let middle = PodcastFolder(name: "Trial Middle")
        let leaf = PodcastFolder(name: "Trial Leaf")
        for folder in [root, middle, leaf] { context.insert(folder) }
        middle.parent = root
        leaf.parent = middle
        for folder in [leaf, root] { context.insert(FolderMembership(folder: folder, podcast: show)) }
        let url = try DownloadPaths.downloadsDirectory().appendingPathComponent("pulse.wav")
        let resource = Bundle.main.url(forResource: "pulse", withExtension: "wav")!
        try Data(contentsOf: resource).write(to: url, options: .atomic)
        let episode = Episode(guid: "lp369-pulse", title: "Trial Pulse",
                              audioURL: feed + "/pulse.wav", durationSeconds: 180, pubDate: .now)
        episode.podcast = show
        context.insert(episode)
        // SwiftData assigns a durable ID on save. Project the local audio only
        // after that transition so the player sees it on the first launch.
        try context.save()
        try LocalStateStore.setTerminalDownloadState(.downloaded, path: url.lastPathComponent,
                                                      on: episode, in: context)
        settings.setBool(true, for: SettingsKey.onboardingComplete)
        settings.setBool(true, for: marker)
        try context.save()
    }
}
