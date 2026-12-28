import XCTest

@MainActor
final class TrialTests: XCTestCase {
    func testLabPersists() {
        continueAfterFailure = false
        let app = XCUIApplication()
        for _ in 0..<2 {
            app.launch()
            let library = app.tabBars.buttons["Library"]
            XCTAssertTrue(library.waitForExistence(timeout: 30), app.debugDescription)
            library.tap()
            let folders = app.buttons["Folders"].firstMatch
            XCTAssertTrue(folders.waitForExistence(timeout: 10), app.debugDescription)
            folders.tap()
            let root = app.buttons.matching(NSPredicate(
                format: "label BEGINSWITH %@", "Folder path: Trial Root")).firstMatch
            XCTAssertTrue(root.waitForExistence(timeout: 10), app.debugDescription)
            root.tap()
            let show = app.buttons.matching(NSPredicate(format: "label == %@", "Trial Beacon"))
            XCTAssertTrue(show.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertEqual(show.count, 1)
            show.firstMatch.tap()
            XCTAssertTrue(app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", "Trial Pulse")).firstMatch
                .waitForExistence(timeout: 10), app.debugDescription)
            app.terminate()
        }
    }
}
