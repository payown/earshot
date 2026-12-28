import AVFoundation
import SwiftData
import XCTest
@testable import Earshot

final class TrialSeedTests: XCTestCase {
    @MainActor
    func testSyntheticLibrary() throws {
        let context = TestStore.freshContext()
        try TrialLibrary.prepare(context)
        try TrialLibrary.prepare(context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Podcast>()), 1)
        let episodes = try context.fetch(FetchDescriptor<Episode>())
        XCTAssertEqual(episodes.count, 1)
        let episode = try XCTUnwrap(episodes.first)
        XCTAssertEqual(episode.downloadStatus, .downloaded)
        try LocalStateStore.hydrate(in: context, repairing: false)
        XCTAssertEqual(episode.downloadStatus, .downloaded)
        let url = try XCTUnwrap(episode.localAudioURL)
        let audio = try AVAudioPlayer(contentsOf: url)
        XCTAssertEqual(audio.duration, 180, accuracy: 0.1)
        let options = PlacesOptions(enabled: true, folders: true, speeds: true, reviewed: true)
        let rows = try PlacesLibraryStore(context, options: options, own: "01234567", now: .now).snapshot()
        XCTAssertEqual(rows.count, 4)
        let sub = try XCTUnwrap(rows.first { !$0.folder })
        XCTAssertEqual(sub.prefs?.speed, 1.25)
        XCTAssertEqual(sub.folders?.count, 2)
        let leaf = try XCTUnwrap(rows.first { $0.name == "Trial Leaf" })
        let middle = try XCTUnwrap(rows.first { $0.name == "Trial Middle" })
        let root = try XCTUnwrap(rows.first { $0.name == "Trial Root" })
        XCTAssertEqual(leaf.parent, middle.id)
        XCTAssertEqual(middle.parent, root.id)
        let stamp = Date.now
        let record = ListeningPlaceRecord.episode(guid: episode.guid, enclosureURL: episode.audioURL,
            positionSeconds: 45, durationSeconds: 180, played: false, updatedAt: stamp)
        let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: "01234567",
            appVersion: "earshot/lab", writtenAt: stamp, records: [record])
        let data = try XCTUnwrap(PlacesPublication.compose(base, rows: rows, label: false, prior: nil))
        try data.write(to: URL.documentsDirectory.appending(path: "trial369-peer.json"), options: .atomic)
        XCTAssertEqual(Set(sub.folders ?? []), [root.id, leaf.id])
    }
}
