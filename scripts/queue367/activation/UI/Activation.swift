import XCTest

@MainActor final class Activation: XCTestCase {
    func testDefaultTap() async throws { try await runProbe(custom: false, tap: true) }
    func testDefault() async throws { try await runProbe(custom: false) }
    func testButtonSpace() async throws { try await runProbe() }
    func testButtonTap() async throws { try await runProbe(tap: true) }
    func testHeaderTap() async throws { try await runProbe(tap: true, header: true) }
    func testHeaderSpace() async throws { try await runProbe(header: true) }
    func runProbe(custom: Bool = true, tap: Bool = false, header: Bool = false) async throws {
        guard #available(iOS 27, *) else { throw XCTSkip() }
        let service = XCUIDevice.shared.voiceOverService
        let original = service.isEnabled
        let app = XCUIApplication()
        defer {
            if !original { try? service.disable() }
            app.terminate()
        }
        app.launch()
        let target = header ? app.staticTexts["Group"] : app.buttons["Sample"]
        XCTAssertTrue(target.waitForExistence(timeout: 8))
        if !original { try service.enable() }
        try await Task.sleep(for: .seconds(2))
        target.tap()
        try await Task.sleep(for: .seconds(1))
        var speech = ""
        for _ in 0..<70 {
            speech = (try? service.currentSpeech().utterance) ?? ""
            if speech.hasPrefix(header ? "Group" : "Sample") { break }
            try await Task.sleep(for: .milliseconds(125))
        }
        print("START", speech)
        guard speech.hasPrefix(header ? "Group" : "Sample") else { return XCTFail("No focus") }
        if custom {
            for _ in 0..<12 {
                app.typeKey(.rightArrow, modifierFlags: [.control,.option,.command])
                speech = try service.currentSpeech().utterance
                print("ROTOR", speech)
                if speech.hasPrefix("Actions") { break }
            }
            guard speech.hasPrefix("Actions") else { return XCTFail("Missing Actions") }
            if !speech.contains("Inspect") {
                app.typeKey(.downArrow, modifierFlags: [.control,.option])
                speech = try service.currentSpeech().utterance
            }
            print("SELECT",speech)
            guard speech.contains("Inspect") else { return XCTFail("Missing Inspect") }
        }
        print("PRE", app.staticTexts["result"].label)
        if tap { target.doubleTap() }
        else { app.typeKey(" ", modifierFlags: [.control,.option]) }
        try await Task.sleep(for: .seconds(1))
        let status = app.staticTexts["result"].label
        print("STATUS", status, try service.currentSpeech().utterance)
        XCTAssertEqual(status, custom ? "Custom performed" : "Default performed")
    }
}
