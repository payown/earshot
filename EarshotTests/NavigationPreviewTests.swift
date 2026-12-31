#if EARSHOT_NAVIGATION_PREVIEW
import XCTest
import SwiftData
import UIKit
@testable import Earshot

final class NavigationPreviewTests: XCTestCase {
    @MainActor
    func testSavedShortcutSurvivesUnrelatedRefreshAndRejectsAnotherStore() throws {
        let source = try ModelContainerFactory.makeInMemory()
        let context = source.mainContext
        let podcast = Podcast(feedURL: "https://example.invalid/large", title: "Large")
        context.insert(podcast)
        let original = Episode(guid: "original", title: "Repeated", audioURL: "https://example.invalid/audio")
        context.insert(original)
        original.podcast = podcast
        try context.save()
        let link = PreviewLink.episode(original.persistentModelID)
        let decoded = try XCTUnwrap(PreviewLink(key: link.key))
        XCTAssertEqual(link, decoded)
        XCTAssertEqual(link.hashValue, decoded.hashValue)
        XCTAssertEqual(link.key, decoded.key)
        XCTAssertNotNil(link.resolve(in: context)?.title)
        XCTAssertNotNil(decoded.resolve(in: context)?.title)
        let tab = PreviewTab.shortcut(link)
        let suite = "links.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let links = PreviewLinks(defaults: defaults)
        links.list(tab, add: true)
        links.reload(in: context)
        XCTAssertTrue(links.listed.contains(tab))
        XCTAssertNotNil(links.target(decoded))
        XCTAssertNotNil(links.target(link))
        for index in 1...835 {
            let item = Episode(guid: "added-\(index)", title: "Repeated", audioURL: "https://example.invalid/audio")
            context.insert(item)
            item.podcast = podcast
        }
        try context.save()
        guard case .episode(let saved) = links.target(link) else { return XCTFail("Lost episode") }
        XCTAssertTrue(saved === original)
        let other = try ModelContainerFactory.makeInMemory()
        other.mainContext.insert(Episode(guid: "different", title: "Repeated", audioURL: "https://example.invalid/audio"))
        try other.mainContext.save()
        XCTAssertNil(link.resolve(in: other.mainContext))
        XCTAssertNil(PreviewLink.folder(original.persistentModelID).resolve(in: context))
        let changed = Notification(name: ModelContext.didSave, userInfo: [
            ModelContext.NotificationKey.deletedIdentifiers.rawValue: [original.persistentModelID]
        ])
        links.invalidateDeleted(changed)
        XCTAssertNil(links.target(link))
        XCTAssertTrue(links.listed.contains(tab))
    }

    @MainActor
    func testContentLinksRestoreExactRecordsAndPreserveListeningState() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "navigation.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func openStore() throws -> ModelContainer {
            try ModelContainer(for: Schema(versionedSchema: EarshotSchemaV14.self),
                configurations: ModelConfiguration("FutureMirrored", schema: Schema(EarshotSchemaV14.mirroredModels),
                    url: root.appending(path: "application.store"), cloudKitDatabase: .none),
                ModelConfiguration("DeviceLocal", schema: Schema(EarshotSchemaV14.localModels),
                    url: root.appending(path: "local.store"), cloudKitDatabase: .none))
        }
        do {
            let store = try openStore()
            let context = store.mainContext
            let podcast = Podcast(feedURL: "https://example.invalid/feed", title: "Example")
            let folder = PodcastFolder(name: "Travel")
            let episode = Episode(guid: "original", title: "Episode", audioURL: "https://example.invalid/a", positionSeconds: 123)
            episode.podcast = podcast
            context.insert(podcast)
            context.insert(folder)
            context.insert(episode)
            context.insert(QueueItem(episode: episode, position: 0))
            try context.save()
            let links = PreviewLinks(defaults: defaults)
            let show = PreviewTab.shortcut(.show(podcast.persistentModelID))
            let group = PreviewTab.shortcut(.folder(folder.persistentModelID))
            let item = PreviewTab.shortcut(.episode(episode.persistentModelID))
            links.pin(show, add: true)
            XCTAssertEqual(links.bar.pins, PreviewOrder.defaults)
            links.pin(show, add: true, replacing: .library)
            XCTAssertEqual(links.bar.pins, PreviewOrder.defaults)
            links.pin(show, add: true, replacing: .discover)
            links.pin(show, add: true, replacing: .queue)
            XCTAssertEqual(links.bar.pins, [.inbox, .queue, .library, show])
            links.list(group, add: true)
            links.list(group, add: true)
            links.list(item, add: true)
            var list = PreviewOrder(defaults.string(forKey: PreviewOrder.destinationsKey) ?? "", destinations: true)
            XCTAssertEqual(list.pins.filter { $0.link != nil }, [group, item])
            list.move(group, to: 0)
            defaults.set(list.encoded, forKey: PreviewOrder.destinationsKey)
            XCTAssertFalse(list.encoded.contains("example.invalid"))
            XCTAssertFalse(list.encoded.contains("Travel"))
        }
        let reopened = try openStore()
        let context = reopened.mainContext
        let links = PreviewLinks(defaults: defaults)
        links.reload(in: context)
        let list = PreviewOrder(defaults.string(forKey: PreviewOrder.destinationsKey) ?? "", destinations: true)
        let show = try XCTUnwrap(links.bar.pins.last)
        let group = try XCTUnwrap(list.pins.first)
        let item = try XCTUnwrap(list.pins.last)
        XCTAssertEqual(links.title(show), "Example")
        XCTAssertEqual(links.title(group), "Travel")
        XCTAssertEqual(links.title(item), "Episode, Example")
        let folder = try XCTUnwrap(context.fetch(FetchDescriptor<PodcastFolder>()).first)
        folder.name = "Road trips"
        try context.save()
        XCTAssertEqual(links.title(group), "Road trips")
        context.delete(folder)
        context.insert(PodcastFolder(name: "Road trips"))
        try context.save()
        links.reload(in: context)
        XCTAssertNil(links.target(try XCTUnwrap(group.link)))
        let podcast = try XCTUnwrap(context.fetch(FetchDescriptor<Podcast>()).first)
        podcast.subscriptionStateRaw = PodcastSubscriptionState.catalogOnly.rawValue
        XCTAssertNil(links.target(try XCTUnwrap(show.link)))
        XCTAssertNil(links.target(try XCTUnwrap(item.link)))
        podcast.subscriptionStateRaw = nil
        links.list(item, add: false)
        links.pin(show, add: false)
        links.reload(in: context)
        XCTAssertFalse(links.listed.contains(item))
        XCTAssertFalse(links.pinned.contains(show))
        XCTAssertTrue(podcast.isFollowed)
        let row = try XCTUnwrap(context.fetch(FetchDescriptor<QueueItem>()).first)
        XCTAssertEqual(row.episode?.guid, "original")
        XCTAssertEqual(row.episode?.positionSeconds, 123)
    }

    @MainActor
    func testPlaceIsLocalAndExpiresWithoutLosingEpisodeOrChangingPlayback() throws {
        let store = try ModelContainerFactory.makeInMemory()
        let context = store.mainContext
        let show = Podcast(feedURL: "https://example.invalid/place", title: "Show")
        context.insert(show)
        let episode = Episode(guid: "place", title: "First", audioURL: "https://example.invalid/audio", positionSeconds: 321)
        episode.podcast = show
        context.insert(episode)
        try context.save()
        let key = PreviewLink.place(episode.persistentModelID)
        let list = PreviewTab.shortcut(.listeningPlaces)
        let tab = PreviewTab.shortcut(key)
        let suite = "places.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let links = PreviewLinks(defaults: defaults)
        links.reload(in: context)
        XCTAssertFalse(links.listed.contains(list))
        links.list(list, add: true)
        links.pin(tab, add: true, replacing: .discover)
        let restored = PreviewLinks(defaults: defaults)
        restored.reload(in: context)
        XCTAssertEqual(restored.title(list), "Listening Places")
        XCTAssertEqual(restored.title(tab), "Listening place, First, Show")
        episode.title = "Revised"
        XCTAssertEqual(restored.title(tab), "Listening place, Revised, Show")
        episode.isPlayed = true
        XCTAssertNil(restored.target(key))
        XCTAssertNotNil(PreviewLink.episode(episode.persistentModelID).resolve(in: context)?.title)
        episode.isPlayed = false
        restored.pin(tab, add: false)
        restored.list(list, add: false)
        restored.reload(in: context)
        XCTAssertFalse(restored.listed.contains(list))
        XCTAssertFalse(restored.pinned.contains(tab))
        XCTAssertTrue(show.isFollowed)
        XCTAssertEqual(episode.positionSeconds, 321)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Episode>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<QueueItem>()), 0)
    }

    func testNowPlayingIsOptionalAndPreservesLegacyOrders() {
        var order = PreviewOrder()
        XCTAssertEqual(order.tabs, [.inbox, .queue, .library, .discover, .navigate])
        XCTAssertEqual(order.resolve(.nowPlaying).selection, .navigate)
        XCTAssertFalse(order.setPinned(true, tab: .nowPlaying))
        XCTAssertTrue(order.setPinned(false, tab: .discover))
        XCTAssertTrue(order.setPinned(true, tab: .nowPlaying))
        order.move(.nowPlaying, to: 0)
        let restored = PreviewOrder(order.encoded)
        XCTAssertEqual(restored.tabs, [.nowPlaying, .inbox, .queue, .library, .navigate])
        XCTAssertEqual(restored.resolve(.nowPlaying).selection, .nowPlaying)
        XCTAssertTrue(order.setPinned(false, tab: .nowPlaying))
        XCTAssertEqual(order.resolve(.settings).selection, .navigate)
        let legacy = "queue,library,inbox,settings,personalAudio,downloads,discover"
        XCTAssertEqual(PreviewOrder(legacy, destinations: true).encoded, legacy + ",nowPlaying")
    }

    func testShortcutOrdersAreDestinationLocalAndIgnoreUnknownOrInapplicableCommands() {
        let stored = "search,unknown,manageTabs,manageTabs,manageNavigate,downloadSettings"
        XCTAssertEqual(PreviewShortcut.ordered(for: .discover, stored: stored), [.search, .manageNavigate])
        XCTAssertEqual(PreviewShortcut.ordered(for: .settings, stored: stored), [.manageTabs, .manageNavigate])
        XCTAssertEqual(PreviewShortcut.ordered(for: .downloads, stored: stored), [.manageNavigate, .downloadSettings])
        XCTAssertEqual(PreviewShortcut.ordered(for: .downloads, stored: ""), [.downloadSettings, .manageNavigate])
        XCTAssertEqual(PreviewShortcut.ordered(for: .library, stored: stored), [.manageNavigate])
        let keys = PreviewTab.allCases.map { PreviewShortcut.key(for: $0) }
        XCTAssertEqual(Set(keys).count, PreviewTab.allCases.count)
        XCTAssertTrue(Set(keys).isDisjoint(with: [PreviewOrder.orderKey, PreviewOrder.destinationsKey, PreviewOrder.enabledKey]))
    }

    func testNormalize() {
        XCTAssertEqual(PreviewOrder("unknown,navigate").pins, PreviewOrder.defaults)
        XCTAssertEqual(PreviewOrder("library,queue,library,navigate,unknown").tabs, [.library,.queue,.navigate])
        let full = PreviewOrder("downloads,settings,inbox,queue,library")
        XCTAssertEqual(full.tabs, [.downloads,.settings,.inbox,.library,.navigate])
        XCTAssertEqual(PreviewOrder(full.encoded), full)
    }

    func testDragAndActionsAgreeAndRejectInvalidTargets() {
        for isList in [false, true] {
            let original = PreviewOrder(destinations: isList)
            for (i, tab) in original.pins.enumerated() {
                for target in original.pins.indices {
                    var drag = original
                    drag.move(tab, to: target)
                    var buttons = original
                    for _ in 0..<abs(i - target) { buttons.move(tab, by: target > i ? 1 : -1) }
                    XCTAssertEqual(drag, buttons)
                    XCTAssertEqual(PreviewOrder(drag.encoded, destinations: isList), drag)
                }
            }
            var unchanged = original
            unchanged.move(.navigate, to: 1)
            unchanged.move(.queue, to: -1)
            unchanged.move(.queue, to: original.pins.count)
            XCTAssertEqual(unchanged, original)
        }
    }

    func testPinActionCannotReverseOrBypassCapacity() {
        var order = PreviewOrder()
        XCTAssertTrue(order.isFull)
        XCTAssertFalse(order.setPinned(true, tab: .downloads))
        XCTAssertFalse(order.setPinned(false, tab: .library))
        XCTAssertFalse(order.setPinned(false, tab: .navigate))
        XCTAssertTrue(order.setPinned(false, tab: .queue))
        XCTAssertFalse(order.setPinned(false, tab: .queue))
        XCTAssertFalse(order.setPinned(true, tab: .navigate))
        XCTAssertFalse(order.setPinned(true, tab: .inbox))
        XCTAssertTrue(order.setPinned(true, tab: .downloads))
        XCTAssertFalse(order.setPinned(true, tab: .downloads))
        XCTAssertFalse(order.setPinned(true, tab: .queue))
        XCTAssertEqual(order.tabs, [.inbox, .library, .discover, .downloads, .navigate])
    }

    func testMoveAndPin() {
        var order = PreviewOrder()
        order.move(.inbox, by: -1)
        order.move(.discover, by: 1)
        order.move(.library, by: 2)
        order.setPinned(true, tab: .settings)
        order.setPinned(false, tab: .library)
        order.setPinned(true, tab: .navigate)
        XCTAssertEqual(order, PreviewOrder())
        order.move(.inbox, by: 1)
        XCTAssertEqual(order.pins, [.queue, .inbox, .library, .discover])
        order.move(.inbox, by: -1)
        XCTAssertEqual(order, PreviewOrder())
        order.setPinned(false, tab: .queue)
        order.setPinned(true, tab: .settings)
        XCTAssertEqual(order.tabs, [.inbox,.library,.discover,.settings,.navigate])
    }

    func testMoveFocusFollowsDestinationAndValidDirection() {
        for layout in ["inbox,library", "library,queue,downloads", "settings,discover,queue,library"] {
            let order = PreviewOrder(layout)
            for (index, tab) in order.pins.enumerated() {
                for step in [-1, 1] where order.pins.indices.contains(index + step) {
                    var next = order
                    next.move(tab, by: step)
                    let control = step < 0 ? PreviewFocus.left(tab) : .right(tab)
                    let stillAvailable = next.pins.indices.contains(index + 2 * step)
                    XCTAssertEqual(control.resolved(in: next.pins), stillAvailable ? control : .position(tab))
                    XCTAssertEqual(PreviewFocus.position(tab).resolved(in: next.pins), .position(tab))
                    XCTAssertEqual(next.pins[index + step], tab)
                }
            }
        }
    }

    func testNavigateOrderIsCompleteAndIndependent() {
        var order = PreviewOrder("queue,unknown,queue,navigate", destinations: true)
        XCTAssertEqual(order.pins.first, .queue)
        XCTAssertEqual(order.pins.count, PreviewTab.allCases.count - 1)
        XCTAssertEqual(Set(order.pins), Set(PreviewTab.allCases).subtracting([.navigate]))
        order.move(.queue, by: 1)
        XCTAssertEqual(PreviewOrder(order.encoded, destinations: true), order)
        XCTAssertEqual(PreviewOrder().pins, [.inbox, .queue, .library, .discover])
        XCTAssertFalse(PreviewOrder().pins.contains(.personalAudio))
    }

    func testDestinationNeighborsFollowRepeatedMovesAndRelaunch() throws {
        var order = PreviewOrder("inbox,library,queue", destinations: true)
        func check(_ delta: Int, _ before: PreviewTab?, _ after: PreviewTab?,
                   file: StaticString = #filePath, line: UInt = #line) throws {
            order.move(.inbox, by: delta)
            let saved = PreviewOrder(order.encoded, destinations: true)
            XCTAssertEqual(saved, order, file: file, line: line)
            let index = try XCTUnwrap(saved.pins.firstIndex(of: .inbox))
            XCTAssertEqual(index > 0 ? saved.pins[index - 1] : nil, before, file: file, line: line)
            XCTAssertEqual(index + 1 < saved.pins.count ? saved.pins[index + 1] : nil, after, file: file, line: line)
        }
        try check(-1, nil, .library)
        try check(1, .library, .queue)
        try check(1, .queue, .discover)
        try check(-1, .library, .queue)
        try check(1, .queue, .discover)
        order.move(.inbox, to: order.pins.count - 1)
        try check(1, .nowPlaying, nil)
        try check(-1, .personalAudio, .nowPlaying)
    }

    @MainActor
    func testNavigateStackKeepsLabelsAndActionsInCurrentOrder() throws {
        let stack = PreviewDestinationRows.Stack()
        stack.axis = .vertical
        stack.frame = CGRect(x: 0, y: 0, width: 360, height: 640)
        var calls = 0
        func render(_ names: [PreviewTab]) throws -> [UILabel] {
            stack.render(names) { _, _, _ in calls += 1; return names }
            stack.layoutIfNeeded()
            let rows = try XCTUnwrap(stack.accessibilityElements as? [UILabel])
            XCTAssertEqual(rows.map(\.accessibilityIdentifier), names.map { "position." + $0.rawValue })
            XCTAssertEqual(rows.compactMap(\.superview), stack.arrangedSubviews)
            for (index, row) in rows.enumerated() {
                let expected = (index == 0 ? [] : ["Move Up"]) + (index == rows.count - 1 ? [] : ["Move Down"]) + ["Pick Up"]
                XCTAssertEqual(row.accessibilityCustomActions?.map(\.name) ?? [], expected)
            }
            return rows
        }
        let original = try render([.inbox, .library, .queue])
        let old = try XCTUnwrap(original[2].accessibilityCustomActions?.first)
        let first = try render([.inbox, .queue, .library])
        XCTAssertTrue(first[1] === original[2])
        XCTAssertEqual(old.actionHandler?(old), false)
        let second = try render([.queue, .inbox, .library])
        XCTAssertTrue(second[0] === original[2])
        XCTAssertEqual(second.map(\.text), ["Queue, 1 of 3", "Inbox, 2 of 3", "Library, 3 of 3"])
        XCTAssertEqual(calls, 0)
        let down = try XCTUnwrap(second[0].accessibilityCustomActions?.first)
        XCTAssertEqual(down.actionHandler?(down), true)
        XCTAssertEqual(calls, 1)
    }

    @MainActor
    func testScopedPickupAndInvalidation() throws {
        let stack = PreviewDestinationRows.Stack()
        let other = PreviewDestinationRows.Stack()
        let initial: [PreviewTab] = [.inbox, .library, .queue]
        var saved = initial
        var commits = 0
        stack.render(initial) { source, snapshot, index in
            guard snapshot == saved else { return nil }
            var order = PreviewOrder("inbox,library,queue")
            order.move(source, to: index)
            commits += 1
            saved = order.pins
            return saved
        }
        other.render([.queue, .library]) { _, _, _ in XCTFail("Wrong container"); return nil }
        let rows = try XCTUnwrap(stack.accessibilityElements as? [UILabel])
        func action(_ index: Int, _ name: String) throws -> UIAccessibilityCustomAction {
            try XCTUnwrap(rows[index].accessibilityCustomActions?.first { $0.name == name })
        }
        func run(_ command: UIAccessibilityCustomAction, _ expected: Bool = true) {
            XCTAssertEqual(command.actionHandler?(command), expected)
        }
        run(try action(1, "Pick Up"))
        XCTAssertEqual(rows.map { $0.accessibilityCustomActions?.map(\.name) },
                       [["Drop Before"], ["Cancel Move"], ["Drop After"]])
        XCTAssertEqual((other.accessibilityElements?.first as? UILabel)?.accessibilityCustomActions?.map(\.name),
                       ["Move Down", "Pick Up"])
        let stale = try action(0, "Drop Before")
        run(try action(1, "Cancel Move"))
        run(try action(1, "Pick Up"))
        run(stale, false)
        let background = try action(2, "Drop After")
        stack.abandon()
        run(background, false)
        XCTAssertEqual(saved, initial)
        XCTAssertEqual(commits, 0)
        run(try action(1, "Pick Up"))
        run(try action(2, "Drop After"))
        XCTAssertEqual(saved, [.inbox, .queue, .library])
        XCTAssertEqual(commits, 1)
        run(try action(1, "Pick Up"))
        let left = try action(0, "Drop Before")
        stack.invalidate()
        run(left, false)
        XCTAssertEqual(commits, 1)
    }

    func testRelativeMoveBoundaries() {
        let members: [PreviewTab] = [.inbox, .library, .queue]
        XCTAssertNil(PreviewMove(.queue, relativeTo: .queue, side: .after, in: members))
        XCTAssertNil(PreviewMove(.settings, relativeTo: .queue, side: .after, in: members))
        XCTAssertNil(PreviewMove(.queue, relativeTo: .settings, side: .before, in: members))
        XCTAssertNil(PreviewMove(.queue, relativeTo: .library, side: .after, in: members))
        XCTAssertEqual(PreviewMove(.queue, relativeTo: .inbox, side: .before, in: members)?.result,
                       [.queue, .inbox, .library])
    }

    func testResolveAll() {
        for layout in ["", "library", "settings,downloads,library,discover"] {
            let order = PreviewOrder(layout)
            for target in PreviewTab.allCases {
                let result = order.resolve(target)
                XCTAssertTrue(order.tabs.contains(result.selection))
                XCTAssertEqual(result.detail ?? result.selection, target)
            }
            XCTAssertEqual(order.resolve(PreviewTab(RootTab.library)).selection, .library)
            XCTAssertNil(order.resolve(.library).detail)
        }
    }
}
#endif
