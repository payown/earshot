import Foundation
import XCTest
@testable import Earshot

final class ListeningPlacesOrderingSafetyTests: XCTestCase {
    private let id = "episode:aaaaaaaaaaaaaaaa"

    func testTwoUntrustedFutureClocksNeverAcquireAReadTime() throws {
        let bytes = Data("""
            {"format":"listening-places/1","device":"desktop","app":"cast/test",
             "written_at":"2099-01-01T00:00:00Z","records":[
              {"id":"episode:aaaaaaaaaaaaaaaa","kind":"episode","position_ms":120000,
               "played":false,"updated_at":"2099-01-02T00:00:00Z"}]}
            """.utf8)
        for now in [Date(timeIntervalSince1970: 100), Date(timeIntervalSince1970: 700)] {
            let parsed = try ListeningPlacesInboundParser.parse(data: bytes, now: now)
            XCTAssertTrue(parsed.entries.isEmpty)
            XCTAssertEqual(parsed.futureClockCorrectionCount, 1)
        }
    }

    func testSamePeerAndTimeCannotReplaceJournaledPlace() {
        let local = event(position: 120, time: 30, device: "desktop")
        let changed = remote(position: 60, time: 30, device: "desktop")
        XCTAssertEqual(decide(local: local, remote: [changed]), .keepLocal)
    }

    func testMissingWinningPeerDoesNotLetLowerTieRollBack() {
        let local = event(position: 120, time: 30, device: "z")
        let lower = remote(position: 60, time: 30, device: "a")
        XCTAssertEqual(decide(local: local, remote: [lower]), .keepLocal)
        let higher = remote(position: 180, time: 30, device: "zz")
        XCTAssertEqual(decide(local: local, remote: [higher]),
                       .apply(event(position: 180, time: 30, device: "zz")))
    }

    func testPeerTieStillBeatsOwnLocalEvent() {
        let local = event(position: 120, time: 30, device: "phone")
        let incoming = remote(position: 60, time: 30, device: "a")
        XCTAssertEqual(decide(local: local, remote: [incoming]),
                       .apply(event(position: 60, time: 30, device: "a")))
    }

    private func decide(
        local: ListeningPlacesStateEvent, remote: [ListeningPlacesRemoteEvent]
    ) -> ListeningPlacesMergeDecision {
        ListeningPlacesMergePlanner.decide(
            id: id, local: .event(local), remote: remote,
            isLoaded: false, ownDeviceID: "phone"
        )
    }

    private func event(position: Int, time: TimeInterval, device: String) -> ListeningPlacesStateEvent {
        ListeningPlacesStateEvent(
            id: id, positionMilliseconds: position, played: false,
            updatedAt: Date(timeIntervalSince1970: time),
            sourceDeviceID: device, isReset: false
        )
    }

    private func remote(position: Int, time: TimeInterval, device: String) -> ListeningPlacesRemoteEvent {
        let record = ListeningPlaceRecord(
            id: id, kind: "episode", positionMilliseconds: position,
            durationMilliseconds: nil, played: false,
            updatedAt: Date(timeIntervalSince1970: time),
            label: nil, feed: nil, deleted: nil
        )
        return ListeningPlacesRemoteEvent(
            deviceID: device,
            entry: ListeningPlacesInboundEntry(
                record: record, effectiveUpdatedAt: record.updatedAt
            )
        )
    }
}
