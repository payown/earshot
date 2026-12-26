"""Add timing only to a fresh disposable simulator copy."""
from pathlib import Path
import subprocess
import sys

dst = Path(sys.argv[1]).resolve()
subprocess.run([sys.executable, "-B", "scripts/post362/stage.py", str(dst)], check=True)

def insert(name, anchor, statement, count=1):
    path, = dst.glob("Earshot*/**/" + name + ".swift")
    code = path.read_text()
    assert code.count(anchor) == count, (name, anchor, code.count(anchor))
    path.write_text(code.replace(anchor, anchor + "\n        " + statement))

for name, anchor, label in [
    ("FeedRefreshSettingsView", "struct LiveFeedRefreshInlineStatus: View {\n    @Environment(AppRuntime.self) private var runtime\n\n    var body: some View {", "inline"),
    ("RootView", "var body: some View {\n        // Live unplayed-inbox count from the same source of truth as the Inbox", "root"),
    ("SubscriptionsView", "let readOnlyIDs = readOnlyPodcastIDs", "library"),
    ("InboxScreen", "var body: some View {\n        Group {\n            if let selectedFolder {", "folderInbox"),
]:
    insert(name, anchor, 'let _ = Audit.mark("body-' + label + '")')

for name, anchor, label in [
    ("EarshotApp", "runtime.updateLaunchScenePhase(phase)", r"phase \(phase)"),
    ("SubscriptionsView", "if !sharedRefreshInProgress { loadPodcasts() }", "activitySink"),
    ("SubscriptionsView", "Announcer.announce(report.announcement)", "done"),
    ("FeedRefreshStatus", "func progress(checked: Int, total: Int) {", "progress"),
    ("FeedRefreshStatus", "func checkpoint(_ checkpoint: FeedRefreshStatusCheckpoint) {", "checkpoint"),
    ("DownloadManager", "func downloadQueuedIfEnabled() async {", "downloadQueue"),
    ("DownloadManager", "func startPendingDownloads() async {", "pending"),
    ("Announcer", "static func announce(_ message: String, assertive: Bool = false) {", "request"),
    ("Announcer", "UIAccessibility.post(notification: .announcement, argument: attributed)", "posted"),
]:
    insert(name, anchor, 'Audit.mark("' + label + '")')
insert("RootView", "private func reload() {", 'Audit.mark("badgeStart"); defer { Audit.mark("badgeIssued") }', 2)
insert("RootView", "count = loaded.count", 'Audit.mark("badgeEnd")', 2)
insert("ScreenshotHarness", "@MainActor static func probe() {", r'''
        mark("pid \(ProcessInfo.processInfo.processIdentifier)")
        _ = NotificationCenter.default.addObserver(forName: UIAccessibility.announcementDidFinishNotification,
            object: nil, queue: nil) { _ in mark("speechEnd") }
        Task.detached {
            while !Task.isCancelled {
                try await Task.sleep(for: .milliseconds(100))
                let start = ProcessInfo.processInfo.systemUptime
                await MainActor.run { mark("wait \((ProcessInfo.processInfo.systemUptime - start)*1000)") }
            }
        }''')
with (dst / "EarshotUITests/EarshotUITests.swift").open("a") as output:
    output.write(Path(__file__).with_name("Route.swift.txt").read_text())

# The repeat run also brackets the background transport census and count worker.
if "--workers" in sys.argv[2:]:
    for name, anchor, label in [
        ("MediaTransportDiagnostics", "pending = Task.detached(priority: .utility) {", "census"),
        ("AppIconBadge", "private func drain() async {", "icon"),
        ("SubscriptionsView", "let worker = Task.detached(priority: .utility) {", "countWorker"),
    ]:
        insert(name, anchor, f'Audit.mark("{label}Start"); defer {{ Audit.mark("{label}End") }}')
    status, = dst.glob("Earshot/**/FeedRefreshSettingsView.swift")
    code = status.read_text()
    key = "var spokenText: String {\n        switch"
    assert code.count(key) == 1
    status.write_text(code.replace(key, 'var spokenText: String {\n        Audit.mark("statusText")\n        return switch'))
    insert("RootView", ".onChange(of: isFocusedWindow) { _, active in", 'Audit.mark("windowFocus")')
    insert("ScreenshotHarness", "@MainActor static func probe() {", '''
        for (event, label) in [(UIWindow.didBecomeKeyNotification,"keyIn"),
                               (UIWindow.didResignKeyNotification,"keyOut"),
                               (UIAccessibility.voiceOverStatusDidChangeNotification,"voChange")] {
            _ = NotificationCenter.default.addObserver(forName:event,object:nil,queue:nil) { _ in mark(label) }
        }''')

if "--entry" in sys.argv[2:]:
    # Debug-only, synthetic simulator. Redirect diagnostic output inside its container.
    insert("ScreenshotHarness", "@MainActor static func probe() {", '''
        let target = URL.documentsDirectory.appending(path: "changes363.txt")
        FileManager.default.createFile(atPath: target.path, contents: nil)
        if let file = try? FileHandle(forWritingTo: target) {
            _ = dup2(file.fileDescriptor, STDOUT_FILENO)
        }''')
    insert("SubscriptionsView", 'let _ = Audit.mark("body-library")', '''
        let _ = Self._printChanges()
        let _ = fflush(nil)''')
    insert("SubscriptionsView", "let visibleIDs = visible.map(\\.persistentModelID)", 'let _ = Audit.mark("sorted")')
    insert("RootView", "let oldTab = currentTab", 'Audit.mark("from \\(oldTab)")')
    ui = dst / "EarshotUITests/EarshotUITests.swift"
    source = ui.read_text()
    cut = source.index("        func sample(_ label: String")
    ui.write_text(source[:cut] + '        XCTAssertTrue(ready.isHittable)\n    }\n}\n')

if "--legacy-probe" not in sys.argv[2:]:
    # The inherited stale-count test adds a direct read of the focus state.
    # Restore the original app dependency graph for this control.
    screen, = dst.glob("Earshot/**/SubscriptionsView.swift")
    focus = ".onChange(of: focusedRowID) { _, id in exerciseFocus(id) }\n        "
    code = screen.read_text()
    assert code.count(focus) == 1
    screen.write_text(code.replace(focus, ""))

if "--interaction" in sys.argv[2:]:
    with (dst / "EarshotUITests/EarshotUITests.swift").open("a") as output:
        output.write(Path(__file__).with_name("Interaction.swift.txt").read_text())
    repo, = dst.glob("Earshot/**/SubscriptionRepository.swift")
    code = repo.read_text()
    for anchor, event in [
        ("onCheckpoint: { checkpoint in", "main"),
        ("guard let downloader, !episodeIDsPerPodcast.isEmpty else { return }", "auto"),
        ("checkpointOnly: Bool = false\n    ) {", "merge"),
        ("private func allPodcastsForCapCheck() -> [Podcast] {", "fetchCap"),
    ]:
        assert code.count(anchor) == 1
        code = code.replace(anchor, anchor + f'\n        Audit.mark("{event}Start"); defer {{ Audit.mark("{event}End") }}')
    code = code.replace("let allPodcasts = allPodcastsForCapCheck()", 'Audit.mark("capStart"); defer { Audit.mark("capEnd") }; let allPodcasts = allPodcastsForCapCheck()')
    repo.write_text(code)
    insert("SettingsScreen", "@Bindable var settings = settings", 'let _ = Audit.mark("settingsBody")')
    with (dst / "EarshotUITests/EarshotUITests.swift").open("a") as output:
        output.write(Path(__file__).with_name("Focus.swift.txt").read_text())
    # Keep all 45 VoiceOver calls inside the check, away from the completion
    # announcement. Leave touch input and the earlier slow chart probe alone.
    harness = dst / "Earshot/App/Screenshots/ScreenshotHarness.swift"
    text = harness.read_text()
    timing = 'CommandLine.arguments.contains("-slow") ? 1200 : 250'
    assert text.count(timing) == 1
    harness.write_text(text.replace(timing, 'CommandLine.arguments.contains("-focusWindow") ? 500 : (' + timing + ')'))
