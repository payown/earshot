"""Instrument a new disposable copy. Use the same script with either checked-out source."""
from pathlib import Path
import subprocess
import sys

here = Path(__file__).resolve().parent
sys.path.insert(0, str(Path.cwd() / "scripts/accessibility"))
import run

dst = Path(sys.argv[1]).resolve()
dst.mkdir(parents=True, exist_ok=False)
run.stage(dst)


def patch(name, replacements=(), append=None):
    path, = dst.glob("Earshot*/**/" + name + ".swift")
    code = path.read_text()
    for old, new in replacements:
        if old not in code:
            raise RuntimeError(f"Check {name} anchor {old}")
        code = code.replace(old, new, 1)
    if append:
        code += "\n" + (here / (append + ".swift.txt")).read_text()
    path.write_text(code)


def before(old, event):
    return old, 'Audit.mark("' + event + '"); ' + old


patch("EarshotApp", [("return try? ModelContainerFactory.makeInMemory()", "return Audit.container()")])
seed = "static func seed(into context: ModelContext) {"
patch("ScreenshotFixtures", [(seed, seed + " if ScreenshotHarness.isSeeding { Audit.seed(context); return }")])
patch("ScreenshotHarness", append="Fixture")
patch("EarshotUITests", append="Entry")
patch("RootView", [before("let oldTab = currentTab", r"select \(newTab)")])
patch("SubscriptionsView", [
    before("let counts = try await LibraryUnplayedCounts.load(", r"count \(ids.count)"),
    before("if counts != unplayedCounts", r"settle \(counts.count) \(counts.values.reduce(0,+))"),
    before('let interval = PerformanceSignposts.signposter.beginInterval("LibrarySnapshotLoad")', "load"),
    before("hasLoadedPodcasts = true", "loaded"),
    (".accessibilityFocused($focusedRowID, equals: podcast.persistentModelID)",
     '.onAppear { if podcast.title == "Show 000" { Audit.mark("row") } }\n'
     '                            .accessibilityFocused($focusedRowID, equals: podcast.persistentModelID)')])
patch("InboxScreen", [
    before("let snapshot = try await InboxSnapshotLoader.all(", "global"),
    before("candidates = loaded", r"resolved \(loaded.count)"),
    before("let visible = EpisodeSearchFilter.filter(inbox, query: searchText)", r"render \(inbox.count)")])
patch("InboxRepository", [
    ("liveEpisodes(candidates, in: context).filter {", r'''Audit.mark("check \(candidates.count)")
        defer { Audit.mark("checked") }
        return liveEpisodes(candidates, in: context).filter {''')])
patch("DirectoryPodcastResults", [
    before("let feeds = results.map", r"key \(results.count)"),
    ("let feeds = results.map", 'defer { Audit.mark("keyEnd") }; let feeds = results.map')])
patch("PodcastCategoriesView", [
    before("let previous = visibleCount", r"page \(visibleCount)")])
patch("SubscriptionRepositoryTests", append="Sweeps")
patch("DownloadManager", [
    ("let items = (try? context.fetch(FetchDescriptor<QueueItem>())) ?? []\n        for item in items {\n            guard let episode = item.episode, episode.downloadStatus == .none",
     """let start = ProcessInfo.processInfo.systemUptime
        let items = (try? context.fetch(FetchDescriptor<QueueItem>())) ?? []
        defer { print("SCAN", items.count, (ProcessInfo.processInfo.systemUptime - start) * 1000) }
        for item in items {
            guard let episode = item.episode, episode.downloadStatus == .none""")])
patch("ScreenshotHarness", [
    ("e.podcast = p\n                writer.insert(e)", """e.podcast = p
                if CommandLine.arguments.contains("-stale"), i == 0, j > 0 { e.isPlayed = true }
                writer.insert(e)"""),
    ("settings.setLaunchScreen(.inbox)", """settings.setLaunchScreen(.inbox)
        settings.setBool(CommandLine.arguments.contains("-stale"), for: SettingsKey.hideCaughtUpPodcasts)""")])
patch("SubscriptionsView", [
    (".onChange(of: visibleIDs)", ".onChange(of: focusedRowID) { _, id in exerciseFocus(id) }\n        .onChange(of: visibleIDs)"),
    ("                try Task.checkCancellation()\n                Audit.mark", """                if BlockedCount.enabled { await blockSnapshot(counts) }
                try Task.checkCancellation()
                Audit.mark"""),
    ("// A newer snapshot", "verifyRejectedSnapshot()\n                // A newer snapshot")], append="Stale")
patch("DirectoryPodcastDescriptionServiceTests", append="Chart")

# Keep a literal copy of the released loader only in the test target. Both
# versions run in the same process against the same committed rows.
source = "Earshot/Features/Subscriptions/Presentation/SubscriptionsView.swift"
released = subprocess.check_output(["git", "show", "5ad820cb0563fe786db9f8a812beda22ad0850e5:" + source], text=True)
loader = released[released.index("enum LibraryUnplayedCounts {"):].replace("enum LibraryUnplayedCounts", "private enum PreviousCounts", 1)
patch("LibraryPodcastSnapshotTests", append="Pair")
with (dst / "EarshotTests/LibraryPodcastSnapshotTests.swift").open("a") as output:
    output.write("\n" + loader)
