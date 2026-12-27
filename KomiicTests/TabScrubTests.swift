import XCTest
@testable import Komiic

final class TabScrubTests: XCTestCase {
    func testInvalidProgressDoesNotSelectAnOutOfRangePage() {
        let position = AppPagerPosition()
        for value: CGFloat in [-1, .infinity, .nan, CGFloat(AppPage.ordered.count)] {
            position.progress = value
            XCTAssertNil(position.settledPage)
        }
        position.progress = 0
        XCTAssertEqual(position.settledPage, .catalog(.all))
    }

    func testFingerChoosesTheItemUnderneathAtRelease() {
        for (index, tab) in AppTab.allCases.enumerated() {
            let x = CGFloat(index) * 100
            for delta: CGFloat in [1, 50, 99] {
                XCTAssertEqual(TabScrub(x: x + delta, width: 400, rightToLeft: false).tab, tab)
                XCTAssertEqual(TabScrub(x: 400 - x - delta, width: 400, rightToLeft: true).tab, tab)
            }
        }
    }

    func testEdgesClampAndPreviewMovesContinuously() {
        XCTAssertEqual(TabScrub(x: -100, width: 400, rightToLeft: false).progress, 0)
        XCTAssertEqual(TabScrub(x: 500, width: 400, rightToLeft: false).progress, 3)
        XCTAssertEqual(TabScrub(x: 90, width: 400, rightToLeft: false).progress, 0.4, accuracy: 0.001)
        XCTAssertEqual(TabScrub(x: 310, width: 400, rightToLeft: true).progress, 0.4, accuracy: 0.001)
    }

    func testContentSwipesStillDriveTheirOwnHeaderAndTabProgress() {
        let position = AppPagerPosition()
        for section in CatalogPage.allCases {
            position.progress = CGFloat(AppPage.catalog(section).index)
            XCTAssertEqual(position.settledPage, .catalog(section))
            XCTAssertEqual(position.tabProgress, 0)
            XCTAssertEqual(position.homeOpacity, 1)
        }
        position.progress = CGFloat(AppPage.favorites.index) + 0.5
        XCTAssertNil(position.settledPage)
        XCTAssertEqual(position.opacity(for: .favorites), 0.5)
        XCTAssertEqual(position.opacity(for: .library), 0.5)
    }
}
