import XCTest
import SwiftUI
import SwiftData
@testable import Earshot

@MainActor final class GroupedTableTests: XCTestCase {
    private func seed(_ context: ModelContext) throws -> QueueRepository {
        for i in 1...3 {
            let podcast = Podcast(feedURL: "https://fixture.invalid/\(i)", title: "Same")
            context.insert(podcast)
            for n in 0..<2 {
                let episode = Episode(guid: "\(i)-\(n)", title: "Episode \(i)-\(n)", audioURL: "https://fixture.invalid/\(i)-\(n)")
                episode.podcast = podcast
                context.insert(episode)
                context.insert(QueueItem(episode: episode, position: i*2+n))
            }
        }
        try context.save()
        return QueueRepository(context: context)
    }

    func testIdenticalUpdatesKeepHeaderAndSkipDataSourceAndCellWork() throws {
        let context = TestStore.freshContext()
        let repo = try seed(context)
        let controller = GroupTableController(style: .insetGrouped)
        var log = [String]()
        GroupTableController.record = { log.append($0) }
        defer { GroupTableController.record = nil }
        func update() throws {
            let state = try XCTUnwrap(GroupTableState(groups: repo.groupedQueue()))
            controller.update(GroupTableBridge(state: state, actions: { _ in [] }, content: { _,_ in AnyView(EmptyView()) }))
        }
        try update()
        controller.tableView.layoutIfNeeded()
        let header = try XCTUnwrap(controller.tableView(controller.tableView, viewForHeaderInSection: 0))
        XCTAssertEqual(log.filter { $0 == "snapshot" }.count, 1)
        log.removeAll()
        for _ in 0..<32 { try update() }
        XCTAssertEqual(log, Array(repeating: "unchanged", count: 32))
        XCTAssertTrue(header === controller.tableView(controller.tableView, viewForHeaderInSection: 0))
        XCTAssertTrue(header.accessibilityTraits.contains(.header))
        XCTAssertEqual(header.accessibilityLabel, "Same, 2 episodes")
    }

    func testLiveHeaderHandlerReordersTheCorrectDuplicateThenRejectsStaleID() throws {
        let context = TestStore.freshContext()
        let repo = try seed(context)
        let initial = repo.groupedQueue()
        let controller = GroupTableController(style: .insetGrouped)
        func update(_ groups: [QueueGroup]) throws {
            let state = try XCTUnwrap(GroupTableState(groups: groups))
            controller.update(GroupTableBridge(state: state, actions: { group in
                [QuickActionItem(id: "down", label: "Move Group Down", isDestructive: false) {
                    if let podcast = group.podcast { _ = repo.moveGroupDown(podcast) }
                }]
            }, content: { _,_ in AnyView(EmptyView()) }))
        }
        try update(initial)
        let header = try XCTUnwrap(controller.tableView(controller.tableView, viewForHeaderInSection: 0))
        let down = try XCTUnwrap(header.accessibilityCustomActions?.first)
        XCTAssertEqual(down.name, "Move Group Down")
        XCTAssertTrue(down.actionHandler?(down) == true)
        let changed = repo.groupedQueue()
        XCTAssertEqual(changed.map(\.kind), [initial[1].kind, initial[0].kind, initial[2].kind])
        try update(changed)
        XCTAssertTrue(header === controller.tableView(controller.tableView, viewForHeaderInSection: 1))
        try update(changed.filter { $0.kind != initial[0].kind })
        XCTAssertFalse(down.actionHandler?(down) == true)
        let fresh = ModelContext(context.container)
        XCTAssertEqual(QueueRepository(context: fresh).groupedQueue().map(\.kind), changed.map(\.kind))
    }

    func testLargeQueueRepeatedProjectionNeverReconfiguresUnchangedRows() throws {
        let context = TestStore.freshContext()
        for i in 0..<36 {
            let show = Podcast(feedURL: "https://fixture.invalid/\(i)", title: "Podcast \(i)")
            context.insert(show)
            for j in 0..<(i < 7 ? 24 : 23) {
                let n = i * 23 + min(i, 7) + j
                let episode = Episode(guid: "\(n)", title: "Row \(n)", audioURL: "https://fixture.invalid/\(n)")
                episode.podcast = show
                context.insert(episode)
                context.insert(QueueItem(episode: episode, position: n))
            }
        }
        try context.save()
        let groups = QueueRepository(context: context).groupedQueue()
        XCTAssertEqual(groups.count, 36)
        let controller = GroupTableController(style: .insetGrouped)
        var log = [String]()
        GroupTableController.record = { log.append($0) }
        defer { GroupTableController.record = nil }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        func render() throws {
            let state = try XCTUnwrap(GroupTableState(groups: groups))
            XCTAssertEqual(state.episodes.count, 835)
            controller.update(GroupTableBridge(state: state, actions: { _ in [] },
                content: { episode, _ in AnyView(Text(episode.title)) }))
            controller.tableView.layoutIfNeeded()
        }
        try render()
        let first = try XCTUnwrap(controller.tableView(controller.tableView, viewForHeaderInSection: 0))
        XCTAssertFalse(controller.tableView.visibleCells.isEmpty)
        log.removeAll()
        let start = ProcessInfo.processInfo.systemUptime
        for _ in 0..<32 { try render() }
        print("RENDER367 ms", (ProcessInfo.processInfo.systemUptime - start)*1000, "events", log.count)
        XCTAssertEqual(log, Array(repeating: "unchanged", count: 32))
        XCTAssertTrue(first === controller.tableView(controller.tableView, viewForHeaderInSection: 0))
        groups[0].podcast?.title = "New title"
        try render()
        XCTAssertEqual(first.accessibilityLabel, "New title, 24 episodes")
        XCTAssertFalse(log.contains("snapshot"))
    }

    func testFilteredCountsAndDuplicateProtection() throws {
        let context = TestStore.freshContext()
        let repo = try seed(context)
        let groups = repo.groupedQueue()
        let first = try XCTUnwrap(groups.first)
        XCTAssertNil(GroupTableState(groups: [first,first]))
        let other = QueueGroup(kind: .unfiled, title: "Other", episodes: first.episodes, podcast: nil)
        XCTAssertNil(GroupTableState(groups: [first,other]))
        let filtered = QueueGroup(kind: first.kind, title: first.title, episodes: [first.episodes[1]], podcast: first.podcast)
        let state = try XCTUnwrap(GroupTableState(groups: [filtered]))
        XCTAssertEqual(state.sections.first?.ids, [first.episodes[1].persistentModelID])
        XCTAssertFalse(state.samePresentation(as: try XCTUnwrap(GroupTableState(groups: groups))))
        XCTAssertEqual(repo.groupedQueueByFolder().groups.first?.kind, .unfiled)
    }
}

extension GroupedTableTests {
    func testPlaybackPositionsSurviveGroupingFilteringAndOrderOnlyUpdates() throws {
        let context = TestStore.freshContext()
        let repo = try seed(context)
        let rows = repo.queue()
        XCTAssertEqual(rows.count, 6)
        // A1 B1 C1 A2 B2. B1 is second in playback, third on screen, first in B.
        let playback = [rows[0], rows[2], rows[4], rows[1], rows[3]]
        let cache = QueuePlaybackPositions.Cache()
        let first = cache.positions(for: playback)
        let target = rows[2].persistentModelID
        XCTAssertEqual(first[target], 2)
        XCTAssertEqual(first.total, 5)
        let match = EpisodeSearchFilter.filter(playback, query: rows[2].title)
        XCTAssertEqual(match.map(\.persistentModelID), [target])
        let group = repo.groupedQueue()[1]
        let filtered = QueueGroup(kind: group.kind, title: group.title, episodes: match, podcast: group.podcast)
        let initial = try XCTUnwrap(GroupTableState(groups: [filtered], positions: first))
        for _ in 0..<32 { XCTAssertTrue(cache.positions(for: playback) === first) }

        let moved = cache.positions(for: [rows[0], rows[1], rows[2], rows[4], rows[3]])
        XCTAssertEqual(moved[target], 3)
        XCTAssertEqual(moved.total, 5)
        let changed = try XCTUnwrap(GroupTableState(groups: [filtered], positions: moved))
        XCTAssertTrue(initial.sameTopology(as: changed))
        XCTAssertFalse(initial.samePresentation(as: changed))
        let deleted = cache.positions(for: [rows[0], rows[2], rows[4], rows[3]])
        XCTAssertEqual(deleted[target], 2)
        XCTAssertEqual(deleted.total, 4)
        XCTAssertNil(deleted[rows[1].persistentModelID])
        XCTAssertEqual(first[target], 2)
    }
}
