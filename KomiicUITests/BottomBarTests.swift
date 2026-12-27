import XCTest

final class BottomBarTests: XCTestCase {
    @MainActor
    func testDraggingAndTapping() throws {
        let app = XCUIApplication()
        app.launch()
        let names = ["首页","喜爱","资料库","账号"]
        func button(_ i: Int) -> XCUIElement { app.buttons[names[i]].firstMatch }
        func center(_ i: Int) -> XCUICoordinate {
            button(i).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        }
        func check(_ i: Int, _ label: String) {
            Thread.sleep(forTimeInterval: 0.7)
            let photo = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            photo.name = label
            photo.lifetime = .keepAlways
            add(photo)
            print("CHECK", label, names.map { app.buttons[$0].firstMatch.isSelected })
            XCTAssertTrue(button(i).isSelected, label)
        }
        XCTAssertTrue(button(0).waitForExistence(timeout: 10))
        guard button(0).exists else { print(app.debugDescription); return }
        check(0,"home")
        let start = center(0)
        let target = center(2).withOffset(CGVector(dx: -32, dy: 0))
        let flag = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("komiic-first-drag")
        try Data(String(Date().timeIntervalSince1970).utf8).write(to: flag)
        start.press(forDuration: 0.65, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 26.0)
        check(2,"library")
        XCTAssertTrue(app.staticTexts["我的书柜"].waitForExistence(timeout: 4))
        center(2).press(forDuration: 0.35, thenDragTo: center(1))
        check(1,"favorites")
        XCTAssertTrue(app.staticTexts["我的喜爱"].waitForExistence(timeout: 4))
        center(3).tap()
        check(3,"tap-account")
        center(3).press(forDuration: 0.5, thenDragTo: center(0))
        check(0,"back-home")
        center(0).press(forDuration: 0.4, thenDragTo: center(0).withOffset(CGVector(dx: 25,dy: -5)))
        check(0,"short-drag")
        center(1).tap()
        check(1,"tap-favorites")
        app.swipeLeft()
        check(2,"content-swipe")
    }
}
