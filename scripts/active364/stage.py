"""Instrument only a new disposable copy. Run from the repository root."""
from pathlib import Path
import subprocess
import sys

dst = Path(sys.argv[1]).resolve()
subprocess.run([sys.executable, "-B", "scripts/refresh363/stage.py", str(dst),
                "--interaction", "--workers"], check=True)
with (dst / "EarshotUITests/EarshotUITests.swift").open("a") as output:
    route = Path(__file__).with_name("Route.swift.txt").read_text()
    if "--folders" in sys.argv:
        route = route.replace('["changed", "304", "unchanged", "failures"]', '["changed"]')
    output.write(route)

def edit(name, anchor, replacement):
    path, = dst.glob("Earshot/**/" + name + ".swift")
    code = path.read_text()
    assert code.count(anchor) == 1, (name,anchor)
    path.write_text(code.replace(anchor, replacement))

held = "actor HeldRefreshUITestFeed: FeedFetching {"
edit("ScreenshotHarness", held, held + r'''
    func refresh(_ request: FeedRefreshRequest) async throws -> FeedRefreshFetchResult {
        guard CommandLine.arguments.contains("-mode") else {
            return .modified(try await fetch(request.urlString), validators: nil)
        }
        let mode = CommandLine.arguments.last!
        let number = Int(request.urlString.split(separator: "/").last!)!
        try await Task.sleep(for: .milliseconds(250))
        if mode == "304" { return .notModified(validators: nil) }
        if mode == "failures" {
            if number.isMultiple(of: 4) { throw URLError(.timedOut) }
            return .notModified(validators: nil)
        }
        let old = mode == "unchanged"
        let entry = ParsedEpisode(guid: old ? "\(number)-0" : "arrival-\(number)",
            title: old ? "Audio \(number) 0" : "Refresh arrival",
            audioURL: "https://fixture.invalid/audio/\(number)/\(old ? 0 : 201).mp3",
            description: String(repeating: "A", count: 384),
            pubDate: Date(timeIntervalSince1970: old ? 1700000000 : 1700000100))
        return .modified(ParsedFeed(title: String(format: "Show %03d", number),
                                   episodes: [entry]), validators: nil)
    }
''')
anchor = "Announcer.announce(report.announcement)"
edit("SubscriptionsView", anchor, r'''Audit.mark("outcome \(report.attempted) \(report.failed) \(report.durableInsertions)")
        ''' + anchor)
anchor = 'Audit.mark("mainStart");'
edit("SubscriptionRepository", anchor, anchor + '''
        if CommandLine.arguments.last == "changed", checkpoint.count == 1 {
            let overlap = await BackgroundFeedRefresher.runUserInitiatedRefresh(
                trigger: .manualToolbar, total: 288, operation: { fatalError("overlap accepted") })
            if overlap == nil { Audit.mark("overlapRejected") }
        }
        ''')
if "--changes" in sys.argv:
    anchor = "@MainActor static func probe() {"
    edit("ScreenshotHarness", anchor, anchor + '''
        let target = URL.documentsDirectory.appending(path: "changes364.txt")
        FileManager.default.createFile(atPath: target.path, contents: nil)
        if let file = try? FileHandle(forWritingTo: target) {
            _ = dup2(file.fileDescriptor, STDOUT_FILENO)
        }''')
    for anchor in ["Group {\n            if let selectedFolder {", "Group {\n            if let candidates {"]:
        edit("InboxScreen", anchor, 'let _ = Self._printChanges()\n        let _ = fflush(nil)\n        ' + anchor)

if "--folders" in sys.argv:
    anchor = "let writer = ModelContext(context.container)"
    edit("ScreenshotHarness", anchor, anchor + r'''
        let groups = (0..<24).map { PodcastFolder(name: "Group \($0)", sortOrder: $0) }
        for (n, group) in groups.enumerated() {
            writer.insert(group)
            if n >= 6 { group.parent = groups[n % 6] }
        }''')
    anchor = "writer.insert(p)"
    edit("ScreenshotHarness", anchor, anchor + '''
            writer.insert(FolderMembership(folder: groups[i % groups.count], podcast: p))''')
