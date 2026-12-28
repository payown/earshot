import Foundation
#if canImport(Earshot)
import XCTest
@testable import Earshot

final class ListeningPlacesGuideTests: XCTestCase {
    func testNovemberPlaybackAndIdentityExamples() throws {
        try ListeningPlacesGuide.run()
    }
}
#endif

/// Shared by XCTest and the isolated Swift host runner. Only invented identities.
enum ListeningPlacesGuide {
    struct Mismatch: Error { let example: Int }

    static func run() throws {
        func check(_ number: Int, _ condition: Bool) throws {
            if !condition { throw Mismatch(example: number) }
        }
        let now = Date(timeIntervalSince1970: 1_798_500_000)
        let id = ListeningPlacesFormat.episodeID(guid: " guid ", enclosureURL: "")
        let own = "bbbbbbbb"
        let peer = "abcdef12"
        let at = now.addingTimeInterval(-60)
        let previous = at.addingTimeInterval(-60)
        typealias File = ListeningPlacesOtherDeviceRead.File
        func document(_ rows: [[String: Any]], device: String = "abcdef12", version: Int = 1,
                      time: Date? = nil) throws -> File {
            let data = try JSONSerialization.data(withJSONObject: [
                "format": "listening-places/\(version)", "device": device, "app": "synthetic",
                "written_at": PlacesRow.stamp(time ?? now), "records": rows
            ])
            return File(fileName: device + ".json", data: data)
        }
        func row(_ seconds: Int, _ time: Date?, played: Bool = false) -> [String: Any] {
            var value: [String: Any] = ["kind": "episode", "id": id, "played": played,
                                        "position_ms": seconds * 1000, "duration_ms": 3600000]
            if let time { value["updated_at"] = PlacesRow.stamp(time) }
            return value
        }
        func parse(_ file: File) throws -> ListeningPlacesInboundFile {
            try ListeningPlacesInboundParser.parse(data: file.data, now: now)
        }
        func decide(_ files: [File], local: ListeningPlacesLocalPlace) throws -> ListeningPlacesMergeDecision {
            var candidates = [ListeningPlacesRemoteEvent]()
            for file in files {
                guard let parsed = try? parse(file), !parsed.isStale else { continue }
                candidates += parsed.entries.map { .init(deviceID: parsed.deviceID, entry: $0) }
            }
            return ListeningPlacesMergePlanner.decide(id: id, local: local, remote: candidates, isLoaded: false, ownDeviceID: own)
        }
        func event(_ seconds: Int, _ time: Date, source: String, reset: Bool = false) -> ListeningPlacesStateEvent {
            .init(id: id, positionMilliseconds: seconds * 1000, played: false, updatedAt: time,
                  sourceDeviceID: source, isReset: reset)
        }
        let local = ListeningPlacesLocalPlace.event(event(2400, previous, source: own))
        for (number, seconds) in [(1, 2408), (2, 3120)] {
            let expected = event(seconds, at, source: peer)
            try check(number, decide([document([row(seconds, at)])], local: local) == .apply(expected))
            try check(number, ListeningPlacesMergePlanner.disagreement(local: local, accepted: expected) == (number == 2))
        }
        try check(3, decide([document([row(3500, previous.addingTimeInterval(-1))])], local: local) == .keepLocal)
        try check(4, decide([document([row(1, previous)])], local: local) == .apply(event(1, previous, source: peer)))
        let unknown = try document([row(15, nil)])
        try check(5, decide([unknown], local: .knownNoEvent) == .apply(event(15, .distantPast, source: peer)))
        try check(5, decide([unknown], local: local) == .keepLocal)
        let recent = try document([row(2, at)])
        let three = try [document([row(30, previous)], device: "abcd0001"), recent,
                         document([row(60, previous)], device: "abcd0002")]
        for files in [three, Array(three.reversed())] {
            try check(6, decide(files, local: local) == .apply(event(2, at, source: peer)))
        }
        let removal = try document([["id": id, "deleted": true, "updated_at": PlacesRow.stamp(at)]])
        try check(7, decide([removal], local: local) == .apply(event(0, at, source: peer, reset: true)))
        try check(8, decide([document([])], local: local) == .keepLocal)
        let unsupported = try document([row(9, at)], version: 2)
        let junk = File(fileName: "abcd0003.json", data: Data("{".utf8))
        let huge = File(fileName: "abcd0004.json", data: Data(count: 3 * 1024 * 1024))
        for (number, file) in [(9, unsupported), (11, huge), (12, junk)] {
            let report = PlacesEvent.scan([file, recent], own: own, now: now)
            try check(number, report.invalid == 1)
            try check(number, decide([file, recent], local: local) == .apply(event(2, at, source: peer)))
        }
        let mixed = try parse(document([["id": "podcast9:ignored"], row(2, at)]))
        try check(10, mixed.entries.count == 1 && mixed.entries.first?.record.id == id)
        let old = try document([row(9, at)], time: now.addingTimeInterval(-200 * 86400))
        try check(13, decide([old], local: local) == .keepLocal)
        let future = try parse(document([row(9, now.addingTimeInterval(3 * 86400))]))
        try check(14, future.entries.first?.effectiveUpdatedAt == now && future.futureClockCorrectionCount == 1)
        let finished = try parse(document([row(0, at, played: true)])).entries.first?.record
        try check(15, finished?.played == true && finished?.positionMilliseconds == 0)
        try check(16, parse(document([row(3750, at)])).entries.first?.record.positionMilliseconds == 3600000)
        let seen = try Date.ISO8601FormatStyle().parse("2026-11-30T14:00:00Z")
        let stamp = ListeningPlacesFormat.nextStamp(now: seen.addingTimeInterval(-180), after: seen)
        try check(20, stamp >= seen.addingTimeInterval(1))
        let forms = [" HTTPS://Feeds.Example.com:443/Show/?a=1#x ", "https://feeds.example.com/Show?a=1"]
        try check(21, forms.allSatisfy { ListeningPlacesSubscriptionIdentity.shareableID($0) == "sub:c411762416eb5a9a" })
    }
}

import SwiftData

extension ListeningPlacesGuide {
    static func library(in context: ModelContext) throws -> Data {
        let own = "a1b2c3d4"
        let feed = "https://example.org/clean"
        let excluded = "https://example.org/private?token=synthetic"
        let now = Date(timeIntervalSince1970: 1_798_500_000)
        let options = PlacesOptions(enabled: true, folders: true, speeds: true, titles: true,
                                    automaticFollows: true, automaticUnfollows: true, reviewed: true)
        let publicShow = Podcast(feedURL: feed, title: "Synthetic", createdAt: now.addingTimeInterval(-10))
        context.insert(publicShow)
        context.insert(Podcast(feedURL: excluded, title: "Do not disclose"))
        try ListeningPlacesPublicFeedApproval.stageVerifiedDirectoryEvidence(.init(
            origin: .appleITunesDirectory, directoryResponseURL: "https://itunes.apple.com/search",
            directoryFeedURL: feed, requestedFeedURL: feed, resolvedFeedURL: feed, redirectCount: 0,
            access: .provenAnonymous, hasStoredCredentials: false, deviceOnly: false), in: context)
        try PlacesLedger.save(options, key: PlacesLedger.config, in: context)
        try context.save()
        let graph = try PlacesLibraryStore(context, options: options, own: own, now: now)
        let first = try graph.snapshot()
        guard graph.excludedCount == 1, first.count == 1, let sub = first.first, sub.feed_url == feed,
              ListeningPlacesSubscriptionIdentity.shareableID(excluded) == nil else { throw Mismatch(example: 22) }
        let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: own, appVersion: "earshot/test",
                                                              writtenAt: now, records: [])
        guard let initial = try PlacesPublication.compose(base, rows: first, label: false, prior: nil),
              !String(decoding: initial, as: UTF8.self).contains("Do not disclose"),
              !String(decoding: initial, as: UTF8.self).contains("token=") else { throw Mismatch(example: 22) }
        guard try PlacesPublication.compose(base, rows: first, label: false, prior: initial) == nil else {
            throw Mismatch(example: 18)
        }
        let removal = PlacesEvent(row: PlacesRow(id: sub.id, updated_at: PlacesRow.stamp(now), deleted: true),
                                  source: "1234abcd")
        try graph.merge([removal], limit: 10)
        _ = try graph.snapshot()
        try context.save()
        guard !publicShow.isFollowed else { throw Mismatch(example: 23) }
        publicShow.subscriptionStateRaw = nil
        try context.save()
        let newGraph = try PlacesLibraryStore(context, options: options, own: own, now: now.addingTimeInterval(5))
        try newGraph.merge([removal], limit: 10)
        let current = try newGraph.snapshot()
        try context.save()
        guard publicShow.isFollowed, current.first?.removed == false, current.count == 1 else {
            throw Mismatch(example: 23)
        }
        var document = try JSONSerialization.jsonObject(with: initial) as! [String: Any]
        var record = (document["records"] as! [[String: Any]])[0]
        record["updated_at"] = PlacesRow.stamp(now.addingTimeInterval(10))
        record["shelf_rank"] = 17
        record["token_index"] = 23
        record["opaque"] = ["address": excluded]
        record["reviewedNumbers"] = ["unsafe_index": 99]
        document["device"] = "1234abcd"
        document["records"] = [record]
        let incoming = try JSONSerialization.data(withJSONObject: document)
        let events = PlacesEvent.read([.init(fileName: "1234abcd.json", data: incoming)], own: own, now: now)
        let pending = try PlacesLibraryStore(context, options: options, own: own, now: now.addingTimeInterval(11))
        try pending.merge(events, limit: 10)
        guard pending.pending.count == 1, pending.pending.first?.event.row.reviewedNumbers == ["shelf_rank": 17]
        else { throw Mismatch(example: 24) }
        let approved = try PlacesLibraryStore(context, options: options, own: own, now: now.addingTimeInterval(12))
        try approved.merge(events, accepting: events, limit: 10)
        _ = try approved.snapshot()
        try context.save()
        let restarted = try PlacesLibraryStore(ModelContext(context.container), options: options, own: own, now: now.addingTimeInterval(13))
        guard let data = try PlacesPublication.compose(base, rows: restarted.snapshot(), label: false, prior: nil),
              let output = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let returned = (output["records"] as? [[String: Any]])?.first,
              returned["shelf_rank"] as? Int == 17, returned["token_index"] == nil,
              returned["unsafe_index"] == nil, returned["reviewedNumbers"] == nil,
              returned["opaque"] == nil else { throw Mismatch(example: 24) }
        return data
    }
}

#if canImport(Earshot)
extension ListeningPlacesGuideTests {
    @MainActor func testReviewedExtrasExclusionAndDeliberateResubscribe() throws {
        let data = try ListeningPlacesGuide.library(in: TestStore.freshContext())
        try data.write(to: URL.documentsDirectory.appending(path: "guide-reviewed.json"), options: .atomic)
    }

    @MainActor func testReadOnlyProviderReportsFailureAndCanRetry() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let context = TestStore.freshContext()
        let service = ListeningPlacesService(replaceObservedDeviceFile: { _, _, _, _ in
            throw CocoaError(.fileWriteNoPermission)
        })
        service.configure(context: context)
        await service.chooseFolder(root, enableSharing: false)
        await service.changeLibrary(\.enabled, to: true)
        await service.syncLibrary()
        await service.syncLibrary(finishReview: true)
        guard case .failed(let message) = service.status else { return XCTFail("Read-only storage reported success") }
        XCTAssertTrue(message.contains("read-only"))
        service.releasePersistence()
        let restored = ListeningPlacesService()
        restored.configure(context: context)
        await restored.writeNow()
        guard case .lastWritten = restored.status else { return XCTFail("Writable retry failed") }
        await restored.writeNow()
        XCTAssertEqual(restored.status, .ready)
        restored.releasePersistence()
    }
}
#endif

#if canImport(Earshot)
extension ListeningPlacesGuideTests {
    @MainActor func testResetRetiresOwnedRecordAndRelaunchDoesNotRewriteFractions() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let context = TestStore.freshContext()
        let show = Podcast(feedURL: "https://example.com/test", title: "Test")
        let episode = Episode(guid: "guide-seven", title: "Seven", audioURL: "https://example.com/synthetic", positionSeconds: 55)
        episode.podcast = show
        context.insert(show)
        context.insert(episode)
        try ListeningPlacesPublicFeedApproval.stageSyntheticDirectoryFixture(for: show.feedURL, in: context)
        try context.save()
        let first = ListeningPlacesService()
        first.configure(context: context)
        await first.chooseFolder(root, enableSharing: false)
        let own = try XCTUnwrap(AppSettingsStore(context: context).rawValue(SettingsKey.listeningPlacesDeviceID))
        let time = Date(timeIntervalSince1970: floor(Date.now.timeIntervalSince1970) - 59.75)
        try ListeningPlacesEventJournal.stageLocalMutation(of: episode, in: context, deviceID: own, now: time)
        try context.save()
        await first.setEnabled(true)
        let directory = root.appending(path: "Listening Places/devices")
        let file = directory.appending(path: own + ".json")
        let bytes = try Data(contentsOf: file)
        let entry = try XCTUnwrap(ListeningPlacesInboundParser.parse(data: bytes).entries.first)
        first.releasePersistence()
        let resumed = ListeningPlacesService()
        resumed.configure(context: context)
        await resumed.writeNow()
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        let peer = own == "1234abcd" ? "abcd1234" : "1234abcd"
        let reset = try ListeningPlacesFormat.encodedDeviceFile(deviceID: peer, appVersion: "synthetic",
            writtenAt: .now, records: [.tombstone(id: entry.record.id, updatedAt: .now)])
        try reset.write(to: directory.appending(path: peer + ".json"))
        resumed.setReceivePlaybackEnabled(true)
        await resumed.syncPlaybackNow { episode.persistentModelID }
        XCTAssertEqual(episode.positionSeconds, 55)
        await resumed.syncPlaybackNow { nil }
        XCTAssertEqual(episode.positionSeconds, 0)
        XCTAssertTrue(try ListeningPlacesInboundParser.parse(data: Data(contentsOf: file)).entries.isEmpty)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Episode>()), 1)
        resumed.releasePersistence()
    }
}
#endif

#if canImport(Earshot)
extension ListeningPlacesGuideTests {
    @MainActor func testManualSyncPersistsGuidePlaybackAndReportsInvalidSiblings() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let context = TestStore.freshContext()
        let service = ListeningPlacesService()
        service.configure(context: context)
        defer { service.releasePersistence() }
        await service.chooseFolder(root, enableSharing: false)
        let own = try XCTUnwrap(AppSettingsStore(context: context).rawValue(SettingsKey.listeningPlacesDeviceID))
        let devices = root.appending(path: "Listening Places/devices")
        let now = Date(timeIntervalSince1970: floor(Date.now.timeIntervalSince1970) - 10)
        let earlier = now.addingTimeInterval(-100)
        let show = Podcast(feedURL: "https://example.com/guide", title: "Guide")
        context.insert(show)
        let numbers = [1, 2, 3, 4, 5, 6, 8, 14, 15, 16]
        var rows = [[String: Any]]()
        for number in numbers {
            let episode = Episode(guid: "case-\(number)", title: "Synthetic", audioURL: "https://example.com/\(number)",
                                  durationSeconds: 3600, positionSeconds: number == 5 ? 0 : 2400)
            episode.podcast = show
            context.insert(episode)
        }
        try ListeningPlacesEventJournal.stageChangedEpisodesBeforeSave(in: context, localDeviceID: nil)
        try ListeningPlacesPublicFeedApproval.stageSyntheticDirectoryFixture(for: show.feedURL, in: context)
        try context.save()
        let episodes = try context.fetch(FetchDescriptor<Episode>())
        func row(_ number: Int, _ position: Int, _ time: Date?) -> [String: Any] {
            var value: [String: Any] = [
                "id": ListeningPlacesFormat.episodeID(guid: "case-\(number)", enclosureURL: ""),
                "kind": "episode", "position_ms": position * 1000, "duration_ms": 3600000, "played": number == 15
            ]
            if let time { value["updated_at"] = PlacesRow.stamp(time) }
            return value
        }
        for episode in episodes where episode.guid != "case-5" {
            try ListeningPlacesEventJournal.stageLocalMutation(of: episode, in: context, deviceID: own, now: earlier)
        }
        try context.save()
        rows = [row(1, 2408, now), row(2, 3120, now), row(3, 3450, earlier.addingTimeInterval(-1)),
                row(4, 2403, earlier), row(5, 100, nil), row(6, 2405, now),
                row(14, 2407, now.addingTimeInterval(3 * 86400)), row(15, 0, now), row(16, 4000, now),
                ["id": "podcast9:ignored"]]
        let ids = (1...9).map { String(format: "%08x", $0) }.filter { $0 != own }
        func write(_ index: Int, records: [[String: Any]], version: Int = 1, date: Date? = nil) throws {
            let data = try JSONSerialization.data(withJSONObject: [
                "format": "listening-places/\(version)", "device": ids[index], "app": "synthetic",
                "written_at": PlacesRow.stamp(date ?? now), "records": records
            ])
            try data.write(to: devices.appending(path: ids[index] + ".json"))
        }
        try write(0, records: rows)
        try write(1, records: [row(6, 3500, earlier)])
        try write(2, records: [row(6, 3100, earlier.addingTimeInterval(1))])
        try write(3, records: [row(8, 4, now)], version: 2)
        try write(4, records: [row(8, 5, now)], date: now.addingTimeInterval(-200 * 86400))
        try Data(count: 3 * 1024 * 1024).write(to: devices.appending(path: ids[5] + ".json"))
        try Data("{".utf8).write(to: devices.appending(path: ids[6] + ".json"))
        service.setReceivePlaybackEnabled(true)
        await service.syncPlaybackNow { nil }
        let status = service.receivePlaybackStatus
        XCTAssertTrue(status.contains("Skipped 4"), status)
        XCTAssertTrue(status.contains("3 places differed"), status)
        let fresh = ModelContext(context.container)
        let saved = try fresh.fetch(FetchDescriptor<Episode>())
        let expected = [1: 2408, 2: 3120, 3: 2400, 4: 2403, 5: 100, 6: 2405, 8: 2400, 14: 2407, 15: 0, 16: 3600]
        for number in numbers {
            let episode = try XCTUnwrap(saved.first { $0.guid == "case-\(number)" })
            XCTAssertEqual(episode.positionSeconds, expected[number], "case \(number)")
            XCTAssertEqual(episode.isPlayed, number == 15)
            if number == 14 {
                guard case .event(let event) = try ListeningPlacesEventJournal.read(for: episode, in: fresh)
                else { return XCTFail("No corrected clock") }
                XCTAssertEqual(event.updatedAt, now)
            }
        }
        await service.syncPlaybackNow { nil }
        XCTAssertTrue(service.receivePlaybackStatus.contains("Applied 0 places"), service.receivePlaybackStatus)
        XCTAssertFalse(FileManager.default.fileExists(atPath: devices.appending(path: own + ".json").path))
    }
}
#endif
