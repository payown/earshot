"""Run in a fresh disposable git archive only."""
from pathlib import Path

if Path(".git").exists():
    raise SystemExit("Use a disposable source archive")

fixture = Path('Earshot/App/Screenshots/ScreenshotFixtures.swift')
marker = "    static func seed(into context: ModelContext) {\n"
assert fixture.read_text().count(marker) == 1
fixture.write_text(fixture.read_text().replace(marker, marker + r'''        if CommandLine.arguments.contains("-audit835") {
            let settings = AppSettingsStore(context: context)
            settings.setBool(true, for: SettingsKey.onboardingComplete)
            settings.setQueueGrouping(CommandLine.arguments.contains("-grouped835") ? .podcast : .none)
            let shows = (0..<24).map { Podcast(feedURL: "https://fixture.invalid/\($0)", title: String(format: "Program %02d", $0+1)) }
            for show in shows { context.insert(show) }
            for position in 0..<835 {
                let episode = Episode(
                    guid: "fixture-\(position)", title: String(format:"Entry %03d",position+1),
                    audioURL: "https://fixture.invalid/\(position).mp3",
                    durationSeconds: 2400,
                    pubDate: Date(timeIntervalSince1970: 1_700_000_000 - Double(position) * 86400)
                )
                episode.podcast = shows[position % 24]
                context.insert(episode)
                enqueue(episode, at: position, in: context)
            }
            do { try context.save() } catch { preconditionFailure("Fixture failed: \(error)") }
            let groups = QueueRepository(context: context).groupedQueue()
            precondition(groups.count == 24 && Set(groups.map(\.id)).count == 24)
            for (i, group) in groups.enumerated() {
                precondition(group.episodes.map(\.guid) == stride(from: i, to: 835, by: 24).map { "fixture-\($0)" })
            }
            return
        }
'''))

suite = Path('EarshotUITests/EarshotUITests.swift')
marker = 'final class EarshotUITests: XCTestCase {\n'
assert suite.read_text().count(marker) == 1
suite.write_text(suite.read_text().replace(marker, marker + r'''
    func testAudit835() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue", "-audit835"]
        app.launch()
        let options = app.buttons["Queue options"].firstMatch
        func capture(_ name: String) throws {
            let shot = XCUIScreen.main.screenshot()
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            print("AUDIT", name, root.path)
            try shot.pngRepresentation.write(to: root.appendingPathExtension("png"))
            let desc = app.debugDescription
            try desc.write(to: root.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
            let heads = desc.components(separatedBy: "\n").filter { $0.contains("Program ") && $0.contains(" episodes") && $0.contains("StaticText") }
            print("AUDIT", name, heads.count, heads.first ?? "", heads.last ?? "")
        }
        XCTAssertTrue(options.waitForExistence(timeout: 25))
        try capture("flat")
        options.tap()
        try capture("menu")
        if !app.buttons["By podcast"].firstMatch.exists {
            app.buttons["Group queue"].firstMatch.tap()
            try capture("picker")
        }
        app.buttons["By podcast"].firstMatch.tap()
        try capture("grouped")
        let header = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Program 01, 35 episodes'")).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        sleep(3)
        try capture("settled")
        XCTAssertTrue(header.exists)
        for n in 1...4 {
            app.tabBars.buttons["Settings"].firstMatch.tap()
            try capture("settings\(n)")
            app.tabBars.buttons["Queue"].firstMatch.tap()
            try capture("queue\(n)")
            XCTAssertTrue(header.exists)
        }
        for n in 1...7 {
            app.swipeUp(velocity: .fast)
            try capture("next\(n)")
        }
        for n in 1...7 {
            app.swipeDown(velocity: .fast)
            try capture("back\(n)")
        }
    }
'''))
