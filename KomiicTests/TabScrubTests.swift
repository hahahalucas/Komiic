import XCTest
@testable import Komiic

final class TabScrubTests: XCTestCase {
    func testDragPreservesGrabOffsetAndSnapsToNearestTab() {
        let drag = TabScrub(home: .all, startX: 20, x: 160, width: 400, rightToLeft: false)
        XCTAssertEqual(drag.progress, 1.4, accuracy: 0.001)
        XCTAssertEqual(drag.tab, .favorites)
        let back = TabScrub(home: .all, startX: 350, x: 190, width: 400, rightToLeft: false)
        XCTAssertEqual(back.progress, drag.progress, accuracy: 0.001)
        XCTAssertEqual(back.tab, .favorites)
    }

    func testEdgesAndRightToLeftLayout() {
        for rtl in [false, true] {
            let start: CGFloat = rtl ? 350 : 50
            let end: CGFloat = rtl ? -40 : 440
            let forward = TabScrub(home: .all, startX: start, x: end, width: 400, rightToLeft: rtl)
            XCTAssertEqual(forward.tab, .account)
            XCTAssertEqual(forward.progress, 3)
            let back = TabScrub(home: .all, startX: 400 - start, x: 400 - end, width: 400, rightToLeft: rtl)
            XCTAssertEqual(back.tab, .home)
            XCTAssertEqual(back.progress, 0)
        }
    }

    func testEveryCatalogSectionIsOneDragAwayFromFavorites() {
        let position = AppPagerPosition()
        for section in CatalogPage.allCases {
            let scrub = TabScrub(home: section, startX: 50, x: 100, width: 400, rightToLeft: false)
            position.scrub = scrub
            XCTAssertEqual(AppPage.ordered.filter(scrub.shows), [.catalog(section), .favorites, .library, .account])
            for origin in AppPage.ordered {
                position.progress = CGFloat(origin.index)
                for page in AppPage.ordered where scrub.shows(page) {
                    let x = CGFloat(page.index) - position.progress + scrub.offset(for: page, from: position.progress)
                    XCTAssertEqual(x, CGFloat(page.tab.index) - 0.5)
                }
                XCTAssertEqual(position.catalogProgress, CGFloat(AppPage.catalog(section).index))
                XCTAssertEqual(position.homeOpacity, 0.5)
                XCTAssertEqual(position.opacity(for: .favorites), 0.5)
            }
        }
        position.scrub = nil
        XCTAssertEqual(position.settledPage, .account)
        XCTAssertEqual(position.tabProgress, 3)
    }
}
