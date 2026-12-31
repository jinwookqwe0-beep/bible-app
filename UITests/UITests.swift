import XCTest

/// 진짜 손짓: 앱 안의 함수를 부르지 않고 화면을 누르고 끈다.
final class UITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func shot(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["OUT_DIR"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }

    private func verses(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    func testTapVerseOnce() {
        let app = launch(["-demo", "idle"])
        let verse = verses(app, "3절 ")
        XCTAssertTrue(verse.waitForExistence(timeout: 90), "본문이 안 뜸")
        verse.tap()
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "룻기 1:")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "한 번 눌러도 절 메뉴가 안 뜸")
        shot("ui-tap")
    }

    func testSwitchTabs() {
        let app = launch(["-demo", "idle"])
        XCTAssertTrue(verses(app, "1절 ").waitForExistence(timeout: 90), "본문이 안 뜸")
        app.buttons["메모"].tap()
        XCTAssertTrue(app.staticTexts["메모"].waitForExistence(timeout: 10), "메모 탭")
        app.buttons["통독"].tap()
        XCTAssertTrue(app.staticTexts["통독"].waitForExistence(timeout: 10), "통독 탭")
        app.buttons["성경"].tap()
        XCTAssertTrue(app.staticTexts["룻기 1장"].waitForExistence(timeout: 10), "성경 탭")
    }

    func testDragSheetDown() {
        let app = launch(["-demo", "idle"])
        XCTAssertTrue(verses(app, "1절 ").waitForExistence(timeout: 90), "본문이 안 뜸")
        app.buttons["찾기"].tap()
        let close = app.buttons["닫기"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "창이 안 뜸")
        sleep(1)
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(close.waitForNonExistence(timeout: 10), "끌어 내려도 창이 안 닫힘")
    }

    /// 인자 없이 보통으로 켜면 지어낸 글이 없고, 본문 파일을 고르라는 화면이 보인다
    func testPlainLaunchHasNoDemoText() {
        let app = launch([])
        XCTAssertTrue(app.buttons["성경"].waitForExistence(timeout: 60))
        shot("ui-plain-plan")
        app.buttons["성경"].tap()
        XCTAssertTrue(app.staticTexts["아직 성경 본문이 없어요"].waitForExistence(timeout: 30), "본문 없음 화면이 아님")
        XCTAssertFalse(verses(app, "1절 ").exists, "지어낸 글이 보임")
        shot("ui-plain-bible")
    }
}
