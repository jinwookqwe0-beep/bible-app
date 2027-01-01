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
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 10), "성경 탭")
    }

    private func chapter(_ app: XCUIApplication, _ title: String) -> XCUIElement { app.buttons["\(title), 권과 장 고르기"] }

    /// 왼쪽·오른쪽으로 밀면 넘어가고, 짧게 밀면 제자리, 세로로 밀면 장은 그대로이고 막대가 숨었다 나온다
    func testSwipeAndScroll() {
        let app = launch(["-demo", "idle"])
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 90), "본문이 안 뜸")
        sleep(3)
        app.swipeLeft()
        XCTAssertTrue(chapter(app, "룻기 2장").waitForExistence(timeout: 10), "왼쪽으로 밀어도 안 넘어감")
        app.swipeRight()
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 10), "오른쪽으로 밀어도 안 돌아옴")
        sleep(1)
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        XCTAssertTrue(chapter(app, "룻기 1장").exists, "짧게 밀었는데 넘어감")
        app.swipeUp()
        XCTAssertTrue(app.buttons["찾기"].waitForNonExistence(timeout: 10), "내려 읽어도 막대가 안 숨음")
        XCTAssertTrue(app.staticTexts["룻기 1장"].exists, "세로로 밀었는데 장이 바뀜")
        shot("ui-reading")
        app.swipeDown()
        XCTAssertTrue(app.buttons["찾기"].waitForExistence(timeout: 10), "올려도 막대가 안 나옴")
    }

    private func swipeUp(_ app: XCUIApplication, until element: XCUIElement) {
        for _ in 0..<15 where !(element.exists && element.isHittable) { app.swipeUp() }
        sleep(1)
    }

    func testReadAndUndo() {
        let app = launch(["-demo", "plan"])
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 90), "본문이 안 뜸")
        sleep(3)
        let read = app.buttons["1장 읽음"], undo = app.buttons["되돌리기"]
        swipeUp(app, until: read)
        read.tap()
        XCTAssertTrue(chapter(app, "룻기 2장").waitForExistence(timeout: 10), "읽음 뒤 2장이 안 옴")
        sleep(1)
        app.swipeRight()
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 10), "1장으로 안 돌아옴")
        sleep(1)
        swipeUp(app, until: undo)
        undo.tap()
        XCTAssertTrue(read.waitForExistence(timeout: 10), "되돌려도 읽음 단추가 안 돌아옴")
        shot("ui-undo")
    }

    /// 통독 단추 → 읽음 → 통독으로 돌아와 다음 장
    func testPlanReadAndReturn() {
        let app = launch(["-demo", "home-idle"])
        let start = app.buttons["12장 읽기"]
        XCTAssertTrue(start.waitForExistence(timeout: 90), "오늘 자리가 안 뜸")
        sleep(3)
        start.tap()
        XCTAssertTrue(chapter(app, "창세기 12장").waitForExistence(timeout: 10), "12장이 안 열림")
        sleep(1)
        let done = app.buttons["12장 읽음"], next = app.buttons["이어서 13장 읽기"]
        swipeUp(app, until: done)
        done.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 10), "통독으로 안 돌아옴")
        XCTAssertTrue(app.staticTexts["오늘 다 읽었어요"].waitForExistence(timeout: 10), "다 읽음 글이 안 뜸")
        sleep(1)
        shot("ui-plan-done")
        next.tap()
        XCTAssertTrue(chapter(app, "창세기 13장").waitForExistence(timeout: 10), "13장이 안 열림")
    }

    func testTextSizeStays() {
        var app = launch(["-demo", "idle", "-store", "ui-size"])
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 90), "본문이 안 뜸")
        sleep(3)
        app.buttons["글자와 화면"].tap()
        let slider = app.descendants(matching: .any)["글자 크기"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 10), "글자 설정 창이 안 뜸")
        sleep(1)
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        sleep(1)
        let chosen = slider.value as? String
        XCTAssertNotEqual(chosen, "19", "크기가 안 바뀜")
        shot("ui-size")
        app.terminate()
        app = launch(["-demo", "idle", "-store", "ui-size", "-keep", "1"])
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 90), "다시 켠 뒤 본문이 안 뜸")
        sleep(3)
        app.buttons["글자와 화면"].tap()
        let again = app.descendants(matching: .any)["글자 크기"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10), "글자 설정 창이 안 뜸")
        XCTAssertEqual(again.value as? String, chosen, "다시 켜니 크기가 안 남음")
    }

    func testLineStays() {
        var app = launch(["-demo", "idle", "-store", "ui-line"])
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 90), "본문이 안 뜸")
        sleep(3)
        verses(app, "1절 ").tap()
        let paint = verses(app, "칠하기")
        XCTAssertTrue(paint.waitForExistence(timeout: 10), "절 메뉴가 안 뜸")
        sleep(1)
        paint.tap()
        let add = app.buttons["한 줄 붙이기"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "칠했어요 띠가 안 뜸")
        add.tap()
        let field = app.textFields["한 줄"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "한 줄 칸이 안 뜸")
        sleep(2)
        field.typeText("먼저 온 사람")
        // 저장이 안 된 것인지 글이 안 써진 것인지 가른다
        XCTAssertEqual(field.value as? String, "먼저 온 사람", "칸에 글이 안 써짐")
        app.buttons["완료"].firstMatch.tap()
        sleep(1)
        shot("ui-line")
        app.terminate()
        app = launch(["-demo", "idle", "-store", "ui-line", "-keep", "1"])
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 90), "다시 켠 뒤 본문이 안 뜸")
        sleep(3)
        verses(app, "1절 ").tap()
        let row = app.buttons["한 줄 고치기"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "한 줄이 안 남음")
        XCTAssertEqual(row.value as? String, "먼저 온 사람", "한 줄 글이 다름")
    }

    private func openFind(_ app: XCUIApplication) -> XCUIElement {
        XCTAssertTrue(verses(app, "1절 ").waitForExistence(timeout: 90), "본문이 안 뜸")
        sleep(3)
        app.buttons["찾기"].tap()
        let field = app.textFields["찾기"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "창이 안 뜸")
        sleep(1)
        return field
    }

    /// 자리를 치면 자판 단추를 바꾸려고 자판을 다시 부른다. 그때 숫자 판이 글자 판으로 돌아가면 안 된다.
    func testNumberKeysStay() {
        let app = launch(["-demo", "idle"])
        let field = openFind(app)
        field.tap()
        sleep(1)
        field.typeText("룻 ")
        let more = app.keyboards.keys["more"].exists ? app.keyboards.keys["more"] : app.keyboards.keys["numbers"]
        more.tap()
        app.keyboards.keys["1"].tap()
        sleep(1)
        shot("ui-number-keys")
        XCTAssertTrue(app.keyboards.keys["2"].exists, "숫자 판이 글자 판으로 돌아감")
    }

    private func point(_ app: XCUIApplication, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y))
    }

    /// 목록이 맨 위면 끌어 내리면 닫히고, 가운데면 스크롤만
    func testDragSheetDown() {
        let app = launch(["-demo", "idle"])
        let field = openFind(app)
        app.swipeUp()
        sleep(1)
        point(app, 0.5).press(forDuration: 0.05, thenDragTo: point(app, 0.62), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        XCTAssertTrue(field.exists, "목록 가운데서 끌었는데 창이 닫힘")
        let genesis = verses(app, "창세기,"), listTop = genesisTop(app)
        for _ in 0..<8 where !(genesis.exists && genesis.frame.minY >= listTop) { app.swipeDown() }
        sleep(1)
        XCTAssertTrue(field.exists, "맨 위로 올리다 창이 닫힘")
        point(app, 0.35).press(forDuration: 0.05, thenDragTo: point(app, 0.97), withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "맨 위에서 끌어 내려도 창이 안 닫힘")
    }

    /// 목록의 맨 위(화면 y). 구약 칸 아래 128pt 자리.
    private func genesisTop(_ app: XCUIApplication) -> CGFloat { app.buttons["구약"].frame.maxY + 13 }

    func testPickBookAndChapter() {
        let app = launch(["-demo", "idle"])
        _ = openFind(app)
        let samuel = verses(app, "사무엘상,")
        XCTAssertTrue(samuel.waitForExistence(timeout: 10), "사무엘상 줄이 없음")
        samuel.tap()
        let three = app.buttons["3장"]
        XCTAssertTrue(three.waitForExistence(timeout: 10), "안 펼쳐짐")
        sleep(1)
        shot("ui-pick")
        three.tap()
        XCTAssertTrue(chapter(app, "사무엘상 3장").waitForExistence(timeout: 10), "3장이 안 열림")
    }

    func testLongPressChip() {
        let app = launch(["-demo", "idle"])
        _ = openFind(app)
        let chip = app.buttons["2장"]
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "장 칸이 없음")
        chip.press(forDuration: 1.2)
        let only = app.buttons["2장만 읽음으로"]
        XCTAssertTrue(only.waitForExistence(timeout: 10), "메뉴가 안 뜸")
        XCTAssertTrue(app.buttons["2장까지 모두 읽음으로"].exists, "까지 읽음이 없음")
        sleep(1)
        shot("ui-hold")
        only.tap()
        let read = app.buttons["2장, 읽음"]
        XCTAssertTrue(read.waitForExistence(timeout: 10), "읽음으로 안 바뀜")
        shot("ui-hold-read")
        app.buttons["되돌리기"].tap()
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "되돌리기가 안 됨")
    }

    func testSearchWord() {
        let app = launch(["-demo", "idle"])
        let field = openFind(app)
        field.tap()
        field.typeText("등불")
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "창세기 12:4.")).firstMatch
        let found = row.waitForExistence(timeout: 15)
        shot("ui-search")               // 안 나왔을 때의 화면도 남는다
        XCTAssertTrue(found, "결과가 안 나옴")
        row.tap()
        XCTAssertTrue(chapter(app, "창세기 12장").waitForExistence(timeout: 10), "결과가 안 열림")
    }

    private func memoRow(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "메모. 룻은")).firstMatch
    }

    /// 메모 탭에서 이어 쓰고, 완료를 누르지 않은 채 홈으로 나갔다가 강제로 꺼도 남는다
    func testMemoSurvivesKill() {
        var app = launch(["-demo", "memos-idle", "-store", "ui-memo"])
        XCTAssertTrue(memoRow(app).waitForExistence(timeout: 90), "메모 목록이 안 뜸")
        sleep(3)
        memoRow(app).tap()
        let resume = app.buttons["이어 쓰기"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10), "메모 창이 안 뜸")
        resume.tap()
        let text = app.textViews["메모"]
        XCTAssertTrue(text.waitForExistence(timeout: 10), "쓰는 칸이 없음")
        sleep(2)
        text.typeText(" 남는 말")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.terminate()
        app = launch(["-demo", "memos-idle", "-store", "ui-memo", "-keep", "1"])
        XCTAssertTrue(memoRow(app).waitForExistence(timeout: 90), "다시 켠 뒤 목록이 안 뜸")
        XCTAssertTrue(memoRow(app).label.contains("남는 말"), "쓰던 글이 안 남음: \(memoRow(app).label)")
        shot("ui-memo-kept")
    }

    func testMemoOrderStays() {
        var app = launch(["-demo", "memos-idle", "-store", "ui-order"])
        let recent = app.buttons["순서, 최근 순"]
        XCTAssertTrue(recent.waitForExistence(timeout: 90), "순서 단추가 없음")
        sleep(3)
        recent.tap()
        let bible = app.buttons["성경 순"]
        XCTAssertTrue(bible.waitForExistence(timeout: 10), "순서 메뉴가 안 뜸")
        sleep(1)
        shot("ui-memo-order")
        bible.tap()
        XCTAssertTrue(app.buttons["순서, 성경 순"].waitForExistence(timeout: 10), "순서가 안 바뀜")
        app.terminate()
        app = launch(["-demo", "memos-idle", "-store", "ui-order", "-keep", "1"])
        XCTAssertTrue(app.buttons["순서, 성경 순"].waitForExistence(timeout: 90), "다시 켜니 순서가 안 남음")
    }

    /// 인자 없이 보통으로 켜면 지어낸 글이 없고, 본문 파일을 고르라는 화면이 보인다
    /// 처음 화면에서 창세기 12장을 고르고 시작 → 껐다 켜도 처음 화면이 안 나오고 12장까지 읽음
    func testFirstScreenPickAndRestart() {
        var app = launch(["-demo", "first-ui", "-store", "ui-first"])
        let chapter = app.buttons["창세기 12장"]
        XCTAssertTrue(chapter.waitForExistence(timeout: 90), "처음 화면이 안 뜸")
        sleep(2)
        chapter.tap()
        let start = app.buttons["창세기 13장부터 시작"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), "고른 장이 단추에 안 보임")
        start.tap()
        XCTAssertTrue(app.buttons["설정"].waitForExistence(timeout: 10), "통독으로 안 감")
        sleep(2)
        app.terminate()
        app = launch(["-demo", "first-ui", "-store", "ui-first", "-keep", "1"])
        XCTAssertTrue(app.buttons["설정"].waitForExistence(timeout: 90), "처음 화면이 다시 뜸")
        sleep(2)
        app.buttons["설정"].tap()
        let row = app.buttons["읽은 곳 고치기"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "설정이 안 뜸")
        XCTAssertEqual(row.value as? String, "창세기 12장까지", "읽은 곳이 안 남음")
        shot("ui-first-kept")
    }

    /// 아무것도 안 고르고 시작해도(기록 파일이 안 생긴다) 껐다 켜면 처음 화면이 안 나온다
    func testFirstScreenStartWithoutPicking() {
        var app = launch(["-demo", "first-ui", "-store", "ui-first-one"])
        let start = app.buttons["창세기 1장부터 시작"]
        XCTAssertTrue(start.waitForExistence(timeout: 90), "처음 화면이 안 뜸")
        sleep(2)
        start.tap()
        XCTAssertTrue(app.buttons["설정"].waitForExistence(timeout: 10), "통독으로 안 감")
        sleep(2)
        app.terminate()
        app = launch(["-demo", "first-ui", "-store", "ui-first-one", "-keep", "1"])
        XCTAssertTrue(app.buttons["설정"].waitForExistence(timeout: 90), "다시 켠 화면이 안 뜸")
        XCTAssertFalse(app.buttons["창세기 1장부터 시작"].waitForExistence(timeout: 3), "처음 화면이 다시 뜸")
    }

    /// 설정 → 백업 화면까지. keep이면 앞서 켠 앱의 기록을 이어 쓴다.
    private func openBackupPage(_ store: String, keep: Bool = false) -> XCUIApplication {
        let app = launch(["-demo", "backup-ui", "-store", store] + (keep ? ["-keep", "1"] : []))
        XCTAssertTrue(app.buttons["설정"].waitForExistence(timeout: 90), "통독이 안 뜸")
        sleep(2)
        app.buttons["설정"].tap()
        let row = app.buttons["백업"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "설정이 안 뜸")
        row.tap()
        XCTAssertTrue(app.buttons["파일로 내보내기"].waitForExistence(timeout: 10), "백업 화면이 안 뜸")
        sleep(1)
        return app
    }

    /// 백업 화면에서 파일로 내보내기를 눌러 시스템 고르기 창을 띄운다
    private func openExportPicker(_ store: String) -> XCUIApplication {
        let app = openBackupPage(store)
        app.buttons["파일로 내보내기"].tap()
        return app
    }

    private func button(_ app: XCUIApplication, _ labels: [String]) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }

    /// 떠 있는 고르기 창을 취소해 닫는다
    private func cancelPicker(_ app: XCUIApplication, _ before: String, _ after: String) {
        let save = button(app, ["Save", "저장"])
        let shown = save.waitForExistence(timeout: 30)
        shot(before)        // 안 떴을 때의 화면도 남는다
        XCTAssertTrue(shown, "고르기 창이 안 뜸")
        // 이 창에는 취소 단추가 없을 수 있다(iOS 26: 뒤로, 더 보기, 저장). 있으면 누르고, 없으면 아래로 끌어 닫는다.
        let cancel = app.navigationBars.buttons
            .matching(NSPredicate(format: "label IN %@", ["Cancel", "취소", "Close", "닫기"])).firstMatch
        if cancel.exists {
            cancel.tap()
        } else {
            let top = app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
            top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        }
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: save)
        let result = XCTWaiter.wait(for: [closed], timeout: 10)
        shot(after)
        XCTAssertEqual(result, .completed, "고르기 창이 안 닫힘")
    }

    /// 백업이 없을 때 진짜 고르기 창을 취소하면 없는 그대로다
    func testExportCancelKeepsLastBackup() {
        let app = openExportPicker("ui-export-cancel")
        cancelPicker(app, "ui-export-picker", "ui-export-cancelled")
        XCTAssertTrue(app.staticTexts["아직 백업이 없어요"].waitForExistence(timeout: 10), "취소했는데 백업한 것으로 남음")
        XCTAssertFalse(app.staticTexts["마지막 백업"].exists, "취소했는데 백업한 때가 남음")
    }

    /// 이미 백업이 있을 때 취소하면 마지막 백업 때가 그대로다 (지우거나 새로 적으면 걸린다)
    func testExportCancelKeepsEarlierBackup() {
        // 시연 backup-page가 오전 7:10에 내보낸 기록을 만든다 (멈춘 시계는 9:41)
        var app = launch(["-demo", "backup-page", "-store", "ui-export-keep"])
        XCTAssertTrue(app.staticTexts["오늘 오전 7:10"].waitForExistence(timeout: 90), "백업 있는 상태가 안 만들어짐")
        app.terminate()
        app = openBackupPage("ui-export-keep", keep: true)
        XCTAssertTrue(app.staticTexts["마지막 백업"].exists && app.staticTexts["오늘 오전 7:10"].exists, "취소 전 백업 때가 없음")
        app.buttons["파일로 내보내기"].tap()
        cancelPicker(app, "ui-export-keep-picker", "ui-export-keep-cancelled")
        XCTAssertTrue(app.staticTexts["마지막 백업"].exists && app.staticTexts["오늘 오전 7:10"].exists, "취소 뒤 화면의 백업 때가 바뀜")
        // 화면을 새로 안 그렸을 수 있어, 껐다 켜서 저장된 때를 다시 읽는다
        app.terminate()
        app = openBackupPage("ui-export-keep", keep: true)
        XCTAssertTrue(app.staticTexts["마지막 백업"].exists && app.staticTexts["오늘 오전 7:10"].exists, "취소 뒤 저장된 백업 때가 바뀜")
    }

    /// 진짜 저장도 한 번 해 본다. 시뮬레이터의 고르기 창에서 저장 단추를 못 누르면 건너뛴다(시연 backup-done이 대신한다).
    func testExportSave() throws {
        let app = openExportPicker("ui-export-save")
        let save = button(app, ["Save", "저장"])
        let found = save.waitForExistence(timeout: 30)
        shot("ui-export-save-picker")
        try XCTSkipUnless(found && save.isEnabled, "고르기 창의 저장 단추를 못 누름")
        save.tap()
        let replace = button(app, ["Replace", "대치"])
        if replace.waitForExistence(timeout: 3) { replace.tap() }
        XCTAssertTrue(app.staticTexts["마지막 백업"].waitForExistence(timeout: 15), "저장했는데 백업한 때가 안 남음")
        shot("ui-export-saved")
    }

    /// 아이폰 기본 접근성 검사. 걸린 것은 파일에 모두 적고 실패로 치지 않는다(보고서에 옮긴다).
    private func audit(_ app: XCUIApplication, _ screen: String, into found: inout [String], file: String) {
        sleep(1)
        var lines: [String] = []
        do {
            try app.performAccessibilityAudit { issue in
                var place = ""
                if let element = issue.element, element.exists {
                    let f = element.frame
                    place = " [\(element.label)] \(Int(f.width))x\(Int(f.height)) @\(Int(f.minX)),\(Int(f.minY))"
                }
                // 글자 크기 말고는 무엇이 걸렸는지 알 수 있게 긴 설명도 남긴다
                let why = issue.auditType == .dynamicType ? "" : " — \(issue.detailedDescription)"
                lines.append("\(screen): \(issue.compactDescription)\(place)\(why)")
                return true
            }
        } catch { lines.append("\(screen): 검사를 못 돌림 \(error)") }
        found += lines.isEmpty ? ["\(screen): 걸린 것 없음"] : lines
        write(found, file)          // 뒤에서 실패해도 여기까지는 남는다
    }

    private func write(_ found: [String], _ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["OUT_DIR"] else { return }
        try? found.joined(separator: "\n").write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).txt"),
                                                  atomically: true, encoding: .utf8)
    }

    /// 통독, 읽기, 고르기, 메모, 설정, 백업을 한 번 켜서 검사한다. 읽기에서는 절 덩어리를 센다.
    func testAccessibilityMain() {
        var found: [String] = []
        let app = launch(["-demo", "backup-ui", "-store", "ui-audit"])
        XCTAssertTrue(app.buttons["설정"].waitForExistence(timeout: 90), "통독이 안 뜸")
        sleep(2)
        audit(app, "통독", into: &found, file: "audit-main")
        app.buttons["성경"].tap()
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 10), "본문이 안 뜸")
        sleep(1)
        // 절 하나가 한 덩어리: 룻기 1장은 22절. 머리글은 위의 권과 장 단추
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+절 .*")).count, 22, "절 덩어리 수")
        audit(app, "읽기", into: &found, file: "audit-main")
        chapter(app, "룻기 1장").tap()
        XCTAssertTrue(app.buttons["닫기"].waitForExistence(timeout: 10), "고르기 창이 안 뜸")
        audit(app, "고르기", into: &found, file: "audit-main")
        app.buttons["닫기"].tap()
        sleep(1)
        app.buttons["메모"].tap()
        audit(app, "메모", into: &found, file: "audit-main")
        app.buttons["통독"].tap()
        sleep(1)
        app.buttons["설정"].tap()
        XCTAssertTrue(app.buttons["백업"].waitForExistence(timeout: 10), "설정이 안 뜸")
        audit(app, "설정", into: &found, file: "audit-main")
        app.buttons["백업"].tap()
        XCTAssertTrue(app.buttons["파일로 내보내기"].waitForExistence(timeout: 10), "백업 화면이 안 뜸")
        audit(app, "백업", into: &found, file: "audit-main")
    }

    func testAccessibilityFirst() {
        var found: [String] = []
        let app = launch(["-demo", "first-ui", "-store", "ui-audit-first"])
        XCTAssertTrue(app.buttons["창세기 1장부터 시작"].waitForExistence(timeout: 90), "처음 화면이 안 뜸")
        sleep(2)
        audit(app, "처음", into: &found, file: "audit-first")
    }

    func testAccessibilityDiffer() {
        var found: [String] = []
        let app = launch(["-demo", "differ-ui", "-store", "ui-audit-differ"])
        XCTAssertTrue(app.buttons["합치기"].waitForExistence(timeout: 90), "견주는 화면이 안 뜸")
        sleep(2)
        audit(app, "견주기", into: &found, file: "audit-differ")
    }

    /// 홈 화면의 아이콘(밝게, 어둡게) 사진
    func testHomeScreenIcon() {
        XCUIDevice.shared.press(.home)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = home.icons["Bible"]
        for _ in 0..<4 {
            sleep(1)
            if icon.exists && icon.isHittable { break }
            home.swipeLeft()
        }
        shot("ui-home-icon")
        XCTAssertTrue(icon.exists, "홈 화면에 아이콘이 없음")
        XCUIDevice.shared.appearance = .dark
        // 홈 화면 아이콘의 어두운 모양은 화면 모드와 따로 고른다: 빈 곳 길게 → Edit → Customize → Dark.
        // 이 판의 메뉴가 다르면 무엇이 보였는지만 남긴다(설치 파일의 어두운 아이콘은 빌드 작업이 따로 본다).
        var missing: [String] = []
        func tapIfThere(_ label: String) -> Bool {
            let b = home.buttons[label].firstMatch
            guard b.waitForExistence(timeout: 5) else {
                missing.append("\(label) 없음. 보인 단추: \(home.buttons.allElementsBoundByIndex.prefix(40).map(\.label))")
                return false
            }
            b.tap()
            return true
        }
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65)).press(forDuration: 2)
        if tapIfThere("Edit"), tapIfThere("Customize"), tapIfThere("Dark") {
            sleep(1)
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        }
        XCUIDevice.shared.press(.home)          // 첫 쪽으로 돌아가므로 아이콘이 있는 쪽까지 다시 넘긴다
        sleep(2)
        for _ in 0..<4 where !(icon.exists && icon.isHittable) { home.swipeLeft(); sleep(1) }
        sleep(2)
        shot("ui-home-icon-dark")
        write(missing, "home-menu")
        XCUIDevice.shared.appearance = .light
    }

    func testPlainLaunchHasNoDemoText() {
        let app = launch([])
        // 새로 깐 앱이면 처음 화면이 먼저 나온다
        let start = app.buttons["창세기 1장부터 시작"]
        XCTAssertTrue(start.waitForExistence(timeout: 60), "새로 깐 앱에 처음 화면이 안 뜸")
        shot("ui-plain-first")
        start.tap()
        XCTAssertTrue(app.buttons["성경"].waitForExistence(timeout: 60))
        shot("ui-plain-plan")
        app.buttons["성경"].tap()
        XCTAssertTrue(app.staticTexts["아직 성경 본문이 없어요"].waitForExistence(timeout: 30), "본문 없음 화면이 아님")
        XCTAssertFalse(verses(app, "1절 ").exists, "지어낸 글이 보임")
        shot("ui-plain-bible")
    }

    // MARK: 글과 기록을 잃지 않는 길

    /// 본문 보기 중에는 화면 가운데가 메모 창이라, 창 위쪽의 본문만 끌어 장 끝 단추를 올린다
    private func scrollAbove(_ app: XCUIApplication, until element: XCUIElement) {
        for _ in 0..<25 {
            if element.exists && element.isHittable && element.frame.midY < 290 { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.31))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.14)))
        }
        sleep(1)
    }

    /// 1절로 메모를 쓰기 시작하고 "본문 보기"까지
    private func writeInHalf(_ app: XCUIApplication, _ words: String, photo: String) {
        verses(app, "1절 ").tap()
        let memo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "메모로 빼기")).firstMatch
        XCTAssertTrue(memo.waitForExistence(timeout: 10), "절 메뉴가 안 뜸")
        memo.tap()
        let text = app.textViews["메모"]
        XCTAssertTrue(text.waitForExistence(timeout: 10), "메모 창이 안 뜸")
        sleep(2)
        text.typeText(words)
        app.buttons["본문 보기"].tap()
        // 창이 그냥 닫혀도 뒤의 확인이 통과하므로, 본문 보기로 내려간 것을 여기서 본다
        XCTAssertTrue(app.buttons["넓게 쓰기"].waitForExistence(timeout: 10), "본문 보기로 안 내려감")
        XCTAssertTrue(app.textViews["메모"].exists, "쓰는 칸이 없음")
        sleep(1)
        shot(photo)
    }

    /// 통독의 오늘 마지막 장에서 본문 보기 중에 "읽음": 메모를 저장해 닫고 통독으로 간다
    func testReadClosesMemoFromBodyView() {
        let app = launch(["-demo", "home-idle"])
        let start = app.buttons["12장 읽기"]
        XCTAssertTrue(start.waitForExistence(timeout: 90), "오늘 자리가 안 뜸")
        sleep(3)
        start.tap()
        XCTAssertTrue(chapter(app, "창세기 12장").waitForExistence(timeout: 10), "12장이 안 열림")
        sleep(1)
        writeInHalf(app, "본문을 보며 남긴 말", photo: "ui-memo-half-read")
        let done = app.buttons["12장 읽음"]
        scrollAbove(app, until: done)
        done.tap()
        XCTAssertTrue(app.buttons["이어서 13장 읽기"].waitForExistence(timeout: 10), "통독으로 안 돌아옴")
        sleep(1)
        XCTAssertFalse(app.textViews["메모"].exists, "메모 창이 남음")
        XCTAssertEqual(app.keyboards.count, 0, "자판이 남음")
        shot("ui-memo-closed-plan")
        XCTAssertTrue(app.buttons["메모"].isHittable, "막대가 안 눌림")
        app.buttons["메모"].tap()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "본문을 보며 남긴 말")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "메모 탭에 글이 없음")
    }

    /// 자유 읽기에서 본문 보기 중에 "다음 장": 메모 창이 닫히고 새 장은 맨 위에서 시작한다
    func testNextChapterClosesMemoAndStartsAtTop() {
        let app = launch(["-demo", "idle"])
        XCTAssertTrue(chapter(app, "룻기 1장").waitForExistence(timeout: 90), "본문이 안 뜸")
        sleep(3)
        writeInHalf(app, "다음 장 전에 남긴 말", photo: "ui-memo-half-next")
        let next = app.buttons["룻기 2장"]
        scrollAbove(app, until: next)
        next.tap()
        XCTAssertTrue(chapter(app, "룻기 2장").waitForExistence(timeout: 10), "2장으로 안 넘어감")
        sleep(1)
        XCTAssertFalse(app.textViews["메모"].exists, "메모 창이 남음")
        let first = verses(app, "1절 ")
        XCTAssertTrue(first.isHittable && first.frame.minY < 320, "새 장이 맨 위가 아님: \(first.frame)")
        shot("ui-memo-closed-next")
    }

    /// 쓴 메모를 다 지우고 "완료"하면 되돌리기 띠가 뜨고, 누르면 돌아온다
    private func emptyAndUndo(_ app: XCUIApplication, _ name: String) {
        let text = app.textViews["메모"]
        if !text.waitForExistence(timeout: 10) {
            shot("ui-fail-\(name)")
            XCTFail("\(name): 쓰는 칸이 없음\n\(app.debugDescription)")
        }
        sleep(2)
        let count = (text.value as? String)?.count ?? 0
        XCTAssertGreaterThan(count, 0, "쓴 글이 없음")
        text.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count + 2))
        app.buttons["완료"].tap()
        XCTAssertTrue(app.staticTexts["메모를 지웠어요"].waitForExistence(timeout: 10), "\(name): 되돌리기 띠가 없음")
        shot("ui-memo-emptied-\(name)")
        app.buttons["되돌리기"].tap()
    }

    /// 본문 보기에서 메모를 다 지우고 "읽음 · 통독으로": 되돌리기 띠가 통독 화면에 남아 눌린다
    func testEmptiedMemoToastFollowsToPlan() {
        let app = launch(["-demo", "home-memo", "-store", "ui-emptied-plan"])
        let resume = app.buttons["이어 쓰기"]
        XCTAssertTrue(resume.waitForExistence(timeout: 90), "메모 창이 안 뜸")
        sleep(3)
        resume.tap()
        let body = app.buttons["본문 보기"]
        XCTAssertTrue(body.waitForExistence(timeout: 10), "본문 보기가 없음")
        sleep(1)
        body.tap()
        sleep(2)
        let text = app.textViews["메모"]
        XCTAssertTrue(text.waitForExistence(timeout: 10), "쓰는 칸이 없음")
        let count = (text.value as? String)?.count ?? 0
        XCTAssertGreaterThan(count, 0, "쓴 글이 없음")
        text.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count + 2))
        let done = app.buttons["12장 읽음"]
        scrollAbove(app, until: done)
        done.tap()
        XCTAssertTrue(app.staticTexts["메모를 지웠어요"].waitForExistence(timeout: 10), "되돌리기 띠가 없음")
        XCTAssertTrue(app.buttons["이어서 13장 읽기"].exists, "통독 화면이 아님")     // 띠는 6초라 기다리지 않는다
        shot("ui-memo-emptied-plan")
        app.buttons["되돌리기"].tap()
        sleep(1)
        app.buttons["메모"].tap()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "옛 메모 글")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "되돌린 메모가 메모 탭에 없음")
    }

    /// 메모 창 안을 진짜로 눌러도 창이 남고, 머리를 끌면 닫힌다
    func testTapsInsideMemoKeepItOpen() {
        let app = launch(["-demo", "memos-idle", "-store", "ui-inside"])
        XCTAssertTrue(memoRow(app).waitForExistence(timeout: 90), "메모 목록이 안 뜸")
        sleep(3)
        memoRow(app).tap()
        let resume = app.buttons["이어 쓰기"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10), "메모 창이 안 뜸")
        resume.tap()
        let text = app.textViews["메모"]
        XCTAssertTrue(text.waitForExistence(timeout: 10), "쓰는 칸이 없음")
        sleep(2)
        text.typeText(" 안을 누름")
        let more = app.buttons["모두 보기"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "성경 글이 세 줄을 안 넘음")
        more.tap()
        XCTAssertTrue(app.buttons["접기"].waitForExistence(timeout: 10), "안 펼쳐짐")
        sleep(1)
        XCTAssertTrue(text.exists, "펼치기를 눌렀는데 창이 닫힘")
        text.tap()
        sleep(1)
        XCTAssertTrue(text.exists && app.buttons["완료"].exists, "쓰는 칸을 눌렀는데 창이 닫힘")
        shot("ui-memo-inside")
        let head = app.buttons["완료"].frame.midY
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: app.frame.width / 2, dy: head))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: app.frame.width / 2, dy: app.frame.height - 60)))
        XCTAssertTrue(text.waitForNonExistence(timeout: 10), "끌어도 안 닫힘")
        XCTAssertTrue(memoRow(app).waitForExistence(timeout: 10) && memoRow(app).label.contains("안을 누름"), "적은 글이 없음")
    }

    func testEmptiedMemoCanBeUndoneInMemoTab() {
        let app = launch(["-demo", "memos-idle", "-store", "ui-emptied"])
        XCTAssertTrue(memoRow(app).waitForExistence(timeout: 90), "메모 목록이 안 뜸")
        sleep(3)
        memoRow(app).tap()
        let resume = app.buttons["이어 쓰기"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10), "메모 창이 안 뜸")
        resume.tap()
        emptyAndUndo(app, "tab")
        XCTAssertTrue(memoRow(app).waitForExistence(timeout: 10), "되돌렸는데 메모가 없음")

        // 창의 머리를 아래로 끌면 저장하고 닫힌다
        memoRow(app).tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 10), "메모 창이 안 뜸")
        resume.tap()
        let text = app.textViews["메모"]
        XCTAssertTrue(text.waitForExistence(timeout: 10), "쓰는 칸이 없음")
        sleep(2)
        text.typeText(" 끌어 닫기")
        let head = app.buttons["완료"].frame.midY
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: app.frame.width / 2, dy: head))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: app.frame.width / 2, dy: app.frame.height - 60)))
        XCTAssertTrue(text.waitForNonExistence(timeout: 10), "끌어도 안 닫힘")
        XCTAssertTrue(memoRow(app).waitForExistence(timeout: 10) && memoRow(app).label.contains("끌어 닫기"), "끌어 닫은 글이 없음")
    }

    func testEmptiedMemoCanBeUndoneInBible() {
        let app = launch(["-demo", "memos-idle", "-store", "ui-emptied-bible"])
        XCTAssertTrue(memoRow(app).waitForExistence(timeout: 90), "메모 목록이 안 뜸")
        sleep(3)
        memoRow(app).tap()
        let resume = app.buttons["이어 쓰기"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10), "메모 창이 안 뜸")
        resume.tap()
        let body = app.buttons["본문 보기"]
        XCTAssertTrue(body.waitForExistence(timeout: 10), "본문 보기가 없음")
        sleep(1)
        body.tap()          // 성경 탭이 이어받아 쓴다
        sleep(2)
        emptyAndUndo(app, "bible")
        app.buttons["메모"].tap()
        XCTAssertTrue(memoRow(app).waitForExistence(timeout: 10), "되돌렸는데 메모가 없음")
    }

    /// 한 줄을 다 비운 채 앱이 뒤로 가고 그대로 꺼져도 옛 한 줄은 남는다
    func testEmptyLineSurvivesBackgroundAndKill() {
        var app = launch(["-demo", "idle", "-store", "ui-line"])
        var verse = verses(app, "3절 ")
        XCTAssertTrue(verse.waitForExistence(timeout: 90), "본문이 안 뜸")
        sleep(3)
        verse.tap()
        let paint = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "칠하기")).firstMatch
        XCTAssertTrue(paint.waitForExistence(timeout: 10), "절 메뉴가 안 뜸")
        paint.tap()
        let add = app.buttons["한 줄 붙이기"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), "칠한 뒤 띠가 없음")
        add.tap()
        var field = app.textFields["한 줄"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "한 줄 칸이 없음")
        sleep(2)
        field.typeText("옛 한 줄\n")
        sleep(2)
        verse.tap()
        let edit = app.buttons["한 줄 고치기"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "고치기가 없음")
        edit.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 10), "한 줄 칸이 안 열림")
        sleep(2)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(field.waitForExistence(timeout: 10), "돌아오니 칸이 닫힘")
        sleep(2)
        shot("ui-line-emptied-back")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.terminate()
        app = launch(["-demo", "idle", "-store", "ui-line", "-keep", "1"])
        verse = verses(app, "3절 ")
        XCTAssertTrue(verse.waitForExistence(timeout: 90), "다시 켠 뒤 본문이 안 뜸")
        sleep(3)
        verse.tap()
        let kept = app.buttons["한 줄 고치기"]
        XCTAssertTrue(kept.waitForExistence(timeout: 10), "옛 한 줄이 없음")
        XCTAssertEqual(kept.value as? String, "옛 한 줄")
        shot("ui-line-kept")
    }
}
