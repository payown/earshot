import SwiftUI
import XCTest
@testable import Earshot

final class PodcastDescriptionPresentationTests: XCTestCase {
    func testPresentationRejectsMissingOrWhitespaceOnlyDescriptions() {
        XCTAssertNil(PodcastDescriptionPresentation(title: "Show", descriptionHTML: nil))
        XCTAssertNil(PodcastDescriptionPresentation(title: "Show", descriptionHTML: "  \n "))
    }

    func testPresentationRetainsTitleAndFullHTML() throws {
        let html = "<p>First paragraph.</p><p>Second paragraph.</p>"
        let presentation = try XCTUnwrap(
            PodcastDescriptionPresentation(title: "Show", descriptionHTML: html)
        )

        XCTAssertEqual(presentation.title, "Show")
        XCTAssertEqual(presentation.descriptionHTML, html)
        XCTAssertEqual(
            EpisodeSummary.paragraphs(presentation.descriptionHTML),
            ["First paragraph.", "Second paragraph."]
        )
    }
}

@MainActor
final class ShowDetailDescriptionTests: XCTestCase {
    func testOnlyLongDescriptionsAtAccessibilitySizesUseAPreview() {
        let short = String(repeating: "a", count: 80)
        let long = String(repeating: "a", count: 700)
        XCTAssertFalse(ShowDetailDescription.needsPreview(short, at: .accessibility5))
        XCTAssertFalse(ShowDetailDescription.needsPreview(long, at: .large))
        XCTAssertFalse(ShowDetailDescription.needsPreview(long, at: .xxxLarge))
        XCTAssertTrue(ShowDetailDescription.needsPreview(long, at: .accessibility1))
        XCTAssertTrue(ShowDetailDescription.needsPreview(long, at: .accessibility5))
    }
}
