import SwiftData
import XCTest
@testable import Earshot

@MainActor
final class MediaTransportDiagnosticsTests: XCTestCase {
    func testCaptureCountsSchemesWithoutPersistingContent() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let context = container.mainContext
        context.insert(Episode(guid: "http", title: "A", audioURL: "http://legacy.example/a.mp3"))
        context.insert(Episode(guid: "https", title: "B", audioURL: "https://secure.example/b.mp3"))
        context.insert(Episode(guid: "file", title: "C", audioURL: "file:///tmp/c.mp3"))
        try context.save()
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "media-transport-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MediaTransportDiagnosticStore(
            url: directory.appending(path: "diagnostics.json")
        )

        context.autosaveEnabled = false
        context.insert(Episode(guid: "pending", title: "Unsaved", audioURL: "https://pending.example/d.mp3"))
        MediaTransportDiagnostics.schedule(
            in: container,
            trigger: .fullRefresh,
            at: Date(timeIntervalSince1970: 10),
            store: store
        )

        await MediaTransportDiagnostics.waitForPendingSamples()
        let snapshot = try XCTUnwrap(store.load().first)
        XCTAssertEqual(snapshot.recordedAt, Date(timeIntervalSince1970: 10))
        XCTAssertEqual(snapshot.trigger, .fullRefresh)
        XCTAssertEqual(snapshot.totalEpisodes, 3)
        XCTAssertEqual(snapshot.cleartextHTTPEpisodes, 1)
        XCTAssertEqual(snapshot.secureHTTPSEpisodes, 1)
        XCTAssertEqual(snapshot.otherEpisodes, 1)
        XCTAssertEqual(try store.load(), [snapshot])
        let persisted = try String(contentsOf: store.url, encoding: .utf8)
        XCTAssertFalse(persisted.contains("legacy.example"))
        XCTAssertFalse(persisted.contains("secure.example"))
        XCTAssertFalse(persisted.contains("http://"))
        XCTAssertFalse(persisted.contains("https://"))
    }

    func testRefreshAndImportPreserveOrderedHistoryAcrossContainers() async throws {
        let first = try ModelContainerFactory.makeInMemory()
        let second = try ModelContainerFactory.makeInMemory()
        first.mainContext.insert(Episode(guid: "one", title: "A", audioURL: "https://test.invalid/a"))
        try first.mainContext.save()
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MediaTransportDiagnosticStore(url: directory.appending(path: "history.json"), recordLimit: 3)

        for index in 0..<10 {
            let refresh = index.isMultiple(of: 2)
            MediaTransportDiagnostics.schedule(
                in: refresh ? first : second, trigger: refresh ? .fullRefresh : .bulkImport,
                at: Date(timeIntervalSince1970: Double(index)), store: store
            )
        }
        await MediaTransportDiagnostics.waitForPendingSamples()
        let records = try store.load()
        XCTAssertEqual(records.map(\.trigger), [.bulkImport, .fullRefresh, .bulkImport])
        XCTAssertEqual(records.map(\.totalEpisodes), [0, 1, 0])
        XCTAssertEqual(records.map { $0.recordedAt.timeIntervalSince1970 }, [7, 8, 9])
    }

    func testStoreKeepsNewestBoundedSnapshots() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "media-transport-retention-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MediaTransportDiagnosticStore(
            url: directory.appending(path: "diagnostics.json"),
            recordLimit: 2
        )

        for index in 0..<3 {
            try store.record(MediaTransportSnapshot(
                recordedAt: Date(timeIntervalSince1970: Double(index)),
                trigger: .bulkImport,
                totalEpisodes: index,
                cleartextHTTPEpisodes: 0,
                secureHTTPSEpisodes: index
            ))
        }

        XCTAssertEqual(try store.load().map(\.totalEpisodes), [1, 2])
    }
}
