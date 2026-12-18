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
