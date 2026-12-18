#if EARSHOT_NAVIGATION_PREVIEW
import XCTest
@testable import Earshot

final class NavigationPreviewTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(PreviewOrder("unknown,navigate").pins, PreviewOrder.defaults)
        XCTAssertEqual(PreviewOrder("library,queue,library,navigate,unknown").tabs, [.library,.queue,.navigate])
        let full = PreviewOrder("downloads,settings,inbox,queue,library")
        XCTAssertEqual(full.tabs, [.downloads,.settings,.inbox,.library,.navigate])
        XCTAssertEqual(PreviewOrder(full.encoded), full)
    }

    func testMoveAndPin() {
        var order = PreviewOrder()
        order.move(.inbox, by: -1)
        order.move(.discover, by: 1)
        order.move(.library, by: 2)
        order.toggle(.settings)
        order.toggle(.library)
        order.toggle(.navigate)
        XCTAssertEqual(order, PreviewOrder())
        order.move(.inbox, by: 1)
        XCTAssertEqual(order.pins, [.queue, .inbox, .library, .discover])
        order.move(.inbox, by: -1)
        XCTAssertEqual(order, PreviewOrder())
        order.toggle(.queue)
        order.toggle(.settings)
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
