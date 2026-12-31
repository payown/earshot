import notify
import XCTest
import UIKit

@MainActor
final class EarshotUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        // A landscape-specific test can leave CoreSimulator mid-rotation when
        // XCTest launches the next app instance. Most UI tests exercise the
        // conventional portrait baseline.
        XCUIDevice.shared.orientation = .portrait
    }

    func testListeningPlacesSubscriptionReview() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-emptyDiscoverLibrary", "-screenshotScreen", "library", "-placesReviewFixture"]
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 30))
        settings.tap()
        func reveal(_ element: XCUIElement) {
            for _ in 0..<7 where !element.isHittable { app.swipeUp() }
            XCTAssertTrue(element.isHittable, app.debugDescription)
        }
        let places = app.buttons["Listening Places"].firstMatch
        reveal(places)
        places.tap()
        let exchange = app.switches["Exchange public subscriptions"].firstMatch
        reveal(exchange)
        XCTAssertEqual(exchange.value as? String, "0")
        exchange.switches.firstMatch.tap()
        XCTAssertEqual(exchange.value as? String, "1")
        let sync = app.buttons["Sync Now"].firstMatch
        reveal(sync)
        sync.tap()
        let review = app.buttons["Review changes, 1 incoming"].firstMatch
        XCTAssertTrue(review.waitForExistence(timeout: 10), app.debugDescription)
        reveal(review)
        review.tap()
        let apply = app.buttons["Apply, Follow Synthetic podcast"].firstMatch
        XCTAssertTrue(apply.waitForExistence(timeout: 10), app.debugDescription)
        apply.tap()
        let finish = app.buttons["Finish review and start sharing"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        finish.tap()
        XCTAssertTrue(finish.waitForNonExistence(timeout: 10), app.debugDescription)
        app.navigationBars.buttons.firstMatch.tap()
        let folders = app.switches["Share folder names and memberships"].firstMatch
        for _ in 0..<4 where !folders.isHittable { app.swipeDown() }
        XCTAssertTrue(folders.isHittable)
        folders.switches.firstMatch.tap()
        XCTAssertEqual(folders.value as? String, "1")
        reveal(sync)
        sync.tap()
        let added = app.buttons["Review changes, 0 incoming"].firstMatch
        reveal(added)
        added.tap()
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Folder, Empty shelf"].waitForExistence(timeout: 8))
        finish.tap()
        XCTAssertTrue(finish.waitForNonExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        let disconnect = app.buttons["Disconnect Without Removing File"].firstMatch
        reveal(disconnect)
        disconnect.tap()
        let confirm = app.buttons["Disconnect"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(disconnect.waitForNonExistence(timeout: 10))
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "Synthetic podcast")).firstMatch.waitForExistence(timeout: 8), app.debugDescription)
    }

    func testListeningPlacesReceivingStartsOffInSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-emptyDiscoverLibrary", "-screenshotScreen", "library"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Settings"].tap()
        let places = app.buttons["Listening Places"].firstMatch
        for _ in 0..<6 where !places.isHittable { app.swipeUp() }
        XCTAssertTrue(places.isHittable, app.debugDescription)
        places.tap()
        XCTAssertTrue(app.navigationBars["Listening Places"].waitForExistence(timeout: 5))
        let receive = app.switches["Receive playback places"].firstMatch
        let sync = app.buttons["Sync Playback Now"].firstMatch
        for _ in 0..<6 where !receive.isHittable { app.swipeUp() }
        XCTAssertTrue(receive.exists, app.debugDescription)
        XCTAssertEqual(receive.value as? String, "0")
        XCTAssertFalse(receive.isEnabled, "Choosing a folder precedes receiving consent")
        XCTAssertTrue(sync.exists)
        XCTAssertFalse(sync.isEnabled)
    }

    func testPodcastResumeRewindSettingDefaultsToSavedPlaceAndPersists() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Settings"].tap()
        let playback = app.buttons["Playback"]
        XCTAssertTrue(playback.waitForExistence(timeout: 5))
        playback.tap()

        let resume = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Resume from")
        ).firstMatch
        for _ in 0..<6 where !resume.isHittable { app.swipeUp() }
        XCTAssertTrue(resume.isHittable, app.debugDescription)
        XCTAssertEqual(resume.value as? String, "Saved position")
        resume.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.65)).tap()
        let earlier = app.buttons["15s earlier"].firstMatch
        if !earlier.waitForExistence(timeout: 2) {
            resume.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.65)).tap()
        }
        XCTAssertTrue(earlier.waitForExistence(timeout: 5), app.debugDescription)
        earlier.tap()
        XCTAssertEqual(resume.value as? String, "15 seconds earlier")

        app.navigationBars.buttons["Settings"].tap()
        playback.tap()
        for _ in 0..<6 where !resume.isHittable { app.swipeUp() }
        XCTAssertEqual(resume.value as? String, "15 seconds earlier")
    }

    func testPodcastSettingsVoiceOverCallLatencyIdleHeldAndSettled() throws {
        guard #available(iOS 27.0, *) else {
            throw XCTSkip("VoiceOver UI automation requires iOS 27")
        }
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"
        ]
        app.launch()
        let show = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Our Perspective"
        )).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 20), app.debugDescription)
        let refresh = app.buttons["Refresh library"].firstMatch
        XCTAssertTrue(refresh.waitForExistence(timeout: 5))

        func measure(_ phase: String) throws {
            XCTAssertTrue(show.isHittable, app.debugDescription)
            show.tap()
            XCTAssertTrue(app.navigationBars["Our Perspective"].waitForExistence(timeout: 5))
            let voiceOver = XCUIDevice.shared.voiceOverService
            try voiceOver.enable()
            defer { try? voiceOver.disable() }
            var calls: [TimeInterval] = []
            var found = false
            for _ in 0..<18 {
                let start = Date()
                let utterance = try voiceOver.moveForward().utterance
                calls.append(Date().timeIntervalSince(start))
                if utterance.contains("Podcast settings") { found = true; break }
            }
            XCTAssertTrue(found, "Podcast settings should remain in focus order: \(phase)")
            print("VOICEOVER_CALL_LATENCY phase=\(phase) count=\(calls.count) total=\(calls.reduce(0, +)) max=\(calls.max() ?? 0)")
        }

        try measure("idle")
        app.navigationBars["Our Perspective"].buttons["BackButton"].tap()
        refresh.tap()
        XCTAssertTrue(app.buttons["Refreshing library"].waitForExistence(timeout: 5))
        try measure("held")
        app.navigationBars["Our Perspective"].buttons["BackButton"].tap()
        XCTAssertTrue(refresh.waitForExistence(timeout: 60),
                      "The held refresh should eventually finish")
        try measure("settled")
    }

    func testWatchDownloadPickerOpensTwiceWithoutCrashing() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()

        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15), app.debugDescription)
        settings.tap()

        let pickerLink = app.buttons["Apple Watch Downloads"]
        XCTAssertTrue(pickerLink.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<2 {
            pickerLink.tap()
            let pickerBar = app.navigationBars["Apple Watch Downloads"]
            XCTAssertTrue(pickerBar.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(app.buttons["Our Perspective"].waitForExistence(timeout: 5),
                          "The picker should list followed shows after loading")
            XCTAssertTrue(app.buttons["Technically Working"].exists)
            pickerBar.buttons["BackButton"].tap()
            XCTAssertTrue(pickerLink.waitForExistence(timeout: 5))
        }
    }

    func testIPadExposesNewWindowAction() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Multiple windows are an iPad feature")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()

        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15), app.debugDescription)
        settings.tap()
        let newWindow = app.buttons["Open another Earshot window"]
        XCTAssertTrue(newWindow.waitForExistence(timeout: 5), app.debugDescription)
    }

    func testIPadLibraryKeepsPodcastSidebarWhileBrowsing() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Persistent Library sidebar requires an iPad layout")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()

        let firstShow = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Technically Working"
        )).firstMatch
        let secondShow = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Our Perspective"
        )).firstMatch
        XCTAssertTrue(firstShow.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(secondShow.exists)
        firstShow.tap()
        XCTAssertTrue(secondShow.waitForExistence(timeout: 5),
                      "The show list should remain beside the selected show")
        XCTAssertTrue(firstShow.isSelected, "The sidebar should expose its selected show")
        let episode = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#170 – Turn the Right Knob"
        )).firstMatch
        for _ in 0..<5 where !episode.exists { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(episode.waitForExistence(timeout: 5), app.debugDescription)
        episode.tap()
        XCTAssertTrue(app.descendants(matching: .any)["episode.detail"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Back to episodes"].exists)
        XCTAssertTrue(secondShow.exists, "Episode detail should keep the Library sidebar")
        app.buttons["Back to episodes"].tap()
        XCTAssertTrue(episode.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(firstShow.isSelected)
        secondShow.tap()
        XCTAssertTrue(firstShow.exists)
        XCTAssertTrue(app.navigationBars["Our Perspective"].waitForExistence(timeout: 5),
                      app.debugDescription)
        XCTAssertFalse(episode.exists, "Changing shows should replace the episode content")
        app.buttons["Inbox"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 5))
        app.buttons["Library"].firstMatch.tap()
        XCTAssertTrue(secondShow.waitForExistence(timeout: 5))
        XCTAssertTrue(secondShow.isSelected, "Switching tabs should retain the selected show")
    }

    func testIPadSearchSwitchesPodcastDetails() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Search detail columns require an iPad layout")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        guard window.frame.width >= 800 else {
            throw XCTSkip("Search detail columns require a window at least 800 points wide")
        }
        let searchButton = app.buttons["Search your library"]
        XCTAssertTrue(searchButton.waitForExistence(timeout: 15), app.debugDescription)
        searchButton.tap()
        let field = app.searchFields["Search your library"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        field.tap()
        field.typeText("e")
        let firstResult = app.buttons["Technically Working, Michael Babcock & Damashe Thomas"]
        let secondSidebarShow = app.buttons["Our Perspective, 2 unplayed episodes, Kolby & Michael"]
        XCTAssertTrue(firstResult.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(secondSidebarShow.exists)
        firstResult.tap()
        let firstEpisode = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#170 – Turn the Right Knob"
        )).firstMatch
        XCTAssertTrue(firstEpisode.waitForExistence(timeout: 5), app.debugDescription)
        secondSidebarShow.tap()
        XCTAssertTrue(secondSidebarShow.isSelected, "The sidebar selection should switch podcasts")
        XCTAssertTrue(firstEpisode.waitForNonExistence(timeout: 5),
                      "Switching shows must replace the episode data source")
    }

    func testIPadSearchQueryRestoresAfterPodcastDetail() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Search detail navigation requires an iPad layout")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        guard window.frame.width >= 800 else {
            throw XCTSkip("Search detail navigation requires a window at least 800 points wide")
        }
        app.buttons["Search your library"].tap()
        let field = app.searchFields["Search your library"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        field.tap()
        field.typeText("e")
        let firstResult = app.buttons.matching(NSPredicate(
            format: "label == %@", "Technically Working, Michael Babcock & Damashe Thomas"
        )).firstMatch
        XCTAssertTrue(firstResult.waitForExistence(timeout: 10), app.debugDescription)
        firstResult.tap()
        let detailBar = app.navigationBars["Technically Working"]
        XCTAssertTrue(detailBar.waitForExistence(timeout: 5), app.debugDescription)
        detailBar.buttons["BackButton"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(field.isHittable, "Back should restore the Library search field")
        XCTAssertEqual(field.value as? String, "e", "Back should preserve the Library query")
        field.tap()
        field.typeText(XCUIKeyboardKey.delete.rawValue + "pers")
        XCTAssertEqual(field.value as? String, "pers", "The restored Library query should be editable")
        XCTAssertTrue(firstResult.waitForNonExistence(timeout: 5),
                      "Editing the query should remove the old result")
        let secondResult = app.buttons.matching(NSPredicate(
            format: "label == %@", "Our Perspective, Kolby & Michael"
        )).firstMatch
        XCTAssertTrue(secondResult.waitForExistence(timeout: 5), app.debugDescription)
        secondResult.tap()
        XCTAssertTrue(app.navigationBars["Our Perspective"].waitForExistence(timeout: 5))
    }

    func testIPadLibraryVoiceOverReadsSelectedSidebarShow() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad, #available(iOS 27.0, *) else {
            throw XCTSkip("VoiceOver sidebar automation requires iPadOS 27")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()
        let show = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Technically Working"
        )).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 15), app.debugDescription)
        show.tap()
        XCTAssertTrue(show.isSelected)

        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        var speech: [String] = []
        for _ in 0..<60 {
            let utterance = try voiceOver.moveForward().utterance
            speech.append(utterance)
            if utterance.contains("Technically Working") { break }
        }
        let selection = try XCTUnwrap(speech.first(where: { $0.contains("Technically Working") }),
                                      "VoiceOver could not reach the selected show: \(speech)")
        XCTAssertTrue(selection.localizedCaseInsensitiveContains("selected"),
                      "VoiceOver should announce the selected show: \(speech)")
    }

    func testIPadMiniLibraryRemainsNavigableAtLargestText() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("This checks iPad Dynamic Type navigation")
        }
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        let show = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Technically Working"
        )).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(show.isHittable, "The show row should remain reachable at large text")
        show.tap()
        XCTAssertTrue(app.navigationBars["Technically Working"].waitForExistence(timeout: 5),
                      app.debugDescription)
    }

    func testCompactLibraryCanReturnFromEpisodeToShows() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("This checks the compact iPhone navigation path")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()

        let show = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Technically Working"
        )).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 15), app.debugDescription)
        show.tap()
        let episode = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#170 – Turn the Right Knob"
        )).firstMatch
        for _ in 0..<5 where !episode.exists { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(episode.waitForExistence(timeout: 5), app.debugDescription)
        episode.tap()
        XCTAssertTrue(app.descendants(matching: .any)["episode.detail"].waitForExistence(timeout: 5))
        app.buttons["Back to episodes"].tap()
        XCTAssertTrue(app.segmentedControls["Filter episodes"].waitForExistence(timeout: 5),
                      "Returning from details should restore the show episode list")
        let backToShows = app.descendants(matching: .any)["BackButton"].firstMatch
        XCTAssertTrue(backToShows.waitForExistence(timeout: 5), app.debugDescription)
        backToShows.tap()
        XCTAssertTrue(show.waitForExistence(timeout: 5))
    }

    func testEpisodeSelectionAndPlayAreSeparate() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()

        let episode = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#170 – Turn the Right Knob"
        )).firstMatch
        XCTAssertTrue(episode.waitForExistence(timeout: 15), app.debugDescription)
        episode.tap()
        XCTAssertTrue(app.descendants(matching: .any)["episode.detail"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Show notes"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Mini player, "
        )).firstMatch.exists, "Selecting an episode must not load playback")

        let play = app.buttons["episode.detail.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5),
                      "Play should present the active player immediately")
        XCTAssertEqual(app.buttons["player.playPause"].label, "Pause")
        app.buttons["Close player"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Mini player, "
        )).firstMatch.waitForExistence(timeout: 5), "Play must load the selected episode")
    }

    func testVoiceOverEpisodeFirstActionPlaysAndUnavailableFirstFallsBackToDetails() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let voiceOver = XCUIDevice.shared.voiceOverService
        defer { try? voiceOver.disable() }
        for arguments in [
            ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"],
            ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList", "-uiTestEpisodeFirstUnavailable"]
        ] {
            let app = XCUIApplication()
            app.launchArguments = arguments
            app.launch()
            let row = app.buttons.matching(NSPredicate(
                format: "label BEGINSWITH %@", "#170 – Turn the Right Knob"
            )).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            try voiceOver.enable()
            // XCTest's tap may activate the focused VoiceOver row. Do not send
            // a second activation after navigation or playback already began.
            row.tap()
            if arguments.contains("-uiTestEpisodeFirstUnavailable") {
                let details = app.descendants(matching: .any)["episode.detail"]
                if !details.waitForExistence(timeout: 2) && !app.buttons["Close player"].exists {
                    row.doubleTap()
                }
                XCTAssertTrue(details.waitForExistence(timeout: 5))
                XCTAssertFalse(app.buttons["Close player"].exists)
            } else {
                let player = app.buttons["Close player"]
                if !player.waitForExistence(timeout: 2) && !app.descendants(matching: .any)["episode.detail"].exists {
                    row.doubleTap()
                }
                XCTAssertTrue(player.waitForExistence(timeout: 5))
            }
            try voiceOver.disable()
            app.terminate()
        }
    }

    func testCompactInboxVoiceOverDefaultFollowsSavedFirstAction() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let voiceOver = XCUIDevice.shared.voiceOverService
        defer { try? voiceOver.disable() }
        for firstMarkPlayed in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
                + (firstMarkPlayed ? ["-uiTestEpisodeFirstMarkPlayed"] : [])
            app.launch()
            XCTAssertTrue(app.buttons.matching(NSPredicate(
                format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
            )).firstMatch.waitForExistence(timeout: 15))
            app.buttons["Inbox"].firstMatch.tap()
            let row = app.buttons.matching(NSPredicate(
                format: "label BEGINSWITH %@", "#169 – Apple's Price Hikes"
            )).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            try voiceOver.enable()
            row.tap()
            row.doubleTap()
            if firstMarkPlayed {
                XCTAssertFalse(row.waitForExistence(timeout: 3),
                               "Saved Mark as played first must remove the episode from Inbox")
                XCTAssertFalse(app.buttons["Close player"].exists)
            } else {
                XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5),
                              "Default Play now must start from compact Inbox")
            }
            try voiceOver.disable()
            app.terminate()
        }
    }

    func testCompactInboxTouchDetailsAndVoiceOverSelectionStayAvailable() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch.waitForExistence(timeout: 15))
        app.buttons["Inbox"].firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#169 – Apple's Price Hikes"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["episode.detail"].waitForExistence(timeout: 5),
                      "Ordinary touch must still open Episode Details")
        app.terminate()

        app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch.waitForExistence(timeout: 15))
        app.buttons["Inbox"].firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        let select = app.buttons["Select"].firstMatch
        select.tap()
        if !app.buttons["Done"].firstMatch.waitForExistence(timeout: 2) { select.doubleTap() }
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 5))
        row.tap()
        if !row.isSelected { row.doubleTap() }
        XCTAssertTrue(row.isSelected, "Selection mode must use the checkbox, not Play now")
        XCTAssertFalse(app.buttons["Close player"].exists)
    }

    func testVoiceOverQueueFirstRemovalAsksBeforeChangingQueue() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue", "-uiTestQueueFirstRemove"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        let voiceOver = XCUIDevice.shared.voiceOverService
        defer { try? voiceOver.disable() }
        try voiceOver.enable()
        row.tap()
        row.doubleTap()
        XCTAssertTrue(app.buttons["Remove from queue"].waitForExistence(timeout: 5))
        XCTAssertTrue(row.exists, "The queue item must remain until removal is confirmed")
    }

    func testVoiceOverQueueFirstSharedMarkPlayedHonorsRetention() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let voiceOver = XCUIDevice.shared.voiceOverService
        defer { try? voiceOver.disable() }
        for keep in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                                   "-uiTestQueueFirstMarkPlayed"]
                + (keep ? ["-uiTestQueueKeepFinished"] : [])
            app.launch()
            let row = app.buttons.matching(NSPredicate(
                format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
            )).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            try voiceOver.enable()
            row.tap()
            if row.exists && !row.label.contains("Played") { row.doubleTap() }
            if keep {
                XCTAssertTrue(row.waitForExistence(timeout: 5), "Retention on keeps the played Queue row")
                XCTAssertTrue(row.label.contains("Played"))
            } else {
                XCTAssertFalse(row.waitForExistence(timeout: 5), "Retention off removes the played Queue row")
            }
            XCTAssertFalse(app.buttons["Close player"].exists,
                           "Plain Mark as played must not start the next episode")
            try voiceOver.disable()
            app.terminate()
        }
    }

    func testVoiceOverQueueUnavailableFirstKeepsEpisodeDetailsDefault() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                               "-uiTestQueueFirstUnavailable"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        row.tap()
        if !app.descendants(matching: .any)["episode.detail"].waitForExistence(timeout: 2) {
            row.doubleTap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["episode.detail"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Close player"].exists)
    }

    func testVoiceOverEpisodeRemoveDownloadDefaultAsksBeforeDeletingAudio() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "episodeList", "-uiTestEpisodeFirstRemoveDownload"
        ]
        app.launch()
        let row = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#170 – Turn the Right Knob"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        XCTAssertTrue(row.label.contains("Downloaded"), "The fixture must exercise local-file removal")
        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        row.tap()
        let confirm = app.buttons["Remove download"]
        if !confirm.waitForExistence(timeout: 2) && !app.buttons["Close player"].exists {
            row.doubleTap()
        }
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(row.exists, "The downloaded episode must remain until removal is confirmed")
        XCTAssertTrue(row.label.contains("Downloaded"), "Confirmation must not remove audio before approval")
    }

    func testVoiceOverQueueFirstPlayNowOpensPlayer() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        row.tap()
        row.doubleTap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
    }

    func testVoiceOverPodcastFirstNotificationActionKeepsTouchNavigation() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-uiTestPodcastFirstNotification"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Technically Working"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        let voiceOver = XCUIDevice.shared.voiceOverService
        defer { try? voiceOver.disable() }
        try voiceOver.enable()
        row.tap()
        row.doubleTap()
        XCTAssertFalse(app.navigationBars["Technically Working"].exists,
                       "VoiceOver default must run the configured toggle, not navigate")
        try voiceOver.disable()
        row.tap()
        XCTAssertTrue(app.navigationBars["Technically Working"].waitForExistence(timeout: 5),
                      "Ordinary touch must still open the podcast")
        app.buttons["Podcast settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Podcast Settings"].waitForExistence(timeout: 5))
        // The Form virtualizes distant rows. A fixed switch index can be absent
        // until the notifications section scrolls into the accessibility tree.
        let notifications = app.staticTexts["New Episode Notifications"].firstMatch
        for _ in 0..<16 where !notifications.isHittable { app.swipeUp() }
        XCTAssertTrue(notifications.isHittable, app.debugDescription)
        // The iOS Form exposes a labeled row switch plus an unlabeled nested
        // switch. Scope to this row so Queue or Inbox toggles cannot satisfy
        // the assertion if they remain in the virtualized tree.
        let notificationRow = app.cells.containing(
            .staticText, identifier: "Notify on new episodes"
        ).firstMatch
        XCTAssertTrue(notificationRow.waitForExistence(timeout: 5), app.debugDescription)
        let notificationToggle = notificationRow.switches.firstMatch
        XCTAssertTrue(notificationToggle.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(notificationToggle.value as? String, "1")
    }

    func testPodcastPartiallyPlayedFilterKeepsOneRowStopAndCanShowAll() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()

        let filter = app.segmentedControls["Filter episodes"]
        XCTAssertTrue(filter.waitForExistence(timeout: 15), app.debugDescription)
        let partial = filter.buttons["Partially Played"]
        XCTAssertTrue(partial.exists)
        partial.tap()
        XCTAssertTrue(app.staticTexts["2 partially played episodes"].waitForExistence(timeout: 5))

        let started = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#170 – Turn the Right Knob"
        )).firstMatch
        XCTAssertTrue(started.waitForExistence(timeout: 5), app.debugDescription)
        let inbox = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "In Inbox, #169 – Apple's Price Hikes"
        ))
        XCTAssertTrue(inbox.firstMatch.exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", "#168 – Multi-Agent Madness"
        )).firstMatch.exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#170 – Turn the Right Knob"
        )).count, 1, "The filter must not create duplicate accessible row buttons")
        XCTAssertEqual(inbox.count, 1, "The Inbox row must remain one accessible stop")

        filter.buttons["All"].tap()
        XCTAssertTrue(app.staticTexts["6 episodes"].waitForExistence(timeout: 5),
                      "All should restore the full six-episode show, including off-screen rows")
    }

    func testPartiallyPlayedRowsRemainConsecutiveVoiceOverStops() throws {
        guard #available(iOS 27.0, *) else {
            throw XCTSkip("VoiceOver UI automation requires iOS 27")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()
        let filter = app.segmentedControls["Filter episodes"]
        XCTAssertTrue(filter.waitForExistence(timeout: 15), app.debugDescription)
        filter.buttons["Partially Played"].tap()

        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        var speech: [String] = []
        for _ in 0..<40 {
            let utterance = try voiceOver.moveForward().utterance
            speech.append(utterance)
            if utterance.contains("#169 – Apple's Price Hikes") { break }
        }
        let first = try XCTUnwrap(speech.firstIndex(where: { $0.contains("#170 – Turn the Right Knob") }),
                                  "First partially played episode not reached: \(speech)")
        let second = try XCTUnwrap(speech.firstIndex(where: { $0.contains("#169 – Apple's Price Hikes") }),
                                   "Second partially played episode not reached: \(speech)")
        XCTAssertEqual(second, first + 1, "Partially played episodes should be one stop each: \(speech)")
    }

    func testQueueEpisodeSelectionAndPlayAreSeparate() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()

        let episode = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch
        XCTAssertTrue(episode.waitForExistence(timeout: 15), app.debugDescription)
        episode.tap()
        XCTAssertTrue(app.descendants(matching: .any)["episode.detail"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Mini player, "
        )).firstMatch.exists)

        app.buttons["episode.detail.play"].tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["player.playPause"].label, "Pause")
    }

    func testQueueSelectionCancelAndBulkRemovalKeepUnselectedEpisode() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()
        let firstTitle = "#166 – If You Used a Passkey"
        let secondTitle = "#165 – No Excuses Left"
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", firstTitle)).firstMatch
        let second = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", secondTitle)).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        XCTAssertTrue(second.exists)

        app.buttons["Select episodes"].tap()
        let selectable = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", firstTitle)).firstMatch
        selectable.tap()
        XCTAssertTrue(app.buttons["Remove 1 episode from Queue"].waitForExistence(timeout: 5))
        let secondSelectable = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", secondTitle)).firstMatch
        secondSelectable.tap()
        XCTAssertTrue(app.buttons["Remove 2 episodes from Queue"].waitForExistence(timeout: 5))
        secondSelectable.tap()
        XCTAssertTrue(app.buttons["Remove 1 episode from Queue"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(first.exists, "Canceling selection must leave Queue membership alone")

        app.buttons["Select episodes"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", firstTitle)).firstMatch.tap()
        app.buttons["Remove 1 episode from Queue"].tap()
        XCTAssertFalse(first.waitForExistence(timeout: 2))
        XCTAssertTrue(second.exists)
        XCTAssertFalse(app.buttons["Close player"].exists, "Selection must not start playback")
    }

    func testQueuePausedLoadedSelectionRemovalDoesNotStartSurvivor() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                               "-uiTestQueueDetailsDisabled"]
        app.launch()
        let firstTitle = "#166 – If You Used a Passkey"
        let siblingTitle = "#165 – No Excuses Left"
        let survivorTitle = "Welcome to Our Perspective"
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", firstTitle)).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        first.tap() // Ordinary touch opens Queue episode details.
        XCTAssertTrue(app.descendants(matching: .any)["episode.detail"].waitForExistence(timeout: 5))
        app.buttons["episode.detail.play"].tap()
        let close = app.buttons["Close player"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        let transport = app.buttons["player.playPause"].firstMatch
        XCTAssertEqual(transport.label, "Pause")
        transport.tap()
        XCTAssertEqual(transport.label, "Play")
        close.tap()
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }

        app.buttons["Select episodes"].tap()
        app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@ AND NOT label BEGINSWITH %@", firstTitle, "Mini player, "
        )).firstMatch.tap()
        app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@ AND NOT label BEGINSWITH %@", siblingTitle, "Mini player, "
        )).firstMatch.tap()
        app.buttons["Remove 2 episodes from Queue"].tap()

        XCTAssertFalse(first.exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", siblingTitle
        )).firstMatch.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", survivorTitle
        )).firstMatch.exists)
        let miniPlayer = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Mini player, "
        )).firstMatch
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 5))
        XCTAssertTrue(miniPlayer.label.contains(survivorTitle),
                      "Continue After may load the survivor but must not start audio")
        miniPlayer.tap()
        XCTAssertEqual(app.buttons["player.playPause"].firstMatch.label, "Play",
                       "Removing a paused loaded Queue row must stay silent")
    }

    func testQueueSelectionMarkPlayedHonorsQueueRetention() {
        for keep in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
                + (keep ? ["-uiTestQueueSelectionKeepFinished"] : [])
            app.launch()
            let title = "#166 – If You Used a Passkey"
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            app.buttons["Select episodes"].tap()
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch.tap()
            app.buttons["Mark 1 episode as played"].tap()
            XCTAssertTrue(app.buttons["Mark as played"].waitForExistence(timeout: 5))
            app.buttons["Mark as played"].tap()
            if keep {
                XCTAssertTrue(row.waitForExistence(timeout: 5))
                XCTAssertTrue(row.label.contains("Played"))
            } else {
                XCTAssertFalse(row.waitForExistence(timeout: 3))
            }
            XCTAssertFalse(app.buttons["Close player"].exists)
            app.terminate()
        }
    }

    func testQueueVoiceOverSelectionActivatesCheckboxWithoutPlayback() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()
        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        let select = app.buttons["Select episodes"].firstMatch
        XCTAssertTrue(select.waitForExistence(timeout: 15))
        select.tap()
        if !app.buttons["Done"].firstMatch.waitForExistence(timeout: 2) { select.doubleTap() }
        let row = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", "#166 – If You Used a Passkey"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        if !row.isSelected { row.doubleTap() }
        XCTAssertTrue(row.isSelected)
        XCTAssertTrue(app.buttons["Remove 1 episode from Queue"].exists)
        XCTAssertFalse(app.buttons["Close player"].exists)
    }

    func testQueueReorderIsSeparateFromSelectionAndDoesNotStartPlayback() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()
        XCTAssertTrue(app.buttons["Select episodes"].waitForExistence(timeout: 15))
        app.buttons["Queue options"].tap()
        app.buttons["Reorder Queue"].tap()
        XCTAssertTrue(app.buttons["Done reordering"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Remove from Queue"].exists)
        app.buttons["Done reordering"].tap()
        XCTAssertTrue(app.buttons["Select episodes"].exists)
        XCTAssertFalse(app.buttons["Close player"].exists)
    }

    func testQueueDetailsStillOpenByTouchWhenRotorDetailsIsDisabled() {
        if #available(iOS 27.0, *) { try? XCUIDevice.shared.voiceOverService.disable() }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                               "-uiTestQueueDetailsDisabled"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["queue.row.play"].waitForExistence(timeout: 5),
                      "This is the ordinary-touch path with VoiceOver off")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["episode.detail"].waitForExistence(timeout: 5),
                      "Disabling the configurable rotor item must not remove ordinary details navigation")
        XCTAssertFalse(app.buttons["Close player"].exists)
    }

    func testQueueDisabledDetailsHasSeparateVoiceOverRoute() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                               "-uiTestQueueDetailsDisabled"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        let details = app.buttons["queue.row.details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5),
                      "Disabling the rotor action must leave an independently focusable details route")
        XCTAssertTrue(details.label.contains("#166 – If You Used a Passkey"))
        details.tap()
        if !app.descendants(matching: .any)["episode.detail"].exists { details.doubleTap() }
        XCTAssertTrue(app.descendants(matching: .any)["episode.detail"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Close player"].exists)
    }

    func testQueueDisabledDetailsKeepsVoiceOverFirstPlayNow() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                               "-uiTestQueueDetailsDisabled"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        row.tap()
        if !app.buttons["Close player"].exists { row.doubleTap() }
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5),
                      "A separate details control must not replace the configured first action")
    }

    func testQueueSeparateVoiceOverDetailsIsAbsentDuringSelectionAndReorder() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver UI automation requires iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                               "-uiTestQueueDetailsDisabled"]
        app.launch()
        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        let details = app.buttons["queue.row.details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 15))
        let select = app.buttons["Select episodes"].firstMatch
        select.tap()
        if !app.buttons["Done"].exists { select.doubleTap() }
        XCTAssertFalse(details.exists, "Selection rows must only toggle selection")
        let done = app.buttons["Done"].firstMatch
        done.tap()
        if !details.exists && done.exists { done.doubleTap() }
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        let options = app.buttons["Queue options"].firstMatch
        options.tap()
        if !app.buttons["Reorder Queue"].exists { options.doubleTap() }
        let reorder = app.buttons["Reorder Queue"].firstMatch
        XCTAssertTrue(reorder.waitForExistence(timeout: 5))
        reorder.tap()
        if !app.buttons["Done reordering"].exists { reorder.doubleTap() }
        XCTAssertFalse(details.exists, "The separate Details stop must not appear in reorder mode")
        let doneReordering = app.buttons["Done reordering"].firstMatch
        doneReordering.tap()
        if !details.exists && doneReordering.exists { doneReordering.doubleTap() }
        XCTAssertTrue(details.waitForExistence(timeout: 5))
    }

    func testQueueSelectionDuringHeldLargeLibraryRefreshKeepsSurvivorsAndSettles() {
        // The held feed makes refresh and Queue cleanup overlap without a
        // network request or the listener's library. Compare idle and two
        // separate overlapping trials; timings are diagnostic, not a thermal
        // assertion about physical hardware.
        for trial in 0..<3 {
            let app = XCUIApplication()
            app.launchArguments = [
                "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"
            ]
            app.launch()
            if trial > 0 {
                let refresh = app.buttons["Refresh library"].firstMatch
                XCTAssertTrue(refresh.waitForExistence(timeout: 20))
                refresh.tap()
                XCTAssertTrue(app.buttons["Refreshing library"].waitForExistence(timeout: 5))
            }
            app.tabBars.buttons["Queue"].tap()
            let first = app.buttons.matching(NSPredicate(
                format: "label CONTAINS %@", "#166 – If You Used a Passkey"
            )).firstMatch
            let second = app.buttons.matching(NSPredicate(
                format: "label CONTAINS %@", "#165 – No Excuses Left"
            )).firstMatch
            let survivor = app.buttons.matching(NSPredicate(
                format: "label CONTAINS %@", "Welcome to Our Perspective"
            )).firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 20))
            let started = Date()
            app.buttons["Select episodes"].tap()
            app.buttons.matching(NSPredicate(
                format: "label CONTAINS %@", "#166 – If You Used a Passkey"
            )).firstMatch.tap()
            app.buttons["Remove 1 episode from Queue"].tap()
            XCTAssertFalse(first.waitForExistence(timeout: 2))
            XCTAssertTrue(second.exists)
            app.buttons["Select episodes"].tap()
            app.buttons.matching(NSPredicate(
                format: "label CONTAINS %@", "#165 – No Excuses Left"
            )).firstMatch.tap()
            app.buttons["Mark 1 episode as played"].tap()
            app.buttons["Mark as played"].tap()
            XCTAssertFalse(second.waitForExistence(timeout: 2))
            XCTAssertTrue(survivor.exists)
            XCTAssertFalse(app.buttons["Close player"].exists)
            print("QUEUE_REFRESH_DIAGNOSTIC trial=\(trial) removeAndMarkSeconds=\(Date().timeIntervalSince(started))")
            if trial > 0 {
                app.tabBars.buttons["Library"].tap()
                XCTAssertTrue(app.buttons["Refresh library"].waitForExistence(timeout: 45),
                              "Held refresh must settle after Queue cleanup")
                app.tabBars.buttons["Queue"].tap()
                XCTAssertTrue(survivor.exists)
                XCTAssertFalse(first.exists, "Refresh must not resurrect a removed Queue row")
                XCTAssertFalse(second.exists, "Refresh must not requeue an episode marked played")
            }
            app.terminate()
        }
    }

    func testQueueVoiceOverHasOneStopPerEpisode() throws {
        guard #available(iOS 27.0, *) else {
            throw XCTSkip("VoiceOver UI automation requires iOS 27")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch.waitForExistence(timeout: 15))

        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }

        // Drive real VoiceOver focus rather than inferring its order from the
        // XCTest element tree, which includes touch-only visual controls.
        var speech: [String] = []
        for _ in 0..<40 {
            let utterance = try voiceOver.moveForward().utterance
            speech.append(utterance)
            if utterance.contains("#165 – No Excuses Left") { break }
        }

        let firstIndex = try XCTUnwrap(speech.firstIndex(where: { $0.contains("#166 – If You Used a Passkey") }),
                                       "Queue's first episode was not reached: \(speech)")
        let secondIndex = try XCTUnwrap(speech.firstIndex(where: { $0.contains("#165 – No Excuses Left") }),
                                        "Queue's second episode was not reached: \(speech)")
        XCTAssertEqual(secondIndex, firstIndex + 1,
                       "Each Queue episode should be one VoiceOver stop: \(speech)")
    }

    func testSharedEpisodeRowVoiceOverHasOneStopPerEpisode() throws {
        guard #available(iOS 27.0, *) else {
            throw XCTSkip("VoiceOver UI automation requires iOS 27")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#170 – Turn the Right Knob"
        )).firstMatch.waitForExistence(timeout: 15), app.debugDescription)

        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }

        var speech: [String] = []
        for _ in 0..<40 {
            let utterance = try voiceOver.moveForward().utterance
            speech.append(utterance)
            if utterance.contains("#169 – Apple's Price Hikes") { break }
        }

        let firstIndex = try XCTUnwrap(speech.firstIndex(where: { $0.contains("#170 – Turn the Right Knob") }),
                                       "The first show episode was not reached: \(speech)")
        let secondIndex = try XCTUnwrap(speech.firstIndex(where: { $0.contains("#169 – Apple's Price Hikes") }),
                                        "The second show episode was not reached: \(speech)")
        XCTAssertEqual(secondIndex, firstIndex + 1,
                       "Each shared episode row should be one VoiceOver stop: \(speech)")
    }

    func testLibraryEpisodeRowsExposeInboxAndQueuePlacementInOneLabel() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()

        let inbox = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "In Inbox, #169 – Apple's Price Hikes"
        )).firstMatch
        // The explicit show playback action adds a row above the lazy episode
        // list. Bring the episode into view before checking its spoken label.
        for _ in 0..<4 where !inbox.exists {
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(inbox.waitForExistence(timeout: 15), app.debugDescription)
        let queued = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Queued, #166 – If You Used a Passkey"
        )).firstMatch
        // The List is lazy; #166 starts below the visible #169 row.
        for _ in 0..<4 where !queued.exists {
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(queued.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(queued.label.contains("In Inbox"), "Queue placement should win over Inbox")
    }

    func testLibrarySearchEpisodeResultsExposePlacementInOneRow() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()

        let searchButton = app.buttons["Search your library"]
        XCTAssertTrue(searchButton.waitForExistence(timeout: 15), app.debugDescription)
        searchButton.tap()
        let field = app.searchFields["Search your library"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        field.tap()
        field.typeText("Price Hikes")
        let inbox = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "In Inbox, #169 – Apple's Price Hikes"
        )).firstMatch
        XCTAssertTrue(inbox.waitForExistence(timeout: 15), app.debugDescription)

        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Price Hikes".count) + "Passkey")
        let queued = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Queued, #166 – If You Used a Passkey"
        )).firstMatch
        XCTAssertTrue(queued.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertFalse(queued.label.contains("In Inbox"), "The Queue takes priority in Search")
    }

    func testQuickActionsSettingsNameReversibleEpisodeActions() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()
        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 15), app.debugDescription)
        settingsTab.tap()
        let quickActions = app.buttons["Quick Actions"]
        for _ in 0..<5 where !quickActions.isHittable { app.swipeUp() }
        XCTAssertTrue(quickActions.waitForExistence(timeout: 5), app.debugDescription)
        quickActions.tap()
        let download = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@", "Download / Remove Download, enabled"
        ))
        XCTAssertTrue(download.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        let played = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@", "Mark as Played / Unplayed, enabled"
        ))
        for _ in 0..<8 where !played.firstMatch.exists { app.swipeUp() }
        XCTAssertTrue(played.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
    }

    func testInboxVoiceOverHasOneStopPerEpisode() throws {
        guard #available(iOS 27.0, *) else {
            throw XCTSkip("VoiceOver UI automation requires iOS 27")
        }
        let app = XCUIApplication()
        // Seed while Queue is active, then enter Inbox after launch services
        // finish. An Inbox-first screenshot launch can query before the DEBUG
        // fixture is seeded and display a stale empty snapshot.
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch.waitForExistence(timeout: 15))
        app.buttons["Inbox"].firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#169 – Apple's Price Hikes"
        )).firstMatch.waitForExistence(timeout: 15), app.debugDescription)

        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }

        var speech: [String] = []
        for _ in 0..<40 {
            let utterance = try voiceOver.moveForward().utterance
            speech.append(utterance)
            if utterance.contains("#167 – We're Going to Atlanta") { break }
        }

        let firstIndex = try XCTUnwrap(speech.firstIndex(where: { $0.contains("#169 – Apple's Price Hikes") }),
                                       "Inbox's first episode was not reached: \(speech)")
        let secondIndex = try XCTUnwrap(speech.firstIndex(where: { $0.contains("#167 – We're Going to Atlanta") }),
                                        "Inbox's second episode was not reached: \(speech)")
        XCTAssertEqual(secondIndex, firstIndex + 1,
                       "Each Inbox episode should be one VoiceOver stop: \(speech)")
    }

    func testInboxBatchCountDropsWhenSelectedEpisodeLeavesInbox() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                               "-inboxSelectionRefreshTest"]
        app.launch()
        app.buttons["Inbox"].firstMatch.tap()

        let title = "#169 – Apple's Price Hikes"
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["Select"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 5))
        row.tap()

        let staleAction = app.buttons["Mark 1 episode as played"].firstMatch
        XCTAssertTrue(staleAction.waitForExistence(timeout: 5))
        app.buttons["Simulate Inbox update"].firstMatch.tap()
        XCTAssertFalse(row.waitForExistence(timeout: 3), "The selected episode left the Inbox")
        XCTAssertFalse(staleAction.exists,
                       "The batch bar must not claim a removed episode remains actionable")
        let noSelection = app.buttons["Mark as played"].firstMatch
        XCTAssertTrue(noSelection.waitForExistence(timeout: 5))
        XCTAssertFalse(noSelection.isEnabled, "An empty Inbox selection must not offer a no-op action")
    }

    func testInboxBatchDoesNotMarkEpisodePlayedAfterPodcastLeavesScope() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                               "-inboxSelectionScopeTest"]
        app.launch()
        app.buttons["Inbox"].firstMatch.tap()

        let title = "#169 – Apple's Price Hikes"
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["Select"].firstMatch.tap()
        row.tap()
        XCTAssertTrue(app.buttons["Mark 1 episode as played"].firstMatch.waitForExistence(timeout: 5))

        app.buttons["Simulate podcast Inbox exclusion"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Scope test played: no"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Mark 1 episode as played"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Scope test played: no"].firstMatch.waitForExistence(timeout: 5),
                      "An episode excluded from Inbox before activation must not be marked Played")
    }

    func testInboxBatchDoesNotMarkEpisodePlayedAfterFolderMembershipLeavesScope() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                               "-inboxSelectionFolderScopeTest"]
        app.launch()
        app.buttons["Inbox"].firstMatch.tap()

        let title = "#169 – Apple's Price Hikes"
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), app.debugDescription)
        app.buttons["Select"].firstMatch.tap()
        row.tap()
        XCTAssertTrue(app.buttons["Mark 1 episode as played"].firstMatch.waitForExistence(timeout: 5))

        app.buttons["Simulate folder membership removal"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Scope test played: no"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Mark 1 episode as played"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Scope test played: no"].firstMatch.waitForExistence(timeout: 5),
                      "A podcast removed from the selected folder before activation must not be marked Played")
    }

    func testIPadInboxVoiceOverSelectionAndMarkPlayed() throws {
        guard #available(iOS 27.0, *) else {
            throw XCTSkip("VoiceOver UI automation requires iOS 27")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "#166 – If You Used a Passkey"
        )).firstMatch.waitForExistence(timeout: 15))
        app.buttons["Inbox"].firstMatch.tap()

        let episodeTitle = "#169 – Apple's Price Hikes"
        let normalRow = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", episodeTitle
        )).firstMatch
        XCTAssertTrue(normalRow.waitForExistence(timeout: 15), app.debugDescription)

        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }

        let select = app.buttons["Select"].firstMatch
        XCTAssertTrue(select.waitForExistence(timeout: 5), app.debugDescription)
        select.tap()
        let done = app.buttons["Done"].firstMatch
        if !done.waitForExistence(timeout: 2) {
            // With VoiceOver active, a synthesized single tap may only focus.
            // Its double tap then activates the focused toolbar control.
            select.doubleTap()
        }
        XCTAssertTrue(done.waitForExistence(timeout: 5),
                      "VoiceOver activation must enter selection mode")

        let row = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", episodeTitle
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(row.isSelected, "Entering selection must not select an episode")
        let markPlayed = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Mark 1 episode as played"
        )).firstMatch
        row.tap()
        if !markPlayed.waitForExistence(timeout: 2) {
            row.doubleTap()
        }
        XCTAssertTrue(markPlayed.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.isSelected, "The row must expose its selected trait to VoiceOver")
        markPlayed.tap()
        if row.waitForExistence(timeout: 2) {
            // With VoiceOver active, a synthesized tap may only move focus to
            // the action. Activate that same control before judging the result.
            markPlayed.doubleTap()
        }
        XCTAssertFalse(row.waitForExistence(timeout: 3), "Played episode should leave Inbox")
    }

    func testCatalogDownloadFromDetail() throws { try checkCatalogDownload(library: false) }
    func testCatalogDownloadFromLibrary() throws { try checkCatalogDownload(library: true) }

    private func checkCatalogDownload(library: Bool) throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", library ? "library" : "episodeList", "-catalogDownloadInventoryTest"]
        app.launch()
        if library {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Technically Working")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            row.press(forDuration: 1)
        }
        let action = app.buttons["Download all episodes"].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 15))
        action.tap()
        let summary = "Available offline 5. Queued or downloading 0. Waiting for Wi-Fi 0."
        let counts = app.staticTexts[summary].firstMatch
        XCTAssertTrue(counts.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["1 episode to download"].exists)
        if #available(iOS 27, *), !library {
            let vo = XCUIDevice.shared.voiceOverService
            try vo.enable()
            defer { try? vo.disable() }
            counts.tap()
            let deadline = Date().addingTimeInterval(8)
            while Date() < deadline && (try? vo.currentSpeech().utterance.contains("Waiting for Wi-Fi")) != true {
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            }
            XCTAssertTrue(try vo.currentSpeech().utterance.contains("Available offline 5"))
        }
        let keep = app.switches["Keep this batch until I remove it"].firstMatch
        keep.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(keep.value as? String, "1")
        let button = app.buttons["catalog.confirmDownloads"].firstMatch
        app.swipeUp()
        XCTAssertTrue(button.isHittable)
        button.tap()
        let start = app.buttons["Start downloads"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "new and existing downloads")).firstMatch.exists)
        if app.buttons["Cancel"].firstMatch.exists {
            app.buttons["Cancel"].firstMatch.tap()
        } else {
            app.otherElements["PopoverDismissRegion"].firstMatch
                .coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.1)).tap()
        }
        XCTAssertTrue(start.waitForNonExistence(timeout: 5))
        XCTAssertTrue(counts.waitForExistence(timeout: 5))
    }

    func testSpeedFromPodcastSettings() { changePodcastSpeed(entry: "episodeList") }
    func testSpeedFromLibraryQuickAction() { changePodcastSpeed(entry: "quick") }
    func testSpeedFromFolderPodcastSettings() { changePodcastSpeed(entry: "folder") }

    private func changePodcastSpeed(entry: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen",
                               entry == "episodeList" ? "episodeList" : "library"]
        if entry == "folder" { app.launchArguments.append("-folderRunTest") }
        app.launch()
        if entry == "folder" {
            let folders = app.buttons["Folders"].firstMatch
            XCTAssertTrue(folders.waitForExistence(timeout: 15))
            folders.tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Folder path: Backlog test")).firstMatch.tap()
            app.buttons["Folder test show"].firstMatch.tap()
        }
        if entry == "quick" {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Technically Working")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            row.press(forDuration: 1)
            app.buttons["Edit per-podcast speed"].firstMatch.tap()
        } else {
            let settings = app.buttons["Podcast settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 15))
            settings.tap()
        }
        let speed = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Playback speed")).firstMatch
        for _ in 0..<8 where !speed.isHittable { app.swipeUp() }
        XCTAssertTrue(speed.isHittable)
        speed.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.65)).tap()
        app.buttons["1.5×"].firstMatch.tap()
        XCTAssertEqual(speed.value as? String, "1.5 times speed")
    }

    func testPodcastDownloadOverrideShowsEffectivePolicy() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()
        let settings = app.buttons["Podcast settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let policy = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "New episode downloads,"
        )).firstMatch
        XCTAssertTrue(policy.waitForExistence(timeout: 5))
        XCTAssertTrue(policy.isHittable)
        XCTAssertTrue((policy.value as? String)?.contains("Use global setting") == true)
        for option in ["Stream on demand", "Automatically download new episodes"] {
            policy.tap()
            app.buttons[option].firstMatch.tap()
            XCTAssertEqual(policy.value as? String, option)
            XCTAssertTrue(app.staticTexts["Effective setting: " + option].exists)
        }
    }

    func testSearchFollowOff() { followFixture(browse: false, preview: false, ask: false) }
    func testSearchPreviewFollowOn() { followFixture(browse: false, preview: true, ask: true) }
    func testBrowseFollowOn() { followFixture(browse: true, preview: false, ask: true) }
    func testBrowsePreviewFollowOff() { followFixture(browse: true, preview: true, ask: false) }

    func testSearchPreviewVoiceOverFollowWithoutFolders() throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator speech") }
        followFixture(browse: false, preview: true, ask: true, hasFolders: false)
    }

    private func followFixture(browse: Bool, preview: Bool, ask: Bool, hasFolders: Bool = true) {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library",
                               "-previewPagingTest"]
        if hasFolders { app.launchArguments.append("-inboxSelectionFolderScopeTest") }
        app.launch()
        let tabs = app.tabBars
        XCTAssertTrue(tabs.buttons["Settings"].waitForExistence(timeout: 20))
        if ask {
            tabs.buttons["Settings"].tap()
            let toggle = app.switches["Ask where to file newly followed podcasts"].firstMatch
            for _ in 0..<6 where !toggle.isHittable { app.swipeUp() }
            XCTAssertEqual(toggle.value as? String, "0")
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            XCTAssertEqual(toggle.value as? String, "1")
            tabs.buttons["Library"].tap()
        }
        app.buttons["Discover podcasts"].firstMatch.tap()
        if browse {
            app.buttons["Browse categories"].firstMatch.tap()
            app.buttons["Fiction"].firstMatch.tap()
            app.buttons["Top Fiction shows"].firstMatch.tap()
        } else {
            let field = app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 8))
            field.tap()
            field.typeText("Preview paging")
        }
        let row = app.buttons[browse ? "Fixture show 0" : "Preview paging show"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        if preview {
            row.tap()
            let follow = app.buttons["Follow"].firstMatch
            XCTAssertTrue(follow.waitForExistence(timeout: 6))
            if #available(iOS 27, *), !hasFolders {
                let vo = XCUIDevice.shared.voiceOverService
                XCTAssertNoThrow(try vo.enable())
                defer { try? vo.disable() }
                follow.tap()
                if !app.buttons["Unfollow"].firstMatch.waitForExistence(timeout: 2) {
                    follow.doubleTap()
                }
                XCTAssertTrue(app.buttons["Unfollow"].firstMatch.waitForExistence(timeout: 8))
                print("FOLLOW SPEECH", (try? vo.currentSpeech().utterance) ?? "")
            } else {
                follow.tap()
            }
        } else {
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        let picker = app.navigationBars["Add to another folder"]
        if ask && hasFolders {
            XCTAssertTrue(picker.waitForExistence(timeout: 8))
            app.buttons[preview ? "Cancel" : "Scope test folder, folder"].firstMatch.tap()
            XCTAssertTrue(picker.waitForNonExistence(timeout: 5))
        } else {
            XCTAssertFalse(picker.waitForExistence(timeout: 3))
        }
        if preview {
            XCTAssertTrue(app.buttons["Unfollow"].firstMatch.waitForExistence(timeout: 5))
        } else {
            XCTAssertTrue((row.value as? String)?.contains("Following") == true)
        }
        XCTAssertFalse(app.buttons["player.playPause"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mini player")).firstMatch.exists)
    }

    func testManageFoldersCreatesUnderSelectedBranch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList", "-nestedPickerTest"]
        app.launch()
        let settings = app.buttons["Podcast settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let manage = app.buttons["Manage folders…"].firstMatch
        for _ in 0..<12 where !manage.isHittable { app.swipeUp() }
        manage.tap()
        let parent = app.buttons["Technology › Accessibility"].firstMatch
        let alternate = app.buttons["Work › Accessibility"].firstMatch
        XCTAssertTrue(parent.waitForExistence(timeout: 5))
        XCTAssertTrue(parent.isSelected)
        XCTAssertFalse(alternate.isSelected)
        app.buttons["New folder…"].firstMatch.tap()
        let field = app.textFields["Folder name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Not saved")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(parent.isSelected)
        XCTAssertFalse(alternate.isSelected)
        XCTAssertFalse(app.buttons["Technology › Accessibility › Not saved"].exists)
        app.buttons["New folder…"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Screen Readers")
        let path = "Technology, Accessibility, Screen Readers"
        XCTAssertTrue(app.staticTexts["Create at: " + path].waitForExistence(timeout: 5))
        app.buttons["Create and Add"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Create at " + path + "?"].waitForExistence(timeout: 5))
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@", "Create and Add"))
            .allElementsBoundByIndex.first(where: { $0.isHittable })
        try XCTUnwrap(confirm).tap()
        let child = app.buttons["Technology › Accessibility › Screen Readers"].firstMatch
        XCTAssertTrue(child.waitForExistence(timeout: 5))
        XCTAssertTrue(child.isSelected)
        XCTAssertTrue(parent.isSelected)
        XCTAssertFalse(alternate.isSelected)
        XCTAssertFalse(app.buttons["Work › Accessibility › Screen Readers"].exists)
        if #available(iOS 27.0, *) {
            let voiceOver = XCUIDevice.shared.voiceOverService
            try voiceOver.enable()
            defer { try? voiceOver.disable() }
            let deadline = Date().addingTimeInterval(10)
            while (try? voiceOver.currentSpeech().utterance.isEmpty) != false && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            }
            var spoken = [String]()
            for _ in 0..<10 {
                let words = try voiceOver.moveForward().utterance
                spoken.append(words)
                if words.contains("Screen Readers") { break }
            }
            XCTAssertTrue(spoken.contains {
                $0.contains("Technology") && $0.contains("Accessibility") && $0.contains("Screen Readers")
            }, spoken.description)
            print("NESTED PICKER", spoken)
        }
    }

    func testFolderMembershipPickerKeepsSelectionCurrent() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()
        let settings = app.buttons["Podcast settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let manage = app.buttons["Manage folders…"].firstMatch
        for _ in 0..<12 where !manage.isHittable { app.swipeUp() }
        XCTAssertTrue(manage.isHittable, app.debugDescription)
        manage.tap()
        let create = app.buttons["New folder…"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        let field = app.textFields["Folder name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        field.tap()
        field.typeText("Picker performance test")
        XCTAssertTrue(app.staticTexts["Create at: Picker performance test"]
            .waitForExistence(timeout: 5), app.debugDescription)
        let createAndAdd = app.buttons["Create and Add"].firstMatch
        XCTAssertTrue(createAndAdd.waitForExistence(timeout: 5), app.debugDescription)
        createAndAdd.tap()
        XCTAssertTrue(app.staticTexts["Create at Picker performance test?"]
            .waitForExistence(timeout: 5), app.debugDescription)
        let confirm = app.buttons.matching(NSPredicate(
            format: "label == %@", "Create and Add"
        )).allElementsBoundByIndex.first(where: { $0.isHittable })
        XCTAssertNotNil(confirm, app.debugDescription)
        confirm?.tap()
        let folder = app.buttons["Picker performance test"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        XCTAssertTrue(folder.isSelected)
        folder.tap()
        expectation(for: NSPredicate(format: "selected == false"), evaluatedWith: folder)
        waitForExpectations(timeout: 5)
        folder.tap()
        expectation(for: NSPredicate(format: "selected == true"), evaluatedWith: folder)
        waitForExpectations(timeout: 5)
    }

    func testEpisodeSortIsIndependentForEachPodcast() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()
        func openPodcast(_ title: String) {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), app.debugDescription)
            row.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
        }
        openPodcast("Technically Working")
        let oldest = app.buttons["Sort oldest to newest"]
        let newest = app.buttons["Sort newest to oldest"]
        XCTAssertTrue(oldest.waitForExistence(timeout: 5))
        oldest.tap()
        XCTAssertTrue(newest.waitForExistence(timeout: 5))
        app.navigationBars.buttons["Library"].tap()
        openPodcast("Our Perspective")
        XCTAssertTrue(oldest.waitForExistence(timeout: 5), "Another podcast must retain newest-first")
        app.navigationBars.buttons["Library"].tap()
        openPodcast("Technically Working")
        XCTAssertTrue(newest.waitForExistence(timeout: 5), "Returning must restore this podcast's oldest-first choice")
    }

    func testShowPlayInThisOrderIsSeparateFromSorting() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()
        let playOrder = app.buttons["show.playInThisOrder"]
        XCTAssertTrue(playOrder.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(playOrder.label.contains("Play in this order"))
        let oldest = app.buttons["Sort oldest to newest"]
        XCTAssertTrue(oldest.exists)
        oldest.tap()
        XCTAssertTrue(app.buttons["Sort newest to oldest"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Mini player, "
        )).firstMatch.exists, "Sorting alone must not start playback")
        XCTAssertTrue(playOrder.exists, "The explicit action remains available after sorting")
        let filter = app.segmentedControls["Filter episodes"]
        XCTAssertTrue(filter.exists)
        filter.buttons["All"].tap()
        XCTAssertTrue(playOrder.exists, "The action also supports the full All list")
        playOrder.tap()
        let miniPlayer = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Mini player, "
        )).firstMatch
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10), app.debugDescription)
    }

    func testLeavingShowCancelsPendingPlayInThisOrder() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "episodeList", "-heldShowOrderUITest"
        ]
        app.launch()
        let playOrder = app.buttons["show.playInThisOrder"]
        XCTAssertTrue(playOrder.waitForExistence(timeout: 15), app.debugDescription)
        playOrder.tap()
        let back = app.navigationBars.buttons["Library"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        // The controlled membership read would finish after the navigation.
        // No show run may start once this screen has left the navigation stack.
        let miniPlayer = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Mini player, "
        )).firstMatch
        XCTAssertFalse(miniPlayer.waitForExistence(timeout: 4), app.debugDescription)
    }

    func testKeepFinishedQueuePreference() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Settings"].tap()
        let playback = app.buttons["Playback"]
        XCTAssertTrue(playback.waitForExistence(timeout: 5))
        playback.tap()
        let toggle = app.switches["Keep finished episodes in Queue"].firstMatch
        for _ in 0..<6 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(
            format: "label CONTAINS %@", "On: a queued episode stays in Queue"
        )).firstMatch.exists)
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "0")
    }

    func testMarkAllPlayedFromPodcastRemovesQueuedEpisodesWhenRetentionIsOff() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()
        let action = app.buttons["Mark all as played"].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 15), app.debugDescription)
        action.tap()
        let confirm = app.buttons["Mark All as Played"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        confirm.tap()

        let queueTab = app.tabBars.buttons["Queue"].firstMatch
        XCTAssertTrue(queueTab.waitForExistence(timeout: 5), app.debugDescription)
        queueTab.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", "Welcome to Our Perspective"
        )).firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", "#166 – If You Used a Passkey"
        )).firstMatch.exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", "#165 – No Excuses Left"
        )).firstMatch.exists)
    }

    func testPlaybackChapterHelpNamesArtworkAndActions() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let playback = app.buttons["Playback"]
        XCTAssertTrue(playback.waitForExistence(timeout: 5))
        playback.tap()
        let help = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "focus Episode artwork in Now Playing"
        )).firstMatch
        for _ in 0..<5 where !help.isHittable { app.swipeUp() }
        XCTAssertTrue(help.isHittable)
        XCTAssertTrue(help.label.contains("VoiceOver Actions rotor"))
        XCTAssertTrue(help.label.contains("Previous chapter or Next chapter"))
    }

    func testPlaybackPositionAdjustmentSetting() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Settings"].tap()
        let playback = app.buttons["Playback"]
        XCTAssertTrue(playback.waitForExistence(timeout: 5))
        playback.tap()

        let adjustment = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Playback position adjustment")
        ).firstMatch
        func revealAdjustment() {
            for _ in 0..<6 where !adjustment.isHittable { app.swipeUp() }
            XCTAssertTrue(adjustment.isHittable, app.debugDescription)
        }
        revealAdjustment()
        XCTAssertEqual(adjustment.value as? String, "Automatic")
        // The VoiceOver representation spans the full row, but the native menu
        // hit region varies by OS. Try its leading edge, then its trailing edge.
        adjustment.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.65)).tap()
        let fiveMinutes = app.buttons["5 minutes"].firstMatch
        if !fiveMinutes.waitForExistence(timeout: 2) {
            adjustment.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.65)).tap()
        }
        XCTAssertTrue(fiveMinutes.waitForExistence(timeout: 5), app.debugDescription)
        fiveMinutes.tap()
        XCTAssertEqual(adjustment.value as? String, "5 minutes")

        app.navigationBars.buttons["Settings"].tap()
        XCTAssertTrue(playback.waitForExistence(timeout: 5))
        playback.tap()
        revealAdjustment()
        XCTAssertEqual(adjustment.value as? String, "5 minutes")
    }

    func testHomeScreenBadgeOptInAndOptOut() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Settings"].tap()
        let appearance = app.buttons["Appearance"]
        for _ in 0..<4 where !appearance.isHittable { app.swipeUp() }
        XCTAssertTrue(appearance.waitForExistence(timeout: 5), app.debugDescription)
        appearance.tap()
        let toggle = app.switches["Badge downloaded unplayed episodes"].firstMatch
        for _ in 0..<6 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(toggle.value as? String, "0")
        // The native switch AX frame includes the two-line label; tap its trailing control.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        expectation(for: NSPredicate(format: "value == %@", "1"), evaluatedWith: toggle)
        waitForExpectations(timeout: 10)
        // The native switch AX frame includes the two-line label; tap its trailing control.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "0")
    }

    func testLibraryCaughtUpFilterAndDeferredTabReentry() {
        let app = XCUIApplication()
        // The existing folder-run fixture supplies a followed podcast with no
        // episodes, alongside the ordinary fixtures with unheard episodes.
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-folderRunTest"]
        app.launch()
        let options = app.buttons["Library options"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 15))
        let caughtUp = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Folder test show, 0 unplayed episodes"
        )).firstMatch
        XCTAssertTrue(caughtUp.waitForExistence(timeout: 10), app.debugDescription)
        options.tap()
        let toggle = app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@", "Hide caught-up podcasts"
        )).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
        toggle.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: caughtUp)
        waitForExpectations(timeout: 5)
        app.tabBars.buttons["Queue"].tap()
        XCTAssertTrue(app.navigationBars["Queue"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Downloads"].tap()
        XCTAssertTrue(app.navigationBars["Downloads"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        XCTAssertFalse(caughtUp.exists)
        options.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        XCTAssertTrue(caughtUp.waitForExistence(timeout: 5), app.debugDescription)
    }

    func testFeedFailureOpensPodcastAndRetryRecoversWithoutNewEpisodes() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "feedRefresh"]
        app.launch()
        let retry = app.buttons["Retry feed check for Feed retry test"]
        func reveal(_ element: XCUIElement) {
            for _ in 0..<12 where !element.isHittable { app.swipeUp() }
            XCTAssertTrue(element.isHittable, app.debugDescription)
        }
        XCTAssertTrue(app.navigationBars["Feed Refresh"].waitForExistence(timeout: 15))
        reveal(retry)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Feed retry test. Refresh failed.")).firstMatch
        XCTAssertTrue(row.isHittable, app.debugDescription)
        row.tap()
        XCTAssertTrue(app.navigationBars["Feed retry test"].waitForExistence(timeout: 5), app.debugDescription)
        app.navigationBars.buttons["Feed Refresh"].tap()
        reveal(retry)
        retry.tap()
        let status = app.staticTexts["feedRetryStatus"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "503"), evaluatedWith: status)
        waitForExpectations(timeout: 15)
        reveal(retry)
        XCTAssertTrue(retry.isEnabled)
        retry.tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Feed check succeeded. No new episodes found."), evaluatedWith: status)
        waitForExpectations(timeout: 15)
        XCTAssertFalse(retry.exists, app.debugDescription)
        XCTAssertFalse(row.exists)
    }

    func testSleepTimerInteractionAcrossSheets() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "nowPlaying"]
        app.launch()
        let more = app.buttons["More options"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        func reveal(_ element: XCUIElement) {
            let list = app.collectionViews.firstMatch
            for _ in 0..<12 {
                let top = app.navigationBars["More options"].frame.maxY + 8
                let bottom = app.buttons["Done"].frame.minY - 8
                if element.exists, element.isHittable, element.frame.minY >= top, element.frame.maxY <= bottom { return }
                let upwards = !element.exists || element.frame.maxY > bottom
                list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: upwards ? 0.75 : 0.35))
                    .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: upwards ? 0.35 : 0.75)))
            }
        }
        let reset = app.switches["Reset sleep timer on interaction"]
        reveal(reset)
        XCTAssertTrue(reset.isHittable)
        XCTAssertEqual(reset.value as? String, "0")
        reset.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(reset.value as? String, "1")
        let picker = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Sleep timer")).firstMatch
        reveal(picker)
        picker.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        app.buttons["5 minutes"].tap()
        let extend = app.buttons["Extend by 5 minutes"]
        reveal(extend)
        XCTAssertTrue(extend.isHittable)
        extend.tap()
        let remaining = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Sleep timer remaining")).firstMatch
        XCTAssertTrue((remaining.value as? String ?? "").contains("10 minutes"))
        app.buttons["Done"].tap()
        more.tap()
        reveal(remaining)
        XCTAssertTrue((remaining.value as? String ?? "").contains("5 minutes"))
        XCTAssertEqual(reset.value as? String, "1")
        let cancel = app.buttons["Cancel sleep timer"]
        reveal(cancel)
        cancel.tap()
        XCTAssertFalse(app.buttons["Cancel sleep timer"].exists)
    }

    func testNowPlayingSpeedShortcutAndReset() throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator VoiceOver") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "nowPlaying"]
        app.launch()
        let badge = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Playback speed")
        ).firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 15))
        let initial = try XCTUnwrap(badge.value as? String)
        badge.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let speed = app.buttons["1.5 times"].firstMatch
        XCTAssertTrue(speed.waitForExistence(timeout: 8))
        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        speed.tap()
        speed.doubleTap()
        XCTAssertTrue(speed.isSelected)
        try voiceOver.disable()
        app.buttons["Done"].tap()
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertTrue((badge.value as? String ?? "").contains("1.5"))
        XCTAssertTrue((badge.value as? String ?? "").contains("podcast override active"))
        badge.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let reset = app.buttons["Reset to global speed"].firstMatch
        for _ in 0..<4 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertEqual(badge.value as? String, initial)
    }

    func testCustomSpeedAndMiniPlayerLabel() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "nowPlaying"]
        app.launch()
        let speed = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Playback speed")).firstMatch
        XCTAssertTrue(speed.waitForExistence(timeout: 10))
        XCTAssertNotEqual(speed.elementType, .button, "Playback speed must remain an adjustable element for VoiceOver rate feedback")
        XCTAssertFalse((speed.value as? String ?? "").isEmpty, "The initial speed must have a spoken value before playback")
        speed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let input = app.textFields["Custom playback speed"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        for _ in 0..<4 where !input.isHittable { app.swipeUp() }
        input.tap()
        let existing = input.value as? String ?? ""
        input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count) + "0.98")
        let apply = app.buttons["Apply custom speed"]
        for _ in 0..<4 where !apply.isHittable { app.swipeUp() }
        apply.tap()
        // iOS 27 can dismiss the custom-speed sheet when Apply is pressed.
        // Earlier systems leave Done visible; both return to the same player.
        let done = app.buttons["Done"]
        if done.exists { done.tap() }
        XCTAssertTrue(speed.waitForExistence(timeout: 5))
        XCTAssertTrue((speed.value as? String ?? "").contains("0.98"))
        app.buttons["Close player"].tap()
        let miniPlayer = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mini player, ")).firstMatch
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(miniPlayer.label.count, "Mini player, ".count)
        miniPlayer.tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
    }

    func testFolderRunPreparesHistoryConfirmsLargeCountAndCanBeCancelled() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-folderRunTest"]
        app.launch()
        let folders = app.buttons["Folders"].firstMatch
        XCTAssertTrue(folders.waitForExistence(timeout: 10))
        folders.tap()
        let folder = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Folder path: Backlog test")).firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5), app.debugDescription)
        folder.tap()
        app.buttons["Folder listening actions"].tap()
        app.buttons["Play unplayed oldest first"].firstMatch.tap()
        let prepare = app.buttons["Check feeds and prepare"].firstMatch
        XCTAssertTrue(prepare.waitForExistence(timeout: 5))
        prepare.tap()
        let confirmation = app.staticTexts["Play 60 unplayed episodes from Backlog test, oldest first?"].firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 20))
        let deferPlayback = app.buttons["Not now"].firstMatch
        XCTAssertTrue(deferPlayback.waitForExistence(timeout: 5), app.debugDescription)
        deferPlayback.tap()
        let cancel = app.buttons["Cancel folder run"].firstMatch
        for _ in 0..<4 where !cancel.isHittable { app.swipeUp() }
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        for _ in 0..<4 { app.swipeDown() }
        let cancelled = app.descendants(matching: .any).matching(NSPredicate(format: "value == %@ OR label CONTAINS %@", "Cancelled", "Cancelled")).firstMatch
        XCTAssertTrue(cancelled.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Resume folder run"].exists)
    }

    func testFolderPodcastRowOpensItsEpisodeList() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-folderRunTest"]
        app.launch()
        let folders = app.buttons["Folders"].firstMatch
        XCTAssertTrue(folders.waitForExistence(timeout: 10))
        folders.tap()
        let folder = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Folder path: Backlog test"
        )).firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5), app.debugDescription)
        folder.tap()

        let podcast = app.buttons.matching(NSPredicate(
            format: "label == %@", "Folder test show"
        )).firstMatch
        XCTAssertTrue(podcast.waitForExistence(timeout: 5), app.debugDescription)
        podcast.tap()
        XCTAssertTrue(
            app.navigationBars["Folder test show"].waitForExistence(timeout: 5),
            "Activating a podcast inside a folder should open its episode list"
        )
        let back = app.navigationBars["Folder test show"].buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(podcast.waitForExistence(timeout: 5),
                      "Back should return to the same folder podcast row")
        let select = app.buttons["Select podcasts"].firstMatch
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        select.tap()
        let selectablePodcast = app.buttons.matching(NSPredicate(
            format: "label == %@", "Folder test show"
        )).firstMatch
        XCTAssertTrue(selectablePodcast.waitForExistence(timeout: 5))
        selectablePodcast.tap()
        XCTAssertTrue(selectablePodcast.isSelected,
                      "Selection mode must select the podcast instead of navigating")
        XCTAssertFalse(app.navigationBars["Folder test show"].exists)
    }

    func testFolderPodcastHasOneAccessibleButton() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-folderRunTest"]
        app.launch()
        let folders = app.buttons["Folders"].firstMatch
        XCTAssertTrue(folders.waitForExistence(timeout: 10))
        folders.tap()
        let folder = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Folder path: Backlog test"
        )).firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10), app.debugDescription)
        folder.tap()
        let podcast = app.buttons.matching(NSPredicate(format: "label == %@", "Folder test show"))
        XCTAssertTrue(podcast.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(podcast.count, 1, "The folder should expose one podcast button")
    }

    func testDownloadActivityUpdatesAfterDelayedFailureAndOffersBoundedRetry() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "downloads", "-downloadActivityTest"]
        app.launch()
        let activity = app.buttons["Download activity"].firstMatch
        XCTAssertTrue(activity.waitForExistence(timeout: 10))
        activity.tap()
        let summary = app.staticTexts["downloadActivitySummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        let failure = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "failed 2", "Downloading 0")
        expectation(for: failure, evaluatedWith: summary)
        waitForExpectations(timeout: 15)
        XCTAssertTrue(summary.isHittable, "The current status should be available to read directly")
        XCTAssertFalse(app.buttons["Read download status"].exists)
        app.buttons["Retry failed downloads"].tap()
        let retry = app.buttons["Retry 2 downloads"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("failed 2"), "Invalid fixture media stays visibly failed after retry")
        XCTAssertTrue(app.buttons["Retry download for Failed test episode"].exists)
    }

    func testDownloadActivityWithLargeLibrarySupportsFilteringPagingAndNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "settings",
                               "-largeDownloadActivityTest"]
        app.launch()
        let activity = app.buttons["Download activity"].firstMatch
        for _ in 0..<8 where !activity.isHittable { app.swipeUp() }
        XCTAssertTrue(activity.waitForExistence(timeout: 30), app.debugDescription)
        activity.tap()

        let summary = app.staticTexts["downloadActivitySummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 30), app.debugDescription)
        let totals = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@",
                                 "Downloading 500", "waiting for Wi-Fi 500", "failed 500", "downloaded 500")
        expectation(for: totals, evaluatedWith: summary)
        waitForExpectations(timeout: 30)

        let completed = app.switches["Include completed downloads"]
        XCTAssertTrue(completed.waitForExistence(timeout: 10), app.debugDescription)
        let firstFailed = app.staticTexts["Large Failed episode 0000"]
        let firstCompleted = app.staticTexts["Large Completed episode 0000"]
        XCTAssertTrue(firstFailed.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(firstCompleted.exists)
        // SwiftUI exposes a labeled wrapper around the native switch. Tap the
        // nested control: the wrapper's center is over the text, not the switch.
        let completedControl = completed.switches.firstMatch
        XCTAssertTrue(completedControl.exists, app.debugDescription)
        completedControl.tap()
        expectation(for: NSPredicate(format: "value == %@", "1"), evaluatedWith: completed)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(firstCompleted.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(firstFailed.exists)
        completedControl.tap()
        expectation(for: NSPredicate(format: "value == %@", "0"), evaluatedWith: completed)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(firstFailed.waitForExistence(timeout: 20), app.debugDescription)

        let showMore = app.buttons["Show more download requests"]
        for _ in 0..<30 where !showMore.isHittable { app.swipeUp() }
        XCTAssertTrue(showMore.isHittable, app.debugDescription)
        showMore.tap()
        let nextPage = app.staticTexts["Large Failed episode 0050"]
        for _ in 0..<5 where !nextPage.exists { app.swipeUp() }
        XCTAssertTrue(nextPage.waitForExistence(timeout: 20), app.debugDescription)

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(activity.waitForExistence(timeout: 15), app.debugDescription)
        activity.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 30), app.debugDescription)
        let retry = app.buttons["Retry failed downloads"]
        XCTAssertTrue(retry.isHittable, app.debugDescription)
        retry.tap()
        XCTAssertTrue(app.buttons["Retry 50 downloads"].waitForExistence(timeout: 10), app.debugDescription)
    }

    func testWorkflowGuideIsAvailableFromDownloadSettingsAtLargestText() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "settings",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let guide = app.buttons["Inbox, Queue, and Downloads guide"].firstMatch
        XCTAssertTrue(guide.waitForExistence(timeout: 10))
        guide.tap()
        XCTAssertTrue(app.navigationBars["Listening workflow guide"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Find listening controls"].firstMatch.exists)
        let screenPurpose = app.staticTexts["What each screen is for"].firstMatch
        for _ in 0..<12 {
            if screenPurpose.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(screenPurpose.isHittable,
                      "The original workflow sections should remain reachable below the new controls section")
        let inbox = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Inbox helps you review")).firstMatch
        for _ in 0..<4 {
            if inbox.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(inbox.isHittable)
    }

    func testPodcastSettingsUnfollowConfirmsCancelsAndReturnsToLibrary() {
        verifyPodcastSettingsUnfollow(largeText: false)
    }

    func testLibraryUnfollowShowsPendingFeedbackAndRemovesConfirmedShow() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library",
                               "-uiTestHoldUnfollowFeedback"]
        app.launch()
        let show = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Our Perspective"
        )).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 15), app.debugDescription)
        show.swipeLeft()
        let unfollow = app.buttons["Unfollow"].firstMatch
        XCTAssertTrue(unfollow.waitForExistence(timeout: 5), app.debugDescription)
        unfollow.tap()
        XCTAssertTrue(app.staticTexts["Unfollow Our Perspective?"].waitForExistence(timeout: 5))
        app.buttons["Unfollow"].firstMatch.tap()
        let pending = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@", "Unfollowing Our Perspective"
        )).firstMatch
        XCTAssertTrue(pending.waitForExistence(timeout: 2),
                      "Confirmed Unfollow needs visible progress before its durable save")
        XCTAssertTrue(show.waitForNonExistence(timeout: 10))
    }

    func testRefreshStatusFollowsSelectedTab() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"
        ]
        app.launch()
        let tabs = app.tabBars.buttons
        let refresh = app.buttons["Refresh library"].firstMatch
        let status = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@", "Refreshing podcasts."
        )).firstMatch
        XCTAssertTrue(refresh.waitForExistence(timeout: 20))
        refresh.tap()
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        tabs["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertFalse(status.exists)
        for tab in ["Inbox", "Library"] {
            tabs[tab].tap()
            XCTAssertTrue(status.waitForExistence(timeout: 5), tab)
            XCTAssertTrue(status.isHittable, tab)
        }
        XCTAssertTrue(refresh.waitForExistence(timeout: 60))
        XCTAssertFalse(status.exists)
    }

    func testSettingsVoiceOverDuringChangedFeedRefresh() throws {
        guard #available(iOS 27.0, *) else {
            throw XCTSkip("VoiceOver UI automation requires iOS 27")
        }
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library",
            "-heldRefreshUITest", "-changedFeedsUITest"
        ]
        app.launch()
        let refresh = app.buttons["Refresh library"].firstMatch
        XCTAssertTrue(refresh.waitForExistence(timeout: 20))
        refresh.tap()
        XCTAssertTrue(app.buttons["Refreshing library"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        do {
            defer { try? voiceOver.disable() }
            var forward: [String] = []
            for _ in 0..<5 { forward.append(try voiceOver.moveForward().utterance) }
            XCTAssertEqual(try voiceOver.moveBackward().utterance, forward[3])
            XCTAssertEqual(try voiceOver.moveBackward().utterance, forward[2])
        }
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.buttons["Refreshing library"].exists)
        XCTAssertTrue(refresh.waitForExistence(timeout: 60))
        let show = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Our Perspective"
        )).firstMatch
        show.tap()
        let arrival = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", "Refresh arrival"
        )).firstMatch
        XCTAssertTrue(arrival.waitForExistence(timeout: 5))
    }

    func testLargeLibraryPodcastActionsAndSettingsRemainReachableDuringHeldRefresh() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"
        ]
        app.launch()
        let show = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Our Perspective"
        )).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 20), app.debugDescription)
        let refresh = app.buttons["Refresh library"].firstMatch
        XCTAssertTrue(refresh.waitForExistence(timeout: 5), app.debugDescription)
        refresh.tap()
        XCTAssertTrue(app.buttons["Refreshing library"].waitForExistence(timeout: 5))

        show.press(forDuration: 1)
        let autoQueue = app.buttons["Turn on auto-queue"].firstMatch
        XCTAssertTrue(autoQueue.waitForExistence(timeout: 5), app.debugDescription)
        autoQueue.tap()
        show.press(forDuration: 1)
        let exclude = app.buttons["Exclude from Inbox"].firstMatch
        XCTAssertTrue(exclude.waitForExistence(timeout: 5), app.debugDescription)
        exclude.tap()
        XCTAssertTrue(app.buttons["Refreshing library"].exists,
                      "Both Quick Actions should finish while refresh is still in flight")

        show.tap()
        XCTAssertTrue(app.navigationBars["Our Perspective"].waitForExistence(timeout: 5))
        let settings = app.buttons["Podcast settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(settings.isHittable, "Refresh status must not cover Podcast settings")
        settings.tap()
        XCTAssertTrue(app.navigationBars["Podcast Settings"].waitForExistence(timeout: 5),
                      "Podcast Settings should open before the held refresh completes")
        app.buttons["Done"].firstMatch.tap()
        app.navigationBars["Our Perspective"].buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["Refresh library"].waitForExistence(timeout: 45),
                      "The refresh should finish and restore the Library refresh control")
        show.tap()
        XCTAssertTrue(app.buttons["Podcast settings"].waitForExistence(timeout: 5))
        app.buttons["Podcast settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Podcast Settings"].waitForExistence(timeout: 5),
                      "Podcast Settings should remain reachable after refresh")
    }

    func testPodcastSettingsStaysInVoiceOverOrderDuringHeldRefresh() throws {
        guard #available(iOS 27.0, *) else {
            throw XCTSkip("VoiceOver UI automation requires iOS 27")
        }
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"
        ]
        app.launch()
        let show = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Our Perspective"
        )).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 20))
        app.buttons["Refresh library"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Refreshing library"].waitForExistence(timeout: 5))
        show.tap()
        XCTAssertTrue(app.navigationBars["Our Perspective"].waitForExistence(timeout: 5))

        let voiceOver = XCUIDevice.shared.voiceOverService
        try voiceOver.enable()
        defer { try? voiceOver.disable() }
        var speech: [String] = []
        for _ in 0..<18 {
            let utterance = try voiceOver.moveForward().utterance
            speech.append(utterance)
            if utterance.contains("Podcast settings") { break }
        }
        XCTAssertTrue(speech.contains(where: { $0.contains("Podcast settings") }),
                      "Podcast settings must be in VoiceOver focus order during refresh: \(speech)")
    }

    func testAllPodcastToolbarActionsRemainUsableDuringHeldRefresh() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"
        ]
        app.launch()
        let show = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Our Perspective"
        )).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 20), app.debugDescription)
        app.buttons["Refresh library"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Refreshing library"].waitForExistence(timeout: 5))
        show.tap()
        XCTAssertTrue(app.navigationBars["Our Perspective"].waitForExistence(timeout: 5))

        let played = app.buttons["Mark all as played"].firstMatch
        let settings = app.buttons["Podcast settings"].firstMatch
        let select = app.buttons["Select episodes"].firstMatch
        for control in [played, settings, select] {
            XCTAssertTrue(control.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(control.isHittable, "Podcast toolbar action is covered during refresh: \(control.label)")
        }

        played.tap()
        XCTAssertTrue(app.buttons["Mark All as Played"].waitForExistence(timeout: 5),
                      "Mark all as played must open confirmation while refresh is active")
    }

    func testPodcastSelectAndSettingsRemainUsableDuringHeldRefresh() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"
        ]
        app.launch()
        let show = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Our Perspective"
        )).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 20))
        app.buttons["Refresh library"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Refreshing library"].waitForExistence(timeout: 5))
        show.tap()
        XCTAssertTrue(app.navigationBars["Our Perspective"].waitForExistence(timeout: 5))
        let select = app.buttons["Select episodes"].firstMatch
        let settings = app.buttons["Podcast settings"].firstMatch
        XCTAssertTrue(select.isHittable)
        XCTAssertTrue(settings.isHittable)
        select.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5),
                      "Select episodes must enter selection mode while refresh is active")
        app.buttons["Done"].firstMatch.tap()
        settings.tap()
        XCTAssertTrue(app.navigationBars["Podcast Settings"].waitForExistence(timeout: 5),
                      "Podcast Settings must open while refresh is active")
        app.buttons["Done"].firstMatch.tap()
        app.navigationBars["Our Perspective"].buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["Refreshing library"].exists,
                      "All three actions must complete before held refresh ends")
    }

    func testPodcastSettingsUnfollowAtLargestText() {
        verifyPodcastSettingsUnfollow(largeText: true)
    }

    private func verifyPodcastSettingsUnfollow(largeText: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList",
                               "-uiTestHoldUnfollowFeedback"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        let settings = app.buttons["Podcast settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let unfollow = app.buttons["Unfollow"].firstMatch
        let form = app.collectionViews.firstMatch
        for _ in 0..<16 {
            if unfollow.exists, unfollow.isHittable,
               unfollow.frame.maxY < app.frame.maxY - 35,
               unfollow.frame.minY > app.navigationBars["Podcast Settings"].frame.maxY { break }
            form.swipeUp()
        }
        XCTAssertTrue(unfollow.isHittable)
        XCTAssertGreaterThanOrEqual(unfollow.frame.height, 44)
        unfollow.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(app.navigationBars["Podcast Settings"].exists)
        XCTAssertTrue(unfollow.isHittable)
        unfollow.tap()
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        app.alerts.buttons["Unfollow"].firstMatch.tap()
        let pending = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@", "Unfollowing "
        )).firstMatch
        XCTAssertTrue(pending.waitForExistence(timeout: 2))
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        // Library may be exposed underneath the dismissing sheet before its
        // transition completes. Wait for both outgoing surfaces to disappear.
        XCTAssertTrue(app.navigationBars["Podcast Settings"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Podcast settings"].waitForNonExistence(timeout: 5))
    }

    func testPodcastNameEditorSavesAndRestoresPublisherName() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "episodeList"]
        app.launch()
        let settings = app.buttons["Podcast settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let rename = app.buttons["Rename podcast"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        let originalName = rename.value as? String
        rename.tap()
        let field = app.textFields["Podcast name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let existing = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count) + "Personal Podcast")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        XCTAssertEqual(rename.value as? String, "Personal Podcast")
        rename.tap()
        app.buttons["Restore original name"].firstMatch.tap()
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        XCTAssertEqual(rename.value as? String, originalName)
    }

    func testPlayerTransportActionsFillTopRowWidth() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "nowPlaying",
            "-playerTransportActionLayoutTest"
        ]
        app.launch()

        let back = app.buttons["player.transportAction.skipBack120"]
        let forward = app.buttons["player.transportAction.skipForward300"]
        let position = app.descendants(matching: .any).matching(identifier: "player.position").firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        XCTAssertTrue(forward.exists)
        XCTAssertTrue(position.exists)
        XCTAssertTrue(back.isHittable)
        XCTAssertTrue(forward.isHittable)
        XCTAssertEqual((back.frame.midX + forward.frame.midX) / 2, position.frame.midX, accuracy: 2,
                       "The action row should center within the available player controls")
        XCTAssertEqual(back.frame.minX, position.frame.minX, accuracy: 4,
                       "The first action should align with the leading edge of the player controls")
        XCTAssertEqual(forward.frame.maxX, position.frame.maxX, accuracy: 4,
                       "The last action should align with the trailing edge of the player controls")
        XCTAssertLessThan(back.frame.maxY, position.frame.minY,
                          "The configured actions should sit in one row above the position slider")
    }

    func testPlayerTransportActionRowScrollsWhenItOverflows() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "nowPlaying",
            "-playerTransportActionLayoutTest", "-playerTransportActionOverflowTest",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launch()

        let row = app.scrollViews["player.transportActions"]
        let lastAction = app.buttons["player.transportAction.skipBack10"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(lastAction.waitForExistence(timeout: 5))
        row.swipeLeft()
        XCTAssertTrue(lastAction.isHittable)
        XCTAssertGreaterThanOrEqual(lastAction.frame.minY, row.frame.minY - 1)
        XCTAssertLessThanOrEqual(lastAction.frame.maxY, row.frame.maxY + 1)
    }

    func testAnchoredPlayerStabilityAndSliderEdges() { verifyAnchoredPlayer(largeText: false) }
    func testAnchoredPlayerStabilityAtLargestText() { verifyAnchoredPlayer(largeText: true) }

    func testPlayerTransportRemainsReachableInLandscape() {
        verifyLandscapePlayer(largeText: false)
    }

    func testPlayerTransportRemainsReachableInLandscapeAtLargestText() {
        verifyLandscapePlayer(largeText: true)
    }

    private func verifyLandscapePlayer(largeText: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "nowPlaying"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launch()

        let play = app.buttons["player.playPause"]
        let position = app.descendants(matching: .any).matching(identifier: "player.position").firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(play.isHittable)
        XCTAssertTrue(position.isHittable)
        XCTAssertTrue(app.buttons["Close player"].isHittable)
        XCTAssertTrue(app.buttons["More options"].isHittable)
    }

    private func verifyAnchoredPlayer(largeText: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "nowPlaying", "-playerLayoutTransition"]
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        let play = app.buttons["player.playPause"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        let position = app.descendants(matching: .any).matching(identifier: "player.position").firstMatch
        let notes = app.buttons["Show notes"]
        let route = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "AirPlay")).firstMatch
        let controls = [position, app.buttons["player.gobackward"], play, app.buttons["player.goforward"], route, notes]
        let initial = controls.map(\.frame)
        XCTAssertGreaterThan(position.frame.height, 55.99,
                                    "The accessibility focus frame should retain its 56-point target within floating-point rounding")
        XCTAssertEqual(position.frame.midX, play.frame.midX, accuracy: 2,
                       "VoiceOver's playback-position focus frame should span the transport center within the safe area")
        XCTAssertTrue(play.isHittable)
        XCTAssertLessThanOrEqual(play.frame.maxY, app.frame.maxY)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Episode artwork")).firstMatch.exists)
        XCTAssertTrue(notes.isEnabled)
        XCTAssertEqual(app.buttons.matching(identifier: "Show notes").count, 1)
        XCTAssertGreaterThanOrEqual(route.frame.height, 44)
        XCTAssertGreaterThanOrEqual(notes.frame.height, 56)
        XCTAssertGreaterThan(route.frame.minY, play.frame.maxY)
        XCTAssertGreaterThan(notes.frame.minY, play.frame.maxY)
        XCTAssertLessThanOrEqual(position.frame.maxY, play.frame.minY)
        XCTAssertFalse(route.frame.intersects(notes.frame))
        XCTContext.runActivity(named: "Player frames AX5=\(largeText): \(controls.map { NSCoder.string(for: $0.frame) }.joined(separator: "; "))") { _ in }
        let prior = position.value as? String
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.08)).tap()
        XCTAssertNotEqual(position.value as? String, prior)
        let first = position.value as? String
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.92)).tap()
        XCTAssertNotEqual(position.value as? String, first)
        // Changes arrive after the initial measurements, without reopening the sheet.
        let changed = app.scrollViews["player.episodeContent"].staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "A long episode title")).firstMatch
        XCTAssertTrue(changed.waitForExistence(timeout: 20))
        for (control, rect) in zip(controls, initial) {
            XCTAssertEqual(control.frame.minY, rect.minY, accuracy: 1)
            XCTAssertEqual(control.frame.height, rect.height, accuracy: 1)
        }
        let episodeContent = app.scrollViews["player.episodeContent"]
        for _ in 0..<12 where !changed.isHittable {
            // Short, directed drags reveal a tall heading without flicking past
            // it in a small viewport. Pause before release to avoid momentum.
            let direction = changed.frame.midY > episodeContent.frame.midY ? -0.3 : 0.3
            episodeContent.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1,
                       thenDragTo: episodeContent.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + direction)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(changed.isHittable, app.debugDescription)
        for (control, rect) in zip(controls, initial) {
            XCTAssertEqual(control.frame.minY, rect.minY, accuracy: 1)
        }
        XCTAssertTrue(app.buttons["More options"].isHittable)
        XCTAssertTrue(app.buttons["Close player"].isHittable)
        XCTAssertFalse(position.frame.intersects(play.frame))
        XCTAssertTrue(notes.exists)
        XCTAssertFalse(notes.isEnabled)
        XCTAssertGreaterThan(notes.frame.minY, play.frame.maxY)
        XCTAssertLessThan(notes.frame.maxY, app.frame.maxY)
        let separateDetails = app.scrollViews["player.details"].exists
        let scroll = separateDetails ? app.scrollViews["player.details"] : episodeContent
        let extend = scroll.buttons["Extend sleep timer by 5 minutes"]
        if separateDetails && largeText {
            XCTAssertGreaterThanOrEqual(scroll.frame.height, 159,
                                        "The details viewport must remain scrollable at the largest text size")
        }
        for _ in 0..<20 {
            if extend.exists && extend.isHittable && extend.frame.maxY <= scroll.frame.maxY { break }
            scroll.swipeUp()
        }
        XCTAssertTrue(extend.isHittable, app.debugDescription)
        XCTAssertLessThanOrEqual(extend.frame.maxY, scroll.frame.maxY)
        if separateDetails {
            XCTAssertGreaterThanOrEqual(scroll.frame.minY, notes.frame.maxY)
        }
        XCTAssertLessThanOrEqual(episodeContent.frame.maxY, position.frame.minY)
        XCTAssertEqual(play.frame.minY, initial[2].minY, accuracy: 1)
        for control in [app.buttons["Close player"], app.buttons["More options"]] {
            XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
        }
    }

    func testPlayerBottomRowOpensNotesAndExposesNativeAudioRouteButton() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "nowPlaying"]
        app.launch()
        let notes = app.buttons["Show notes"]
        XCTAssertTrue(notes.waitForExistence(timeout: 10))
        notes.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.85)).tap()
        XCTAssertTrue(app.navigationBars["Show notes"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        let route = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "AirPlay")).firstMatch
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        let nativeRouteButton = app.buttons["AirPlay"].firstMatch
        XCTAssertTrue(nativeRouteButton.isHittable)
        XCTAssertGreaterThanOrEqual(nativeRouteButton.frame.width, 44)
        XCTAssertGreaterThanOrEqual(nativeRouteButton.frame.height, 44)
        XCTAssertLessThan(nativeRouteButton.frame.maxX, notes.frame.minX)
        XCTAssertLessThan(nativeRouteButton.frame.maxY, app.frame.maxY)
        app.buttons["Close player"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mini player, ")).firstMatch.tap()
        XCTAssertTrue(app.buttons["AirPlay"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["AirPlay"].firstMatch.isHittable)
    }

    func testPlayerOptionsAndTouchTargets() {
        verifyPlayerOptionsAndTargets(largeText: false)
    }

    func testPlayerOptionsAndTouchTargetsAtLargestText() {
        verifyPlayerOptionsAndTargets(largeText: true)
    }

    private func verifyPlayerOptionsAndTargets(largeText: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "nowPlaying"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        let more = app.buttons["More options"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Player options"].exists)
        XCTAssertFalse(app.buttons["Episode actions"].exists)
        let back = app.buttons["player.gobackward"]
        let forward = app.buttons["player.goforward"]
        let play = app.buttons["player.playPause"]
        for (control, minimum) in [(more, 44.0), (back, 64.0), (play, 80.0), (forward, 64.0)] {
            XCTAssertGreaterThanOrEqual(control.frame.width + 0.01, minimum)
            XCTAssertGreaterThanOrEqual(control.frame.height + 0.01, minimum)
            XCTAssertGreaterThanOrEqual(control.frame.minX, 0)
            XCTAssertLessThanOrEqual(control.frame.maxX, app.frame.width)
        }
        XCTAssertFalse(back.frame.intersects(play.frame))
        XCTAssertFalse(play.frame.intersects(forward.frame))
        // Measure the full player, not the mini bar behind its sheet.
        more.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.85)).tap()
        XCTAssertTrue(app.navigationBars["More options"].waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(app.buttons["Done"].frame.height, 44)
        let mark = app.buttons["Mark as played"].firstMatch
        for _ in 0..<6 where !mark.isHittable { app.swipeUp() }
        XCTAssertTrue(mark.isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: "Mark as played").count, 1)
        let bookmarks = app.buttons["Bookmarks"].firstMatch
        // Hittable can also include a row clipped UNDER the navigation bar.
        // Large flicks can overshoot Bookmarks, placing its tap center in the
        // header. Use short, directed drags to reveal the entire target.
        let optionsList = app.collectionViews.firstMatch
        let navigationBar = app.navigationBars["More options"]
        for _ in 0..<12 {
            let top = navigationBar.frame.maxY + 4
            let bottom = app.buttons["Done"].frame.minY - 4
            if bookmarks.isHittable && bookmarks.frame.minY >= top && bookmarks.frame.maxY <= bottom { break }
            let direction = bookmarks.exists && bookmarks.frame.minY < top ? 0.25 : -0.25
            optionsList.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1,
                       thenDragTo: optionsList.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + direction)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(bookmarks.isHittable)
        XCTAssertGreaterThanOrEqual(bookmarks.frame.minY, navigationBar.frame.maxY)
        XCTAssertLessThanOrEqual(bookmarks.frame.maxY, app.buttons["Done"].frame.minY)
        bookmarks.tap()
        XCTAssertTrue(app.navigationBars["Bookmarks"].waitForExistence(timeout: 5), app.debugDescription)
    }

    func testShortcutsGuideIsReachableFromSiriSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let settings = app.buttons["Siri and Search"].firstMatch
        for _ in 0..<5 where !settings.isHittable { app.swipeUp() }
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        app.buttons["Shortcuts guide"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Shortcuts guide"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Ready to use"].firstMatch.exists)
    }

    func testQueueClearRequiresConfirmationAndCancelPreservesQueue() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue"]
        app.launch()
        let options = app.buttons["Queue options"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        let library = app.buttons["Library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 5), app.debugDescription)
        library.tap()
        app.buttons["Queue"].firstMatch.tap()
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        let clearQueue = app.buttons["Clear queue"].firstMatch
        func openClearConfirmation() {
            options.tap()
            if !clearQueue.waitForExistence(timeout: 5) {
                // System menus occasionally dismiss during a tab transition
                // on the CI simulator; retry the actual menu presentation once.
                options.tap()
            }
            XCTAssertTrue(clearQueue.waitForExistence(timeout: 5), app.debugDescription)
            clearQueue.tap()
        }
        openClearConfirmation()
        let clear = app.buttons["Clear entire Queue"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertFalse(clear.exists)
        openClearConfirmation()
        clear.tap()
        XCTAssertTrue(app.staticTexts["Queue is empty"].firstMatch.waitForExistence(timeout: 5))
    }

    func testSeededLibraryLaunchAndTabNavigationSmoke() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed",
            "-screenshotScreen", "library",
        ]

        app.launch()

        // TabView is exposed as a tab bar on iPhone and as adaptive buttons on
        // iPad. Query the button directly so this smoke test covers both forms.
        let libraryTab = app.buttons["Library"].firstMatch
        XCTAssertTrue(libraryTab.waitForExistence(timeout: 10))
        XCTAssertTrue(libraryTab.isSelected)

        let seededPodcast = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "Technically Working")
        ).firstMatch
        XCTAssertTrue(
            seededPodcast.waitForExistence(timeout: 10),
            "The deterministic screenshot fixture should render a Library podcast."
        )

        let inboxTab = app.buttons["Inbox"].firstMatch
        XCTAssertTrue(inboxTab.exists)
        inboxTab.tap()

        let seededInboxEpisode = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "Apple's Price Hikes")
        ).firstMatch
        XCTAssertTrue(
            seededInboxEpisode.waitForExistence(timeout: 5),
            "Screenshot-mode maintenance must not expire deterministic Inbox fixtures."
        )

        let queueTab = app.buttons["Queue"].firstMatch
        XCTAssertTrue(queueTab.exists)
        queueTab.tap()

        XCTAssertTrue(queueTab.isSelected)
        XCTAssertTrue(app.navigationBars["Queue"].waitForExistence(timeout: 5))
    }

    func testPersonalAudioIsFirstLibraryDestinationAndShowsItsEmptyStateAndAddAction() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()

        let personalAudio = app.buttons["Personal Audio"].firstMatch
        let podcast = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Technically Working")).firstMatch
        XCTAssertTrue(personalAudio.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(podcast.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertLessThan(personalAudio.frame.minY, podcast.frame.minY)
        XCTAssertEqual(personalAudio.value as? String, "0 items")

        personalAudio.tap()
        XCTAssertTrue(app.navigationBars["Personal Audio"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Add audio files from Files to listen to them in Earshot."].exists)
        let add = app.buttons["Add to Earshot"].firstMatch
        XCTAssertTrue(add.exists)
    }

    func testPersonalAudioItemSpeaksItsTitleWithoutARepeatedSectionName() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-personalAudioRowTest",
        ]
        app.launch()

        let personalAudio = app.buttons["Personal Audio"].firstMatch
        XCTAssertTrue(personalAudio.waitForExistence(timeout: 10))
        personalAudio.tap()

        let item = app.buttons["Field recording"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(item.label, "Field recording")
        XCTAssertTrue(app.buttons["Add to Earshot"].firstMatch.exists)
    }

    func testPersonalAudioAddOpensFilesPicker() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library"]
        app.launch()

        let personalAudio = app.buttons["Personal Audio"].firstMatch
        XCTAssertTrue(personalAudio.waitForExistence(timeout: 10))
        personalAudio.tap()
        let add = app.buttons["Add to Earshot"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()

        let browse = app.buttons["Browse"].firstMatch
        XCTAssertTrue(browse.waitForExistence(timeout: 5), app.debugDescription)
        browse.tap()
        XCTAssertTrue(app.staticTexts["On My iPhone"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.exists)
    }

    func testAddPodcastSearchAndCategoryLandingOrder() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed",
            "-screenshotScreen", "library",
        ]
        app.launch()

        let addPodcast = app.buttons["Discover podcasts"].firstMatch
        XCTAssertTrue(addPodcast.waitForExistence(timeout: 10))
        addPodcast.tap()

        XCTAssertTrue(app.navigationBars["Discover podcasts"].waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        let browse = app.buttons["Browse categories"].firstMatch
        let rss = app.buttons["Add by RSS URL"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(browse.waitForExistence(timeout: 5))
        XCTAssertTrue(rss.waitForExistence(timeout: 5))
        XCTAssertLessThan(search.frame.minY, browse.frame.minY)
        XCTAssertLessThan(browse.frame.minY, rss.frame.minY)

        browse.tap()
        XCTAssertTrue(app.navigationBars["Browse categories"].waitForExistence(timeout: 5))

        let fiction = app.buttons["Fiction"].firstMatch
        XCTAssertTrue(fiction.waitForExistence(timeout: 5))
        fiction.tap()
        XCTAssertTrue(app.buttons["Top Fiction shows"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Comedy Fiction"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Drama"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Science Fiction"].firstMatch.exists)
    }

    #if targetEnvironment(simulator)
    // A completed tap or navigation transition can still have the previous
    // screen's utterance. Observe the transition without moving focus.
    @available(iOS 27, *)
    private func waitForShowSpeech(_ matches: (String) -> Bool) async throws -> String {
        let vo = XCUIDevice.shared.voiceOverService
        let deadline = ContinuousClock.now + .seconds(10)
        var speech = ""
        while ContinuousClock.now < deadline {
            if vo.isEnabled {
                speech = (try? vo.currentSpeech().utterance) ?? ""
                if !speech.isEmpty && matches(speech) { return speech }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("VoiceOver did not settle on the expected element. Last utterance \(speech.prefix(80))")
        return speech
    }

    private func launchOPMLPreview(size: UIContentSizeCategory = .large) throws -> XCUIApplication {
        if #available(iOS 27, *), XCUIDevice.shared.voiceOverService.isEnabled {
            try XCUIDevice.shared.voiceOverService.disable()
        }
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-showTextTest", "-opmlPreviewTest",
            "-UIPreferredContentSizeCategoryName", size.rawValue
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Import Podcasts"].waitForExistence(timeout: 25))
        XCTAssertTrue(app.staticTexts["0 of 3 selected"].waitForExistence(timeout: 5))
        let empty = app.buttons["Import 0"].firstMatch
        XCTAssertTrue(empty.exists)
        XCTAssertFalse(empty.isEnabled)
        return app
    }

    private func opmlRow(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    private func cancelOPMLPreview(_ app: XCUIApplication) {
        let cancel = app.navigationBars["Import Podcasts"].buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(app.navigationBars["Import Podcasts"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(opmlRow("Sample Stories", in: app).waitForExistence(timeout: 10))
        for title in ["River News", "Garden Hour", "City News"] {
            XCTAssertFalse(opmlRow(title, in: app).exists, "Cancel must leave the library unchanged")
        }
    }

    func testOPMLPickersFromSettingsAndDiscover() throws {
        if #available(iOS 27, *), XCUIDevice.shared.voiceOverService.isEnabled {
            try XCUIDevice.shared.voiceOverService.disable()
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-showTextTest"]
        app.launch()
        for settings in [true, false] {
            let tab = app.tabBars.buttons[settings ? "Settings" : "Library"]
            XCTAssertTrue(tab.waitForExistence(timeout: 15))
            tab.tap()
            let route = app.buttons[settings ? "Data" : "Discover podcasts"].firstMatch
            for _ in 0..<5 where !route.isHittable { app.swipeUp() }
            route.tap()
            let pick = app.buttons[settings ? "Import podcasts (OPML)" : "Import OPML file"].firstMatch
            for _ in 0..<4 where !pick.isHittable { app.swipeUp() }
            pick.tap()
            let cancel = app.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 8))
            cancel.tap()
            XCTAssertTrue(pick.waitForExistence(timeout: 5))
            XCTAssertFalse(app.navigationBars["Import Podcasts"].exists)
        }
    }

    func testOPMLPreviewImportMatching() throws {
        let app = try launchOPMLPreview()
        app.buttons["Select All"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["3 of 3 selected"].waitForExistence(timeout: 5))
        app.buttons["Deselect All"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["0 of 3 selected"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Import 0"].firstMatch.isEnabled)
        let field = app.textFields["Search podcasts"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("News\n")
        let matching = app.buttons["Select Matching"].firstMatch
        XCTAssertTrue(matching.waitForExistence(timeout: 5))
        XCTAssertFalse(opmlRow("Garden Hour", in: app).exists)
        matching.tap()
        XCTAssertTrue(app.staticTexts["2 of 3 selected"].waitForExistence(timeout: 5))
        let confirm = app.buttons["Import 2"].firstMatch
        XCTAssertTrue(confirm.isEnabled && confirm.isHittable)
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Import Podcasts"].waitForNonExistence(timeout: 10))
        for title in ["River News", "City News"] {
            XCTAssertTrue(opmlRow(title, in: app).waitForExistence(timeout: 15), "Missing \(title) in Library")
        }
        XCTAssertTrue(opmlRow("Sample Stories", in: app).exists)
        XCTAssertFalse(opmlRow("Garden Hour", in: app).exists)
        print("OPML confirmed two matching shows in Library")
    }

    func testOPMLPreviewSearchAndCancel() throws {
        let app = try launchOPMLPreview()
        let garden = opmlRow("Garden Hour", in: app)
        garden.tap()
        XCTAssertTrue(garden.isSelected)
        let field = app.textFields["Search podcasts"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("News\n")
        let matching = app.buttons["Select Matching"].firstMatch
        XCTAssertTrue(matching.waitForExistence(timeout: 5))
        matching.tap()
        XCTAssertTrue(app.staticTexts["3 of 3 selected"].waitForExistence(timeout: 5))
        app.buttons["Deselect Matching"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["1 of 3 selected"].waitForExistence(timeout: 5))
        XCTAssertFalse(opmlRow("River News", in: app).isSelected)
        XCTAssertFalse(opmlRow("City News", in: app).isSelected)
        field.tap()
        field.typeText("zzzz\n")
        XCTAssertTrue(app.staticTexts["No matching podcasts"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Import 1"].exists, "The hidden selection must survive an empty result")
        cancelOPMLPreview(app)
    }

    func testOPMLPreviewLargestText() throws {
        let app = try launchOPMLPreview(size: .accessibilityExtraExtraExtraLarge)
        let river = opmlRow("River News", in: app)
        for _ in 0..<6 where !river.isHittable { app.swipeUp() }
        XCTAssertTrue(river.isHittable)
        river.tap()
        XCTAssertTrue(river.isSelected)
        let confirm = app.buttons["Import 1"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(confirm.isHittable && confirm.isEnabled)
        cancelOPMLPreview(app)
    }

    func testFeedRepairKeyboardDecision() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-showTextTest", "-repairTest"]
        app.launch()
        let review = app.buttons["Needs Review (2)"].firstMatch
        XCTAssertTrue(review.waitForExistence(timeout: 25))
        review.tap()
        let filter = app.textFields["Filter shows"].firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.tap()
        filter.typeText("Wave\n")
        XCTAssertTrue(app.navigationBars["Feed repair report"].waitForExistence(timeout: 5))
        app.typeKey("s", modifierFlags: [.command, .shift])
        XCTAssertTrue(app.staticTexts["No matching podcasts"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.buttons["Needs Review (1)"].firstMatch.waitForExistence(timeout: 5))
    }

    func testFeedRepairVoiceOverDecision() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires VoiceOver automation") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-showTextTest", "-repairTest"]
        app.launch()
        let review = app.buttons["Needs Review (2)"].firstMatch
        XCTAssertTrue(review.waitForExistence(timeout: 25))
        let vo = XCUIDevice.shared.voiceOverService
        try vo.enable()
        addTeardownBlock { @MainActor in try? XCUIDevice.shared.voiceOverService.disable() }
        _ = try await waitForShowSpeech { _ in true }
        for button in [review, app.buttons["Sample Stories"].firstMatch] {
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
            _ = try await waitForShowSpeech { $0.contains(button.label) }
            button.doubleTap()
        }
        XCTAssertTrue(app.navigationBars["Feed repair report"].waitForExistence(timeout: 5))
        let report = app.staticTexts["The publisher returned HTTP 410."].firstMatch
        report.tap()
        _ = try await waitForShowSpeech { $0.contains("410") }
        var headings = 0
        for _ in 0..<28 {
            let speech = try vo.moveForward().utterance
            print("REPAIR \(speech.prefix(68))")
            if speech.localizedCaseInsensitiveContains("heading") { headings += 1 }
            if speech.contains("Snooze for 7 days") { break }
        }
        XCTAssertGreaterThanOrEqual(headings, 2)
        let snooze = app.buttons["Snooze for 7 days"].firstMatch
        XCTAssertTrue(snooze.isHittable)
        snooze.doubleTap()
        XCTAssertTrue(app.navigationBars["Review Feed Repairs"].waitForExistence(timeout: 5))
        let next = try await waitForShowSpeech { $0.contains("Wave Report") }
        print("REPAIR focus \(next.prefix(80))")
    }

    func testOPMLPreviewVoiceOverSelection() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires VoiceOver automation") }
        let app = try launchOPMLPreview()
        let garden = opmlRow("Garden Hour", in: app)
        XCTAssertTrue(garden.waitForExistence(timeout: 5))
        let vo = XCUIDevice.shared.voiceOverService
        try vo.enable()
        addTeardownBlock { @MainActor in try? XCUIDevice.shared.voiceOverService.disable() }
        _ = try await waitForShowSpeech { _ in true }
        garden.tap()
        let before = try await waitForShowSpeech { $0.contains("Garden Hour") }
        print("OPML initial \(before.prefix(100))")
        XCTAssertFalse(garden.isSelected)
        XCTAssertTrue(before.localizedCaseInsensitiveContains("not selected"))
        for selected in [true, false] {
            garden.doubleTap()
            let count = selected ? "1 of 3 selected" : "0 of 3 selected"
            XCTAssertTrue(app.staticTexts[count].waitForExistence(timeout: 5))
            XCTAssertEqual(garden.isSelected, selected)
            // currentSpeech may contain the count announcement. Without tapping
            // or refocusing, the next row must still follow Garden Hour.
            let current = try await waitForShowSpeech { _ in true }
            print("OPML after toggle \(current.prefix(100))")
            let next = try vo.moveForward().utterance
            print("OPML next \(next.prefix(100))")
            XCTAssertTrue(next.contains("City News"))
            let returned = try vo.moveBackward().utterance
            print("OPML re-entry \(returned.prefix(100))")
            XCTAssertTrue(returned.contains("Garden Hour"))
            XCTAssertTrue(returned.localizedCaseInsensitiveContains("selected"))
            XCTAssertEqual(returned.localizedCaseInsensitiveContains("not selected"), !selected)
        }
        XCTAssertFalse(app.buttons["Import 0"].isEnabled)
    }

    func testShowTextDiscoverMiniReturn() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires VoiceOver automation") }
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-previewPagingTest",
            "-showTextTest", "-showTextMini", "-UIPreferredContentSizeCategoryName",
            UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
        ]
        let vo = XCUIDevice.shared.voiceOverService
        if vo.isEnabled { try vo.disable() }
        app.launch()
        let mini = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mini player, ")).firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 20))
        for label in ["Discover podcasts", "Browse categories", "Arts", "Top Arts shows"] {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15), "Missing \(label)")
            button.tap()
        }
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fixture show 0")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        try vo.enable()
        addTeardownBlock { @MainActor in try? XCUIDevice.shared.voiceOverService.disable() }
        _ = try await waitForShowSpeech { _ in true }
        first.tap()
        _ = try await waitForShowSpeech { $0.contains("Fixture show 0") }
        // Touch-explore the inline player, then flick left back into
        // Discover. The forward path may also include a system scroll bar.
        for attempt in 1...5 {
            mini.tap()
            _ = try await waitForShowSpeech { $0.contains("Mini player") }
            let previous = try vo.moveBackward().utterance
            print("DETAIL reverse \(attempt) \(previous.prefix(90))")
            XCTAssertTrue(previous.contains("Load 25 more results"))
        }
        XCTAssertFalse(app.buttons["Close player"].exists)
    }

    func testFollowedShowTextLarge() async throws {
        try await verifyShowText(preview: false, size: .large)
    }

    func testFollowedShowTextAXXXL() async throws {
        try await verifyShowText(preview: false, size: .accessibilityExtraExtraExtraLarge)
    }

    func testPreviewShowTextLarge() async throws {
        try await verifyShowText(preview: true, size: .large)
    }

    func testPreviewShowTextAXXXL() async throws {
        try await verifyShowText(preview: true, size: .accessibilityExtraExtraExtraLarge)
    }

    func testShowTextReadFullDescription() async throws {
        try await verifyShowText(preview: false, size: .accessibilityExtraExtraExtraLarge, readFull: true)
    }

    func testDiscoverReadFullDescription() async throws {
        try await verifyShowText(preview: true, size: .accessibilityExtraExtraExtraLarge, readFull: true)
    }

    func testDiscoverDescriptionInteractiveDismissal() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-previewPagingTest", "-showTextTest",
            "-UIPreferredContentSizeCategoryName", UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
        ]
        app.launch()
        for label in ["Discover podcasts", "Browse categories", "Arts", "Top Arts shows"] {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15))
            button.tap()
        }
        let show = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fixture show 0")).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 15))
        show.tap()
        let opener = app.buttons["Read full description"].firstMatch
        XCTAssertTrue(opener.waitForExistence(timeout: 10))
        opener.tap()
        let sheet = app.navigationBars["Podcast Description"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        sheet.swipeDown()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertTrue(opener.exists)
        XCTAssertTrue(app.navigationBars["Fixture show 0"].exists)
    }

    private func verifyShowText(preview: Bool, size: UIContentSizeCategory, readFull: Bool = false) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires VoiceOver automation") }
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestScreenshotSeed", "-screenshotScreen", "library", "-previewPagingTest", "-showTextTest",
            "-UIPreferredContentSizeCategoryName", size.rawValue
        ]
        let title = preview ? "Fixture show 0" : "Sample Stories"
        let episodes = preview ? ["Preview episode 119", "Preview episode 118"] : ["River Episode 1", "River Episode 2"]
        print("DETAIL \(preview ? "preview" : "followed") \(size.rawValue)")
        let vo = XCUIDevice.shared.voiceOverService
        if vo.isEnabled { try vo.disable() }
        app.launch()
        if preview {
            for label in ["Discover podcasts", "Browse categories", "Arts", "Top Arts shows"] {
                let button = app.buttons[label].firstMatch
                XCTAssertTrue(button.waitForExistence(timeout: 15), "Missing \(label)")
                button.tap()
            }
        }
        let show = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 20), "Missing synthetic show")
        try vo.enable()
        addTeardownBlock { @MainActor in try? XCUIDevice.shared.voiceOverService.disable() }

        _ = try await waitForShowSpeech { _ in true }
        show.tap()
        _ = try await waitForShowSpeech { $0.localizedCaseInsensitiveContains(title) }
        show.doubleTap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 12))
        // currentSpeech can retain the selected Library row (including a
        // snippet) even after the navigation bar changes. Only the standalone
        // detail description starts with the opening words of the fixture.
        // Use forward moves exclusively from here until the requested target.
        var speech = try vo.currentSpeech().utterance
        var described = false, sorted = false, readButton = false
        var reached = 0
        for stop in 0..<24 {
            if stop > 0 { speech = try vo.moveForward().utterance }
            let lower = speech.lowercased()
            print("DETAIL \(stop) \(speech.prefix(50)) length=\(speech.count)")
            if lower.hasPrefix("a quiet morning") {
                XCTAssertFalse(described, "Expected one description stop")
                XCTAssertTrue(lower.contains("the final crossing"), "The spoken description was truncated")
                described = true
            }
            if lower.contains("read full description") {
                XCTAssertTrue(described && !sorted)
                readButton = true
                if readFull {
                    try await verifyDescriptionSheet(app, title: title)
                    return
                }
            }
            if described {
                XCTAssertFalse(lower.contains("scroll bar") || lower.contains("scrollbar"), "Stopped on \(speech)")
            }
            if lower.contains("sort oldest to newest") {
                XCTAssertTrue(described)
                sorted = true
            }
            for (index, name) in episodes.enumerated() {
                guard speech.range(of: name + #"\b"#, options: [.regularExpression, .caseInsensitive]) != nil else { continue }
                XCTAssertTrue(sorted, "VoiceOver skipped the sort control")
                XCTAssertEqual(index, reached, "Unexpected episode order")
                reached += 1
                break
            }
            if reached == episodes.count { break }
        }
        XCTAssertFalse(readFull, "Read full description was unreachable")
        XCTAssertEqual(readButton, size.isAccessibilityCategory)
        XCTAssertEqual(reached, episodes.count, "Forward navigation did not reach both episodes")
    }

    @available(iOS 27, *)
    private func verifyDescriptionSheet(_ app: XCUIApplication, title: String) async throws {
        app.buttons["Read full description"].firstMatch.doubleTap()
        let sheet = app.navigationBars["Podcast Description"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        var speech = try XCUIDevice.shared.voiceOverService.currentSpeech().utterance
        for _ in 0..<8 {
            print("DETAIL sheet \(speech.prefix(50)) length=\(speech.count)")
            if speech.contains("A quiet morning") && speech.contains("the final crossing") { break }
            speech = try XCUIDevice.shared.voiceOverService.moveForward().utterance
        }
        XCTAssertTrue(speech.contains("A quiet morning") && speech.contains("the final crossing"))
        let done = sheet.buttons["Done"].firstMatch
        done.tap()
        _ = try await waitForShowSpeech { $0.contains("Done") }
        done.doubleTap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars[title].exists)
        // The sheet used to return to Back. Wait for actual VoiceOver output
        // and verify the cursor by moving forward and back without touching.
        let vo = XCUIDevice.shared.voiceOverService
        let restored = try await waitForShowSpeech { $0.contains("Read full description") }
        print("DETAIL restored \(title) \(restored.prefix(80))")
        XCTAssertTrue(restored.contains("Read full description"))
        let next = try vo.moveForward().utterance
        let back = try vo.moveBackward().utterance
        print("DETAIL next \(next.prefix(80)) reverse \(back.prefix(80))")
        XCTAssertFalse(next.localizedCaseInsensitiveContains("scroll bar"))
        XCTAssertTrue(back.contains("Read full description"))
    }
    #endif

    func testUnfollowedPreviewPageExpansionKeepsBackAvailable() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-previewPagingTest"]
        app.launch()
        app.buttons["Discover podcasts"].firstMatch.tap()
        app.buttons["Browse categories"].firstMatch.tap()
        app.buttons["Fiction"].firstMatch.tap()
        app.buttons["Top Fiction shows"].firstMatch.tap()
        let loadMore = app.buttons["Load 25 more results"].firstMatch
        for _ in 0..<5 where !loadMore.exists { app.swipeUp() }
        XCTAssertTrue(loadMore.waitForExistence(timeout: 30), app.debugDescription)
        loadMore.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Preview paging show")).firstMatch
        for _ in 0..<12 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable, app.debugDescription)
        let rowLabel = row.label

        row.tap()
        XCTAssertTrue(app.navigationBars["Preview paging show"].waitForExistence(timeout: 10), app.debugDescription)
        let back = app.buttons["BackButton"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(back.isHittable, app.debugDescription)
        let loadEpisodes = app.buttons["Load 50 more episodes"].firstMatch
        for _ in 0..<20 {
            if loadEpisodes.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(loadEpisodes.exists, app.debugDescription)
        loadEpisodes.tap()
        XCTAssertTrue(back.isHittable, app.debugDescription)
        back.tap()
        XCTAssertTrue(app.navigationBars["Fiction"].waitForExistence(timeout: 10))

        let sameRow = app.buttons.matching(NSPredicate(format: "label == %@", rowLabel)).firstMatch
        XCTAssertTrue(sameRow.waitForExistence(timeout: 10), app.debugDescription)
        sameRow.tap()
        XCTAssertTrue(app.buttons["Follow"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Sort oldest to newest"].firstMatch.waitForExistence(timeout: 30), app.debugDescription)
        app.swipeUp()
        app.swipeDown()
        XCTAssertTrue(back.isHittable, app.debugDescription)
        back.tap()
        XCTAssertTrue(app.navigationBars["Fiction"].waitForExistence(timeout: 10))
    }
    func testPlayerQueueActionsRemainAvailableInVisibleMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "nowPlaying"]
        app.launch()
        let actions = app.buttons["More options"].firstMatch
        XCTAssertTrue(actions.waitForExistence(timeout: 10))
        let skipBack = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Skip back")).firstMatch
        let skipForward = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Skip forward")).firstMatch
        XCTAssertTrue(skipBack.exists)
        XCTAssertTrue(skipForward.exists)
        actions.tap()
        XCTAssertTrue(app.buttons["Previous in Queue"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Next in Queue"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Mark as played and next in Queue"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Mark as played"].firstMatch.exists)
    }

}

extension EarshotUITests {
    func testLargeLibraryTabAudit() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EARSHOT_AUDIT"] == "1")
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"]
        let show = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Our Perspective")).firstMatch
        func sample(_ name: String, _ work: () -> Void) {
            let start = ProcessInfo.processInfo.systemUptime
            work()
            print("TAB_AUDIT \(name) \((ProcessInfo.processInfo.systemUptime - start) * 1000)")
        }
        for _ in 0..<3 {
            sample("launch") {
                app.launch()
                XCTAssertTrue(show.waitForExistence(timeout: 30))
            }
            XCUIDevice.shared.press(.home)
            sample("activate") {
                app.activate()
                XCTAssertTrue(show.waitForExistence(timeout: 10))
            }
            for tab in ["Inbox", "Settings", "Queue", "Library"] {
                let button = app.tabBars.buttons[tab].firstMatch
                XCTAssertTrue(button.exists)
                sample(tab) {
                    button.tap()
                    XCTAssertTrue(button.isSelected)
                    switch tab {
                    case "Inbox":
                        let row = app.descendants(matching: .any).matching(
                            NSPredicate(format: "label CONTAINS %@", "Apple's Price Hikes")
                        ).firstMatch
                        XCTAssertTrue(row.waitForExistence(timeout: 10))
                    case "Settings": XCTAssertTrue(app.buttons["Playback"].waitForExistence(timeout: 10))
                    case "Queue": XCTAssertTrue(app.navigationBars["Queue"].waitForExistence(timeout: 10))
                    default: XCTAssertTrue(show.waitForExistence(timeout: 10))
                    }
                }
            }
            sample("episodes") {
                show.tap()
                XCTAssertTrue(app.navigationBars["Our Perspective"].waitForExistence(timeout: 10))
            }
            app.terminate()
        }
    }

    func testSeededLibraryAccessibilityAudit() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EARSHOT_AUDIT"] == "1")
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"]
        app.launch()
        let show = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Our Perspective")).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 30))
        // Collect all findings, including any failures on system elements.
        continueAfterFailure = true
        try app.performAccessibilityAudit()
    }

    func testSeededLibraryLaunchMetric() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EARSHOT_AUDIT"] == "1")
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"]
        measure(metrics: [XCTApplicationLaunchMetric()]) { app.launch() }
    }
}

extension EarshotUITests {
    func testAuditEmptySelectedFolderExit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
            "-inboxSelectionRefreshTest", "-inboxSelectionFolderScopeTest", "-emptyInboxSelection"]
        app.launch()
        app.buttons["Inbox"].firstMatch.tap()
        let select = app.buttons["Select"].firstMatch
        XCTAssertTrue(select.waitForExistence(timeout: 20))
        select.tap()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        app.buttons["Simulate Inbox update"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No new episodes"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(done.exists && done.isEnabled, "Selection needs an exit after the folder empties")
        done.tap()
        XCTAssertFalse(done.exists)
        XCTAssertFalse(select.exists)
        let picker = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@ OR value == %@", "Scope test folder", "Scope test folder"
        )).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5) && picker.isEnabled, app.debugDescription)
        picker.tap()
        let all = app.descendants(matching: .any)["All folders"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5), app.debugDescription)
        all.tap()
        XCTAssertTrue(select.waitForExistence(timeout: 10), app.debugDescription)
    }
}

/// Opt-in. Use the disposable simulator runner in scripts/accessibility.
@MainActor
final class EarshotSpeechTests: XCTestCase {
    private func record(_ screen: String, _ action: String, _ text: String) {
        let line = "AX351 | \(UIDevice.current.systemVersion) | \(screen) | \(action) | \(text.replacingOccurrences(of: "\n", with: " "))"
        print(line)
        let attachment = XCTAttachment(string: line)
        attachment.name = "\(screen) \(action)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func requireRunner() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EARSHOT_SPEECH"] == "1")
    }

    private func checkKnown(_ screen: String) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("VoiceOver requires iOS 27") }
        let vo = XCUIDevice.shared.voiceOverService
        try await session(screen) { app in
            let prefix = screen == "queue" ? "#166" : "Queued, #166"
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
            guard app.collectionViews.firstMatch.waitForExistence(timeout: 20) else {
                XCTFail("Setup: missing list on \(screen)"); return
            }
            for _ in 0..<4 where !row.exists || !row.isHittable { app.collectionViews.firstMatch.swipeUp() }
            guard row.exists && row.isHittable else { XCTFail("Setup: #166 not hittable on \(screen)"); return }
            try await activateSpeech(screen)
            let deadline = ContinuousClock.now + .seconds(12)
            while ContinuousClock.now < deadline && !((row.value as? String)?.contains("46") ?? false) {
                try await Task.sleep(for: .milliseconds(200))
            }
            let value = row.value as? String ?? ""
            record(screen, "row snapshot", row.label + " | " + value)
            XCTAssertTrue(hasName(row.label, "Passkey"))
            XCTAssertTrue(hasDuration(value), "Missing exposed duration")
            let preceding = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND NOT label BEGINSWITH %@", "#167", "Play ")).firstMatch
            if screen == "episodeList", preceding.exists, preceding.isHittable {
                preceding.tap()
            } else {
                row.tap()
            }
            let speech = try await findSpeech(screen, containing: "Passkey", limit: 32)
            XCTAssertTrue(hasDuration(speech), "Missing uttered duration")
            let next = try vo.moveForward().utterance
            record(screen, "forward", next)
            XCTAssertTrue(hasName(next, "No Excuses Left"), "Expected the next episode, not a Play button")
            let back = try vo.moveBackward().utterance
            record(screen, "backward", back)
            XCTAssertTrue(hasName(back, "Passkey") && hasDuration(back))
        }
    }

    @available(iOS 27, *)
    private func findSpeech(_ screen: String, containing fragment: String, limit: Int) async throws -> String {
        let vo = XCUIDevice.shared.voiceOverService
        var last = ""
        for step in 0...limit {
            do {
                last = step == 0 ? try vo.currentSpeech().utterance : try vo.moveForward().utterance
            } catch {
                record(screen, "service error at step \(step)", error.localizedDescription)
                if step == 0 { continue }
                throw error
            }
            record(screen, step == 0 ? "currentSpeech" : "forward \(step)", last)
            if hasName(last, fragment) { return last }
        }
        throw NSError(domain: "Earshot.Focus", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Focus did not reach \(fragment) on \(screen), last utterance \(last)"
        ])
    }

    func testPairedDuration() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("VoiceOver requires iOS 27") }
        let vo = XCUIDevice.shared.voiceOverService
        for (show, marker) in [("Talking Scripture", "Mountain"), ("Meridian Magazine", "Sunrise")] {
            try await session("library", args: ["-speechMatrix", "-pairedSpeech", show]) { app in
                let podcast = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", show)).firstMatch
                guard podcast.waitForExistence(timeout: 20) else { return XCTFail("Missing show " + show) }
                podcast.tap()
                var values: [String] = []
                for surface in ["Library", "Queue"] {
                    let context = show + " " + surface
                    if surface == "Queue" { app.tabBars.buttons["Queue"].tap() }
                    let rows = app.buttons.matching(NSPredicate(
                        format: "label CONTAINS %@ AND NOT label BEGINSWITH %@", "River journey", "Play "
                    ))
                    let row = rows.firstMatch
                    guard row.waitForExistence(timeout: 10), row.isHittable else {
                        return XCTFail("Missing episode on " + context)
                    }
                    try await activateSpeech(context)
                    let ready = XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "value CONTAINS %@", marker), object: row
                    )
                    let result = await XCTWaiter.fulfillment(of: [ready], timeout: 8)
                    XCTAssertEqual(result, .completed, context)
                    XCTAssertEqual(rows.count, 1, context)
                    let value = try XCTUnwrap(row.value as? String)
                    values.append(value)
                    record(context, "button", row.label + " | " + value)
                    row.tap()
                    let deadline = ContinuousClock.now + .seconds(8)
                    var speech = ""
                    repeat {
                        speech = try vo.currentSpeech().utterance
                        if hasName(speech, "River journey") { break }
                        try await Task.sleep(for: .milliseconds(120))
                    } while ContinuousClock.now < deadline
                    record(context, "focused", speech)
                    XCTAssertTrue(hasName(speech, "River journey"), context)
                    let next = try vo.moveForward().utterance
                    record(context, "forward", next)
                    XCTAssertTrue(hasName(next, "Forest trail") && next.contains(marker), context)
                    XCTAssertFalse(next.localizedCaseInsensitiveContains("minute"), context)
                    let back = try vo.moveBackward().utterance
                    record(context, "backward", back)
                    XCTAssertTrue(hasName(back, "River journey"), context)
                    for text in [value, speech, back] {
                        let start = try XCTUnwrap(text.range(of: marker), context + " " + text)
                        XCTAssertTrue(hasDuration(String(text[..<start.lowerBound])), context + " " + text)
                    }
                    try vo.disable()
                }
                XCTAssertEqual(values[0], values[1], show)
            }
        }
    }

    func testLibraryKnownDuration() async throws { try await checkKnown("episodeList") }
    func testQueueKnownDuration() async throws { try await checkKnown("queue") }

    private func hasName(_ text: String, _ fragment: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        return !words.isEmpty && words.first != "play" && text.localizedCaseInsensitiveContains(fragment)
    }

    private func hasDuration(_ text: String) -> Bool {
        text.range(of: #"(?i)\b(?:46|forty[ -]six)\s+minutes?\b"#, options: .regularExpression) != nil
    }

    func testDurationOracle() throws {
        try requireRunner()
        XCTAssertTrue(hasName("Queued, #166 – Passkey", "passkey"))
        XCTAssertFalse(hasName("", "Passkey"))
        XCTAssertFalse(hasName("Play #166 – Passkey", "Passkey"))
        XCTAssertTrue(hasDuration("46 minutes, description"))
        XCTAssertTrue(hasDuration("Forty-six minutes."))
        XCTAssertFalse(hasDuration("46 seconds"))
        XCTAssertFalse(hasDuration("146 minutes"))
        XCTAssertFalse(hasDuration("Passkey, button"))
    }

    @available(iOS 27, *)
    private func session(_ screen: String, args: [String] = [],
                         work: (XCUIApplication) async throws -> Void) async throws {
        try requireRunner()
        let vo = XCUIDevice.shared.voiceOverService
        let initial = vo.isEnabled
        let app = XCUIApplication()
        defer {
            if vo.isEnabled != initial {
                do { if initial { try vo.enable() } else { try vo.disable() } }
                catch { XCTFail("VoiceOver restoration failed: \(error)") }
            }
            app.terminate()
        }
        if initial { try vo.disable() }
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", screen,
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + args
        record(screen, "launch", args.joined(separator: " "))
        app.launch()
        try await work(app)
    }

    @available(iOS 27, *)
    private func activateSpeech(_ screen: String) async throws {
        let vo = XCUIDevice.shared.voiceOverService
        try vo.enable()
        let until = ContinuousClock.now + .seconds(15)
        var errorText = ""
        repeat {
            do {
                let speech = try vo.currentSpeech().utterance
                if !speech.isEmpty {
                    record(screen, "ready", speech)
                    return
                }
            } catch { errorText = error.localizedDescription }
            try await Task.sleep(for: .milliseconds(200))
        } while ContinuousClock.now < until
        record(screen, "startup timeout", errorText)
        throw NSError(domain: "Earshot.VoiceOverSetup", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "No initial speech on \(screen). \(errorText)"])
    }

    private func controls(_ screen: String, disabled: Bool) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("VoiceOver requires iOS 27") }
        let args = ["-speechMatrix"] + (disabled ? ["-durationOff", "-flatQueue"] : [])
        try await session(screen, args: args) { app in
            if screen == "episodeList" {
                let all = app.segmentedControls["Filter episodes"].buttons["All"]
                guard all.waitForExistence(timeout: 20) else { XCTFail("Setup: missing All filter"); return }
                all.tap()
            }
            @MainActor
            func row(_ title: String) -> XCUIElement {
                app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND NOT label BEGINSWITH %@", title, "Play ")).firstMatch
            }
            let unknown = row("Harbor lights")
            let target = row("Twilight crossing")
            guard app.collectionViews.firstMatch.waitForExistence(timeout: 15) else { XCTFail("Setup: missing list"); return }
            for _ in 0..<4 where !target.exists || !target.isHittable { app.swipeUp() }
            guard target.exists, unknown.exists, unknown.isHittable else { XCTFail("Setup: missing matrix episodes"); return }
            if screen == "queue" {
                XCTAssertEqual(app.staticTexts["Disney, 2 episodes"].exists, !disabled)
            }
            try await activateSpeech(screen)
            for element in [unknown, target] {
                let value = element.value as? String ?? ""
                record(screen, "snapshot", element.label + " | " + value)
                XCTAssertTrue(value.isEmpty, "No description or duration expected")
            }
            XCTAssertEqual(target.label.contains("Played"), !disabled)
            unknown.tap()
            let first = try await findSpeech(screen, containing: "Harbor lights", limit: 18)
            let second = try XCUIDevice.shared.voiceOverService.moveForward().utterance
            record(screen, disabled ? "duration disabled" : "played", second)
            XCTAssertTrue(hasName(second, "Twilight crossing"))
            XCTAssertEqual(second.localizedCaseInsensitiveContains("played"), !disabled)
            for speech in [first, second] {
                XCTAssertFalse(speech.localizedCaseInsensitiveContains("minute"))
                XCTAssertFalse(speech.localizedCaseInsensitiveContains("hour"))
            }
        }
    }

    func testLibraryControls() async throws { try await controls("episodeList", disabled: false) }
    func testQueueControls() async throws { try await controls("queue", disabled: false) }
    func testLibraryDisabled() async throws { try await controls("episodeList", disabled: true) }
    func testQueueDisabled() async throws { try await controls("queue", disabled: true) }

    func testDuplicateHeadings() async throws {
        try await checkQueueHeadings(distinct: false, reverseImmediately: false)
    }

    func testDuplicateHeadingsImmediate() async throws {
        try await checkQueueHeadings(distinct: false, reverseImmediately: true)
    }

    func testDistinctHeadingsImmediate() async throws {
        try await checkQueueHeadings(distinct: true, reverseImmediately: true)
    }

    private func checkQueueHeadings(distinct: Bool, reverseImmediately: Bool) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("VoiceOver requires iOS 27") }
        let second = distinct ? "Adventure" : "Disney"
        let args = ["-speechMatrix", "-headingPair"] + (distinct ? ["-distinctHeadings"] : [])
        try await session("queue", args: args) { app in
            let start = app.staticTexts["Double Tap, 1 episode"].firstMatch
            guard start.waitForExistence(timeout: 20) else { XCTFail("Setup: missing grouped Queue"); return }
            let headers = app.staticTexts.matching(identifier: "Disney, 2 episodes")
            XCTAssertEqual(headers.count, distinct ? 1 : 2)
            let other = app.staticTexts.matching(identifier: "\(second), 2 episodes")
            XCTAssertEqual(other.count, distinct ? 1 : 2)
            let firstY = headers.element(boundBy: 0).frame.midY
            let secondY = other.element(boundBy: distinct ? 0 : 1).frame.midY
            record("grouped queue", "heading centers", "\(start.frame.midY), \(firstY), \(secondY)")
            XCTAssertLessThan(start.frame.midY, firstY)
            XCTAssertLessThan(firstY, secondY)
            try await activateSpeech("queue")
            start.tap()
            // The tap can move focus before currentSpeech updates. A forward
            // move here would skip the heading and match its name on Opening.
            let vo = XCUIDevice.shared.voiceOverService
            let deadline = ContinuousClock.now + .seconds(8)
            var first = ""
            repeat {
                first = try vo.currentSpeech().utterance
                if first.hasPrefix("Double Tap, 1 episode") && first.localizedCaseInsensitiveContains("heading") {
                    break
                }
                try await Task.sleep(for: .milliseconds(120))
            } while ContinuousClock.now < deadline
            record("grouped queue", "initial heading", first)
            guard first.hasPrefix("Double Tap, 1 episode"), first.localizedCaseInsensitiveContains("heading") else {
                return XCTFail("Expected the Double Tap heading before traversal, heard \(first)")
            }
            // Sequential VoiceOver movement includes intervening episodes.
            // XCUIVoiceOverService cannot select the system Headings rotor.
            var path = ["Opening", "Disney", "Harbor lights", "Twilight crossing", second]
            if !reverseImmediately { path.append("Morning ferry") }
            for reverse in [false, true] {
                let expected = reverse ? Array((["Double Tap"] + Array(path.dropLast())).reversed()) : path
                for title in expected {
                    let output = reverse ? try vo.moveBackward() : try vo.moveForward()
                    let speech = output.utterance
                    record("grouped queue", reverse ? "backward" : "forward", speech)
                    XCTAssertTrue(hasName(speech, title), "Expected \(title), heard \(speech)")
                    let header = title == "Disney" || title == second || title == "Double Tap"
                    XCTAssertEqual(speech.localizedCaseInsensitiveContains("heading"), header)
                    if title == "Morning ferry" { XCTAssertTrue(hasDuration(speech)) }
                }
            }
        }
    }

    func testDetailUnknownDuration() async throws {
        try await verifySilentDetail("unknown", title: "Harbor lights")
    }

    func testDetailPlayedDuration() async throws {
        try await verifySilentDetail("played", title: "Twilight crossing")
    }

    func testDetailDurationDisabled() async throws {
        try await verifySilentDetail("disabled", title: "Twilight crossing", disabled: true)
    }

    private func verifySilentDetail(_ state: String, title: String, disabled: Bool = false) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("VoiceOver requires iOS 27") }
        let screen = "detail " + state
        let args = ["-speechMatrix"] + (disabled ? ["-durationOff"] : [])
        try await session("episodeList", args: args) { app in
            let all = app.segmentedControls["Filter episodes"].buttons["All"]
            guard all.waitForExistence(timeout: 20) else { XCTFail("Setup: missing filter"); return }
            all.tap()
            let row = app.buttons.matching(NSPredicate(
                format: "label CONTAINS %@ AND NOT label BEGINSWITH %@", title, "Play "
            )).firstMatch
            for _ in 0..<4 where !row.exists || !row.isHittable { app.swipeUp() }
            guard row.exists && row.isHittable else { XCTFail("Missing " + title); return }
            XCTAssertEqual(row.label.contains("Played"), state == "played")
            row.tap()
            let play = app.buttons["episode.detail.play"].firstMatch
            guard play.waitForExistence(timeout: 10) else { XCTFail("Missing detail Play"); return }
            XCTAssertTrue(play.label.contains(title))
            XCTAssertFalse(app.staticTexts["episode.detail.duration"].exists)
            let vo = XCUIDevice.shared.voiceOverService
            try vo.enable()
            let heading = app.staticTexts[title].firstMatch
            XCTAssertTrue(heading.waitForExistence(timeout: 5))
            heading.tap()
            let deadline = ContinuousClock.now + .seconds(15)
            var start = ""
            repeat {
                if let output = try? vo.currentSpeech().utterance { start = output }
                if hasName(start, title) { break }
                try await Task.sleep(for: .milliseconds(200))
            } while ContinuousClock.now < deadline
            record(screen, "title", start)
            guard hasName(start, title) else { XCTFail("No speech for the detail title"); return }
            var heard = [start]
            for _ in 0..<10 {
                let output = try vo.moveForward().utterance
                heard.append(output)
                record(screen, "forward", output)
                if output.contains("Show notes") { break }
            }
            XCTAssertTrue(heard.contains { $0.contains("Play") && $0.contains(title) })
            XCTAssertTrue(heard.last?.contains("Show notes") == true, "Incomplete detail traversal")
            for speech in heard {
                XCTAssertNil(speech.range(of: #"(?i)\b(minutes?|mins?|hours?|hrs?|seconds?)\b"#,
                                          options: .regularExpression), speech)
            }
            XCTAssertFalse(app.buttons["Close player"].exists)
        }
    }

    func testEpisodeDetails() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("VoiceOver requires iOS 27") }
        try await session("episodeList") { app in
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Queued, #166")).firstMatch
            guard app.collectionViews.firstMatch.waitForExistence(timeout: 20) else { XCTFail("Setup: list missing"); return }
            for _ in 0..<4 where !row.exists || !row.isHittable { app.swipeUp() }
            guard row.exists && row.isHittable else { XCTFail("Setup: missing #166"); return }
            row.tap()
            let play = app.buttons["episode.detail.play"].firstMatch
            guard play.waitForExistence(timeout: 10) else { XCTFail("Detail sheet did not open"); return }
            XCTAssertTrue(play.label.hasPrefix("Play ") && play.label.contains("Passkey"))
            XCTAssertTrue(app.staticTexts["Show notes"].exists)
            let duration = app.staticTexts["episode.detail.duration"].firstMatch
            XCTAssertTrue(duration.exists, "The detail pane should expose duration separately from Play")
            try await activateSpeech("detail")
            let vo = XCUIDevice.shared.voiceOverService
            @MainActor
            func focusedSpeech(_ expected: (String) -> Bool) async throws -> String {
                let deadline = ContinuousClock.now + .seconds(8)
                var current = ""
                repeat {
                    if let speech = try? vo.currentSpeech().utterance { current = speech }
                    if expected(current) { break }
                    try await Task.sleep(for: .milliseconds(200))
                } while ContinuousClock.now < deadline
                return current
            }
            if duration.exists {
                duration.tap()
                let time = try await focusedSpeech { self.hasDuration($0) }
                record("detail", "duration", time)
                XCTAssertTrue(hasDuration(time))
            }
            play.tap()
            let spoken = try await focusedSpeech { $0.contains("Play") && $0.contains("Passkey") }
            record("detail", "Play button", spoken)
            XCTAssertTrue(spoken.contains("Play") && spoken.contains("Passkey"))
            XCTAssertFalse(app.buttons["Close player"].exists)
        }
    }
}

@MainActor
final class EarshotSurfaceTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EARSHOT_SPEECH"] == "1")
        continueAfterFailure = false
    }

    private func launch(_ screen: String, extra: [String] = []) {
        // The screenshot destination named "settings" opens Downloads settings.
        let initial = ["inbox", "settings"].contains(screen) ? "queue" : screen
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", initial,
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
        if screen != initial {
            // Enter after seeding so the initial Inbox snapshot includes the fixture.
            XCTAssertTrue(button("#166").waitForExistence(timeout: 25))
            app.tabBars.buttons[screen == "inbox" ? "Inbox" : "Settings"].firstMatch.tap()
            if screen == "settings" && extra.isEmpty {
                let link = app.buttons["Accessibility"].firstMatch
                for _ in 0..<3 where !link.isHittable { app.swipeUp() }
            }
        }
    }

    private func button(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func check(_ item: XCUIElement, _ role: XCUIElement.ElementType,
                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(item.waitForExistence(timeout: 20), "Missing \(role)", file: file, line: line)
        XCTAssertEqual(item.elementType, role, file: file, line: line)
        XCTAssertFalse(item.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       "Missing accessible name", file: file, line: line)
        XCTAssertTrue(item.isEnabled && item.isHittable, "Unavailable \(item.label)", file: file, line: line)
        print("AX351 | \(UIDevice.current.systemVersion) | \(name) | snapshot | \(item.label) | \(item.value ?? "-")")
    }

    // These tests retain visual evidence alongside XCUI frames. A full accessible
    // name alone cannot tell us whether the glyphs actually fit.
    func testRenderedIntermediate() { captureRendered("XXXL") }
    func testRenderedAccessibility() { captureRendered("AccessibilityM") }
    func testRenderedLargest() { captureRendered("AccessibilityXXXL") }

    func testVisibleGeometry() {
        for screen in ["episodeList", "settings"] {
            launch(screen)
            let anchor = screen == "settings" ? "Accessibility" : "Podcast settings"
            XCTAssertTrue(button(anchor).waitForExistence(timeout: 15))
            for step in 0...2 {
                if step > 0 {
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.80))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.46))
                    start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
                }
                captureLayout("geo-\(screen)-\(step)")
            }
            app.terminate()
        }
    }

    private func captureLayout(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "pic-" + name
        image.lifetime = .keepAlways
        add(image)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "tree-" + name
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func captureRendered(_ suffix: String) {
        let size = "UICTContentSizeCategory" + suffix
        let heights = listActionHeights(size: size)
        XCTAssertEqual(heights.count, 7)
        for screen in ["queue", "inbox", "downloads"] {
            launch(screen, extra: ["-UIPreferredContentSizeCategoryName", size])
            let field = app.searchFields["Search " + screen].firstMatch
            if !field.isHittable { app.swipeDown() }
            check(field, .searchField)
            captureLayout(suffix + "-" + screen)
            app.terminate()
        }
    }

    func testEpisodeBadgeWrapping() {
        for size in ["UICTContentSizeCategoryXXXL", "UICTContentSizeCategoryAccessibilityXXL"] {
            launch("episodeList", extra: ["-UIPreferredContentSizeCategoryName", size])
            let row = button("In Inbox, #169")
            for _ in 0..<6 where !row.exists || row.frame.midY > app.frame.maxY - 160 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                    .press(forDuration: 0.2,
                           thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.47)),
                           withVelocity: .slow, thenHoldForDuration: 0.3)
            }
            check(row, .button)
            let capture = XCTAttachment(screenshot: app.screenshot())
            capture.name = "Badge wrapping " + size
            capture.lifetime = .keepAlways
            add(capture)
            let placement = row.staticTexts["In Inbox"].firstMatch
            let duration = row.staticTexts["40 min left · 55 min total"].firstMatch
            guard placement.exists && duration.exists else {
                XCTFail("Missing episode badge layout in " + size)
                return
            }
            XCTAssertLessThanOrEqual(placement.frame.maxY, duration.frame.minY, size)
            XCTAssertGreaterThan(duration.frame.width, row.frame.width / 2, size)
            app.terminate()
        }
    }

    func testListActionsAtLargestText() {
        let standard = listActionHeights(size: "UICTContentSizeCategoryL")
        let largest = listActionHeights(size: "UICTContentSizeCategoryAccessibilityXXXL")
        XCTAssertEqual(standard.count, 7)
        for (name, height) in standard {
            XCTAssertGreaterThan(largest[name] ?? 0, height, "Expected a taller frame for " + name)
        }
    }

    private func listActionHeights(size: String) -> [String: CGFloat] {
        var heights: [String: CGFloat] = [:]
        for (screen, labels) in [
            ("library", ["Personal Audio"]),
            ("episodeList", ["Sort oldest to newest", "Play in this order"]),
            ("settings", ["Apple Watch Downloads", "Apple Watch Playback", "History & Stats"])
        ] {
            launch(screen, extra: ["-UIPreferredContentSizeCategoryName", size])
            if screen == "episodeList" {
                XCTAssertTrue(button("Podcast settings").waitForExistence(timeout: 15))
                let bar = app.navigationBars.firstMatch
                let headings = app.staticTexts.matching(NSPredicate(
                    format: "label == %@", "Technically Working"
                )).allElementsBoundByIndex
                let content = headings.filter { $0.frame.minY >= bar.frame.maxY && $0.isHittable }
                XCTAssertEqual(content.count, 1, "Expected one visible show title below the navigation bar")
                captureLayout(size + "-title")
            }
            for name in labels {
                let control = app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
                for _ in 0..<6 where !control.isHittable {
                    if control.exists && control.frame.midY < app.frame.midY {
                        app.swipeDown(velocity: .slow)
                    } else {
                        app.swipeUp(velocity: .slow)
                    }
                }
                if control.exists && control.frame.maxY > app.frame.maxY - 90 {
                    app.swipeUp(velocity: .slow)
                }
                check(control, .button)
                captureLayout(size + "-" + name)
                heights[name] = control.frame.height
                print("List size \(size) \(name) \(control.frame)")
            }
            if screen == "episodeList" {
                let count = app.staticTexts["5 unplayed episodes"].firstMatch
                for _ in 0..<3 where !count.exists || !count.isHittable { app.swipeUp(velocity: .slow) }
                XCTAssertTrue(count.exists && count.isHittable)
                captureLayout(size + "-count")
                heights["Count"] = count.frame.height
                print("List size \(size) Count \(count.frame)")
            }
            app.terminate()
        }
        return heights
    }

    func testSearchFieldsAtLargestText() {
        for screen in ["queue", "inbox", "downloads"] {
            launch(screen, extra: ["-UIPreferredContentSizeCategoryName",
                                   "UICTContentSizeCategoryAccessibilityXXXL"])
            let field = app.searchFields["Search \(screen)"].firstMatch
            if !field.isHittable { app.swipeDown() }
            check(field, .searchField)
            XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 5))
            let capture = XCTAttachment(screenshot: app.screenshot())
            capture.name = "Largest text \(screen)"
            capture.lifetime = .keepAlways
            add(capture)
            field.tap()
            field.typeText("Passkey")
            XCTAssertEqual(field.value as? String, "Passkey")
            app.terminate()
        }
    }

    func testEpisodePlayTargets() {
        for screen in ["queue", "inbox"] {
            launch(screen)
            let id = screen == "queue" ? "queue.row.play" : "episode.row.play"
            let targets = app.buttons.matching(identifier: id)
            XCTAssertTrue(targets.firstMatch.waitForExistence(timeout: 12))
            let buttons = targets.allElementsBoundByIndex
            XCTAssertEqual(buttons.count, 3)
            for button in buttons {
                let frame = button.frame
                print("Play target \(screen) \(frame)")
                XCTAssertTrue(button.isHittable)
                // CGRect subtraction at fractional origins can lose a few ulps.
                XCTAssertGreaterThanOrEqual(frame.width, 44 - 1e-9)
                XCTAssertGreaterThanOrEqual(frame.height, 44 - 1e-9)
            }
            app.terminate()
        }
    }

    func testInbox() {
        launch("inbox")
        check(button("#169"), .button)
        XCTAssertTrue(app.tabBars.buttons["Inbox"].firstMatch.isSelected)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '#169'")).count, 1)
    }

    func testUpgradeContrastControl() {
        launch("settings")
        let heading = app.staticTexts["Earshot Plus"].firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 10))
        let upgrade = app.buttons["Upgrade to Earshot Plus"].firstMatch
        check(upgrade, .button)
        XCTAssertLessThanOrEqual(heading.frame.maxY, upgrade.frame.minY + 0.5)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Upgrade contrast"
        capture.lifetime = .keepAlways
        add(capture)
        upgrade.tap()
        let sheet = app.navigationBars["Earshot Plus"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        let close = sheet.buttons["Close"].firstMatch
        check(close, .button)
        close.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        check(upgrade, .button)
    }

    func testSettings() {
        launch("settings")
        let link = app.buttons["Accessibility"].firstMatch
        check(link, .button)
        link.tap()
        let duration = app.switches["Duration or time remaining"].firstMatch
        check(duration, .switch)
        XCTAssertEqual(duration.value as? String, "1")
        // SwiftUI includes the label in the switch frame. Tap the trailing control.
        for expected in ["0", "1"] {
            duration.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: duration)
            wait(for: [changed], timeout: 5)
            print("AX351 | \(UIDevice.current.systemVersion) | settings | duration switch | \(duration.value ?? "-")")
        }
    }

    func testPlayer() {
        launch("nowPlaying")
        check(app.buttons["Close player"], .button)
        let controls = ["player.gobackward", "player.playPause", "player.goforward"].map { app.buttons[$0] }
        for control in controls {
            check(control, .button)
            XCTAssertGreaterThanOrEqual(min(control.frame.width, control.frame.height), 44)
        }
        XCTAssertFalse(controls[0].frame.intersects(controls[1].frame))
        XCTAssertFalse(controls[1].frame.intersects(controls[2].frame))
        // The spoken wrapper is separate from the actionable child in XCUI.
        let wrapper = app.otherElements["Chapter"].firstMatch
        XCTAssertTrue(wrapper.waitForExistence(timeout: 10))
        let chapter = wrapper.buttons["Getting your levels right so people hear you"].firstMatch
        check(chapter, .button)
        XCTAssertEqual(wrapper.value as? String, chapter.label)
        chapter.tap()
        let chapters = app.navigationBars["Chapters"].firstMatch
        XCTAssertTrue(chapters.waitForExistence(timeout: 10))
        chapters.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(chapters.waitForNonExistence(timeout: 10))
        app.buttons["Close player"].tap()
        check(button("Mini player, "), .button)
    }

    func testDownloads() {
        launch("downloads", extra: ["-downloadActivityTest"])
        let link = app.buttons["Download activity"].firstMatch
        check(link, .button)
        link.tap()
        let status = app.staticTexts["downloadActivitySummary"]
        check(status, .staticText)
        XCTAssertTrue(status.label.localizedCaseInsensitiveContains("failed"))
    }

    func testLibrary() {
        launch("library")
        check(app.buttons["Personal Audio"].firstMatch, .button)
        XCTAssertEqual(app.buttons["Personal Audio"].firstMatch.value as? String, "0 items")
        check(button("Technically Working"), .button)
        check(app.buttons["Discover podcasts"].firstMatch, .button)
    }

    func testDiscover() {
        launch("library")
        let discover = app.buttons["Discover podcasts"].firstMatch
        check(discover, .button)
        discover.tap()
        check(app.searchFields.firstMatch, .searchField)
        let browse = app.buttons["Browse categories"].firstMatch
        check(browse, .button)
        browse.tap()
        let fiction = app.buttons["Fiction"].firstMatch
        check(fiction, .button)
        fiction.tap()
        check(app.buttons["Top Fiction shows"].firstMatch, .button)
    }

    private func audit(_ screen: String, anchor: String) throws {
        launch(screen)
        XCTAssertTrue(button(anchor).waitForExistence(timeout: 25), "Audit setup: \(screen)")
        // Capture the seeded hierarchy before XCTest probes different sizes.
        // A later snapshot can lose the identity of recycled list cells.
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "Before audit " + screen
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        continueAfterFailure = true
        try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription,
                                                .elementDetection, .dynamicType, .textClipped, .trait]) { issue in
            let detail = issue.detailedDescription.replacingOccurrences(of: "\n", with: " ")
            let element = issue.element?.debugDescription.split(separator: "\n").first.map(String.init)
            print("AX351 | \(screen) | audit | \(issue.compactDescription) | \(detail) | \(element ?? "unspecified element")")
            // Keep native failures, screenshots and inspection metadata.
            return false
        }
    }

    func testAuditLibrary() throws { try audit("library", anchor: "Personal Audio") }
    func testAuditEpisodeList() throws { try audit("episodeList", anchor: "Podcast settings") }
    func testAuditQueue() throws { try audit("queue", anchor: "#166") }
    func testAuditInbox() throws { try audit("inbox", anchor: "#169") }
    func testAuditDownloads() throws { try audit("downloads", anchor: "Download activity") }
    func testAuditPlayer() throws { try audit("nowPlaying", anchor: "Close player") }
    func testAuditSettings() throws { try audit("settings", anchor: "Accessibility") }
}

@MainActor
final class DiscoverRouteTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        guard #available(iOS 27, *) else { return }
        let vo = XCUIDevice.shared.voiceOverService
        let initial = vo.isEnabled
        addTeardownBlock { @MainActor in
            let service = XCUIDevice.shared.voiceOverService
            if service.isEnabled != initial {
                if initial { try service.enable() } else { try service.disable() }
            }
        }
        if initial { try vo.disable() }
    }

    private func open(_ app: XCUIApplication, _ name: String) {
        let item = app.buttons[name].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 15), name)
        XCTAssertTrue(item.isHittable, name)
        item.tap()
    }

    private func benchmark(held: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest", "-previewPagingTest"]
        app.launch()
        XCTAssertTrue(app.buttons["Refresh library"].waitForExistence(timeout: 30))
        if held {
            open(app, "Refresh library")
            XCTAssertTrue(app.buttons["Refreshing library"].waitForExistence(timeout: 10))
        }
        app.tabBars.buttons["Inbox"].firstMatch.tap()
        XCTAssertTrue(app.tabBars.buttons["Inbox"].firstMatch.isSelected)
        let discover = app.buttons["Discover podcasts"]
        let direct = discover.firstMatch.exists
        let start = ProcessInfo.processInfo.systemUptime
        XCTAssertTrue(direct, "Direct entry must be present")
        open(app, "Discover podcasts")
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(app.searchFields.firstMatch.isHittable)
        let ready = ProcessInfo.processInfo.systemUptime
        print("DISC held=\(held) direct=\(direct) entry=\(ready - start)")
        open(app, "Browse categories")
        open(app, "Fiction")
        let chart = ProcessInfo.processInfo.systemUptime
        open(app, "Top Fiction shows")
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fixture show 0")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        XCTAssertTrue(first.isHittable)
        let end = ProcessInfo.processInfo.systemUptime
        print("DISC held=\(held) direct=\(direct) chart=\(end - chart) total=\(end - start)")
    }

    func testDiscoverBenchmarkIdle() { benchmark(held: false) }
    func testDiscoverBenchmarkRefresh() { benchmark(held: true) }

    private func launch(_ origin: String, large: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue", "-previewPagingTest"]
        if large {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        XCTAssertTrue(app.buttons["Select episodes"].waitForExistence(timeout: 25))
        if origin != "Queue" { app.tabBars.buttons[origin].firstMatch.tap() }
        XCTAssertTrue(app.tabBars.buttons[origin].firstMatch.isSelected)
        return app
    }

    private func enter(_ app: XCUIApplication) {
        let links = app.buttons.matching(identifier: "Discover podcasts")
        XCTAssertTrue(links.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(links.count, 1)
        open(app, "Discover podcasts")
        XCTAssertTrue(app.navigationBars["Discover podcasts"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.searchFields.firstMatch.isHittable)
        XCTAssertTrue(app.buttons["Browse categories"].exists)
    }

    private func back(_ app: XCUIApplication, origin: String) {
        // Active native search temporarily replaces the navigation bar.
        let button = app.navigationBars.buttons["BackButton"].firstMatch
        if !button.exists {
            let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Cancel"])).firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 5), app.debugDescription)
            close.tap()
        }
        XCTAssertTrue(button.waitForExistence(timeout: 10), app.debugDescription)
        button.tap()
        XCTAssertTrue(app.buttons["Discover podcasts"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Discover podcasts"].exists)
        XCTAssertTrue(app.tabBars.buttons[origin].firstMatch.isSelected)
    }

    func testInboxReturn() {
        let app = launch("Inbox")
        enter(app)
        back(app, origin: "Inbox")
        XCTAssertTrue(app.buttons["Inbox options"].exists)
    }

    func testFilteredSelectedQueueNestedReturn() async throws {
        try await nestedReturn(speech: false)
    }

    func testNestedQueueVoiceOverReturn() async throws {
        try await nestedReturn(speech: true)
    }

    private func nestedReturn(speech: Bool) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("VoiceOver service requires iOS 27") }
        let vo = XCUIDevice.shared.voiceOverService
        @MainActor
        func utterance(_ stage: String, _ target: String) async throws -> String {
            let deadline = ContinuousClock.now + .seconds(8)
            var last = ""
            repeat {
                if let text = try? vo.currentSpeech().utterance { last = text }
                if !last.isEmpty && last.contains(target) { break }
                try await Task.sleep(for: .milliseconds(200))
            } while ContinuousClock.now < deadline
            print("DISC nested \(stage) \(last)")
            return last
        }
        @MainActor
        func activate(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 12) && element.isHittable)
            element.tap()
            if speech { element.doubleTap() }
        }
        let app = launch("Queue")
        let search = app.searchFields["Search queue"].firstMatch
        if !search.isHittable { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 8), app.debugDescription)
        search.tap()
        search.typeText("Passkey\n")
        let kept = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "#166")).firstMatch
        let excluded = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "#165")).firstMatch
        XCTAssertTrue(excluded.waitForNonExistence(timeout: 5))
        XCTAssertTrue(kept.isHittable)
        XCTAssertTrue(app.buttons["Select episodes"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        open(app, "Select episodes")
        kept.tap()
        let selected = app.buttons["Remove 1 episode from Queue"].firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        let trigger = app.buttons["Discover podcasts"].firstMatch
        if speech {
            try vo.enable()
            _ = try await utterance("ready", "Button")
            trigger.tap()
            let start = try await utterance("trigger", "Discover podcasts")
            XCTAssertTrue(start.contains("Discover podcasts"))
            trigger.doubleTap()
        } else {
            enter(app)
        }
        for name in ["Browse categories", "Fiction", "Top Fiction shows"] {
            activate(app.buttons[name].firstMatch)
        }
        let more = app.buttons["Load 25 more results"].firstMatch
        if speech {
            // One-finger swipes navigate with VoiceOver and do not scroll a List.
            let first = app.buttons["Fixture show 0"].firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 10))
            first.tap()
            var current = try await utterance("first", "Fixture show 0")
            for _ in 0..<30 where !current.contains("Load 25 more") {
                current = try vo.moveForward().utterance
            }
            print("DISC nested pagination \(current)")
            XCTAssertTrue(current.contains("Load 25 more"))
        } else {
            for _ in 0..<9 where !more.isHittable { app.swipeUp() }
        }
        XCTAssertTrue(more.isHittable)
        activate(more)
        let added = app.buttons["Fixture show 25"].firstMatch
        if speech {
            _ = try await utterance("after load", "Load")
            if !added.isHittable {
                for _ in 0..<28 {
                    let text = try vo.moveBackward().utterance
                    if text.contains("Fixture show 25") { break }
                }
            }
        } else {
            for _ in 0..<3 where !added.isHittable { app.swipeUp() }
        }
        XCTAssertTrue(added.isHittable, app.debugDescription)
        let y = added.frame.midY
        activate(added)
        XCTAssertTrue(app.navigationBars["Fixture show 25"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Follow"].firstMatch.waitForExistence(timeout: 10))
        let backButton = app.navigationBars.buttons["BackButton"].firstMatch
        activate(backButton)
        XCTAssertTrue(app.navigationBars["Fiction"].waitForExistence(timeout: 10))
        XCTAssertTrue(added.waitForExistence(timeout: 5) && added.isHittable, app.debugDescription)
        XCTAssertEqual(added.frame.midY, y, accuracy: 5)
        if speech {
            let focus = try await utterance("preview return", "Fixture show 25")
            XCTAssertTrue(focus.contains("Fixture show 25"), focus)
        }
        activate(backButton)
        XCTAssertTrue(app.navigationBars["Browse categories"].waitForExistence(timeout: 10))
        activate(backButton)
        XCTAssertTrue(app.buttons["Browse categories"].firstMatch.waitForExistence(timeout: 10))
        if speech {
            activate(backButton)
            XCTAssertTrue(trigger.waitForExistence(timeout: 10))
            let focus = try await utterance("outer return", "Discover podcasts")
            XCTAssertTrue(focus.contains("Discover podcasts") && focus.contains("Button"), focus)
        } else {
            back(app, origin: "Queue")
        }
        XCTAssertTrue(selected.isHittable, app.debugDescription)
        XCTAssertTrue(kept.isHittable)
        XCTAssertFalse(excluded.exists)
        XCTAssertEqual(search.value as? String, "Passkey")
    }

    func testQueueReturnWithSelection() {
        let app = launch("Queue")
        open(app, "Select episodes")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "#166")).firstMatch
        row.tap()
        let remove = app.buttons["Remove 1 episode from Queue"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        enter(app)
        back(app, origin: "Queue")
        XCTAssertTrue(remove.isHittable)
        XCTAssertTrue(row.isHittable)
    }

    func testDownloadsReturnAtLargestText() {
        let app = launch("Downloads", large: true)
        enter(app)
        back(app, origin: "Downloads")
        XCTAssertTrue(app.buttons["Download activity"].firstMatch.isHittable)
    }

    func testOneEntranceInEmptyLibrary() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-emptyDiscoverLibrary"]
        app.launch()
        let empty = app.staticTexts["No podcasts yet"].firstMatch
        XCTAssertTrue(empty.waitForExistence(timeout: 20))
        enter(app)
        back(app, origin: "Library")
        XCTAssertTrue(empty.exists)
    }

    func testLibraryReturnWithScroll() {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-heldRefreshUITest"]
        app.launch()
        XCTAssertTrue(app.buttons["Refresh library"].waitForExistence(timeout: 25))
        app.collectionViews.firstMatch.swipeUp()
        let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "ZZ Scale show"))
        guard let anchor = rows.allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.midY > 240 }) else {
            XCTFail("Expected a visible scale fixture"); return
        }
        let label = anchor.label
        let y = anchor.frame.midY
        enter(app)
        back(app, origin: "Library")
        let same = app.buttons[label].firstMatch
        XCTAssertTrue(same.isHittable)
        XCTAssertEqual(same.frame.midY, y, accuracy: 4)
    }

    func testSearchEmptyErrorAndRetry() {
        let app = launch("Downloads")
        enter(app)
        let field = app.searchFields.firstMatch
        field.tap()
        field.typeText("empty")
        XCTAssertTrue(app.staticTexts["No podcasts found in the directory."].waitForExistence(timeout: 10))
        field.buttons.firstMatch.tap()
        field.typeText("retry")
        let retry = app.buttons["Try Again"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Couldn't search the directory. Check your connection."].exists)
        retry.tap()
        XCTAssertTrue(app.buttons["Preview paging show"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(retry.exists)
    }

    func testAccessibilityReturn() async throws { try await voiceOverReturn("Inbox") }
    func testDownloadsVoiceOverReturn() async throws { try await voiceOverReturn("Downloads") }
    func testQueueVoiceOverReturn() async throws { try await voiceOverReturn("Queue") }
    func testLibraryVoiceOverReturn() async throws { try await voiceOverReturn("Library") }

    private func voiceOverReturn(_ origin: String) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("VoiceOver automation requires iOS 27") }
        let vo = XCUIDevice.shared.voiceOverService
        let app = launch(origin)
        try vo.enable()
        @MainActor
        func speech(_ stage: String, containing fragment: String) async throws -> String {
            let end = ContinuousClock.now + .seconds(12)
            var last = ""
            repeat {
                if let output = try? vo.currentSpeech().utterance { last = output }
                if !last.isEmpty && (fragment.isEmpty || last.contains(fragment)) { break }
                try await Task.sleep(for: .milliseconds(200))
            } while ContinuousClock.now < end
            print("DISC speech \(origin) \(stage) \(last)")
            XCTAssertFalse(last.isEmpty, "VoiceOver service silent at \(stage)")
            return last
        }
        _ = try await speech("startup", containing: "")
        let link = app.buttons["Discover podcasts"].firstMatch
        link.tap()
        let trigger = try await speech("trigger", containing: "Discover podcasts")
        XCTAssertTrue(trigger.contains("Discover podcasts"))
        link.doubleTap()
        let bar = app.navigationBars["Discover podcasts"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        let landing = try await speech("landing", containing: "Heading")
        XCTAssertTrue(landing.contains("Discover podcasts") && landing.contains("Heading"))
        let back = bar.buttons["BackButton"].firstMatch
        back.tap()
        back.doubleTap()
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        let returned = try await speech("return", containing: "Discover podcasts")
        XCTAssertTrue(returned.contains("Discover podcasts") && returned.contains("Button"))
    }
}

#if EARSHOT_NAVIGATION_PREVIEW
@MainActor
final class NavigationPreviewUITests: XCTestCase {
    private let app = XCUIApplication()
    private var tabs: XCUIElementQuery { app.tabBars.buttons }
    override func setUp() async throws {
        try await super.setUp()
        if #available(iOS 27, *) {
            let service = XCUIDevice.shared.voiceOverService
            let wasEnabled = service.isEnabled
            if wasEnabled { try service.disable() }
            addTeardownBlock { @MainActor in
                let service = XCUIDevice.shared.voiceOverService
                if service.isEnabled != wasEnabled {
                    if wasEnabled { try service.enable() } else { try service.disable() }
                }
            }
        }
    }

    private let standard = ["Inbox", "Queue", "Library", "Discover", "Navigate"]
    private let legacy = ["Inbox", "Queue", "Library", "Downloads", "Settings"]

    private func launch(_ extra: [String] = []) {
        continueAfterFailure = false
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library", "-previewPagingTest"] + extra
        app.launch()
        XCTAssertTrue(tabs["Library"].waitForExistence(timeout: 20))
    }

    private func capture(_ name: String) {
        let snapshot = XCTAttachment(string: app.debugDescription)
        snapshot.name = "Tree " + name
        snapshot.lifetime = .keepAlways
        add(snapshot)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func verifyTabs(_ names: [String]) {
        XCTAssertTrue(tabs[names.last!].waitForExistence(timeout: 10))
        let items = tabs.allElementsBoundByIndex
        print("NAV tabs", items.map { ($0.label, $0.value as? String ?? "") })
        XCTAssertEqual(items.map(\.label), names)
        XCTAssertFalse(tabs["More"].exists)
        if #available(iOS 27, *) {
            for item in items {
                let expected = ["Inbox", "Queue"].contains(item.label) ? "3 items" : ""
                XCTAssertEqual(item.value as? String ?? "", expected, item.label)
            }
        }
    }

    private func tap(_ name: String) {
        let button = app.buttons[name].firstMatch
        for _ in 0..<5 {
            if button.exists && button.isHittable { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(button.isHittable, name)
        button.tap()
    }

    private func toggle() {
        let control = app.switches["Navigation Preview"].firstMatch
        for _ in 0..<4 where !control.exists || !control.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(control.isHittable)
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
    }

    private func startPreview() {
        launch(["-earshot.navigationPreview.v1.enabled", "YES",
                "-earshot.navigationPreview.v1.order", "inbox,queue,library,discover"])
        verifyTabs(standard)
    }

    func testHiddenQueueRoute() {
        continueAfterFailure = false
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "queue",
                               "-earshot.navigationPreview.v1.enabled", "YES",
                               "-earshot.navigationPreview.v1.order", "library,discover"]
        app.launch()
        XCTAssertTrue(app.buttons["Select episodes"].waitForExistence(timeout: 20))
        verifyTabs(["Library", "Discover", "Navigate"])
        XCTAssertTrue(tabs["Navigate"].isSelected)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        tap("Library")
        XCTAssertTrue(tabs["Library"].isSelected)
    }

    func testLibraryShowPinAndEpisodeShortcut() throws {
        launch(["-earshot.navigationPreview.v1.enabled", "YES", "-showTextTest", "-freshShortcutFixture"])
        let show = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sample Stories")).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        show.press(forDuration: 1)
        tap("Pin to Tab Bar")
        tap("Replace Discover")
        let pin = tabs["Sample Stories"].firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 6))
        pin.tap()
        let episode = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", ".*River Episode 1([^0-9].*)?")).firstMatch
        for _ in 0..<4 where !episode.exists || !episode.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(episode.waitForExistence(timeout: 8))
        episode.tap()
        tap("Shortcuts")
        tap("Add to Navigate")
        tap("Back to episodes")
        tabs["Navigate"].tap()
        let shortcut = app.buttons["River Episode 1, Sample Stories"].firstMatch
        XCTAssertTrue(shortcut.waitForExistence(timeout: 6))
        if #available(iOS 27, *) {
            let vo = XCUIDevice.shared.voiceOverService
            try vo.enable()
            defer { try? vo.disable() }
            shortcut.tap()
            let speech = try vo.currentSpeech().utterance
            print("LINK SPEECH", speech)
            XCTAssertTrue(speech.contains("River Episode 1") && speech.contains("Sample Stories") && speech.contains("Actions available"), speech)
            shortcut.doubleTap()
        } else { shortcut.tap() }
        XCTAssertTrue(app.buttons["episode.detail.play"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["Close player"].exists)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        shortcut.press(forDuration: 1)
        tap("Remove from Navigate")
        XCTAssertTrue(shortcut.waitForNonExistence(timeout: 6))
        tap("Manage Tabs")
        tap("Unpin Sample Stories")
        tap("Restore Default Tabs")
        tap("Done")
        tabs["Library"].tap()
        XCTAssertTrue(show.waitForExistence(timeout: 6))
    }

    func testLibraryFolderShortcutOpensLiveFolder() {
        launch(["-earshot.navigationPreview.v1.enabled", "YES", "-folderRunTest", "-freshShortcutFixture"])
        tap("Folders")
        let folder = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Folder path: Backlog test")).firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 8))
        folder.press(forDuration: 1)
        tap("Add to Navigate")
        tabs["Navigate"].tap()
        tap("Backlog test")
        XCTAssertTrue(app.buttons["Folder test show"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        app.buttons["Backlog test"].firstMatch.press(forDuration: 1)
        tap("Remove from Navigate")
        XCTAssertTrue(app.buttons["Backlog test"].firstMatch.waitForNonExistence(timeout: 5))
        tabs["Library"].tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 6))
    }

    func testLocalListeningPlaceShortcuts() throws {
        launch(["-earshot.navigationPreview.v1.enabled", "YES", "-freshShortcutFixture"])
        tabs["Navigate"].tap()
        tap("Settings")
        tap("Listening Places")
        tap("Add to Navigate")
        for _ in 0..<2 { app.navigationBars.buttons["BackButton"].firstMatch.tap() }
        tap("Listening Places")
        let place = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "#169")).firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 8))
        if #available(iOS 27, *) {
            let vo = XCUIDevice.shared.voiceOverService
            try vo.enable()
            defer { try? vo.disable() }
            place.tap()
            let speech = try vo.currentSpeech().utterance
            print("PLACE SPEECH", speech)
            XCTAssertTrue(speech.contains("Technically Working") && speech.contains("Actions available"), speech)
        }
        place.press(forDuration: 1)
        tap("Pin to Tab Bar")
        tap("Replace Discover")
        let pin = tabs.matching(NSPredicate(format: "label CONTAINS %@", "#169")).firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 6))
        pin.tap()
        XCTAssertTrue(app.buttons["episode.detail.play"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["episode.detail.duration"].exists)
        XCTAssertFalse(app.buttons["player.playPause"].exists)
        tap("Shortcuts")
        XCTAssertTrue(app.buttons["Unpin from Tab Bar"].firstMatch.waitForExistence(timeout: 5))
        tap("Unpin from Tab Bar")
        XCTAssertTrue(pin.waitForNonExistence(timeout: 6))
        tabs["Navigate"].tap()
        if !place.exists { tap("Listening Places") }
        XCTAssertTrue(place.waitForExistence(timeout: 8))
        tap("Remove from Navigate")
        tap("Manage Tabs")
        tap("Restore Default Tabs")
        tap("Done")
        verifyTabs(standard)
    }

    func testVoiceOverOpensSameSearchShowAfterFollow() throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator speech") }
        launch(["-earshot.navigationPreview.v1.enabled", "YES", "-freshShortcutFixture"])
        tap("Discover podcasts")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Preview paging")
        let row = app.buttons["Preview paging show"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let vo = XCUIDevice.shared.voiceOverService
        for followed in [false, true] {
            if followed {
                row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
                XCTAssertTrue((row.value as? String)?.contains("Following") == true)
            }
            try vo.enable()
            defer { try? vo.disable() }
            row.tap()
            let speech = try vo.currentSpeech().utterance
            print("SHOW FOLLOWED", followed, speech)
            XCTAssertTrue(speech.contains("Preview paging show"), speech)
            row.doubleTap()
            XCTAssertTrue(app.navigationBars["Preview paging show"].waitForExistence(timeout: 8))
            XCTAssertFalse(app.buttons["player.playPause"].exists)
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mini player")).firstMatch.exists)
            if !followed {
                try vo.disable()
                app.navigationBars.buttons["BackButton"].firstMatch.tap()
                XCTAssertTrue(row.waitForExistence(timeout: 8))
            }
        }
    }

    func testOptionalNowPlayingPinAndRestore() {
        launch(["-earshot.navigationPreview.v1.enabled", "YES"])
        tabs["Navigate"].tap()
        tap("Settings")
        tap("Manage Tabs")
        tap("Restore Default Tabs")
        app.swipeDown()
        tap("Unpin Discover")
        tap("Pin Now Playing")
        tap("Done")
        verifyTabs(["Inbox", "Queue", "Library", "Now Playing", "Navigate"])
        tabs["Now Playing"].tap()
        XCTAssertTrue(app.staticTexts["Nothing Playing"].waitForExistence(timeout: 8))
        XCTAssertTrue(tabs["Now Playing"].isSelected)
        XCTAssertFalse(app.buttons["player.playPause"].exists)
        tabs["Navigate"].tap()
        if app.navigationBars["Settings"].exists { app.navigationBars.buttons["BackButton"].firstMatch.tap() }
        tap("Manage Tabs")
        tap("Unpin Now Playing")
        tap("Done")
        verifyTabs(["Inbox", "Queue", "Library", "Navigate"])
        tap("Now Playing")
        XCTAssertTrue(app.staticTexts["Nothing Playing"].waitForExistence(timeout: 8))
        tap("Done")
        tap("Manage Tabs")
        tap("Restore Default Tabs")
        tap("Done")
        verifyTabs(standard)
    }

    func testNowPlayingTabKeepsPlaybackAcrossTabChanges() throws {
        launch(["-earshot.navigationPreview.v1.enabled", "YES",
                "-showTextTest", "-showTextMini", "-longSilentPlayerTest"])
        tabs["Navigate"].tap()
        tap("Manage Tabs")
        tap("Restore Default Tabs")
        app.swipeDown()
        tap("Unpin Discover")
        tap("Pin Now Playing")
        tap("Done")
        let tab = tabs["Now Playing"].firstMatch
        tab.tap()
        let play = app.buttons["player.playPause"].firstMatch
        let position = app.descendants(matching: .any).matching(identifier: "player.position").firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertEqual(play.label, "Play")
        XCTAssertTrue(app.buttons["player.gobackward"].isHittable)
        XCTAssertTrue(app.buttons["player.goforward"].isHittable)
        let start = try XCTUnwrap(position.value as? String)
        app.buttons["player.goforward"].tap()
        let afterSkip = try XCTUnwrap(position.value as? String)
        XCTAssertNotEqual(start, afterSkip)
        play.tap()
        tabs["Navigate"].tap()
        tap("Manage Tabs")
        tap("Edit")
        tap("Move Left, Now Playing")
        tap("Done")
        XCTAssertEqual(tabs.allElementsBoundByIndex.map(\.label), ["Inbox", "Queue", "Now Playing", "Library", "Navigate"])
        tab.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertEqual(play.label, "Pause")
        play.tap()
        let paused = try XCTUnwrap(position.value as? String)
        print("PLAYER CLOCK", start, afterSkip, paused)
        XCTAssertNotEqual(start, paused)
        XCTAssertNotEqual(afterSkip, paused)
        XCTAssertEqual(play.label, "Play")
        tabs["Library"].tap()
        tab.tap()
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        XCTAssertEqual(position.value as? String, paused)
        XCTAssertEqual(play.label, "Play")
        tabs["Navigate"].tap()
        tap("Manage Tabs")
        tap("Restore Default Tabs")
        tap("Done")
    }

    func testNowPlayingTabSeekAndVoiceOverTransport() throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator VoiceOver") }
        launch(["-earshot.navigationPreview.v1.enabled", "YES",
                "-earshot.navigationPreview.v1.order", "inbox,queue,library,nowPlaying",
                "-showTextTest", "-showTextMini", "-longSilentPlayerTest"])
        tabs["Now Playing"].tap()
        let position = app.descendants(matching: .any).matching(identifier: "player.position").firstMatch
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let value = try XCTUnwrap(position.value as? String)
        XCTAssertTrue(value.contains("1 minute"), value)
        let vo = XCUIDevice.shared.voiceOverService
        try vo.enable()
        defer { try? vo.disable() }
        position.tap()
        let time = try vo.currentSpeech().utterance
        print("PLAYER SEEK", time)
        XCTAssertTrue(time.contains("Playback position") && time.contains(value), time)
        let play = app.buttons["player.playPause"].firstMatch
        play.tap()
        play.doubleTap()
        XCTAssertEqual(play.label, "Pause")
        let playing = try vo.currentSpeech().utterance
        print("PLAYER ACTIVE", playing)
        // RootView announces the state separately from the control's next action.
        XCTAssertTrue(playing == "Playing" || playing.contains("Pause"), playing)
        play.doubleTap()
        XCTAssertEqual(play.label, "Play")
        let paused = try vo.currentSpeech().utterance
        print("PLAYER PAUSED", paused)
        XCTAssertTrue(paused == "Paused" || paused.contains("Play"), paused)
        let next = try vo.moveForward().utterance
        let previous = try vo.moveBackward().utterance
        print("PLAYER NEIGHBORS", next, previous)
        XCTAssertTrue(next.contains("Skip forward"), next)
        XCTAssertTrue(previous.contains("Play"), previous)
        let notes = app.buttons["Show notes"].firstMatch
        notes.tap()
        notes.doubleTap()
        XCTAssertTrue(app.navigationBars["Show notes"].waitForExistence(timeout: 5))
        let done = app.buttons["Done"].firstMatch
        done.tap()
        done.doubleTap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertEqual(play.label, "Play")
    }

    func testNowPlayingTabVoiceOverAndMiniPlayer() throws {
        launch(["-earshot.navigationPreview.v1.enabled", "YES",
                "-earshot.navigationPreview.v1.order", "inbox,queue,library,nowPlaying",
                "-showTextTest", "-showTextMini", "-longSilentPlayerTest"])
        let tab = tabs["Now Playing"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        if #available(iOS 27, *) {
            let vo = XCUIDevice.shared.voiceOverService
            try vo.enable()
            defer { try? vo.disable() }
            tab.tap()
            let speech = try vo.currentSpeech().utterance
            print("PLAYER TAB", speech)
            XCTAssertTrue(speech.contains("Now Playing") && speech.contains("Tab"), speech)
            tab.doubleTap()
            XCTAssertTrue(app.buttons["player.playPause"].waitForExistence(timeout: 8))
            tab.tap()
            let selected = try vo.currentSpeech().utterance
            print("PLAYER SELECTED", selected)
            XCTAssertTrue(selected.localizedCaseInsensitiveContains("selected"), selected)
        } else { tab.tap() }
        XCTAssertTrue(tab.isSelected)
        XCTAssertFalse(app.buttons["Close player"].exists)
        let play = app.buttons["player.playPause"].firstMatch
        XCTAssertEqual(play.label, "Play")
        let position = app.descendants(matching: .any).matching(identifier: "player.position").firstMatch
        XCTAssertTrue(position.exists)
        tap("Show notes")
        XCTAssertTrue(app.navigationBars["Show notes"].waitForExistence(timeout: 5))
        tap("Done")
        tabs["Library"].tap()
        let mini = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mini player, ")).firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 8))
        mini.tap()
        tap("Close player")
        tab.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertEqual(play.label, "Play")
    }

    func testNavigateActionOrderFromSettings() throws {
        startPreview()
        tabs["Navigate"].tap()
        tap("Settings")
        tap("Navigate Actions")
        tap("Downloads")
        tap("Restore Default Actions")
        tap("Move Up, Manage Navigate")
        XCTAssertTrue(app.buttons["Move Down, Manage Navigate"].waitForExistence(timeout: 5))
        if #available(iOS 27, *) {
            let vo = XCUIDevice.shared.voiceOverService
            try vo.enable()
            defer { try? vo.disable() }
            app.staticTexts["Manage Navigate"].firstMatch.tap()
            let speech = try vo.currentSpeech().utterance
            XCTAssertTrue(speech.contains("Manage Navigate") && speech.contains("1 of 2") && speech.contains("Actions available"), speech)
            let next = try vo.moveForward().utterance
            XCTAssertTrue(next.contains("Download Settings") && next.contains("2 of 2"), next)
        }
        app.terminate()
        startPreview()
        tabs["Navigate"].tap()
        let downloads = app.buttons["Downloads"].firstMatch
        XCTAssertTrue(downloads.waitForExistence(timeout: 8))
        downloads.press(forDuration: 1)
        let settings = app.buttons["Download Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        let manage = app.buttons.matching(identifier: "Manage Navigate").allElementsBoundByIndex
        XCTAssertTrue(manage.contains { $0.isHittable && $0.frame.midY < settings.frame.midY })
        settings.tap()
        XCTAssertTrue(app.switches["Download on Wi-Fi only"].firstMatch.waitForExistence(timeout: 6))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        verifyTabs(standard)
        tap("Settings")
        tap("Navigate Actions")
        tap("Downloads")
        tap("Restore Default Actions")
        XCTAssertTrue(app.buttons["Move Up, Manage Navigate"].waitForExistence(timeout: 5))
    }

    func testManageNavigateFromSettingsKeepsTabsAndEditorOrdersSeparate() throws {
        startPreview()
        tabs["Navigate"].tap()
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        if #available(iOS 27, *) {
            let button = app.buttons["Manage Navigate"].firstMatch
            for _ in 0..<4 where !button.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(button.isHittable)
            let vo = XCUIDevice.shared.voiceOverService
            try vo.enable()
            defer { try? vo.disable() }
            button.tap()
            let speech = try vo.currentSpeech().utterance
            XCTAssertTrue(speech.contains("Manage Navigate"), speech)
            button.doubleTap()
        } else {
            tap("Manage Navigate")
        }
        XCTAssertTrue(app.navigationBars["Manage Navigate"].waitForExistence(timeout: 5))
        tap("Restore Navigate Order")
        app.swipeDown()
        tap("Edit")
        tap("Move Up, Queue")
        tap("Done")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        verifyTabs(standard)
        tap("Manage Navigate")
        tap("Edit")
        XCTAssertFalse(app.buttons["Move Up, Queue"].exists)
        XCTAssertTrue(app.buttons["Move Up, Inbox"].exists)
        tap("Restore Navigate Order")
        tap("Done")
        verifyTabs(standard)
    }

    func testEnableEditRestoreAndDisable() {
        launch()
        verifyTabs(legacy)
        tabs["Settings"].tap()
        toggle()
        verifyTabs(standard)
        capture("Default pins")
        tabs["Navigate"].tap()
        tap("Manage Tabs")
        XCTAssertFalse(app.buttons["Right.inbox"].exists)
        tap("Edit")
        XCTAssertFalse(app.buttons["Move Left, Inbox"].exists)
        XCTAssertFalse(app.buttons["Move Right, Discover"].exists)
        XCTAssertFalse(app.buttons["Unpin Library"].exists)
        tap("Move Right, Inbox")
        tap("Done")
        verifyTabs(["Queue", "Inbox", "Library", "Discover", "Navigate"])
        capture("Moved")
        app.terminate()
        launch()
        verifyTabs(["Queue", "Inbox", "Library", "Discover", "Navigate"])
        tabs["Navigate"].tap()
        tap("Manage Tabs")
        tap("Unpin Queue")
        tap("Done")
        verifyTabs(["Inbox", "Library", "Discover", "Navigate"])
        capture("Unpinned")
        tap("Queue")
        XCTAssertTrue(app.navigationBars["Queue"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        tap("Manage Tabs")
        tap("Restore Default Tabs")
        tap("Done")
        verifyTabs(standard)
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        toggle()
        verifyTabs(legacy)
        // The prior scene was terminated. The fixture's legacy launch preference is Inbox.
        XCTAssertTrue(tabs["Inbox"].isSelected)
        app.terminate()
        launch()
        verifyTabs(legacy)
    }

    func testDiscoverRetainsSearchAndBack() {
        startPreview()
        tabs["Discover"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Preview paging")
        let result = app.buttons["Preview paging show"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        XCTAssertTrue(app.navigationBars["Preview paging show"].waitForExistence(timeout: 10))
        tabs["Library"].tap()
        tabs["Discover"].tap()
        XCTAssertTrue(app.navigationBars["Preview paging show"].waitForExistence(timeout: 8))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "Preview paging")
        tabs["Queue"].tap()
        tabs["Discover"].tap()
        capture("Restored query")
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "Preview paging")
    }

    func testBrowseAndFeedEntry() {
        startPreview()
        tabs["Discover"].tap()
        tap("Add by RSS URL")
        XCTAssertTrue(app.navigationBars["Add podcast"].waitForExistence(timeout: 8))
        tap("Cancel")
        for name in ["Browse categories", "Fiction", "Top Fiction shows"] { tap(name) }
        let more = app.buttons["Load 25 more results"].firstMatch
        for _ in 0..<9 where !more.isHittable { app.swipeUp() }
        more.tap()
        let added = app.buttons["Fixture show 25"].firstMatch
        for _ in 0..<3 where !added.isHittable { app.swipeUp() }
        let y = added.frame.midY
        added.tap()
        XCTAssertTrue(app.navigationBars["Fixture show 25"].waitForExistence(timeout: 10))
        tabs["Queue"].tap()
        tabs["Discover"].tap()
        XCTAssertTrue(app.navigationBars["Fixture show 25"].waitForExistence(timeout: 10))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Fiction"].waitForExistence(timeout: 8))
        XCTAssertTrue(added.isHittable)
        XCTAssertEqual(added.frame.midY, y, accuracy: 5)
    }

    func testNavigateSearchShortcut() {
        launch(["-earshot.navigationPreview.v1.enabled", "YES",
                "-earshot.navigationPreview.v1.order", "queue,library"])
        tabs["Navigate"].tap()
        // The hidden cold-launch Inbox may still be on Navigate's stack.
        if app.navigationBars["Inbox"].exists {
            app.navigationBars.buttons["BackButton"].firstMatch.tap()
        }
        tap("Search Podcasts")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText("Preview paging")
        let result = app.buttons["Preview paging show"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        XCTAssertTrue(app.navigationBars["Preview paging show"].waitForExistence(timeout: 8))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "Preview paging")
        tabs["Library"].tap()
        tabs["Navigate"].tap()
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "Preview paging")
        verifyTabs(["Queue", "Library", "Navigate"])
    }

    private func revealFirstPosition() {
        // Pulling down when the sheet is already at the top dismisses it.
        if !app.staticTexts["position.inbox"].firstMatch.isHittable { app.swipeDown() }
    }

    func testDragInEditorsKeepsNavigateSelected() {
        // Don't override the order via launch arguments. That higher priority
        // defaults domain masks changes while the editor is still presented.
        launch(["-earshot.navigationPreview.v1.enabled", "YES"])
        tabs["Navigate"].tap()
        for editor in ["Manage Tabs", "Manage Navigate"] {
            tap(editor)
            tap(editor == "Manage Tabs" ? "Restore Default Tabs" : "Restore Navigate Order")
            revealFirstPosition()
            let handle = app.descendants(matching: .any)["handle.inbox"].firstMatch
            XCTAssertFalse(handle.exists)
            tap("Edit")
            XCTAssertTrue(handle.waitForExistence(timeout: 5))
            let destination = app.descendants(matching: .any)["position.queue"].firstMatch
            handle.press(forDuration: 1.1, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0.8)
            let moved = app.descendants(matching: .any)["position.inbox"].firstMatch
            let changed = expectation(for: NSPredicate(format: "label CONTAINS %@", "Inbox, 2 of"), evaluatedWith: moved)
            wait(for: [changed], timeout: 6)
            tap("Finish Editing")
            XCTAssertFalse(handle.exists)
            tap("Done")
            XCTAssertTrue(tabs["Navigate"].isSelected)
            XCTAssertFalse(app.buttons.matching(NSPredicate(
                format: "label BEGINSWITH %@", "Mini player, "
            )).firstMatch.exists, "Moving a destination must not start playback")
            verifyTabs(["Queue", "Inbox", "Library", "Discover", "Navigate"])
        }

        app.terminate()
        launch(["-earshot.navigationPreview.v1.enabled", "YES"])
        verifyTabs(["Queue", "Inbox", "Library", "Discover", "Navigate"])
        tabs["Navigate"].tap()
        let list = app.collectionViews.firstMatch
        func checkList(queueFirst: Bool) {
            let queue = list.buttons["Queue"].firstMatch
            XCTAssertTrue(queue.waitForExistence(timeout: 6))
            XCTAssertEqual(queue.frame.midY < list.buttons["Inbox"].firstMatch.frame.midY, queueFirst)
        }
        checkList(queueFirst: true)
        tap("Manage Tabs")
        tap("Restore Default Tabs")
        tap("Done")
        verifyTabs(standard)
        checkList(queueFirst: true)
        tap("Manage Navigate")
        tap("Restore Navigate Order")
        tap("Done")
        checkList(queueFirst: false)
        verifyTabs(standard)
    }

    func testManageNavigateAndPersonalAudio() {
        startPreview()
        tabs["Navigate"].tap()
        tap("Manage Navigate")
        XCTAssertFalse(app.buttons["Left.queue"].exists)
        tap("Edit")
        XCTAssertFalse(app.buttons["Move Up, Inbox"].exists)
        tap("Move Up, Queue")
        tap("Done")
        func verifyOrder() {
            let inbox = app.buttons["Inbox"].firstMatch
            let queue = app.buttons["Queue"].firstMatch
            XCTAssertTrue(queue.waitForExistence(timeout: 6))
            let list = app.collectionViews.firstMatch
            XCTAssertLessThan(list.buttons["Queue"].firstMatch.frame.midY, list.buttons["Inbox"].firstMatch.frame.midY)
            XCTAssertTrue(inbox.exists)
            verifyTabs(standard)
        }
        verifyOrder()
        app.terminate()
        startPreview()
        tabs["Navigate"].tap()
        verifyOrder()
        tap("Personal Audio")
        XCTAssertTrue(app.navigationBars["Personal Audio"].waitForExistence(timeout: 8))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        tap("Manage Navigate")
        tap("Restore Navigate Order")
        tap("Done")
        verifyTabs(standard)
    }

    func testUnpinnedSearchAndSettings() {
        launch(["-earshot.navigationPreview.v1.enabled", "YES",
                "-earshot.navigationPreview.v1.order", "library,queue,inbox"])
        tabs["Navigate"].tap()
        tap("Discover")
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
        if app.buttons["Close"].firstMatch.isHittable { app.buttons["Close"].firstMatch.tap() }
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        verifyTabs(["Library", "Queue", "Inbox", "Navigate"])
    }

    func testManageTabsSingleStops() throws {
        try checkPinRows(settings: false)
    }

    func testSettingsSingleStopsInEdit() throws {
        try checkPinRows(settings: true)
    }

    private func checkPinRows(settings: Bool) throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator speech") }
        let vo = XCUIDevice.shared.voiceOverService
        let original = vo.isEnabled
        if original { try vo.disable() }
        defer { if original { try? vo.enable() } else { try? vo.disable() } }
        launch(["-earshot.navigationPreview.v1.enabled", "YES", "-traceTabFocus"])
        tabs["Navigate"].tap()
        if settings { tap("Settings") }
        tap("Manage Tabs")
        tap("Restore Default Tabs")
        app.swipeDown()
        XCTAssertFalse(app.buttons["Unpin Library"].exists)
        XCTAssertFalse(app.buttons["Pin Downloads"].firstMatch.isEnabled)
        let full = app.staticTexts["available.downloads"].firstMatch
        XCTAssertTrue((full.value as? String)?.contains("Unpin another tab first") == true)
        tap("Unpin Queue")
        XCTAssertTrue(app.buttons["Pin Queue"].firstMatch.isEnabled)
        tap("Pin Queue")
        tap("Unpin Queue")
        if settings {
            app.swipeDown()
            tap("Edit")
        }
        try vo.enable()
        let item = app.staticTexts["position.inbox"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        let initial = try vo.currentSpeech().utterance
        print("PIN first", initial)
        XCTAssertTrue(initial.contains("Inbox") && initial.contains("Actions available"))
        item.doubleTap()
        XCTAssertTrue(item.exists, "Default activation must not unpin")
        item.tap()
        for name in ["Library", "Discover", "Other destinations", "Queue", "Downloads", "Settings", "Personal Audio", "Now Playing"] {
            let next = try vo.moveForward().utterance
            print("PIN next", next)
            XCTAssertTrue(next.contains(name), next)
            if ["Queue", "Downloads", "Settings", "Personal Audio", "Now Playing"].contains(name) {
                XCTAssertTrue(next.contains("Actions available") && next.contains("Not pinned"), next)
            }
        }
        XCTAssertFalse(app.buttons["Unpin Inbox"].exists)
        XCTAssertFalse(app.buttons["Pin Queue"].exists)
        XCTAssertFalse(app.buttons["Right.inbox"].exists)
        try vo.disable()
        if settings { tap("Finish Editing") }
        tap("Restore Default Tabs")
        tap("Done")
        verifyTabs(standard)
    }

    func testVoiceOverMove() async throws {
        try await exerciseQueueActions(settings: false)
    }

    func testSettingsVoiceOverMoves() async throws {
        try await exerciseQueueActions(settings: true)
    }

    private func exerciseQueueActions(settings: Bool) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator speech") }
        let vo = XCUIDevice.shared.voiceOverService
        let original = vo.isEnabled
        if original { try vo.disable() }
        defer { if original { try? vo.enable() } else { try? vo.disable() } }
        launch(["-earshot.navigationPreview.v1.enabled", "YES", "-traceTabFocus", "-exerciseQueueActions"])
        tabs["Navigate"].tap()
        if settings { tap("Settings") }
        tap("Manage Tabs")
        tap("Restore Default Tabs")
        app.swipeDown()
        if settings { tap("Edit") }
        try vo.enable()
        // A touch on Queue waits for UI idleness through the first action,
        // sometimes missing that sample. Enter via the previous row instead.
        let first = app.staticTexts["position.inbox"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        first.tap()
        let next = try vo.moveForward().utterance
        XCTAssertTrue(next.contains("Queue") && next.contains("Actions available"), next)
        let done = app.buttons["Done"].firstMatch
        for (order, phrase) in [
            ("inbox,library,discover", "Not pinned"),
            ("inbox,library,discover,queue", "4 of 4"),
            ("inbox,library,queue,discover", "3 of 4"),
            ("inbox,queue,library,discover", "2 of 4"),
            ("inbox,library,queue,discover", "3 of 4"),
            ("inbox,library,discover", "Not pinned")
        ] {
            let predicate = NSPredicate(format: "value BEGINSWITH %@", order + "|")
            let ready = await fulfillmentResult(predicate, on: done)
            let trace = (done.value as? String ?? "").components(separatedBy: "|")
            let speech = try vo.currentSpeech().utterance
            print("PIN result", trace, speech)
            XCTAssertTrue(ready)
            XCTAssertTrue(trace.dropFirst().allSatisfy { $0.contains(":text:Queue") })
            let expectedLabel = phrase == "Not pinned" ? "Queue" : "Queue, " + phrase
            XCTAssertTrue(trace.last?.hasSuffix(":text:" + expectedLabel) == true)
            XCTAssertTrue(speech.contains("Queue") && speech.contains(phrase), speech)
        }
        try vo.disable()
        if settings { tap("Finish Editing") }
        tap("Restore Default Tabs")
        tap("Done")
        verifyTabs(standard)
    }

    func testTwoDestinationActions() async throws {
        try await exercisePair(reverse: false)
    }

    func testReverseDestinationActions() async throws {
        try await exercisePair(reverse: true)
    }

    func testRelativeDestinationDrops() async throws {
        try await exercisePair(reverse: false, relative: true, cancel: true)
    }

    func testDirectRelativeDrops() async throws {
        try await exercisePair(reverse: false, relative: true)
    }

    private func exercisePair(reverse: Bool, relative: Bool = false, cancel: Bool = false) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator speech") }
        let vo = XCUIDevice.shared.voiceOverService
        launch(["-earshot.navigationPreview.v1.enabled", "YES", "-traceTabFocus", "-exercisePair"]
            + (reverse ? ["-reversePair"] : []) + (relative ? ["-relativeDrops"] : []) + (cancel ? ["-cancelFirst"] : []))
        tabs["Navigate"].tap()
        tap("Manage Navigate")
        tap("Restore Navigate Order")
        revealFirstPosition()
        tap("Edit")
        tap(reverse ? "Move Up, Queue" : "Move Down, Queue")
        tap("Finish Editing")
        let inbox = app.staticTexts["position.inbox"].firstMatch
        let library = app.staticTexts["position.library"].firstMatch
        let queue = app.staticTexts["position.queue"].firstMatch
        func checkOrder(_ rows: [XCUIElement]) {
            for (first, second) in zip(rows, rows.dropFirst()) {
                XCTAssertLessThan(first.frame.midY, second.frame.midY)
            }
        }
        checkOrder(reverse ? [queue, inbox, library] : [inbox, library, queue])
        try vo.enable()
        defer { try? vo.disable() }
        let startup = ContinuousClock.now + .seconds(35)
        while (try? vo.currentSpeech().utterance.isEmpty) != false {
            guard ContinuousClock.now < startup else {
                XCTFail("No starting VoiceOver speech in Manage Navigate")
                return
            }
            try await Task.sleep(for: .milliseconds(250))
        }
        let intro = app.staticTexts["Move destinations up or down without changing your bottom tabs."].firstMatch
        intro.tap()
        func hear(_ spoken: String, _ label: String) {
            print("PAIR", label, spoken)
            XCTAssertTrue(spoken.contains(label), spoken)
        }
        func position(_ label: String) async throws {
            XCTAssertEqual(notify_post("media.payown.earshot.tests.destination"), 0)
            let deadline = ContinuousClock.now + .seconds(10)
            var last = ""
            while ContinuousClock.now < deadline {
                let speech = (try? vo.currentSpeech().utterance) ?? ""
                if speech != last { print("PAIR speech", speech); last = speech }
                if speech.contains(label) {
                    print("PAIR moved", speech)
                    return
                }
                try await Task.sleep(for: .milliseconds(50))
            }
            print("PAIR lost", app.buttons["Done"].firstMatch.value ?? "nil", try vo.moveForward().utterance)
            XCTFail("Missing moved position " + label)
        }
        let sequence: [String]
        let expected: [String]
        if reverse {
            hear(try vo.moveForward().utterance, "Queue, 1")
            hear(try vo.moveForward().utterance, "Inbox, 2")
            try await position("Inbox, 1")
            hear(try vo.moveForward().utterance, "Queue, 2")
            try await position("Queue, 3")
            sequence = try [vo.moveBackward(), vo.moveBackward(), vo.moveForward(), vo.moveForward()].map(\.utterance)
            expected = ["Library, 2", "Inbox, 1", "Library, 2", "Queue, 3"]
        } else {
            hear(try vo.moveForward().utterance, "Inbox, 1")
            if cancel {
                try await position("Picked up Inbox")
                hear(try vo.moveForward().utterance, "Library, 2")
                hear(try vo.moveBackward().utterance, "Inbox, 1")
                try await position("Move cancelled")
            }
            hear(try vo.moveForward().utterance, "Library, 2")
            hear(try vo.moveForward().utterance, "Queue, 3")
            if relative {
                try await position("Picked up Queue")
                hear(try vo.moveBackward().utterance, "Library, 2")
            }
            try await position("Queue, 2")
            hear(try vo.moveForward().utterance, "Library, 3")
            hear(try vo.moveBackward().utterance, "Queue, 2")
            hear(try vo.moveBackward().utterance, "Inbox, 1")
            if relative {
                try await position("Picked up Inbox")
                hear(try vo.moveForward().utterance, "Queue, 2")
            }
            try await position("Inbox, 2")
            // No snapshots or focus resets between the second move and the flick.
            sequence = try [vo.moveForward(), vo.moveBackward(), vo.moveBackward(), vo.moveForward(), vo.moveForward()].map(\.utterance)
            expected = ["Library, 3", "Inbox, 2", "Queue, 1", "Inbox, 2", "Library, 3"]
        }
        let trace = app.buttons["Done"].firstMatch.value as? String ?? ""
        print("PAIR result", sequence, trace, queue.frame.midY, inbox.frame.midY, library.frame.midY)
        for (speech, label) in zip(sequence, expected) {
            hear(speech, label)
        }
        XCTAssertTrue(trace.hasPrefix(reverse ? "inbox,library,queue," : "queue,inbox,library,"))
        checkOrder(reverse ? [inbox, library, queue] : [queue, inbox, library])
        try vo.disable()
        tap("Done")
        app.terminate()
        startPreview()
        tabs["Navigate"].tap()
        tap("Manage Navigate")
        checkOrder(reverse ? [inbox, library, queue] : [queue, inbox, library])
        tap("Restore Navigate Order")
        tap("Done")
    }

    func testDestinationRotorTraversal() async throws {
        try await exerciseDestinations(immediate: false, reverse: false)
    }

    func testDestinationImmediateTraversal() async throws {
        try await exerciseDestinations(immediate: true, reverse: false)
    }

    func testDestinationReversalTraversal() async throws {
        try await exerciseDestinations(immediate: false, reverse: true)
    }

    private func exerciseDestinations(immediate: Bool, reverse: Bool) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator speech") }
        let vo = XCUIDevice.shared.voiceOverService
        var args = ["-earshot.navigationPreview.v1.enabled", "YES", "-traceTabFocus", "-exerciseDestinationActions"]
        if reverse { args.append("-reverseDestination") }
        launch(args)
        tabs["Navigate"].tap()
        tap("Manage Navigate")
        tap("Restore Navigate Order")
        revealFirstPosition()
        tap("Edit")
        tap("Move Down, Queue")
        tap("Finish Editing")
        let inbox = app.staticTexts["position.inbox"].firstMatch
        let library = app.staticTexts["position.library"].firstMatch
        let queue = app.staticTexts["position.queue"].firstMatch
        XCTAssertLessThan(inbox.frame.midY, library.frame.midY)
        XCTAssertLessThan(library.frame.midY, queue.frame.midY)
        try vo.enable()
        defer { try? vo.disable() }
        let startup = ContinuousClock.now + .seconds(35)
        while (try? vo.currentSpeech().utterance.isEmpty) != false {
            guard ContinuousClock.now < startup else {
                XCTFail("No starting VoiceOver speech in Manage Navigate")
                return
            }
            try await Task.sleep(for: .milliseconds(250))
        }
        let intro = app.staticTexts["Move destinations up or down without changing your bottom tabs."].firstMatch
        intro.tap()
        let start = try vo.moveForward().utterance
        print("VERTICAL initial", start)
        XCTAssertTrue(start.contains("Inbox, 1 of 8"), start)
        let done = app.buttons["Done"].firstMatch
        if immediate || reverse {
            for position in reverse ? [2, 3, 2, 3, 2] : [2] {
                let deadline = ContinuousClock.now + .seconds(9)
                while true {
                    let current = (try? vo.currentSpeech().utterance) ?? ""
                    if current.contains("Inbox, \(position) of 8") {
                        print("VERTICAL position", current)
                        break
                    }
                    guard ContinuousClock.now < deadline else {
                        XCTFail("Expected Inbox at \(position), heard \(current)")
                        return
                    }
                    try await Task.sleep(for: .milliseconds(75))
                }
            }
        }
        if !immediate {
            let match = NSPredicate(format: "value BEGINSWITH %@", "library,inbox,queue,")
            let ready = await fulfillmentResult(match, on: done)
            let focus = done.value as? String ?? ""
            let current = try vo.currentSpeech().utterance
            print("VERTICAL trace", focus, current)
            XCTAssertTrue(ready)
            XCTAssertTrue(focus.hasSuffix(":text:Inbox, 2 of 8"))
            XCTAssertTrue(current.contains("Inbox, 2 of 8"), current)
        }
        // No snapshot, wait or refocus between hearing the position and the immediate flick.
        let moves = try [vo.moveForward(), vo.moveBackward(), vo.moveBackward(), vo.moveForward()].map(\.utterance)
        print("VERTICAL neighbors", moves, library.frame.midY, inbox.frame.midY, queue.frame.midY)
        XCTAssertLessThan(library.frame.midY, inbox.frame.midY)
        XCTAssertLessThan(inbox.frame.midY, queue.frame.midY)
        for (spoken, expected) in zip(moves, ["Queue, 3", "Inbox, 2", "Library, 1", "Inbox, 2"]) {
            XCTAssertTrue(spoken.contains(expected), spoken)
        }
        try vo.disable()
        tap("Restore Navigate Order")
        tap("Done")
    }

    func testNavigateVoiceOverMoves() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator speech") }
        let vo = XCUIDevice.shared.voiceOverService
        let original = vo.isEnabled
        if original { try vo.disable() }
        defer {
            if original { try? vo.enable() } else { try? vo.disable() }
        }
        launch(["-earshot.navigationPreview.v1.enabled", "YES", "-traceTabFocus"])
        tabs["Navigate"].tap()
        tap("Manage Navigate")
        tap("Restore Navigate Order")
        revealFirstPosition()
        tap("Edit")
        var pins = ["Inbox", "Queue", "Library", "Discover", "Downloads", "Settings", "Personal Audio", "Now Playing"]
        try vo.enable()
        func speech(_ fragment: String) async throws -> String {
            let deadline = ContinuousClock.now + .seconds(7)
            var last = ""
            repeat {
                if let output = try? vo.currentSpeech().utterance, output != last {
                    print("EDITOR speech", output)
                    last = output
                    if output.contains(fragment) { return output }
                }
                try await Task.sleep(for: .milliseconds(120))
            } while ContinuousClock.now < deadline
            XCTFail("Expected \(fragment) but heard \(last)")
            return last
        }

        func move(_ tab: String, _ delta: Int, keepFocus: Bool = false) async throws {
            let id = tab.lowercased()
            let direction = delta < 0 ? "Left" : "Right"
            let control = direction + "." + id
            let button = app.buttons[control].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5) && button.isHittable, control)
            if !keepFocus {
                button.tap()
                let spokenDirection = delta < 0 ? "Up" : "Down"
                _ = try await speech("Move \(spokenDirection), \(tab)")
            }
            button.doubleTap()
            let old = try XCTUnwrap(pins.firstIndex(of: tab))
            let index = old + delta
            pins.swapAt(old, index)
            let edge = !pins.indices.contains(index + delta)
            let target = edge ? "position." + id : control
            let spoken = try await speech("\(index + 1) of \(pins.count)")
            XCTAssertTrue(spoken.contains(tab))
            let expected = pins.map { $0 == "Personal Audio" ? "personalAudio" : $0 == "Now Playing" ? "nowPlaying" : $0.lowercased() }.joined(separator: ",")
            let done = app.buttons["Done"].firstMatch
            let ready = NSPredicate(format: "value BEGINSWITH %@", expected + "|")
            let result = await fulfillmentResult(ready, on: done)
            XCTAssertTrue(result)
            let trace = (done.value as? String ?? "").components(separatedBy: "|")
            print("EDITOR targets", trace)
            XCTAssertEqual(trace.first, expected)
            let element = app.descendants(matching: .any)[target].firstMatch
            XCTAssertTrue(element.exists)
            let role = edge ? "text" : "button"
            XCTAssertTrue(trace.last?.hasSuffix(":\(role):" + element.label) == true, target)
            XCTAssertTrue(trace.dropFirst().allSatisfy { $0.contains(tab) }, "Focus left the moving tab")
            XCTAssertEqual(button.exists, !edge)
        }

        try await move("Inbox", 1)
        try await move("Inbox", 1, keepFocus: true)
        try await move("Inbox", -1)
        try await move("Inbox", -1, keepFocus: true)
        try vo.disable()
        tap("Restore Navigate Order")
        tap("Done")
        verifyTabs(standard)
    }

    private func fulfillmentResult(_ predicate: NSPredicate, on item: XCUIElement) async -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: item)
        return await XCTWaiter.fulfillment(of: [expectation], timeout: 6) == .completed
    }

    func testMoveRowAdvertisesVoiceOverActions() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator speech") }
        let vo = XCUIDevice.shared.voiceOverService
        let original = vo.isEnabled
        if original { try vo.disable() }
        defer {
            if original { try? vo.enable() } else { try? vo.disable() }
        }
        launch(["-earshot.navigationPreview.v1.enabled", "YES", "-traceTabFocus"])
        tabs["Navigate"].tap()
        tap("Manage Tabs")
        let item = app.descendants(matching: .any)["position.inbox"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        try vo.enable()
        item.tap()
        let initial = try vo.currentSpeech().utterance
        print("ROW initial", initial)
        XCTAssertTrue(initial.contains("Inbox") && initial.contains("Actions available"))
        // The simulator speech service exposes no select-custom-action API.
        // Synthetic drags explore other rows and cannot verify the rotor.
        try vo.disable()
        XCTAssertFalse(app.buttons["Left.inbox"].exists)
        XCTAssertFalse(app.buttons["Right.inbox"].exists)
        tap("Done")
    }

    func testVoiceOverTabs() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires simulator speech") }
        let vo = XCUIDevice.shared.voiceOverService
        let original = vo.isEnabled
        if original { try vo.disable() }
        defer {
            if original { try? vo.enable() } else { try? vo.disable() }
        }
        startPreview()
        try vo.enable()
        func speech(_ word: String) async throws -> String {
            let end = ContinuousClock.now + .seconds(8)
            var text = ""
            repeat {
                text = (try? vo.currentSpeech().utterance) ?? ""
                if text.contains(word) { break }
                try await Task.sleep(for: .milliseconds(150))
            } while ContinuousClock.now < end
            print("NAV speech", text)
            XCTAssertTrue(text.contains(word))
            return text
        }
        let discover = tabs["Discover"]
        discover.tap()
        _ = try await speech("Discover")
        discover.doubleTap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
        let navigate = tabs["Navigate"]
        navigate.tap()
        _ = try await speech("Navigate")
        navigate.doubleTap()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        _ = try await speech("Settings")
        settings.doubleTap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
    }
}
#endif

extension EarshotUITests {
    private func openOnboardingSearch(voiceOver: Bool = false) -> XCUIApplication {
        func activate(_ button: XCUIElement) {
            button.tap()
            if voiceOver { button.doubleTap() }
        }

        if #available(iOS 27, *), !voiceOver, XCUIDevice.shared.voiceOverService.isEnabled {
            try? XCUIDevice.shared.voiceOverService.disable()
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-previewPagingTest", "-onboardingSearchTest"]
        app.launch()
        let next = app.buttons["Next"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        let search = app.buttons["Search podcasts"].firstMatch
        for _ in 0..<9 where !search.exists { activate(next) }
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        activate(search)
        XCTAssertTrue(app.searchFields["Search podcasts to follow"].firstMatch.waitForExistence(timeout: 5))
        return app
    }

    func testOnboardingSearchRoundTrip() {
        let app = openOnboardingSearch()
        let field = app.searchFields["Search podcasts to follow"].firstMatch
        let close = app.buttons["Close Search"].firstMatch
        XCTAssertTrue(close.isHittable)
        field.tap()
        field.typeText("Preview paging")
        let result = app.buttons["Preview paging show"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertTrue(close.isHittable)
        result.tap()
        XCTAssertTrue(app.navigationBars["Preview paging show"].waitForExistence(timeout: 8))
        XCTAssertFalse(close.exists)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Preview paging")
        close.tap()
        XCTAssertTrue(app.buttons["Search podcasts"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(field.exists)
    }

    func testOnboardingCloseWhileTyping() {
        let app = openOnboardingSearch()
        let field = app.searchFields["Search podcasts to follow"].firstMatch
        field.tap()
        field.typeText("Preview")
        app.buttons["Close Search"].firstMatch.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Search podcasts"].isHittable)
    }

    func testOnboardingSearchVoiceOverReturn() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires VoiceOver automation") }
        let vo = XCUIDevice.shared.voiceOverService
        try vo.enable()
        addTeardownBlock { @MainActor in try? XCUIDevice.shared.voiceOverService.disable() }
        let app = openOnboardingSearch(voiceOver: true)
        let field = app.searchFields["Search podcasts to follow"].firstMatch
        field.tap()
        field.doubleTap()
        field.typeText("Preview paging")
        let result = app.buttons["Preview paging show"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 8))

        let close = app.buttons["Close Search"].firstMatch
        close.tap()
        _ = try await waitForShowSpeech { $0.contains("Close Search") }
        result.tap()
        _ = try await waitForShowSpeech { $0.contains("Preview paging show") }
        result.doubleTap()
        XCTAssertTrue(app.navigationBars["Preview paging show"].waitForExistence(timeout: 8))
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        back.tap()
        _ = try await waitForShowSpeech { $0.localizedCaseInsensitiveContains("back") }
        back.doubleTap()
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        _ = try await waitForShowSpeech { $0.contains("Preview paging show") }
        var speech = try vo.currentSpeech().utterance
        for _ in 0..<6 where !speech.contains("Close Search") {
            speech = try vo.moveBackward().utterance
        }
        XCTAssertTrue(speech.contains("Close Search"), speech)
        close.doubleTap()
        XCTAssertTrue(app.buttons["Search podcasts"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(field.exists)
        _ = try await waitForShowSpeech { $0.contains("Search podcasts") && !$0.contains("to follow") }
        let next = try vo.moveForward().utterance
        XCTAssertTrue(next.contains("Add by RSS URL"), next)
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(try vo.currentSpeech().utterance.contains("Add by RSS URL"))
    }
}

extension EarshotUITests {
    func testLibraryCategoryScrollOnReturn() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library",
                               "-previewPagingTest", "-categoryReturnTest"]
        app.launch()
        for label in ["Discover podcasts", "Browse categories", "Arts", "Top Arts shows"] {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15))
            button.tap()
        }
        for index in [16, 18] {
            let name = "Fixture show \(index)"
            let row = app.buttons[name].firstMatch
            for _ in 0..<6 where !row.isHittable { app.swipeUp() }
            XCTAssertTrue(row.isHittable)
            let y = row.frame.midY
            row.tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 10))
            app.navigationBars.buttons["BackButton"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Arts"].waitForExistence(timeout: 8))
            XCTAssertTrue(row.isHittable)
            XCTAssertEqual(row.frame.midY, y, accuracy: 5)
        }
    }

    func testLibraryCategoryVoiceOverReturn() async throws {
        try await checkCategoryReturn(lateDescriptions: false)
    }

    func testLibraryCategoryLateDescriptionReturn() async throws {
        try await checkCategoryReturn(lateDescriptions: true)
    }

    private func checkCategoryReturn(lateDescriptions: Bool) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires VoiceOver automation") }
        let vo = XCUIDevice.shared.voiceOverService
        if vo.isEnabled { try vo.disable() }
        if lateDescriptions { try vo.enable() }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestScreenshotSeed", "-screenshotScreen", "library",
                               "-previewPagingTest", "-categoryReturnTest"]
        if lateDescriptions { app.launchArguments.append("-lateChartDescriptions") }
        app.launch()
        XCTAssertTrue(app.buttons["Discover podcasts"].firstMatch.waitForExistence(timeout: 20))
        if !lateDescriptions { try vo.enable() }
        addTeardownBlock { @MainActor in try? XCUIDevice.shared.voiceOverService.disable() }
        _ = try await waitForShowSpeech { _ in true }
        func open(_ label: String) {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 12), label)
            button.tap()
            button.doubleTap()
        }
        open("Discover podcasts")
        open("Browse categories")
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        for category in ["Arts", "Fiction"] {
            open(category)
            let start = ContinuousClock.now
            open("Top \(category) shows")
            let first = app.buttons["Fixture show 0"].firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 10))
            print("CHART loaded", category, start.duration(to: .now))
            XCTAssertFalse(app.buttons["Fixture show 16"].firstMatch.isHittable)
            first.tap()
            var speech = try await waitForShowSpeech { $0.contains("Fixture show 0") || $0.contains("Top shows") }
            for i in [16, 18, 22] {
                let name = "Fixture show \(i)"
                for _ in 0..<22 where !speech.contains(name) {
                    speech = try vo.moveForward().utterance
                }
                XCTAssertTrue(speech.contains(name), speech)
                let row = app.buttons[name].firstMatch
                let y = row.frame.midY
                row.doubleTap()
                XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 10))
                back.tap()
                _ = try await waitForShowSpeech { $0.localizedCaseInsensitiveContains("back") }
                let pop = ContinuousClock.now
                back.doubleTap()
                print("CHART immediate", category, i, pop.duration(to: .now), try vo.currentSpeech().utterance)
                XCTAssertTrue(app.navigationBars[category].waitForExistence(timeout: 8))
                print("CHART back", category, i, pop.duration(to: .now), try vo.currentSpeech().utterance)
                _ = try await waitForShowSpeech { $0.contains(name) }
                if lateDescriptions {
                    try await Task.sleep(for: .seconds(3))
                    let settled = try vo.currentSpeech().utterance
                    print("CHART settled", category, i, settled)
                    XCTAssertTrue(settled.contains(name), settled)
                    if i == 16 { XCTAssertTrue((row.value as? String)?.contains("Late synthetic") == true) }
                }
                XCTAssertEqual(row.frame.midY, y, accuracy: 5)
                speech = try vo.moveForward().utterance
                print("CHART next", category, i, speech)
                XCTAssertTrue(speech.contains("Fixture show \(i + 1)"), speech)
            }
            back.tap()
            back.doubleTap()
            XCTAssertTrue(app.navigationBars["Browse categories"].waitForExistence(timeout: 8))
        }
    }
}
