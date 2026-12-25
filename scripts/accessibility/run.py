"""Run Earshot's tests only on a new, disposable iOS simulator."""
import argparse
import datetime
import os
from pathlib import Path
import shutil
import subprocess as sp
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
JOURNEYS = """
FeedRepairVoiceOverDecision OPMLPreviewVoiceOverSelection OPMLPreviewSearchAndCancel
ShowTextDiscoverMiniReturn FolderPodcastHasOneAccessibleButton VoiceOverQueueFirstRemovalAsksBeforeChangingQueue
VoiceOverEpisodeRemoveDownloadDefaultAsksBeforeDeletingAudio QueueSelectionCancelAndBulkRemovalKeepUnselectedEpisode
CustomSpeedAndMiniPlayerLabel LibrarySearchEpisodeResultsExposePlacementInOneRow
DownloadActivityUpdatesAfterDelayedFailureAndOffersBoundedRetry PersonalAudioIsFirstLibraryDestinationAndShowsItsEmptyStateAndAddAction
PlayerOptionsAndTouchTargetsAtLargestText InboxVoiceOverHasOneStopPerEpisode
""".split()
LOGIC = ["QuickActionBuildersTests", "EpisodeTimeLogicTests", "AccessibilitySpeechTests", "EpisodeRowLabelTests"]
GROUPS = {
    "logic": LOGIC,
    "inbox": ["EarshotUITests/test" + name for name in (
        "InboxEntryOnce", "GlobalInboxOptIn", "FolderInboxOptIn", "InboxDuringChangedRefresh",
        "InboxDetailReturn", "InboxChangedDetailReturn", "FolderInboxReturnAfterSilentInsert")],
    "refresh": ["EarshotUITests/testSettingsVoiceOverDuringChangedFeedRefresh"],
    "speech": ["EarshotSpeechTests/test" + name for name in (
        "DurationOracle", "PairedDuration", "LibraryKnownDuration", "QueueKnownDuration", "EpisodeDetails",
        "DetailUnknownDuration", "DetailPlayedDuration", "DetailDurationDisabled",
        "LibraryControls", "QueueControls", "LibraryDisabled", "QueueDisabled", "DuplicateHeadings",
        "DuplicateHeadingsImmediate", "DistinctHeadingsImmediate")],
    "screens": ["EarshotSurfaceTests/test" + name for name in (
        "Inbox", "Settings", "Player", "Downloads", "Library", "Discover", "EpisodePlayTargets", "SearchFieldsAtLargestText",
        "ListActionsAtLargestText", "EpisodeBadgeWrapping", "UpgradeContrastControl")],
    "rendering": ["EarshotSurfaceTests/test" + name for name in (
        "RenderedIntermediate", "RenderedAccessibility", "RenderedLargest", "VisibleGeometry")],
    "audit": ["EarshotSurfaceTests/testAudit" + name for name in (
        "Inbox", "Library", "EpisodeList", "Queue", "Downloads", "Settings", "Player")],
    "journeys": ["EarshotUITests/test" + name for name in JOURNEYS],
}


def output(*cmd):
    return sp.check_output(cmd, cwd=ROOT, text=True).strip()


def stage(dst):
    # Restrict the copy to versioned build inputs. Do not copy user files, credentials or stores.
    entries = output("git", "ls-files", "-z", "--", "Earshot", "EarshotTests", "EarshotUITests",
                     "EarshotWatch", "EarshotWatchTests", "EarshotWatchUITests", "EarshotWatchWidgets",
                     "Earshot.xcodeproj", "project.yml", "docs/inbox-queue-downloads-guide.md").split("\0")
    for name in filter(None, entries):
        source = ROOT / name
        if source.is_symlink():
            raise RuntimeError(f"Unexpected symlink {name}")
        (dst / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, dst / name)
    fixture = dst / "Earshot/App/Screenshots/ScreenshotFixtures.swift"
    code = fixture.read_text()
    marker = "    static func seed(into context: ModelContext) {\n"
    if not code.startswith("#if DEBUG") or code.count(marker) != 1:
        raise RuntimeError("Check the DEBUG seed entry point before staging test data")
    fixture.write_text(code.replace(marker, marker + (HERE / "SpeechFixture.swift.txt").read_text()))


def check_inbox_entry(src):
    """Inject counters and controlled membership changes only in the disposable copy."""
    def insert(name, anchor, extra):
        path, = (src / "Earshot").rglob(name + ".swift")
        code = path.read_text()
        if code.count(anchor) != 1:
            raise RuntimeError(f"Review Inbox probe in {name}")
        path.write_text(code.replace(anchor, extra + "\n" + anchor))

    insert("RootView", "                let oldTab = currentTab", """
                if CommandLine.arguments.contains("-checkInboxEntry") {
                    if currentTab == .inbox && newTab == .queue {
                        precondition(inboxEntryLoads == 1, "Expected one global Inbox query per entry")
                    }
                    if newTab == .inbox { inboxEntryLoads = 0 }
                }""")
    insert("InboxScreen", "            let snapshot = try await InboxSnapshotLoader.all(", """
            if CommandLine.arguments.contains("-checkInboxEntry") { inboxEntryLoads += 1 }""")
    path = src / "Earshot/Features/Inbox/Presentation/InboxScreen.swift"
    path.write_text(path.read_text() + "\n@MainActor var inboxEntryLoads = 0\n")
    insert("EpisodeDetailPane", '            .accessibilityIdentifier("episode.detail")', """
            .onAppear {
                if CommandLine.arguments.contains("-changeInboxBehindSheet") {
                    InboxRepository(context: context).dismiss(episode)
                }
            }""")
    insert("EpisodeListView", "            isEpisodeListVisible = true", """
            if CommandLine.arguments.contains("-changeInboxBehindPush") {
                let item = Episode(guid: "silent", title: "Silent arrival", audioURL: "https://example.invalid/a")
                item.podcast = podcast
                context.insert(item)
                try! context.save()
            }""")
    tests = src / "EarshotUITests/EarshotUITests.swift"
    tests.write_text(tests.read_text() + (HERE / "InboxEntry.swift.txt").read_text())


def check_library_reload(src):
    """Count synchronous completion loads in the disposable UI test build only."""
    path = src / "Earshot/Features/Subscriptions/Presentation/SubscriptionsView.swift"
    code = path.read_text()
    # The journey returns from Settings before refresh finishes. Ignore the
    # legitimate onAppear reload and count only from shared finish to speech.
    for anchor, replacement in [
        ("if !sharedRefreshInProgress { loadPodcasts() }",
         "if !sharedRefreshInProgress { completionLoads = 0\n loadPodcasts() }"),
        ("private func loadPodcasts() {", "private func loadPodcasts() {\n completionLoads? += 1"),
        ("Announcer.announce(report.announcement)",
         'if CommandLine.arguments.contains("-changedFeedsUITest") {\n'
         '            precondition(completionLoads == 1, "Expected one Library completion load")\n'
         '            completionLoads = nil\n'
         '        }\n'
         '        Announcer.announce(report.announcement)'),
    ]:
        if code.count(anchor) != 1:
            raise RuntimeError(f"Review Library refresh probe at {anchor}")
        code = code.replace(anchor, replacement)
    path.write_text(code + "\n@MainActor private var completionLoads: Int?\n")


def selection_passed(t, lines):
    if t in LOGIC:
        cases = [line for line in lines if line.startswith("Test Case '-[EarshotTests." + t + " test")
                 and "]' started" not in line]
        return (bool(cases) and all("]' passed" in line for line in cases)
                and any(f"Test Suite '{t}' passed" in line for line in lines))
    return any(t.replace("/", " ") + "]' passed" in line for line in lines)


def run():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("group", choices=[*GROUPS, "all"])
    parser.add_argument("--case", dest="case", help="Run just this test method in the group, e.g. testQueueKnownDuration")
    parser.add_argument("--appearance", choices=["light", "dark"], default="light")
    parser.add_argument("--runtime", default="com.apple.CoreSimulator.SimRuntime.iOS-27-2")
    parser.add_argument("--model", default="com.apple.CoreSimulator.SimDeviceType.iPhone-17")
    args = parser.parse_args()
    tests = [t for key, group in GROUPS.items() if args.group in (key, "all")
             for t in group if not args.case or t == args.case or t.endswith("/" + args.case)]
    if not tests:
        parser.error("No test matches")
    out = Path(tempfile.mkdtemp(prefix="EarshotAX-")).resolve()
    print(f"Local artifacts in {out}", flush=True)
    report = out / "transcript.txt"
    info = [datetime.datetime.now().astimezone().isoformat(), output("xcodebuild", "-version"),
            output("git", "rev-parse", "HEAD"), "Working changes: " + output("git", "status", "--short"),
            "Debug 1.3.2 (351)", args.model, args.runtime, args.appearance, *tests]
    report.write_text("\n".join(info) + "\n")
    with tempfile.TemporaryDirectory(prefix="EarshotAX-build-") as tmp:
        src = Path(tmp) / "source"
        stage(src)
        if args.group in ("inbox", "all"):
            check_inbox_entry(src)
        if args.group in ("refresh", "all"):
            check_library_reload(src)
        sim = output("xcrun", "simctl", "create", out.name, args.model, args.runtime)
        try:
            sp.run(["xcrun", "simctl", "bootstatus", sim, "-b"], check=True)
            sp.run(["xcrun", "simctl", "ui", sim, "appearance", args.appearance], check=True)
            cmd = ["xcodebuild", "-project", "Earshot.xcodeproj", "-scheme", "Earshot",
                   "-destination", "platform=iOS Simulator,id=" + sim,
                   "-derivedDataPath", str(Path(tmp) / "dd"), "-resultBundlePath", str(out / "run.xcresult"),
                   "-parallel-testing-enabled", "NO", "ONLY_ACTIVE_ARCH=YES", "MARKETING_VERSION=1.3.2",
                   "CURRENT_PROJECT_VERSION=351", "test", *["-only-testing:" + ("EarshotTests/" if t in LOGIC else "EarshotUITests/") + t for t in tests]]
            with (out / "run.log").open("w") as log:
                result = sp.run(cmd, cwd=src, stdout=log, stderr=sp.STDOUT,
                                env=dict(os.environ, TEST_RUNNER_EARSHOT_SPEECH="1"))
            lines = (out / "run.log").read_text(errors="replace").splitlines()
            with report.open("a") as f:
                for line in lines:
                    if line.startswith(("AX351 |", "OPML ", "REPAIR ", "DETAIL ", "Test Case ", "** TEST", "Test Suite ")) or "error: " in line:
                        print(line, file=f)
                missing = [t for t in tests if not selection_passed(t, lines)]
                print("Not passed:", missing, file=f)
            print(report, "Not passed:", missing)
            return result.returncode or int(bool(missing))
        finally:
            sp.run(["xcrun", "simctl", "shutdown", sim])
            sp.run(["xcrun", "simctl", "delete", sim], check=True)


if __name__ == "__main__":
    raise SystemExit(run())
