import XCTest

@MainActor final class Rotor: XCTestCase {
    func testLong() async throws { try await check("long") }
    func testShort() async throws { try await check("short") }
    func testNoSearch() async throws { try await check("none") }
    func testPlain() async throws { try await check("plain") }

    func testStretch() async throws { try await check("stretch") }
    func testCompact() async throws { try await check("compact") }
    func testAfter1() async throws { try await check("after1") }
    func testAfter8() async throws { try await check("after8") }
    func testAfter12() async throws { try await check("after12") }
    func testAfter16() async throws { try await check("after16") }
    func testReturn1() async throws { try await check("after1", distance: 5) }
    func testReturn16() async throws { try await check("after16", distance: 5) }
    func testGap20() async throws { try await check("20") }
    func testAutomatic() async throws { try await check("automatic") }
    func testGap8() async throws { try await check("8") }
    func testGap16() async throws { try await check("16") }
    func testSpacing() async throws { try await check("spacing") }
    func testTall() async throws { try await check("tall") }
    func testSwipe() async throws { try await check("swipe", swipe: true) }
    func testTwentyFive() async throws { try await check("25moves", distance: 25) }

    private func check(_ mode: String, distance: Int = 4, swipe: Bool = false) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Simulator voice service requires 27") }
        let app = XCUIApplication()
        let vo = XCUIDevice.shared.voiceOverService
        let initial = vo.isEnabled
        defer {
            do {
                if !initial && vo.isEnabled { try vo.disable() }
                if initial && !vo.isEnabled { try vo.enable() }
            } catch { XCTFail("VoiceOver restoration failed \(error)") }
            app.terminate()
        }
        if initial { try vo.disable() }
        app.launchEnvironment = ["VARIANT": mode]
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        func label(_ i: Int) -> String {
            let near = mode.hasPrefix("after") ? 5 : 4
            let adjusted = mode == "stretch" ? 8 : (Int(mode.replacingOccurrences(of: "after", with: "")) ?? 24)
            let count = i == near ? adjusted : (i <= 7 ? 24 : 23)
            return String(format: "Podcast %02d, ", i) + (mode == "short" || count == 1 ? "1 episode" : "\(count) episodes")
        }
        let first = app.staticTexts[label(1)].firstMatch
        guard first.waitForExistence(timeout: 12) else { return XCTFail("Missing first group") }
        let search = app.searchFields.firstMatch
        print("BOUNDS", mode, app.frame, app.navigationBars.firstMatch.frame, search.exists ? search.frame : .zero, first.frame)
        try vo.enable()
        try await Task.sleep(for: .seconds(2))
        first.tap()
        @MainActor func read(after previous: String) async throws -> String {
            let limit = ContinuousClock.now + .seconds(previous.isEmpty ? 12 : 2)
            var s = ""
            repeat {
                s = (try? vo.currentSpeech().utterance) ?? ""
                if s != previous && !s.isEmpty && (!previous.isEmpty || s.hasPrefix(label(1))) { break }
                try await Task.sleep(for: .milliseconds(60))
            } while ContinuousClock.now < limit
            return s
        }
        var speech = try await read(after: "")
        guard speech.hasPrefix(label(1) + " Heading") else { return XCTFail("Initial heading missing \(speech)") }
        let row = try vo.moveForward().utterance
        speech = try vo.moveBackward().utterance
        print("START", mode, row, speech)
        guard row.hasPrefix("Opening 1"), speech.hasPrefix(label(1) + " Heading") else { return XCTFail("Row check failed") }
        for _ in 0..<12 {
            if swipe { app.rotate(.pi/18, withVelocity: 1.25) }
            else { app.typeKey(.rightArrow, modifierFlags: [.control, .option, .command]) }
            speech = try await read(after: speech)
            print("SELECT", mode, speech)
            if speech == "Headings" { break }
        }
        guard speech == "Headings" else { return XCTFail("Headings unavailable") }
        for reverse in [false, true] {
            for step in 1...distance {
                let expected = reverse ? distance + 1 - step : 1 + step
                if reverse && (step == 1 || (distance == 5 && expected == 4)) {
                    try await Task.sleep(for: .seconds(1))
                    let anchor = try vo.currentSpeech().utterance
                    guard anchor.hasPrefix(label(expected + 1) + " Heading") else { return XCTFail("Wrong anchor \(anchor)") }
                }
                let t = ProcessInfo.processInfo.systemUptime * 1000
                if swipe {
                    if reverse { app.swipeUp() } else { app.swipeDown() }
                } else { app.typeKey(reverse ? .upArrow : .downArrow, modifierFlags: [.control, .option]) }
                speech = try await read(after: speech)
                print("STEP", mode, reverse ? "up" : "down", expected, t, ProcessInfo.processInfo.systemUptime*1000-t, speech)
                guard speech.hasPrefix(label(expected) + " Heading") else {
                    return XCTFail("Expected \(label(expected)), got \(speech)")
                }
            }
        }
    }
}
