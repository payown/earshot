import XCTest
import SwiftData
@testable import Earshot

@MainActor
final class SettingsStoreTests: XCTestCase {

    func testChangesPersistAndReload() {
        let ctx = TestStore.freshContext()
        let store = SettingsStore()
        store.configure(context: ctx)

        store.globalSpeed = 1.5
        store.wifiOnlyDownloads = false
        store.downloadCompletionNotifications = true
        store.skipForwardSeconds = 45
        store.launchScreen = .queue

        // A fresh store over the same context reads the persisted values.
        let reloaded = SettingsStore()
        reloaded.configure(context: ctx)
        XCTAssertEqual(reloaded.globalSpeed, 1.5)
        XCTAssertFalse(reloaded.wifiOnlyDownloads)
        XCTAssertTrue(reloaded.downloadCompletionNotifications)
        XCTAssertEqual(reloaded.skipForwardSeconds, 45)
        XCTAssertEqual(reloaded.launchScreen, .queue)
    }

    func testDefaultsBeforeConfigure() {
        let store = SettingsStore()
        XCTAssertEqual(store.globalSpeed, SettingsDefault.globalSpeed)
        XCTAssertTrue(store.wifiOnlyDownloads)
        XCTAssertFalse(store.downloadCompletionNotifications)
        XCTAssertEqual(store.transcriptExportMetadata, .speakersOnly)
        XCTAssertTrue(store.hapticFeedbackEnabled)
        XCTAssertFalse(store.askWhereToFileNewPodcasts)
    }

    func testFollowFolderPromptDefaultsOffWithoutMaterializingMirroredSetting() {
        let context = TestStore.freshContext()
        let stored = AppSettingsStore(context: context)
        XCTAssertTrue(stored.bool(SettingsKey.askWhereToFileNewPodcasts, default: true),
                      "The 339 fallback could read On without saving an opt-in")
        XCTAssertNil(stored.rawValue(SettingsKey.askWhereToFileNewPodcasts))
        let settings = SettingsStore()
        settings.configure(context: context)
        XCTAssertFalse(settings.askWhereToFileNewPodcasts)
        XCTAssertTrue(AppSettingScope.isMirrored(SettingsKey.askWhereToFileNewPodcasts))
        XCTAssertNil(AppSettingsStore(context: context).rawValue(SettingsKey.askWhereToFileNewPodcasts),
                     "Loading an old unset default must not turn it into an explicit opt-in")

        let folders = FolderRepository(context: context)
        folders.createFolder(name: "Saved folder")
        XCTAssertFalse(FolderLogic.shouldOfferSubscribeToFolder(
            existingFolderCount: folders.folders().count,
            askWhereToFile: settings.askWhereToFileNewPodcasts
        ))
    }

    func testFollowFolderPromptPreservesExplicitOnAndOffAcrossReload() {
        let context = TestStore.freshContext()
        let settings = SettingsStore()
        settings.configure(context: context)
        settings.askWhereToFileNewPodcasts = true

        let optedIn = SettingsStore()
        optedIn.configure(context: ModelContext(context.container))
        XCTAssertTrue(optedIn.askWhereToFileNewPodcasts)
        XCTAssertEqual(AppSettingsStore(context: context).rawValue(SettingsKey.askWhereToFileNewPodcasts), "true")
        XCTAssertTrue(FolderLogic.shouldOfferSubscribeToFolder(
            existingFolderCount: 1, askWhereToFile: optedIn.askWhereToFileNewPodcasts
        ))

        optedIn.askWhereToFileNewPodcasts = false

        let reloaded = SettingsStore()
        reloaded.configure(context: ModelContext(context.container))
        XCTAssertFalse(reloaded.askWhereToFileNewPodcasts)
        XCTAssertEqual(AppSettingsStore(context: context).bool(
            SettingsKey.askWhereToFileNewPodcasts, default: true
        ), false)
    }

    func testPlaybackPositionStepPersistsLocallyAndInvalidValueFallsBack() {
        let context = TestStore.freshContext()
        let settings = SettingsStore()
        settings.configure(context: context)
        XCTAssertEqual(settings.playbackPositionStep, .automatic)
        XCTAssertTrue(AppSettingScope.isLocal(SettingsKey.playbackPositionStep))

        for choice in PlaybackPositionStep.allCases {
            settings.playbackPositionStep = choice
            let reloaded = SettingsStore()
            reloaded.configure(context: context)
            XCTAssertEqual(reloaded.playbackPositionStep, choice)
            XCTAssertEqual(reloaded.skipForwardSeconds, SettingsDefault.skipForwardSeconds)
            XCTAssertEqual(reloaded.skipBackSeconds, SettingsDefault.skipBackSeconds)
        }

        AppSettingsStore(context: context).setRawValue("invalid", for: SettingsKey.playbackPositionStep)
        let reloaded = SettingsStore()
        reloaded.configure(context: context)
        XCTAssertEqual(reloaded.playbackPositionStep, .automatic)
    }

    func testResumeRewindDefaultsToExactAndPersistsOnlyOnThisDevice() {
        let context = TestStore.freshContext()
        let settings = SettingsStore()
        settings.configure(context: context)
        XCTAssertEqual(settings.resumeRewindSeconds, 0)
        XCTAssertTrue(AppSettingScope.isLocal(SettingsKey.resumeRewindSeconds))
        settings.resumeRewindSeconds = 15
        let reloaded = SettingsStore()
        reloaded.configure(context: context)
        XCTAssertEqual(reloaded.resumeRewindSeconds, 15)
        AppSettingsStore(context: context).setInt(900, for: SettingsKey.resumeRewindSeconds)
        let bounded = SettingsStore()
        bounded.configure(context: context)
        XCTAssertEqual(bounded.resumeRewindSeconds, 60)
    }

    func testFreshInstallDefaultsTranscriptExportsToSpeakersOnly() {
        let context = TestStore.freshContext()
        let settings = SettingsStore()

        settings.configure(context: context)

        XCTAssertEqual(settings.transcriptExportMetadata, .speakersOnly)
        XCTAssertEqual(
            AppSettingsStore(context: context).rawValue(SettingsKey.transcriptExportMetadata),
            TranscriptExportMetadata.speakersOnly.rawValue
        )
    }

    func testExistingInstallRetainsSpeakersAndTimestamps() {
        let context = TestStore.freshContext()
        AppSettingsStore(context: context).setBool(true, for: SettingsKey.onboardingComplete)
        let settings = SettingsStore()

        settings.configure(context: context)

        XCTAssertEqual(settings.transcriptExportMetadata, .speakersAndTimestamps)
    }

    func testTranscriptExportMetadataPersistsEveryChoiceAcrossRelaunch() {
        let context = TestStore.freshContext()
        let settings = SettingsStore()
        settings.configure(context: context)

        for metadata in TranscriptExportMetadata.allCases {
            settings.transcriptExportMetadata = metadata
            let reloaded = SettingsStore()
            reloaded.configure(context: context)
            XCTAssertEqual(reloaded.transcriptExportMetadata, metadata)
        }
    }

    func testAccessibilitySpeechDefaultsAndChangesPersist() {
        let ctx = TestStore.freshContext()
        let store = SettingsStore()
        store.configure(context: ctx)
        XCTAssertEqual(store.episodeSpokenDetails, EpisodeSpokenDetails())
        XCTAssertEqual(store.spokenPodcastDescriptionMode, .brief)

        store.spokenEpisodePodcastName = false
        store.spokenEpisodeDuration = false
        store.spokenEpisodeDescriptionMode = .full
        store.spokenPodcastDescriptionMode = .off

        let reloaded = SettingsStore()
        reloaded.configure(context: ctx)
        XCTAssertFalse(reloaded.spokenEpisodePodcastName)
        XCTAssertFalse(reloaded.spokenEpisodeDuration)
        XCTAssertEqual(reloaded.spokenEpisodeDescriptionMode, .full)
        XCTAssertEqual(reloaded.spokenPodcastDescriptionMode, .off)
    }

    func testHapticFeedbackDefaultsOnAndPersistsOff() {
        let context = TestStore.freshContext()
        let settings = SettingsStore()
        settings.configure(context: context)
        XCTAssertTrue(settings.hapticFeedbackEnabled)

        settings.hapticFeedbackEnabled = false

        let reloaded = SettingsStore()
        reloaded.configure(context: context)
        XCTAssertFalse(reloaded.hapticFeedbackEnabled)
        XCTAssertTrue(AppSettingScope.isLocal(SettingsKey.hapticFeedbackEnabled))
    }

    /// Season/episode numbering is OFF by default and round-trips like any other
    /// boolean preference (#452). Default-off means rows show/speak no numbering
    /// until the user opts in.
    func testShowEpisodeNumbersDefaultsFalseAndPersists() {
        XCTAssertFalse(SettingsDefault.showEpisodeNumbers)

        let ctx = TestStore.freshContext()
        let store = SettingsStore()
        store.configure(context: ctx)
        XCTAssertFalse(store.showEpisodeNumbers, "Numbering must be off by default")

        store.showEpisodeNumbers = true

        let reloaded = SettingsStore()
        reloaded.configure(context: ctx)
        XCTAssertTrue(reloaded.showEpisodeNumbers, "The opt-in must persist")
    }

    /// Auto-advance settings default true (existing unconditional behavior) and
    /// round-trip through the store like any other boolean preference (#446).
    func testAutoAdvanceDefaultsTrueAndPersist() {
        let ctx = TestStore.freshContext()
        let store = SettingsStore()
        store.configure(context: ctx)
        XCTAssertTrue(store.continueAfterEpisode)
        XCTAssertTrue(store.continueAfterGroupEnds)

        store.continueAfterEpisode = false
        store.continueAfterGroupEnds = false

        let reloaded = SettingsStore()
        reloaded.configure(context: ctx)
        XCTAssertFalse(reloaded.continueAfterEpisode)
        XCTAssertFalse(reloaded.continueAfterGroupEnds)
    }

    func testFactoryResetDeletesEverything() {
        let ctx = TestStore.freshContext()
        let p = Podcast(feedURL: "https://x/a.xml", title: "Show")
        ctx.insert(p)
        ctx.insert(Episode(guid: "g", title: "Ep", audioURL: "https://x/a.mp3"))
        try? ctx.save()

        SettingsReset.deleteAllLocalData(context: ctx)

        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Podcast>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Episode>()), 0)
    }

    func testOPMLExportRoundTripsFeedURLs() {
        let opml = OPMLDocument.export([
            (title: "A & B", feedURL: "https://a.com/feed"),
            (title: "C", feedURL: "https://c.com/feed"),
        ])
        XCTAssertEqual(OPMLDocument.feedURLs(from: opml), ["https://a.com/feed", "https://c.com/feed"])
    }

    func testOPMLImportDeduplicatesAndIgnoresJunk() {
        let opml = """
        <opml><body>
        <outline xmlUrl="https://a.com/feed"/>
        <outline xmlUrl="https://a.com/feed"/>
        <outline text="no url"/>
        </body></opml>
        """
        XCTAssertEqual(OPMLDocument.feedURLs(from: opml), ["https://a.com/feed"])
    }
}
