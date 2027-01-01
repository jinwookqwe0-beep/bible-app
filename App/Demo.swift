import UIKit

/// 시연의 멈춘 시계. 기록을 만드는 동안에만 옮긴다.
final class DemoClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

/// 맥 시험 빌드에서 스스로 도는 시연. 화면 좌표를 진짜 누르기와 같은 함수에 넘기고,
/// 통과/실패를 Documents/result-<이름>.txt에 남긴다.
@MainActor
final class Demo {
    private let scene: String
    private let model: AppModel
    private let root: RootController
    private let clock: DemoClock
    private var reader: ReaderController { root.reader }
    private var failures: [String] = []
    private var keyboard: CGRect?
    private var keyboardHides = 0
    private var seed: Data?             // 백업 장면에서 두 쪽이 같이 가진 기록
    private var records: URL?

    /// 시연용 앱: 지어낸 본문, 임시 폴더와 설정, 멈춘 시계(2027년 3월 13일 토요일 오전 9:41, 한국 시간)
    static func launch(scene: String, window: UIWindow) {
        var seoul = Calendar(identifier: .gregorian)
        seoul.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let now = seoul.date(from: DateComponents(year: 2027, month: 3, day: 13, hour: 9, minute: 41))!
        let tmp = FileManager.default.temporaryDirectory
        let keep = Launch.value("-keep") == "1"             // 껐다 켜기의 둘째 실행
        let records = tmp.appendingPathComponent("demo-\(Launch.value("-store") ?? UUID().uuidString)")
        if !keep { try? FileManager.default.removeItem(at: records) }
        let defaults = UserDefaults(suiteName: "bible.demo")!
        if !keep { defaults.removePersistentDomain(forName: "bible.demo") }
        let textFolder = tmp.appendingPathComponent("demo-text-\(UUID().uuidString)")
        let clock = DemoClock(now)
        // 기록을 못 열었거나 사본만 남은 장면: 11장까지 읽은 씨앗 기록을 두고, 본 자리에는 새 판 파일이나 사본만
        if scene.hasPrefix("closed") || scene == "copy-restored" {
            let seed = records.appendingPathExtension("seed")
            try? FileManager.default.removeItem(at: seed)
            try? (try? Store(folder: seed, clock: { clock.now }, calendar: seoul))?.correctPosition(through: ChapterRef(1, 11))
            try? FileManager.default.createDirectory(at: records, withIntermediateDirectories: true)
            if scene == "copy-restored" {
                try? FileManager.default.copyItem(at: seed.appendingPathComponent("copies"), to: records.appendingPathComponent("copies"))
            } else {
                try? Data("{\"version\":99}".utf8).write(to: records.appendingPathComponent("records.json"))
            }
        }
        let model = AppModel(records: records, text: textFolder, defaults: defaults, clock: { clock.now }, calendar: seoul)
        if !keep { model.lastPlace = ChapterRef(8, 1) }
        // 빈 폴더로 켜므로 처음 화면이 다 가린다. 처음 화면 장면만 그대로 둔다.
        let fresh = scene.hasPrefix("first") || scene.hasPrefix("restore")
        if !keep && !fresh { model.startedAt = Int(now.timeIntervalSince1970 * 1000) }
        let library = model.library
        model.loadText {
            if scene == "loading" { Thread.sleep(forTimeInterval: 6) }
            if scene == "open-early" { Thread.sleep(forTimeInterval: 3) }
            if scene.hasPrefix("missing") || scene == "install-good" || scene == "info-empty" { return }
            try? FileManager.default.createDirectory(at: library.folder, withIntermediateDirectories: true)
            // 정보 화면은 "©"가 든 저작권 줄로(지어낸 것)
            let text = scene.hasPrefix("info") ? DemoText.data(credit: "지어낸 글 시험판 © 시험용 2027") : DemoText.data()
            try? (scene.hasPrefix("invalid") ? Data("{".utf8) : text).write(to: library.file)
        }
        let root = RootController(model: model)
        window.rootViewController = scene == "parts" ? PartsController() : root
        let demo = Demo(scene: scene, model: model, root: root, clock: clock)
        demo.records = records
        demo.start()
    }

    private init(scene: String, model: AppModel, root: RootController, clock: DemoClock) {
        self.clock = clock
        self.scene = scene
        self.model = model
        self.root = root
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { [weak self] note in
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            MainActor.assumeIsolated { self?.keyboard = frame }
        }
        center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.keyboard = nil; self?.keyboardHides += 1 }
        }
    }

    private func start() {
        // Task가 self를 붙들어 시연이 끝날 때까지 산다
        Task {
            if scene == "loading" {
                await loading()
            } else {
                if scene == "open-early" { root.openText(ChapterRef(8, 1), verse: 15) }     // 본문을 읽기 전에
                await waitForText()
                let stays = ["parts", "tab-plan", "tab-memo", "sheet", "sheet-push", "missing-home", "open-early"]
                let covered = ["first", "closed", "copy-restored", "settings-menu", "info", "backup", "restore", "differ"].contains { scene.hasPrefix($0) }
                if !covered && !stays.contains(scene) && !scene.hasPrefix("home") && !scene.hasPrefix("memos") { root.select(.bible) }
                await wait(Double(Launch.value("-delay") ?? "") ?? 1.5)
                await run()
            }
            finish()
        }
    }

    private func waitForText() async {
        for _ in 0..<600 {
            if case .loading = model.textState { await wait(0.1) } else { return }
        }
        check(false, "본문을 60초 안에 못 읽음")
    }

    private func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    private func check(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }
    private var notes: [String] = []        // 결과 파일에 덧붙이는 잰 값

    private func finish() {
        let size = root.view.window?.bounds.size ?? UIScreen.main.bounds.size
        let text = (failures.isEmpty ? "PASS" : "FAIL: " + failures.joined(separator: ", "))
            + "\n화면 \(Int(size.width))x\(Int(size.height))\n"
            + String(format: "본문 읽기 %.2f초, 띠 최대 %d, 지금 장 배치 %.1fms\n", model.loadSeconds,
                     reader.isViewLoaded ? reader.page.maxStrips : 0, reader.isViewLoaded ? reader.page.layoutMillis : 0)
            + notes.map { $0 + "\n" }.joined()
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? text.write(to: folder.appendingPathComponent("result-\(Launch.value("-out") ?? scene).txt"),
                        atomically: true, encoding: .utf8)
    }

    // MARK: 누르기

    /// 화면 좌표 한 점. 단추면 그 단추를, 본문이면 진짜 누르기와 같은 tapText를 부른다.
    private func press(_ point: CGPoint) {
        guard let window = reader.view.window else { return check(false, "창 없음") }
        var view = window.hitTest(point, with: nil)
        while let v = view {
            if let control = v as? UIControl { return control.sendActions(for: .touchUpInside) }
            if v === reader.page { return reader.tapText(atScreen: point) }
            view = v.superview
        }
        check(false, "누를 것이 없음 (\(Int(point.x)), \(Int(point.y)))")
    }

    private func press(verse n: Int) async {
        guard let p = reader.page.point(ofVerse: n) else { return check(false, "\(n)절 없음") }
        press(reader.page.convert(p, to: nil))
        await wait(0.9)
    }

    private func press(_ button: UIView) {
        press(button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil))
    }

    private func scrollTo(verse n: Int, screenY: CGFloat) async {
        guard let p = reader.page.point(ofVerse: n) else { return check(false, "\(n)절 없음") }
        reader.scroll.setContentOffset(CGPoint(x: 0, y: max(0, p.y - screenY)), animated: false)
        await wait(0.3)
    }

    /// 화면에 그려 둔 배치의 낱말마다 화면 좌표와 스크롤 위치를 적는다
    private func positions() -> [CGPoint] {
        let page = reader.page
        guard let flow = page.flow, !flow.words.isEmpty else { check(false, "배치 없음"); return [] }
        return flow.words.map {
            page.convert(CGPoint(x: PageView.side + CGFloat($0.x), y: page.baseline($0.line)), to: nil)
        } + [reader.scroll.contentOffset]
    }

    /// 기록을 못 열었을 때와 사본에서 되살렸을 때의 글
    private func closedRecords() async {
        if scene == "copy-restored" {
            guard case .restoredMissing? = model.store?.status else { return check(false, "사본에서 못 살림") }
            return check(model.store?.readCount == 11, "살린 기록이 다름")
        }
        check(model.store == nil, "새 판 파일이 열림")
        if scene == "closed-count" { await wait(9) }     // 안내가 걷힌 뒤의 통독 머리
        if scene == "closed-settings" {
            root.openSettings()
            await wait(1.5)
            let values = [root.panel?.position.valueText ?? "", root.panel?.backup.valueText ?? ""]
            check(values == ["기록을 열지 못했어요", "기록을 열지 못했어요"], "설정 값 \(values)")
        }
        if scene == "closed-memo" {
            root.select(.memo)
            await wait(1)
        }
        if scene == "closed-again", let records {
            let good = records.appendingPathExtension("seed").appendingPathComponent("records.json")
            try? Data(contentsOf: good).write(to: records.appendingPathComponent("records.json"))
            NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
            await wait(1)
            check(model.store?.readCount == 11, "다시 열지 못함")
        }
    }

    // MARK: 장면

    private func run() async {
        check(Theme.fontsLoaded, "마루 부리를 못 읽음")
        if scene.hasPrefix("closed") || scene == "copy-restored" { return await closedRecords() }
        check(model.store != nil, "기록 폴더를 못 엶")
        if scene.hasPrefix("home") || scene == "missing-home" { return await home() }
        if scene.hasPrefix("find") || scene.hasPrefix("missing-find") { return await finding() }
        if scene.hasPrefix("memos") { return await memos() }
        if scene == "first-ui" { return }                       // 손짓 시험이 누른다
        if scene.hasPrefix("first") { return await firstScreen() }
        if scene.hasPrefix("settings-menu") { return await settingsMenu() }
        if scene.hasPrefix("info") { return await infoScene() }
        if scene.hasPrefix("backup") { return await backupScene() }
        if scene.hasPrefix("restore") { return await restoreScene() }
        if scene.hasPrefix("differ") { return await differScene() }
        if scene == "open-early" { return await openEarly() }
        switch scene {
        case "parts", "idle", "read", "tab-plan": break
        case "tab-memo": press(root.bar, label: "메모"); await wait(0.6); check(root.currentTab == .memo, "메모 탭이 안 열림")
        case "bar-hidden":
            reader.fingerScroll(by: 300)
            await wait(0.6)
            check(root.barHidden && reader.head.compact, "읽어 내려가도 막대가 안 숨음")
        case "before": await scrollTo(verse: 7, screenY: 200)      // picked와 겹쳐 볼 고르기 전 화면
        case "picked": await picked()
        case "painted": await justPainted()
        case "paint-wait": await paintWait()
        case "repick": await repick(9)          // 칠한 절을 다시 고른 메뉴(한 줄 없음)
        case "repick-line": await repick(10)    // 한 줄 있음
        case "memo": await memo()
        case "interrupt": await interrupt()
        case "sheet": await searchSheet()
        case "sheet-push": await settingsSheet()
        case "toast": await toastLeaves(); ToastView.show("메모를 지웠어요", in: root.view, stays: true, undo: { true })
        case "toast-plain": ToastView.show("복사했어요", in: root.view, stays: true)
        case "missing", "invalid": await noText()
        case "install-bad": await installBad()
        case "missing-bad": await missingBad()
        case "install-good": await installGood()
        case "psalm-top": await open(19, 119)
        case "psalm-ahead": await psalmAhead()
        case "psalm-mid": await open(19, 119); await scrollTo(verse: 88, screenY: 200); await tabsKeepPlace()
        case "psalm-end": await psalmSweep()
        case "psalm-seam": await seam()
        case "long-verse": await longVerse()
        case "title": await open(19, 23)
        case "none-same": await noneSame()
        case "keep-write": await keepWrite()
        case "keep-check": await keepCheck()
        case "plan": await ruthPlan()
        case "plan-end": await ruthEnd()
        case "plan-undo": await ruthUndo()
        case "plan-flow": await readFlow()
        case "free-end": await freeEnd()
        case "one": await genesisPlan()
        case "one-end": await genesisEnd()
        case "one-undo": await genesisDone()
        case "one-flow": await genesisEnd(); press(end: reader.end.readButton); await wait(2)
            check(root.currentTab == .plan, "통독 화면으로 안 넘어감")
        case "turn": await turns()
        case "turn-short": await turns(short: true)
        case "turn-button":                                     // 장 끝 "다음" 단추로 넘기기
            await freeEnd()
            await wait(1)
            press(end: reader.end.goButtons.last)
            await wait(1.5)
            at(8, 2, "단추로 안 넘어감")
        case "bar-video": await barMoves()
        case "settings": await openSettings()
        case "settings-keep": await settingsKeep()
        case "per-line": await reshape { self.model.versePerLine = true }
        case "wide": await reshape { self.model.lineHeight = 38 }
        case "narrow": await reshape { self.model.lineHeight = 30 }
        case "copy": await copy()
        case "paint-undo": await paintUndo()
        case "line-write": await lineWrite()
        case "line-last": await lineLast()
        case "bubble": await bubbleShown(screenY: 260)
        case "bubble-flip": await bubbleShown(screenY: 760, flipped: true)
        case "bubble-flow": await bubbleFlow()
        case "erased": await erased()
        case "erase-undo": await eraseUndo()
        case "memo-half": await memoHalf()
        case "memo-half-last": await memoHalfLast()
        case "memo-view": await memoView(count: 1)
        case "memo-many": await memoView(count: 3)
        case "memo-flow": await memoFlow()
        case "memo-extract": await memoExtract()
        case "memo-quote": await memoQuote()
        default: check(false, "모르는 장면 \(scene)")
        }
    }

    private func press(_ view: UIView, label: String) {
        func find(_ v: UIView) -> UIControl? {
            if let c = v as? UIControl, c.accessibilityLabel == label || (c as? UIButton)?.currentTitle == label
                || (c as? UIButton)?.configuration?.title == label { return c }
            for s in v.subviews { if let found = find(s) { return found } }
            return nil
        }
        guard let control = find(view) else { return check(false, "\(label) 단추 없음") }
        press(control)
    }

    private func open(_ book: Int, _ chapter: Int) async {
        reader.open(ChapterRef(book, chapter))
        await wait(0.6)
        check(reader.page.chapter == ChapterRef(book, chapter), "장이 안 열림")
    }

    private func searchSheet() async {
        press(root.bar.searchButton)
        await wait(1)
        check(root.sheet?.isOpen == true, "찾기 창이 안 열림")
    }

    /// 창 안에서 다음 화면으로 넘어갔다가 돌아오고 다시 넘어간다(설정 → 백업)
    private func settingsSheet() async {
        let width = root.view.bounds.width
        func page(_ title: String, back: Bool) -> UIView {
            let v = UIView()
            let label = (back ? TextStyle.title : TextStyle.big).label(title, color: Theme.ink)
            label.sizeToFit()
            label.center = CGPoint(x: back ? width / 2 : 20 + label.bounds.width / 2, y: 44)
            v.addSubview(label)
            let close = RoundButton(.close, label: "닫기", iconSize: 15)
            close.center = CGPoint(x: width - 38, y: 44)
            v.addSubview(close)
            if back {
                let button = RoundButton(.left, label: "설정으로", iconSize: 16)
                button.center = CGPoint(x: 38, y: 44)
                v.addSubview(button)
            }
            return v
        }
        let first = page("설정", back: false)
        var y: CGFloat = 92
        for row in [RowView("읽은 곳 고치기", value: "창세기 11장까지"), RowView("백업", value: "오늘 오전 9:41"),
                    RowView("글자와 화면", value: "아이폰대로"), RowView("본문과 글꼴 정보", line: false)] {
            row.frame = CGRect(x: 20, y: y, width: width - 40, height: RowView.height)
            first.addSubview(row)
            y += RowView.height
        }
        let sheet = SheetView.present(first, in: root.view, height: 556)
        await wait(1)
        sheet.push(page("백업", back: true))
        await wait(1)
        check(first.isHidden, "다음 화면이 안 넘어옴")
        sheet.pop()
        await wait(1)
        check(!first.isHidden && first.superview != nil, "앞 화면으로 안 돌아옴")
    }

    /// 탭을 바꿨다 돌아와도 읽던 자리가 그대로인지
    private func tabsKeepPlace() async {
        let before = reader.scroll.contentOffset
        for label in ["메모", "성경"] {
            press(root.bar, label: label)
            await wait(0.4)
        }
        check(root.currentTab == .bible && reader.scroll.contentOffset == before, "탭을 바꾸니 읽던 자리가 바뀜")
    }

    /// 닫지 않아도 6초 뒤에 사라지는지
    private func toastLeaves() async {
        let toast = ToastView.show("복사했어요", in: root.view)
        await wait(7)
        check(toast.superview == nil, "6초 뒤에도 띠가 남음")
    }

    private func noText() async {
        check(!reader.missing.isHidden && reader.scroll.isHidden, "본문 없음 화면이 아님")
        if scene == "invalid" {
            if case .invalid = model.textState {} else { check(false, "잘못됨으로 보지 않음") }
        } else {
            if case .missing = model.textState {} else { check(false, "없음으로 보지 않음") }
        }
    }

    private func file(_ data: Data) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pick-\(UUID().uuidString).json")
        try? data.write(to: url)
        return url
    }

    /// 본문이 없을 때 잘못된 파일을 고르면 "읽지 못했어요"와 까닭
    private func missingBad() async {
        reader.install(from: file(Data("{".utf8)))
        await wait(1.5)
        if case .missing = model.textState {} else { check(false, "본문 없음이 바뀜") }
        check(!reader.missing.isHidden && reader.missing.isInvalid, "잘못됐다는 화면이 아님")
    }

    private func installBad() async {
        let before = model.scripture?.verseCount
        reader.install(from: file(Data("{".utf8)))
        await wait(1.5)
        check(before != nil && model.scripture?.verseCount == before, "잘못된 파일이 본문을 건드림")
        check((try? model.library.current())?.verseCount == before, "본문 파일이 바뀜")
        check(!reader.bubble.isHidden, "까닭이 안 보임")
    }

    private func installGood() async {
        check(!reader.missing.isHidden, "본문 없음 화면이 아님")
        reader.install(from: file(DemoText.data()))
        for _ in 0..<100 where model.scripture == nil { await wait(0.1) }
        await wait(0.5)
        check(reader.missing.isHidden && !reader.scroll.isHidden && reader.page.flow != nil, "고른 본문이 안 보임")
    }

    /// 처음부터 끝까지 훑으며 띠가 다섯을 넘지 않는지 센다
    /// 118편을 열면 옆 장 119편을 화면 스레드 밖에서 만든다
    private func psalmAhead() async {
        await open(19, 118)
        await wait(1.5)
        let next = reader.following
        check(next.chapter == ChapterRef(19, 119) && next.page.offMain, "옆 장 119편을 밖에서 만들지 않음")
        notes.append(String(format: "옆 장 119편 배치 %.1fms(화면 스레드 밖), 담을 때 화면 스레드 %.1fms",
                            next.page.layoutMillis, reader.aheadMain))
    }

    private func psalmSweep() async {
        await open(19, 119)
        let end = reader.scroll.contentSize.height - reader.scroll.bounds.height
        check(end > 8000, "긴 장이 아님(\(Int(end)))")
        for y in Array(stride(from: 0, to: end, by: 400)) + [end] {
            reader.scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            await wait(0.05)
            check((1...5).contains(reader.page.subviews.count), "띠 \(reader.page.subviews.count)개")
        }
    }

    /// 칠, 밑줄, 옅어짐이 띠 경계(2700pt)에 걸치게
    private func seam() async {
        await open(19, 119)
        guard let first = reader.page.verses.map(\.number).first(where: { (reader.page.point(ofVerse: $0)?.y ?? 0) > 2640 }),
              first > 3 else { return check(false, "경계의 절을 못 찾음") }
        reader.scroll.setContentOffset(CGPoint(x: 0, y: 2700 - 330), animated: false)
        await wait(0.5)
        await press(verse: first - 1)
        await press(verse: first)
        press(reader.tray.paintButton)
        await wait(0.9)
        await press(verse: first + 1)
        check(reader.selection.sorted == [first + 1], "경계 아래 절을 못 고름")
        // 옅어진 칠이 경계(2700)를 가로질러야 사진이 뜻이 있다(칠은 밑줄선 위 19.5, 아래 7.5)
        check(reader.page.flow?.spans.contains { n, spans in
            reader.page.highlighted.contains(n) && spans.contains { abs(reader.page.baseline($0.line) - 6 - 2700) < 13.5 }
        } == true, "칠이 경계에 안 걸림")
    }

    private func longVerse() async {
        await open(DemoText.longVerse.book, DemoText.longVerse.chapter)
        await scrollTo(verse: DemoText.longVerse.verse, screenY: 200)
        await press(verse: DemoText.longVerse.verse)
        check(reader.selection.sorted == [DemoText.longVerse.verse], "긴 절을 못 고름")
    }

    private func noneSame() async {
        await open(DemoText.noneVerse.book, DemoText.noneVerse.chapter)
        await scrollTo(verse: DemoText.noneVerse.verse, screenY: 300)
        await press(verse: DemoText.sameVerse.verse)
        check(reader.selection.sorted == [DemoText.sameVerse.verse], "상동을 못 고름")
        press(reader.tray.closeButton)
        await wait(0.9)
    }

    // MARK: 절 메뉴, 한 줄, 되돌리기

    private let line = Ref(8, 1, 10)

    private func toast() -> ToastView? { reader.view.subviews.compactMap { $0 as? ToastView }.last }

    private func copy() async {
        ToastView.seconds = 30          // 사진에 띠가 남게
        await scrollTo(verse: 9, screenY: 260)
        await press(verse: 9)
        await press(verse: 10)
        let verses = reader.page.verses.filter { [9, 10].contains($0.number) }.map(\.text)
        press(reader.tray.copyButton)
        await wait(0.9)
        check(UIPasteboard.general.string == verses.joined(separator: " ") + "\n룻기 1:9–10", "복사한 글")
        check(reader.selection.isEmpty && toast() != nil && !root.barHidden, "복사 뒤 모양")
        // 띠가 남은 채 절을 고르면 띠가 메뉴 위 12pt로 올라간다
        await press(verse: 9)
        if let toast = toast() {
            reader.view.layoutIfNeeded()
            check(abs(reader.tray.frame.minY - 12 - toast.frame.maxY) <= 1, "띠가 메뉴에 겹침 \(toast.frame) \(reader.tray.frame)")
        } else {
            check(false, "띠가 벌써 사라짐")
        }
        // 보이는 단추는 32pt, 누르는 자리는 44pt
        let close = reader.tray.closeButton
        check(close.point(inside: CGPoint(x: -5, y: 16), with: nil) && !close.point(inside: CGPoint(x: -7, y: 16), with: nil), "닫기 누르는 자리")
        press(close)
        await wait(0.9)
    }

    private func paintUndo() async {
        do { try model.write { try $0.paint([Ref(8, 1, 9)]) } } catch { check(false, "저장 실패") }
        await justPainted()
        press(reader.painted.undoButton)
        await wait(0.9)
        check(reader.page.highlighted == [9], "먼저 칠한 절이 안 남음 \(reader.page.highlighted)")
        check(!reader.paintedOpen && !root.barHidden, "되돌린 뒤 띠가 남음")
    }

    /// 쓰는 절의 마지막 줄이 칸 위에 보이는지
    private func checkAboveEditor(_ verse: Int) {
        guard let window = reader.view.window, let keyboard, let span = reader.page.flow?.spans[verse]?.last else {
            return check(false, "자판이 안 뜸")
        }
        let y = reader.page.convert(CGPoint(x: 0, y: reader.page.baseline(span.line)), to: nil).y
        let top = keyboard.minY - 12 - LineEditor.height
        check(window.bounds.height - keyboard.minY >= 200 && y + 8 <= top, "\(verse)절이 칸에 가림(\(Int(y)) / \(Int(top)))")
    }

    private func lineWrite() async {
        await justPainted(screenY: 420)
        press(reader.painted.lineButton)
        await waitForKeyboard()
        check(reader.lineEditor.isOpen && !reader.paintedOpen && root.barHidden, "한 줄 칸이 안 뜸")
        reader.lineEditor.field.insertText(keptLine)
        await wait(0.8)
        checkAboveEditor(10)
    }

    /// 장의 마지막 절: 더 올려서 쓰고, 다 쓴 뒤 도로 안 내려간다
    private func lineLast() async {
        guard let n = reader.page.verses.last?.number else { return check(false, "절 없음") }
        await toEnd(490, finger: false)
        await press(verse: n)
        press(reader.tray.paintButton)
        await wait(0.9)
        press(reader.painted.lineButton)
        await waitForKeyboard()
        await wait(0.8)
        checkAboveEditor(n)
        reader.lineEditor.field.insertText(keptLine)
        let offset = reader.scroll.contentOffset.y
        press(reader.lineEditor.doneButton)
        await wait(1.2)
        check(model.store?.line(Ref(8, 1, n)) == keptLine, "한 줄이 저장 안 됨")
        check(abs(reader.scroll.contentOffset.y - offset) < 1, "다 쓴 뒤 내려감 \(Int(offset)) → \(Int(reader.scroll.contentOffset.y))")
    }

    private func paintLine(screenY: CGFloat) async {
        do {
            try model.write { store in
                try store.paint([Ref(8, 1, 9), Ref(8, 1, 10)])
                try store.setLine(line, keptLine)
            }
        } catch { check(false, "저장 실패") }
        await wait(0.4)
        guard let p = reader.page.point(ofMark: .line, verse: 10) else { return check(false, "말풍선 표시 없음") }
        reader.scroll.setContentOffset(CGPoint(x: 0, y: max(0, p.y - screenY)), animated: false)
        await wait(0.4)
    }

    private func pressLineMark() async {
        guard let p = reader.page.point(ofMark: .line, verse: 10) else { return check(false, "말풍선 표시 없음") }
        press(reader.page.convert(p, to: nil))
        await wait(0.6)
    }

    private func bubbleShown(screenY: CGFloat, flipped: Bool = false) async {
        await paintLine(screenY: screenY)
        await pressLineMark()
        check(!reader.bubble.isHidden && root.barHidden, "말풍선이 안 뜸")
        check(reader.bubble.frame.maxY <= reader.view.bounds.height - 30, "말풍선이 아래로 넘침")
        if flipped, let p = reader.page.point(ofMark: .line, verse: 10) {
            check(reader.bubble.frame.maxY < reader.page.convert(p, to: reader.view).y, "말풍선이 위로 안 뒤집힘")
        }
    }

    /// 지우기 → 되돌리기 → 고치기 → 비우기
    private func bubbleFlow() async {
        await bubbleShown(screenY: 260)
        press(reader.bubble.deleteButton)
        await wait(0.8)
        check(model.store?.line(line) == nil && reader.bubble.isHidden && !root.barHidden, "한 줄이 안 지워짐")
        press(toast() ?? reader.view!, label: "되돌리기")
        await wait(0.8)
        check(model.store?.line(line) == keptLine, "한 줄이 안 돌아옴")
        await pressLineMark()
        press(reader.bubble.editButton)
        await waitForKeyboard()
        check(reader.lineEditor.isOpen && reader.lineEditor.field.text == keptLine && reader.bubble.isHidden, "고치기 칸")
        reader.lineEditor.field.text = ""
        press(reader.lineEditor.doneButton)
        await wait(1)
        check(model.store?.line(line) == nil && toast() != nil, "비우면 지워지고 띠가 떠야 함")
    }

    private func erased() async {
        await paintLine(screenY: 300)
        await press(verse: 10)
        press(reader.tray.paintButton)
        await wait(0.9)
        check(model.store?.line(line) == nil && !reader.page.highlighted.contains(10), "칠이 안 지워짐")
        check(toast() != nil && !root.barHidden, "지운 뒤 띠와 막대")
    }

    private func eraseUndo() async {
        await erased()
        press(toast() ?? reader.view!, label: "되돌리기")
        await wait(0.9)
        check(model.store?.line(line) == keptLine && reader.page.highlighted.contains(10), "칠과 한 줄이 안 돌아옴")
    }

    // MARK: 메모 창

    private let memoText = "룻은 아무 약속도 받지 못했는데 따라나선다.\n어디로 가는지보다 누구와 가는지를 먼저 정한 사람. 나는 늘 갈 곳부터 따졌다."

    private func writeMemo(screenY: CGFloat) async {
        await scrollTo(verse: 9, screenY: screenY)
        await openMemo()
        await waitForKeyboard()
        reader.memo.textView.insertText(memoText)
        await wait(1)
    }

    private func memoHalf() async {
        await writeMemo(screenY: 300)
        let before = reader.scroll.contentOffset.y
        press(reader.memo.bodyButton)
        await wait(1.2)
        check(reader.memo.isHalf && reader.page.selected == [9, 10], "본문 보기가 아님")
        if let span = reader.page.flow?.spans[9]?.first {
            let y = reader.page.convert(CGPoint(x: 0, y: reader.page.baseline(span.line)), to: nil).y
            check(abs(y - 134) < 2, "고른 첫 줄이 y\(Int(y))")
        }
        checkKeyboard()
        // 문단 사이 12가 첫 문단 끝의 커서를 내리지 않는다
        let box = reader.memo.textView
        let firstEnd = (box.text as NSString).range(of: "\n").location
        if firstEnd != NSNotFound, let end = box.position(from: box.beginningOfDocument, offset: firstEnd),
           let before = box.position(from: end, offset: -1) {     // 큰 글자에서는 첫 문단이 두 줄이라 끝 줄끼리 견준다
            let a = box.caretRect(for: before).minY, b = box.caretRect(for: end).minY
            check(abs(a - b) < 1, "문단 끝 커서가 \(Int(b - a)) 내려감")
        } else {
            check(false, "메모가 두 문단이 아님")
        }
        press(reader.memo.bodyButton)
        await wait(1.2)
        check(!reader.memo.isHalf && abs(reader.scroll.contentOffset.y - before) < 1, "넓게 쓰기로 안 돌아옴")
        press(reader.memo.bodyButton)
        await wait(1.2)
    }

    /// 마지막 절도 y134까지 올라가고, 닫으면 읽던 자리로
    private func memoHalfLast() async {
        guard let n = reader.page.verses.last?.number else { return check(false, "절 없음") }
        await toEnd(490, finger: false)
        let before = reader.scroll.contentOffset.y
        await press(verse: n)
        press(reader.tray.memoButton)
        await waitForKeyboard()
        press(reader.memo.bodyButton)
        await wait(1.2)
        if let span = reader.page.flow?.spans[n]?.first {
            let y = reader.page.convert(CGPoint(x: 0, y: reader.page.baseline(span.line)), to: nil).y
            check(abs(y - 134) < 2, "마지막 절 첫 줄이 y\(Int(y))")
        }
        press(reader.memo.doneButton)
        await wait(1.5)
        check(abs(reader.scroll.contentOffset.y - before) < 1, "읽던 자리로 안 돌아옴")
    }

    private func addMemos(_ count: Int) async {
        let verses = [Ref(8, 1, 9), Ref(8, 1, 10)]
        do {
            try model.write { store in
                if count > 1 {
                    try at(2, 11) { _ = try store.addMemo(verses, "따르겠다는 말보다 떠나지 않겠다는 말이 먼저다.") }
                    try at(3, 7) { _ = try store.addMemo([Ref(8, 1, 10)], "이름을 부르는 순간 이미 떠나온 사람이다.") }
                }
                try store.addMemo(verses, memoText)
            }
        } catch { check(false, "저장 실패") }
        await scrollTo(verse: 9, screenY: 260)
    }

    private func pressNoteMark() async {
        guard let p = reader.page.point(ofMark: .memo, verse: 10) else { return check(false, "쪽지 표시 없음") }
        press(reader.page.convert(p, to: nil))
        await wait(1)
    }

    private func memoView(count: Int) async {
        await addMemos(count)
        await pressNoteMark()
        check(reader.memos.sheet?.isOpen == true && !reader.memos.isWriting && root.barHidden, "메모 창이 안 열림")
        check(keyboard == nil, "자판이 뜸")
    }

    /// 보기 → 이어 쓰기 → 완료 → 보기 → 지우기 → 되돌리기
    private func memoFlow() async {
        await memoView(count: 1)
        guard let view = reader.memos.sheet else { return }
        press(view, label: "이어 쓰기")
        await waitForKeyboard()
        check(reader.memos.isWriting && reader.memo.textView.text == memoText, "이어 쓰기가 아님")
        reader.memo.textView.insertText(" 더한 말")
        press(reader.memo.doneButton)
        await wait(1.5)
        check(model.store?.memos(on: Ref(8, 1, 10)).first?.memo.text == memoText + " 더한 말", "이어 쓴 글이 안 남음")
        await pressNoteMark()
        guard let again = reader.memos.sheet else { return check(false, "창 없음") }
        press(again, label: "지우기")
        await wait(1)
        check(model.store?.memos(on: Ref(8, 1, 10)).isEmpty == true && !root.barHidden, "안 지워짐")
        press(toast() ?? reader.view!, label: "되돌리기")
        await wait(0.8)
        check(model.store?.memos(on: Ref(8, 1, 10)).count == 1, "메모가 안 돌아옴")
    }

    private func memoExtract() async {
        await writeMemo(screenY: 300)
        press(reader.memo.doneButton)
        await wait(1.5)
        check(!root.barHidden && !reader.head.compact && reader.selection.isEmpty, "뺀 뒤 큰 머리와 막대가 아님")
        check(reader.page.marks[10] == [.memo], "쪽지가 안 붙음")
    }

    private func memoQuote() async {
        await writeMemo(screenY: 300)
        let folded = reader.memo.card.bounds.height
        press(reader.memo.moreButton)
        await wait(1)
        check(reader.memo.isExpanded && reader.memo.card.bounds.height > folded, "모두 보기가 안 펴짐")
        check(reader.memo.textView.isFirstResponder && reader.memo.textView.text == memoText, "쓰던 것이 바뀜")
        checkKeyboard()
    }

    // MARK: 통독 첫 화면

    /// 2027년 month월 day일 21시로 옮겨 body를 하고 지금 시각으로 돌아온다
    private func at(_ month: Int, _ day: Int, _ body: () throws -> Void) rethrows {
        let back = clock.now
        clock.now = model.store?.calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: 21)) ?? back
        defer { clock.now = back }
        try body()
    }

    /// 읽는 화면에 둔 채 기록을 만들고 통독으로 돌아온다(새 상태로 들어온 모습)
    private func planRecords(perDay: Int, through last: ChapterRef, read: [ChapterRef] = []) async {
        root.select(.bible)
        do {
            try model.write { store in
                _ = try store.correctPosition(through: last)
                try store.setPerDay(perDay)
                for c in read { _ = try store.setRead(c, true) }
            }
        } catch { check(false, "통독 준비 실패") }
        root.select(.plan)
        await wait(1.2)
    }

    private var today: PlanBlock? { root.plan.todayBlocks.first }

    private func checkToday(_ heading: String, _ title: String, _ button: String?) {
        check(today?.headingText == heading && today?.titleText == title, "오늘 자리 \(today?.headingText ?? "없음") \(today?.titleText ?? "")")
        let shown = root.plan.todayBlocks.first { $0.button != nil }?.buttonText
        check(shown == button, "단추 \(shown ?? "없음")")
    }

    private func home() async {
        let began = CACurrentMediaTime()
        func ruth(_ n: Int) -> [ChapterRef] { (0..<n).map { ChapterRef(8, $0 + 1) } }
        switch scene {
        case "home", "home-rule", "home-dark":
            await planRecords(perDay: 4, through: ChapterRef(7, 21), read: ruth(1))
            checkToday("오늘", "룻기", "2장 읽기")
            check(root.plan.countText == "233장 읽음", root.plan.countText)
            check(abs(root.plan.offset - CGFloat(root.plan.drawn?.tops[5] ?? -1)) < 1, "여는 자리 \(root.plan.offset)")
            if scene != "home-rule" { root.plan.scrollTo(book: 5) }
        case "home-before":
            await planRecords(perDay: 4, through: ChapterRef(7, 21))
            checkToday("오늘", "룻기", "1장 읽기")
            root.plan.scrollTo(book: 5)
        case "home-done":
            await planRecords(perDay: 4, through: ChapterRef(7, 21), read: ruth(4))
            checkToday("오늘 다 읽었어요", "룻기", "이어서 더 읽기")
            root.plan.scrollTo(book: 5)
        case "home-long":
            await planRecords(perDay: 3, through: ChapterRef(19, 61), read: [ChapterRef(19, 62)])
            checkToday("오늘", "시편", "63편 읽기")
            root.plan.scrollTo(book: 17)
        case "home-two":
            await planRecords(perDay: 4, through: ChapterRef(7, 19), read: [ChapterRef(7, 20)])
            checkToday("오늘", "사사기", "21장 읽기")
            check(root.plan.todayBlocks.count == 2 && root.plan.todayBlocks.last?.headingText == "오늘 이어서", "두 권")
            root.plan.scrollTo(book: 6)
        case "home-one", "home-one-dark", "home-one-big", "missing-home", "home-idle":
            await planRecords(perDay: 1, through: ChapterRef(1, 11))
            checkToday("오늘", "창세기 12장", "12장 읽기")
            check(root.plan.countText == "11장 읽음" && root.plan.offset < 1, "\(root.plan.countText) \(root.plan.offset)")
            check(today?.verseShown.isEmpty == (scene == "missing-home"), "첫 절 \(today?.verseShown ?? "")")
        case "home-one-done":
            await planRecords(perDay: 1, through: ChapterRef(1, 11), read: [ChapterRef(1, 12)])
            checkToday("오늘 다 읽었어요", "창세기 12장", "이어서 13장 읽기")
        case "home-three":
            await planRecords(perDay: 10, through: ChapterRef(30, 8))
            checkToday("오늘", "아모스", "9장 읽기")
            check(root.plan.todayBlocks.count == 4, "권 \(root.plan.todayBlocks.count)")
        case "home-split":
            await planRecords(perDay: 1, through: ChapterRef(1, 2), read: [ChapterRef(1, 4)])
            root.select(.bible)
            do { try model.write { try $0.setPerDay(2) } } catch { check(false, "저장 실패") }
            root.select(.plan)
            await wait(1)
            check(today?.block.range == "3, 5장", today?.block.range ?? "없음")
        case "home-all", "home-next":
            await planRecords(perDay: 1, through: ChapterRef(66, 21), read: [ChapterRef(66, 22)])
            checkToday("오늘 다 읽었어요", "요한계시록 22장", nil)
            check(root.plan.countText == "1,189장 읽음", root.plan.countText)
            if scene == "home-next" {
                root.select(.bible)
                clock.now += 86400
                model.checkDay()
                root.select(.plan)
                await wait(0.5)
                check(root.plan.todayBlocks.isEmpty && root.plan.offset < 1, "다음 날 \(root.plan.offset)")
            }
        case "home-day":
            await planRecords(perDay: 1, through: ChapterRef(1, 11), read: [ChapterRef(1, 12)])
            clock.now += 86400 - 4 * 3600 - 41 * 60      // 다음 날 05:00, 통독 화면을 켜 둔 채
            model.checkDay()
            await wait(0.5)
            checkToday("오늘", "창세기 13장", "13장 읽기")
        case "home-flow", "home-one-video":
            await homeFlow()
        case "home-tab":
            await homeTab()
        case "home-row":
            await planRecords(perDay: 1, through: ChapterRef(1, 11))
            if let row = root.plan.bookRows[3] { press(row) } else { check(false, "레위기 줄 없음") }
            await wait(1)
            check(root.sheet?.isOpen == true, "권 줄을 눌러도 창이 안 열림")
        case "home-settings":
            root.select(.bible)
            await wait(0.6)
            await scrollTo(verse: 9, screenY: 200)
            reader.saveVerse()
            let before = model.lastVerse
            root.select(.plan)
            await wait(0.6)
            root.openTextSettings()
            await wait(1)
            model.fontSize = 23
            reader.retype()
            await wait(0.6)
            root.sheet?.close()
            await wait(1)
            root.select(.bible)
            await wait(0.6)
            reader.saveVerse()
            check(before != nil && model.lastVerse == before, "읽던 절이 바뀜")
        case "home-memo":       // 화면 시험: 통독으로 읽던 본문의 메모를 열어 둔다
            await planRecords(perDay: 1, through: ChapterRef(1, 11))
            do { try model.write { _ = try $0.addMemo([Ref(1, 12, 1)], "옛 메모 글") } } catch { check(false, "저장 실패") }
            root.openText(ChapterRef(1, 12), plan: true)
            await wait(1.5)
            guard let mark = reader.page.point(ofMark: .memo, verse: 1) else { return check(false, "메모 표시 없음") }
            press(reader.page.convert(mark, to: nil))
        default:
            check(false, "모르는 장면")
        }
        await wait(0.6)
        notes.append(String(format: "통독 장면 %.1f초", CACurrentMediaTime() - began))
        notes.append(String(format: "통독 첫 화면 놓기 %.1fms", root.plan.buildSeconds * 1000))
    }

    /// 움직임 8: 통독 단추 → 장 끝 → 읽음 → 통독이 왼쪽에서 들어와 알약이 찬다
    private func homeFlow() async {
        await planRecords(perDay: 1, through: ChapterRef(1, 11))
        guard let button = today?.button else { return check(false, "단추 없음") }
        press(button)
        await wait(1)
        check(root.currentTab == .bible && model.lastPlace == ChapterRef(1, 12) && model.readMode == .plan, "통독으로 안 열림")
        check(reader.head.planTitle == "오늘 통독" && model.recent.isEmpty, "머리 \(reader.head.planTitle ?? "없음")")
        await toEnd(602, finger: true)
        press(end: reader.end.readButton)
        await wait(0.45)
        // 동작 줄이기는 0.2초 뒤에 바로 새 상태라 앞 상태를 보지 않는다
        check(root.currentTab == .plan && (Theme.reduceMotion || today?.headingText == "오늘"), "앞 상태로 들어오지 않음 \(today?.headingText ?? "없음")")
        await wait(1.5)
        checkToday("오늘 다 읽었어요", "창세기 12장", "이어서 13장 읽기")
        check(root.plan.countText == "12장 읽음", root.plan.countText)
        guard scene == "home-flow", let next = today?.button else { return }
        press(next)
        await wait(1)
        check(model.lastPlace == ChapterRef(1, 13) && model.readMode == .plan, "이어서 읽기")
    }

    /// 움직임 5: 읽고 탭으로 돌아오면 알약이 차고 체크가 생긴다
    private func homeTab() async {
        await planRecords(perDay: 4, through: ChapterRef(7, 21))
        root.plan.scrollTo(book: 5)
        await wait(0.5)
        let kept = root.plan.offset
        guard let button = today?.button else { return check(false, "단추 없음") }
        press(button)
        await wait(0.8)
        await toEnd(602, finger: false)
        press(end: reader.end.readButton)
        await wait(1.5)
        press(root.bar, label: "통독")
        check(today?.chips.first?.isRead == false, "들어오기 전에 바뀜")
        await wait(1.2)
        check(today?.chips.first?.isRead == true && today?.buttonText == "2장 읽기", "차오름 뒤 \(today?.buttonText ?? "없음")")
        check(abs(root.plan.offset - kept) < 1, "보던 자리가 바뀜")
    }

    /// 본문을 읽기 전에 절을 열어 두기, 최근 본 곳
    private func openEarly() async {
        await wait(0.5)
        if let p = reader.page.point(ofVerse: 15) {
            let y = reader.page.convert(p, to: nil).y, want = reader.view.safeAreaInsets.top + 100
            check(root.currentTab == .bible && abs(y - want) < 2, "15절이 y\(Int(y))")
        } else {
            check(false, "본문이 없음")
        }
        root.openText(ChapterRef(1, 1))
        root.openText(ChapterRef(19, 23))
        root.openText(ChapterRef(8, 1))
        root.openText(ChapterRef(1, 2), plan: true)
        check(model.recent == [ChapterRef(8, 1), ChapterRef(19, 23), ChapterRef(1, 1)], "최근 본 곳 \(model.recent.map(\.key))")
        root.openText(ChapterRef(19, 23))
        check(model.recent.first == ChapterRef(19, 23) && model.recent.count == 3 && model.readMode == .free, "같은 장은 하나")
        await wait(0.8)
    }

    // MARK: 고르기와 찾기

    /// 사사기까지 232장을 읽고 place를 읽던 중에 창을 연다. 최근 본 곳은 시안의 셋.
    private func openFind(through last: ChapterRef = ChapterRef(7, 21), at place: ChapterRef = ChapterRef(8, 1)) async -> FindView? {
        do { try model.write { _ = try $0.correctPosition(through: last) } } catch { check(false, "준비 실패") }
        for c in [ChapterRef(20, 3), ChapterRef(43, 3), ChapterRef(19, 23)] { model.remember(c) }
        reader.open(place, mode: .free)
        await wait(0.6)
        root.openSearch()
        await wait(1.2)
        guard let find = root.find else { check(false, "창이 안 열림"); return nil }
        notes.append(String(format: "고르기 창 만들기 %.1fms (%@ms; %@ms)", root.findSeconds * 1000, root.findParts, find.buildNote))
        return find
    }

    /// 목록 맨 위에서 줄까지의 거리(움직이는 중에는 보이는 자리)
    private func rowY(_ find: FindView, _ book: Int) -> CGFloat {
        let row = find.rows[book - 1]
        return (row.layer.presentation() ?? row.layer).frame.minY - (find.list.layer.presentation() ?? find.list.layer).bounds.minY
    }

    /// 펼친 권의 이름이 목록 위에서 몇 권째에 있는지
    private func topBooks(_ find: FindView, _ book: Int) -> Bool {
        abs(rowY(find, max(1, book - 2))) < 1
    }

    private func tap(_ find: FindView, row book: Int) { find.rows[book - 1].sendActions(for: .touchUpInside) }

    private func tap(_ find: FindView, chip chapter: Int) {
        guard let book = find.openBook, let tile = find.grids[book]?.tile(chapter) else { return check(false, "\(chapter) 칸 없음") }
        press(tile)
    }

    private func typed(_ find: FindView, _ text: String, keyboard show: Bool = true) async {
        if show {
            find.field.becomeFirstResponder()
            await waitForKeyboard()
        }
        find.setQuery(text)
        await wait(1.5)
        notes.append(String(format: "찾기 \"%@\" %.0fms, %d줄", text, find.searchSeconds * 1000, find.items.count))
    }

    private func closed() -> Bool { root.find == nil && root.sheet?.isOpen != true }

    private func finding() async {
        switch scene {
        case "find", "find-dark":
            guard let find = await openFind() else { return }
            check(find.openBook == 8 && topBooks(find, 8), "여는 자리 \(find.openBook ?? 0) \(rowY(find, 6))")
            check(find.recentButtons.map { $0.attributedTitle(for: .normal)?.string ?? "" } == ["시편 23편", "요한복음 3장", "잠언 3장"], "최근")
            check(find.grids[8]?.tile(1)?.isHere == true, "지금 장 테두리")
        case "find-first":
            guard let find = await openFind() else { return }
            find.list.contentOffset.y = 0
            await wait(1)
            check(find.list.contentOffset.y == 0 && find.topFadeOpacity == 0, "맨 위의 옅어짐 \(find.topFadeOpacity)")
        case "find-long":
            guard let find = await openFind(through: ChapterRef(19, 61), at: ChapterRef(19, 62)) else { return }
            await wait(0.5)
            guard let tile = find.grids[19]?.tile(62) else { return check(false, "62편 칸 없음") }
            let y = tile.convert(tile.bounds, to: find).minY
            check(find.openBook == 19 && y > 300 && y < 500, "62편 칸 y\(Int(y))")
            notes.append(String(format: "시편 장 칸 %.1fms / 전체 %.1fms", find.gridSeconds.first * 1000, find.gridSeconds.total * 1000))
        case "find-big", "find-big-mock":
            guard let find = await openFind(at: ChapterRef(52, 1)) else { return }
            check(find.openBook == 52 && topBooks(find, 52), "여는 자리")
            // 시안은 골로새서부터 보이게 그렸다: 견주는 사진만 그 자리로
            if scene == "find-big-mock" { find.list.contentOffset.y = find.rows[50].frame.minY }
        case "find-jump":
            guard let find = await openFind() else { return }
            press(find.segments.button(0))      // 이미 고른 구약을 눌러도 창세기로
            await wait(1)
            check(find.list.contentOffset.y < 1, "창세기 \(find.list.contentOffset.y)")
            press(find.segments.button(1))
            await wait(1)
            check(abs(rowY(find, 40)) < 1, "마태복음 \(rowY(find, 40))")
            find.list.contentOffset.y -= 400
            await wait(0.3)
            check(find.segments.selectedIndex == 0, "손으로 올려도 구약으로 안 바뀜")
            press(find.segments.button(1))
            await wait(1)
        case "find-collapse":
            guard let find = await openFind(through: ChapterRef(19, 61), at: ChapterRef(19, 62)) else { return }
            find.list.contentOffset.y += 300
            await wait(0.4)
            let name = find.convert(CGPoint(x: 120, y: find.list.convert(find.list.bounds, to: find).minY + 20), to: nil)
            press(name)
            await wait(1)
            check(find.openBook == nil && abs(rowY(find, 19)) < 1, "붙은 이름을 눌러도 안 접힘 \(rowY(find, 19))")
        case "find-toggle":
            guard let find = await openFind() else { return }
            func open(_ book: Int, _ name: String, keeps: Bool = true) async {
                let before = rowY(find, book)
                tap(find, row: book)
                await wait(0.8)
                let after = rowY(find, book)
                notes.append(String(format: "%@ 펼침 y %.1f → %.1f", name, before, after))
                check(find.openBook == book && after <= before + 0.5 && after >= -0.5, "\(name) 줄 \(before) → \(after)")
                if keeps { check(abs(after - before) < 1, "\(name) 줄이 움직임 \(before) → \(after)") }
            }
            find.list.contentOffset.y += 150     // 아래로 넘치지 않는 자리: 줄이 그대로여야 한다
            await wait(0.4)
            await open(9, "사무엘상")
            find.list.contentOffset.y = CGFloat(17 * 54 + find.grids[9]!.frame.height) - 200
            await wait(0.4)
            await open(19, "시편", keeps: false)
            notes.append(String(format: "시편 장 칸 %.1fms / 전체 %.1fms", find.gridSeconds.first * 1000, find.gridSeconds.total * 1000))
            find.list.contentOffset.y = 0
            await wait(0.4)
            await open(1, "창세기")
            find.list.contentOffset.y = find.grids[1]!.frame.height - 100
            await wait(0.4)
            await open(2, "출애굽기", keeps: false)
            check(find.list.contentOffset.y >= -0.5, "창세기 위에 빈 곳")
            find.list.contentOffset.y = find.list.contentSize.height + find.list.contentInset.bottom - find.list.bounds.height
            await wait(0.4)
            await open(66, "요한계시록", keeps: false)
            tap(find, row: 66)
            await wait(0.8)
            check(find.openBook == nil, "다시 눌러도 안 접힘")
        case "find-pick-video":
            guard let find = await openFind() else { return }
            find.list.contentOffset.y += 150
            await wait(1)
            let before = rowY(find, 9)
            tap(find, row: 9)
            var worst: CGFloat = 0
            for _ in 0..<40 {
                await wait(0.012)
                worst = max(worst, abs(rowY(find, 9) - before))
            }
            notes.append(String(format: "누른 줄 흔들림 최대 %.2fpt", worst))
            check(worst <= 1, "누른 줄이 \(worst)pt 흔들림")
            await wait(0.6)
            tap(find, chip: 3)
            tap(find, chip: 4)      // 두 번 눌러도 한 번만
            await wait(1.2)
            check(closed() && model.lastPlace == ChapterRef(9, 3), "3장이 안 열림 \(model.lastPlace.key)")
        case "find-early":
            // 창이 다 올라오기 전(0.2초)에 누름: 새로 만든 줄의 속이 왼쪽 위에서 날아오면 안 된다
            root.openSearch()
            await wait(0.2)
            guard let find = root.find else { return check(false, "창이 안 뜸") }
            tap(find, row: 9)
            await wait(0.05)
            let strayed = find.rows.filter { row in
                row.subviews.contains { ($0.layer.presentation()?.frame.minX ?? $0.frame.minX) < 20 }
            }
            check(strayed.isEmpty, "속이 날아오는 줄 \(strayed.map(\.book))")
            await wait(1)
        case "find-mid", "find-mid-dark", "find-mid-other":
            // 펼치는 중(0.1초 뒤)에 움직이고 있는 다른 권 줄을 누름. 손 떼는 판정은 release를 지난다.
            // find-mid는 접히던 룻기(8), find-mid-other는 접혀 있던 사사기(7)
            let second = scene == "find-mid-other" ? 7 : 8
            guard let find = await openFind() else { return }
            tap(find, row: 9)
            await wait(0.1)
            let row = find.rows[second - 1]
            guard let content = row.superview, let shownRow = row.layer.presentation(), let shownList = find.list.layer.presentation()
            else { return check(false, "움직이는 중이 아님") }
            let point = CGPoint(x: shownRow.frame.midX, y: shownRow.frame.midY + find.list.bounds.minY - shownList.bounds.minY)
            check(find.window?.hitTest(content.convert(point, to: nil), with: nil) === row, "보이는 자리의 줄을 못 찾음")
            let before = rowY(find, second)
            row.release(from: .zero, to: .zero)
            var worst: CGFloat = 0
            for _ in 0..<40 {
                await wait(0.012)
                worst = max(worst, abs(rowY(find, second) - before))
            }
            notes.append(String(format: "펼치는 중에 누른 줄 흔들림 최대 %.2fpt", worst))
            check(find.openBook == second && worst <= 1, "둘째 권 \(find.openBook ?? 0), 흔들림 \(worst)pt")
            await wait(0.6)
            if second == 8 { check(find.topFadeOpacity == 1, "위 끝 옅어짐 \(find.topFadeOpacity)") }
        case "find-sheet-video":
            await wait(1)
            guard let find = await openFind() else { return }
            await wait(0.8)
            tap(find, chip: 2)
            await wait(1.2)
            check(closed() && model.lastPlace == ChapterRef(8, 2) && root.currentTab == .bible, "2장이 안 열림")
        case "find-119", "find-119-video":
            guard let find = await openFind() else { return }
            find.list.contentOffset.y = 18 * 54 - 100
            await wait(0.6)
            tap(find, row: 19)
            await wait(0.8)
            find.list.contentOffset.y = find.grids[19]!.frame.minY + 23 * 56 - 300
            await wait(0.8)
            tap(find, chip: 119)
            await wait(1.5)
            notes.append(String(format: "시편 119편 열기 %.1fms", find.openSeconds * 1000))
            check(closed() && model.lastPlace == ChapterRef(19, 119), "119편이 안 열림")
        case "find-cho":
            guard let find = await openFind() else { return }
            await typed(find, "ㅇㅎ")
            check(find.items.first == .book(6, last: false), "첫소리 결과")
        case "find-cho-open":
            guard let find = await openFind() else { return }
            await typed(find, "ㅇㅎ")
            find.toggleFound(6)
            await wait(1)
            check(find.items.contains(.grid(6)), "그 자리에서 안 펼쳐짐")
        case "find-word":
            guard let find = await openFind() else { return }
            await typed(find, DemoText.word)
            check(find.items.first == .header(total: 15, old: 9), "개수")
        case "find-word-dark":
            guard let find = await openFind() else { return }
            await typed(find, DemoText.word)
        case "find-ref":
            guard let find = await openFind() else { return }
            await typed(find, "룻 1:16")
            check(find.items == [.verse(Ref(8, 1, 16)), .chapter(ChapterRef(8, 1), fromTop: true)], "절 카드")
            check(find.field.returnKeyType == .go, "자리를 치면 이동")
            await typed(find, "룻 1:16절")        // 한글 뒤에서는 키가 그대로
            check(find.field.returnKeyType == .go, "한글 뒤에도 이동")
            await typed(find, "룻 1:16")
        case "find-chapter":
            guard let find = await openFind() else { return }
            await typed(find, "룻 1")
            check(find.items == [.chapter(ChapterRef(8, 1), fromTop: false)], "장 카드")
        case "find-missing":
            guard let find = await openFind() else { return }
            await typed(find, "룻 9")
            check(find.items == [.message("그 자리를 찾지 못했어요", ["룻기는 4장까지 있어요"])], "없는 자리")
            check(find.field.returnKeyType == .search, "없는 자리는 검색")
        case "find-none":
            guard let find = await openFind() else { return }
            await typed(find, "아가페")
            guard case .message(let title, _)? = find.items.first, find.items.count == 1 else { return check(false, "없음") }
            check(title == "‘아가페’는 본문에 없어요", title)
        case "find-mixed":
            guard let find = await openFind() else { return }
            await typed(find, "마")
            check(find.items.first == .book(40, last: false) && find.items.count > 3, "권과 낱말")
        case "find-many":
            guard let find = await openFind() else { return }
            await typed(find, "다")
            check(find.items.count > 10000, "한 글자 결과 \(find.items.count)")
            find.table.scrollToRow(at: IndexPath(row: find.items.count - 1, section: 0), at: .bottom, animated: false)
            await wait(0.6)
            find.table.contentOffset.y = 0
            await wait(0.4)
            find.setQuery("")
            await wait(0.6)
            check(find.items.isEmpty && find.table.isHidden && find.openBook == 8 && topBooks(find, 8), "비우면 보던 자리")
        case "find-result":
            guard let find = await openFind() else { return }
            let reads = model.store?.records
            await typed(find, DemoText.word)
            find.tableView(find.table, didSelectRowAt: IndexPath(row: 2, section: 0))
            await wait(1.5)
            check(closed() && keyboard == nil && model.lastPlace == ChapterRef(1, 12) && model.readMode == .free, "결과 열기 \(model.lastPlace.key)")
            let y = reader.page.point(ofVerse: 4).map { reader.page.convert($0, to: nil).y } ?? -1
            check(y > 60 && y < 700, "4절이 안 보임 y\(Int(y))")
            check(model.store?.records == reads && model.recent.first == ChapterRef(1, 12), "읽음이 바뀜")
        case "find-top":
            guard let find = await openFind() else { return }
            find.onClose?()
            await wait(1)
            await scrollTo(verse: 12, screenY: 200)
            reader.saveVerse()
            root.openSearch()
            await wait(1)
            guard let again = root.find else { return check(false, "창이 안 열림") }
            await typed(again, "룻 1:16", keyboard: false)
            again.choose(ChapterRef(8, 1), fromTop: true)
            await wait(1.2)
            check(reader.scroll.contentOffset.y < 1 && model.lastVerse == nil, "처음부터 \(reader.scroll.contentOffset.y)")
        case "find-return":      // 결과가 오기 전에 자판 단추
            guard let find = await openFind() else { return }
            await typed(find, "룻 1:1", keyboard: false)
            find.field.text = "룻 1:16"
            _ = find.textFieldShouldReturn(find.field)
            await wait(1.2)
            // 16절로 갔으면 1절은 위로 지나가 있다(1절로 갔으면 머리 아래에 남는다)
            let y = reader.page.point(ofVerse: 1).map { reader.page.convert($0, to: nil).y } ?? 999
            check(closed() && y < reader.view.safeAreaInsets.top + 20, "1절이 y\(Int(y))")
        case "find-same":
            guard let find = await openFind() else { return }
            find.onClose?()
            await wait(1)
            reader.open(ChapterRef(8, 1), mode: .plan)
            await wait(0.6)
            await scrollTo(verse: 9, screenY: 200)
            let kept = reader.scroll.contentOffset.y
            root.select(.plan)
            await wait(0.6)
            root.openSearch()
            await wait(1)
            guard let again = root.find else { return check(false, "창이 안 열림") }
            tap(again, chip: 1)
            await wait(1.2)
            check(closed() && root.currentTab == .bible && model.readMode == .plan, "같은 장")
            check(abs(reader.scroll.contentOffset.y - kept) < 1, "스크롤 자리 \(kept) → \(reader.scroll.contentOffset.y)")
        case "find-plan-row":
            await planRecords(perDay: 1, through: ChapterRef(1, 11))
            guard let row = root.plan.bookRows[3] else { return check(false, "레위기 줄 없음") }
            press(row)
            await wait(1.2)
            guard let find = root.find else { return check(false, "창이 안 열림") }
            check(find.openBook == 3 && topBooks(find, 3), "레위기가 안 펼쳐짐")
            let reads = model.store?.records
            tap(find, chip: 2)
            await wait(1.2)
            check(closed() && root.currentTab == .bible && model.lastPlace == ChapterRef(3, 2) && model.readMode == .free, "고르기")
            check(model.store?.records == reads && model.recent.first == ChapterRef(3, 2), "읽음이 바뀜")
        case "find-hold":
            guard let find = await openFind() else { return }
            guard let tile = find.grids[8]?.tile(3), let chapter = tile.chapter else { return check(false, "칸 없음") }
            let actions = root.pickerMenu.actions(chapter)
            check(actions.map(\.title) == ["3장만 읽음으로", "3장까지 모두 읽음으로"], "메뉴")
            check(tile.accessibilityCustomActions?.map(\.name) == actions.map(\.title), "VoiceOver 동작")
            root.pickerMenu.perform(actions[1], on: chapter)
            await wait(0.8)
            check((1...3).allSatisfy { isRead(ChapterRef(8, $0)) } && find.grids[8]?.tile(2)?.isRead == true, "읽음으로 안 바뀜")
            check(find.subviews.contains { $0 is ToastView }, "띠가 창 안에 없음")
            check(root.pickerMenu.actions(chapter).map(\.title) == ["안 읽음으로"], "읽은 칸 메뉴")
        case "find-hold-undo":
            guard let find = await openFind() else { return }
            guard let chapter = find.grids[8]?.tile(3)?.chapter else { return check(false, "칸 없음") }
            let before = model.store?.records.reads.filter { !$0.value.off }.count
            root.pickerMenu.perform(root.pickerMenu.actions(chapter)[1], on: chapter)
            await wait(0.8)
            guard let toast = find.subviews.compactMap({ $0 as? ToastView }).first,
                  let undo = toast.subviews.compactMap({ $0 as? UIButton }).first else { return check(false, "되돌리기 없음") }
            press(undo)
            await wait(0.8)
            check(model.store?.records.reads.filter { !$0.value.off }.count == before && find.grids[8]?.tile(2)?.isRead == false, "되돌리기")
        case "missing-find", "missing-find-word":
            root.openSearch()
            await wait(1.2)
            guard let find = root.find else { return check(false, "창이 안 열림") }
            check(find.openBook == 8, "본문 없는 고르기")
            if scene == "missing-find-word" {
                await typed(find, "룻 1:16")
                check(find.items == [.chapter(ChapterRef(8, 1), fromTop: false)], "본문 없는 자리")
                await typed(find, DemoText.word, keyboard: false)
                check(find.items == [.message("본문 파일이 있어야 낱말을 찾을 수 있어요", [])], "본문 없는 낱말")
            }
        default:
            check(false, "모르는 장면 \(scene)")
        }
        await wait(0.6)
    }

    // MARK: 메모 모아 보기

    private var tab: MemoController { root.memoTab }

    /// 시안의 목록: 3월 것 넷, 2월 것 둘
    private func memoRecords() {
        do {
            try model.write { store in
                // 시안처럼 룻기 1장까지 읽음: 성경 순 머리의 알약이 찬다
                _ = try store.correctPosition(through: ChapterRef(8, 1))
                try at(2, 19) { _ = try store.addMemo([Ref(4, 6, 24), Ref(4, 6, 25), Ref(4, 6, 26)], "축복은 비는 것이 아니라 빌어 주는 것.") }
                try at(2, 25) { try store.paint([Ref(5, 6, 5)]) }
                try at(3, 2) { _ = try store.addMemo([Ref(19, 23, 1)], "부족함이 없다는 말은 다 가졌다는 말이 아니라 맡겼다는 말 같다.") }
                try at(3, 4) { try store.setLine(Ref(6, 1, 9), "두려울 때마다 다시 펴는 곳") }
                try store.paint([Ref(8, 1, 8)])
                clock.now += 60
                defer { clock.now -= 60 }
                _ = try store.addMemo([Ref(8, 1, 16), Ref(8, 1, 17)], memoText)
            }
        } catch { check(false, "저장 실패") }
    }

    private var entries: [MemoController.Entry] {
        tab.rows.compactMap { if case .item(let e) = $0 { return e }; return nil }
    }

    private var headers: [String] {
        tab.rows.compactMap { if case .header(let title, _, _) = $0 { return title }; return nil }
    }

    private func tap(entry i: Int) async {
        guard let row = tab.rows.indices.filter({ if case .item = tab.rows[$0] { return true }; return false }).dropFirst(i).first
        else { return check(false, "\(i)번째 항목 없음") }
        tab.tableView(tab.table, didSelectRowAt: IndexPath(row: row, section: 0))
        await wait(1)
    }

    /// 첫 메모(룻기 1:16–17)를 "이어 쓰기"로 연다
    private func resumeFirst() async -> Bool {
        await tap(entry: 0)
        guard let sheet = tab.host.sheet, sheet.isOpen else { check(false, "메모 창이 안 열림"); return false }
        press(sheet, label: "이어 쓰기")
        await waitForKeyboard()
        check(tab.host.isWriting && tab.host.overlay.textView.text == memoText, "이어 쓰기가 아님")
        return tab.host.isWriting
    }

    private func ruthMemos() -> [(id: String, memo: Memo)] { model.store?.memos(on: Ref(8, 1, 16)) ?? [] }

    private func memos() async {
        let keep = Launch.value("-keep") == "1"
        if scene == "memos-filter-empty" {
            do { try model.write { _ = try $0.addMemo([Ref(8, 1, 16)], memoText) } } catch { check(false, "저장 실패") }
        } else if scene != "memos-empty" && !keep {
            memoRecords()
        }
        let reads = model.store?.records.reads
        root.select(.memo)
        await wait(1)
        switch scene {
        case "memos", "memos-dark", "memos-big", "memos-idle":
            if keep { break }
            check(headers == ["3월", "2월"] && entries.count == 6, "목록 \(headers) \(entries.count)")
            check(entries.first?.place == "룻기 1:16–17" && entries.first?.date == "오늘", "첫 항목")
        case "memos-bible":
            tab.setOrder(.bible)
            await wait(0.8)
            check(headers == ["민수기", "신명기", "여호수아", "룻기", "시편"], "성경 순 \(headers)")
        case "memos-empty":
            check(tab.emptyTitle == "아직 적은 것이 없어요" && tab.segments.isHidden && tab.orderButton.isHidden, "빈 화면")
            if let button = tab.emptyButton { press(button) }
            await wait(0.6)
            check(root.currentTab == .bible, "성경 펴기")
            root.select(.memo)
            await wait(0.8)
        case "memos-filter":
            press(tab.segments.button(1))
            await wait(0.6)
            check(entries.count == 3 && entries.allSatisfy(\.item.isMemo), "메모만 \(entries.count)")
            press(tab.segments.button(2))
            await wait(0.6)
            check(entries.count == 3 && entries.allSatisfy { !$0.item.isMemo }, "칠한 절만 \(entries.count)")
        case "memos-filter-empty":
            press(tab.segments.button(2))
            await wait(0.6)
            check(tab.emptyTitle == "아직 칠한 절이 없어요" && !tab.segments.isHidden, "거른 결과만 빔 \(tab.emptyTitle ?? "없음")")
        case "memos-view":
            await tap(entry: 0)
            check(tab.host.sheet?.isOpen == true && !tab.host.isWriting && keyboard == nil, "보기 창")
        case "memos-gone", "memos-undo":
            if scene == "memos-gone" { ToastView.seconds = 30 }
            await tap(entry: 0)
            guard let sheet = tab.host.sheet else { return check(false, "창 없음") }
            press(sheet, label: "지우기")
            await wait(1)
            check(entries.count == 5 && ruthMemos().isEmpty, "안 지워짐 \(entries.count)")
            guard scene == "memos-undo" else {
                check(found(ToastView.self, in: root.view) != nil, "띠 없음")
                break
            }
            guard let toast = root.view.subviews.compactMap({ $0 as? ToastView }).first else { return check(false, "띠 없음") }
            press(toast, label: "되돌리기")
            await wait(1)
            check(entries.count == 6 && ruthMemos().count == 1, "안 돌아옴 \(entries.count)")
        case "memos-paint":
            await tap(entry: 2)          // 여호수아 1:9
            await wait(0.6)
            check(root.currentTab == .bible && model.lastPlace == ChapterRef(6, 1) && model.readMode == .free, "칠한 절 열기 \(model.lastPlace.key)")
            check(model.recent.first == ChapterRef(6, 1), "최근 본 곳")
        case "memos-open-body":
            await tap(entry: 0)
            guard let sheet = tab.host.sheet else { return check(false, "창 없음") }
            press(sheet, label: "본문 열기")
            await wait(1.2)
            check(root.currentTab == .bible && model.lastPlace == ChapterRef(8, 1), "본문 열기")
        case "memos-resign":       // 모아 저장하기 전에 앱이 뒤로 감
            guard await resumeFirst() else { return }
            tab.host.overlay.textView.insertText(" 더 쓴 말")
            NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil)
            check(ruthMemos().first?.memo.text == memoText + " 더 쓴 말", "뒤로 갈 때 저장 안 됨")
        case "memos-body":
            guard await resumeFirst() else { return }
            let source = tab.host.overlay
            source.textView.insertText(" 더 쓴 말")
            source.textView.selectedRange = NSRange(location: 3, length: 0)
            let text = source.textView.text, hides = keyboardHides
            press(source.bodyButton)
            await wait(1.5)
            check(root.currentTab == .bible && source.isHidden && !tab.host.isWriting, "성경 탭으로 안 넘어감")
            check(reader.memos.isWriting && reader.memo.isHalf && reader.memo.textView.isFirstResponder, "읽는 화면이 안 이어받음")
            check(reader.memo.textView.text == text && reader.memo.textView.selectedRange.location == 3, "글이나 커서가 바뀜 \(reader.memo.textView.selectedRange.location)")
            check(keyboard != nil && keyboardHides == hides, "자판이 내려감 \(keyboardHides - hides)번")
            let y = reader.page.point(ofVerse: 16).map { reader.page.convert($0, to: nil).y } ?? -1
            check(y > 60 && y < 300, "16절이 y\(Int(y))")
            await wait(1)
            notes.append("넘겨받은 화면")
        case "memos-body-done", "memos-body-blank":
            guard await resumeFirst() else { return }
            let source = tab.host.overlay
            if scene == "memos-body-blank" {
                ToastView.seconds = 30
                source.textView.selectedRange = NSRange(location: 0, length: source.textView.textStorage.length)
                source.textView.deleteBackward()
            }
            press(source.bodyButton)
            await wait(1.2)
            if scene == "memos-body-done" { reader.memo.textView.insertText(" 이어서") }
            press(reader.memo.doneButton)
            await wait(1.5)
            let all = model.store?.records.memos.values.filter { !$0.off && $0.verses.first == Ref(8, 1, 16) } ?? []
            if scene == "memos-body-done" {
                check(all.count == 1 && all.first?.text == memoText + " 이어서", "메모가 하나로 안 남음 \(all.count)")
            } else {
                check(all.isEmpty, "빈 글이 안 지워짐")
                check(found(ToastView.self, in: root.view) != nil, "띠 없음")
            }
            check(root.currentTab == .bible && model.lastPlace == ChapterRef(8, 1) && !reader.memos.isWriting, "성경 탭에 안 남음")
        case "memos-body-fail":
            guard await resumeFirst() else { return }
            let source = tab.host.overlay
            source.textView.insertText(" 못 남는 말")
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("demo-\(Launch.value("-store") ?? "")")
            let lock = { (mode: Int) in
                _ = try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: folder.path)
            }
            lock(0o500)
            press(source.bodyButton)
            await wait(1)
            lock(0o700)
            check(root.currentTab == .memo && !source.isHidden && source.textView.text == memoText + " 못 남는 말", "저장 실패인데 넘어감")
        default:
            check(false, "모르는 장면 \(scene)")
        }
        if scene != "memos-idle" { check(model.store?.records.reads == reads, "읽음이 바뀜") }
        await wait(0.6)
    }

    // MARK: 통독과 장 끝

    private func plan(perDay: Int, through last: ChapterRef, open chapter: ChapterRef) async {
        do {
            try model.write { store in
                _ = try store.correctPosition(through: last)
                try store.setPerDay(perDay)
            }
        } catch { check(false, "통독 준비 실패") }
        reader.open(chapter, mode: .plan)
        await wait(0.8)
    }

    private func isRead(_ c: ChapterRef) -> Bool { model.store?.isRead(c) == true }

    private func press(end button: UIButton?) {
        guard let button else { return check(false, "장 끝 단추 없음") }
        button.sendActions(for: .touchUpInside)
    }

    /// 마지막 줄의 밑줄선이 화면 y에 오게. finger면 손가락으로 내린 것처럼(작은 머리, 막대 숨김).
    private func toEnd(_ baseline: CGFloat, finger: Bool) async {
        let y = max(0, reader.page.lastBaseline - baseline)
        if finger { reader.fingerScroll(by: y - reader.scroll.contentOffset.y) }
        else { reader.scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false) }
        await wait(0.6)
    }

    private func ruthPlan() async {
        await plan(perDay: 4, through: ChapterRef(7, 21), open: ChapterRef(8, 1))
        check(reader.head.planTitle == "오늘 통독 1/4", "머리 \(reader.head.planTitle ?? "없음")")
    }

    private func ruthEnd() async {
        await ruthPlan()
        do {
            try model.write { store in
                try store.paint([Ref(8, 1, 17)])
                try store.setLine(Ref(8, 1, 17), keptLine)
            }
        } catch { check(false, "저장 실패") }
        await toEnd(666, finger: true)
        check(reader.end.readButton != nil && root.barHidden, "읽음 큰 단추가 아님")
        check(!isRead(ChapterRef(8, 1)), "끝까지 내렸더니 읽음이 됨")
    }

    /// 읽음을 누르면 2장으로 가고, 돌아오면 되돌리기 모양
    private func ruthUndo() async {
        await ruthEnd()
        press(end: reader.end.readButton)
        press(end: reader.end.readButton)          // 두 번 눌러도 한 번만
        check(isRead(ChapterRef(8, 1)), "누른 즉시 저장되지 않음")
        await wait(1.6)
        check(reader.page.chapter == ChapterRef(8, 2) && !isRead(ChapterRef(8, 2)), "2장으로 안 감")
        check(!root.barHidden && reader.scroll.contentOffset.y == 0, "새 장이 맨 위·막대 있음이 아님")
        await swipe(260, velocity: 600)
        check(reader.page.chapter == ChapterRef(8, 1), "밀어서 1장으로 안 돌아옴")
        await toEnd(666, finger: true)
        check(reader.end.undoButton != nil, "되돌리기 모양이 아님")
    }

    /// 녹화: 읽음 표시. 뒤에 돌아와 되돌리기까지.
    private func readFlow() async {
        await ruthUndo()
        press(end: reader.end.undoButton)
        await wait(1)
        check(!isRead(ChapterRef(8, 1)) && reader.end.readButton != nil, "되돌리기가 안 됨")
    }

    private func freeEnd() async {
        reader.open(ChapterRef(8, 1), mode: .free)
        await wait(0.8)
        await toEnd(490, finger: false)
        check(reader.end.goButtons.count == 2 && reader.head.planTitle == nil && !root.barHidden, "자유 장 끝이 아님")
    }

    private func genesisPlan() async {
        await plan(perDay: 1, through: ChapterRef(1, 11), open: ChapterRef(1, 12))
        check(reader.head.planTitle == "오늘 통독", "머리 \(reader.head.planTitle ?? "없음")")
    }

    private func genesisEnd() async {
        await genesisPlan()
        await toEnd(602, finger: true)
        check(reader.end.readButton != nil, "읽음 큰 단추가 아님")
    }

    private func genesisDone() async {
        await genesisEnd()
        press(end: reader.end.readButton)
        await wait(2)
        check(root.currentTab == .plan && isRead(ChapterRef(1, 12)), "통독 화면으로 안 넘어감")
        press(root.bar, label: "성경")
        await wait(0.6)
        reader.scroll.setContentOffset(.zero, animated: false)     // 시안처럼 내려 읽은 모양(작은 머리)으로
        await toEnd(602, finger: true)
        check(reader.end.undoButton != nil && reader.end.goButtons.count == 1 && root.barHidden, "되돌리기 모양이 아님")
    }

    // MARK: 손짓

    /// 진짜 손짓과 같은 길: 잡고, 옮기고, 놓는다
    private func swipe(_ distance: CGFloat, velocity: CGFloat = 0) async {
        reader.beginDrag()
        for i in 1...18 {
            reader.drag(by: distance * CGFloat(i) / 18)
            await wait(0.016)
        }
        reader.endDrag(velocity: velocity)
        await wait(1)
    }

    private func at(_ book: Int, _ chapter: Int, _ name: String) {
        check(reader.page.chapter == ChapterRef(book, chapter) && model.lastPlace == ChapterRef(book, chapter)
              && reader.head.title == Canon.title(ChapterRef(book, chapter)), name)
    }

    /// 녹화는 앞의 넘기기 셋만(short). 긴 것은 녹화 뒷부분이 안 풀려 사진 장면으로 검사한다
    private func turns(short: Bool = false) async {
        defer { notes.append(String(format: "넘길 때 장 바꾸기 화면 스레드 %.1fms", reader.turnMain)) }
        await swipe(-120)
        at(8, 1, "짧게 밀었는데 넘어감")
        await swipe(-260, velocity: -600)
        at(8, 2, "다음 장으로 안 감")
        check(reader.scroll.contentOffset.y == 0 && !root.barHidden, "새 장이 맨 위·막대 있음이 아님")
        await swipe(260, velocity: 600)
        at(8, 1, "앞 장으로 안 감")
        if short { return }
        await press(verse: 3)
        await swipe(-100)
        check(reader.selection.sorted == [3], "제자리인데 고른 절이 풀림")
        await swipe(-300, velocity: -700)
        at(8, 2, "고른 채 넘기기")
        check(reader.selection.isEmpty && reader.tray.isHidden && !root.barHidden, "넘겼는데 메뉴가 남음")
        // 넘어가는 중에 다시 잡기: 한 번에 한 장씩
        reader.beginDrag()
        reader.drag(by: -250)
        reader.endDrag(velocity: -700)
        await wait(0.1)
        await swipe(-250, velocity: -700)
        at(8, 4, "잇따라 두 번 밀기")
        check(model.store?.records.reads.isEmpty == true, "넘겼더니 읽음이 됨")
        reader.open(ChapterRef(1, 1))
        await wait(0.6)
        await swipe(300, velocity: 800)
        at(1, 1, "창세기 1장 앞으로 넘어감")
    }

    /// "칠했어요" 띠는 6초 뒤 스스로 내려가고 막대가 돌아온다
    private func paintWait() async {
        await justPainted()          // 띠가 뜨고 0.9초 뒤
        await wait(4.3)
        check(reader.paintedOpen && root.barHidden, "6초 전에 띠가 사라짐")
        await wait(1.6)
        check(!reader.paintedOpen && reader.painted.isHidden && !root.barHidden, "6초 뒤에도 띠가 남거나 막대가 안 돌아옴")
    }

    /// 녹화: 막대 숨기기
    private func barMoves() async {
        for _ in 0..<25 {
            reader.fingerScroll(by: 10)
            await wait(0.02)
        }
        await wait(1)
        check(root.barHidden && reader.head.compact, "안 숨음")
        for _ in 0..<6 {
            reader.fingerScroll(by: -5)
            await wait(0.02)
        }
        await wait(1)
        check(!root.barHidden && !reader.head.compact, "위로 올려도 안 나옴")
        reader.fingerScroll(by: 80)
        await wait(1)
        await press(verse: 7)
        press(reader.tray.closeButton)
        await wait(1)
        check(!root.barHidden && !reader.head.compact, "메뉴를 닫아도 안 돌아옴")
    }

    // MARK: 글자 설정

    private func openSettings() async {
        await ruthPlan()
        press(reader.head.textButton)
        await wait(1)
        check(root.sheet?.isOpen == true, "글자 설정 창이 안 열림")
    }

    private func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let found = view as? T { return found }
        for sub in view.subviews { if let found = find(type, in: sub) { return found } }
        return nil
    }

    /// 글자를 바꿔도 읽던 절이 그 자리에 있다
    private func settingsKeep() async {
        await scrollTo(verse: 9, screenY: 250)
        guard let before = reader.capture() else { return check(false, "읽던 절 없음") }
        press(reader.head.textButton)
        await wait(1)
        guard let slider = find(SizeSlider.self, in: root.view) else { return check(false, "막대 없음") }
        for size in [23, 15, 25, 21] {
            slider.set(size)
            await wait(0.3)
            let y = reader.page.y(of: before.anchor).map { $0 - reader.scroll.contentOffset.y }
            check(y.map { abs($0 - before.screenY) < 1 } == true, "크기 \(size)에서 읽던 절이 밀림")
            check(abs(reader.page.typeset.zoom - ReadSettings.zoom(size: size, scale: Double(Theme.scale))) < 0.001, "크기 \(size)가 안 먹음")
        }
        model.versePerLine = true
        reader.retype()
        await wait(0.3)
        let y = reader.page.y(of: before.anchor).map { $0 - reader.scroll.contentOffset.y }
        check(y.map { abs($0 - before.screenY) < 1 } == true, "절마다 새 줄에서 읽던 절이 밀림")
    }

    private func reshape(_ change: () -> Void) async {
        change()
        reader.retype()
        await wait(0.8)
        check(reader.page.flow != nil, "배치 없음")
    }

    /// 창의 "화면: 어둡게"를 고르면 바로 어두워진다(-theme 없이 도는 장면에서만)
    private func chooseDark() async {
        press(reader.head.textButton)
        await wait(1)
        guard let host = root.sheet, let choice = segments("화면", in: host) else { return check(false, "화면 고르기 없음") }
        choice.select(1)
        await wait(0.8)
        check(root.view.traitCollection.userInterfaceStyle == .dark, "어둡게를 골라도 안 바뀜")
        host.close()
        await wait(0.8)
    }

    private func segments(_ label: String, in view: UIView) -> SegmentsView? {
        if let found = view as? SegmentsView, found.accessibilityLabel == label { return found }
        for sub in view.subviews { if let found = segments(label, in: sub) { return found } }
        return nil
    }

    // MARK: 껐다 켜기

    private let keptLine = "먼저 온 사람보다 멀리서 온 사람", keptMemo = "시연 메모"

    private func keepWrite() async {
        await painted()
        do { try model.write { try $0.setRead(ChapterRef(8, 1), true) } } catch { check(false, "읽음 저장 실패") }
        checkKept()
        model.fontSize = 21
        await open(19, 119)          // 칠한 띠와 말풍선이 떠 있으면 작은 머리라 "가"를 못 누른다
        check(!reader.paintedOpen && reader.bubble.isHidden && !reader.head.compact, "장을 열어도 뜬 것이 남음")
        await chooseDark()
        reader.fingerScroll(by: 1500)
        await wait(0.5)
        check(model.lastVerse?.verse(in: ChapterRef(19, 119)) != nil, "읽던 절이 안 남음")
    }

    private func keepCheck() async {
        check(model.lastPlace == ChapterRef(19, 119), "마지막 자리가 안 남음")
        check(model.fontSize == 21, "글자 크기가 안 남음")
        check(model.appearance == .dark && root.view.traitCollection.userInterfaceStyle == .dark, "어두운 화면이 안 남음")
        if let verse = model.lastVerse?.verse(in: ChapterRef(19, 119)), let place = reader.capture() {
            check(place.anchor.verse == verse, "읽던 절 \(verse) 대신 \(place.anchor.verse)")
        } else {
            check(false, "읽던 절이 없음")
        }
        checkKept()
        await open(8, 1)
        await scrollTo(verse: 9, screenY: 260)
        check(reader.page.highlighted == [9, 10] && reader.page.marks[10] == [.line, .memo], "화면에 칠과 표시가 없음")
    }

    private func checkKept() {
        guard let store = model.store else { return check(false, "기록 없음") }
        check(store.isRead(ChapterRef(8, 1)), "읽음")
        check(store.highlighted == [Ref(8, 1, 9), Ref(8, 1, 10)], "칠")
        check(store.line(Ref(8, 1, 10)) == keptLine, "한 줄")
        check(store.records.memos.values.filter { !$0.off }.map(\.text) == [keptMemo], "메모")
    }

    /// 본문을 읽는 동안에도 탭이 바뀌는지
    private func loading() async {
        await wait(1.5)
        for (label, tab) in [("메모", Tab.memo), ("성경", .bible), ("통독", .plan), ("성경", .bible)] {
            press(root.bar, label: label)
            await wait(0.4)
            check(root.currentTab == tab, "\(label) 탭이 안 바뀜")
        }
        if case .loading = model.textState {} else { check(false, "읽는 중이 아닐 때 눌렀음") }
        await waitForText()
        await wait(0.5)
        check(reader.page.flow != nil && !reader.scroll.isHidden, "읽은 뒤에 본문이 안 보임")
    }

    private func picked() async {
        await scrollTo(verse: 7, screenY: 200)
        let before = positions()
        for (n, expected) in [(7, [7]), (8, [7, 8]), (9, [7, 8, 9]), (8, [7, 9])] {
            await press(verse: n)
            check(reader.selection.sorted == expected, "고른 절 \(reader.selection.sorted)")
            check(positions() == before, "\(n)절을 누른 뒤 줄이 밀림")
        }
        press(reader.tray.closeButton)
        await wait(0.9)
        check(reader.selection.isEmpty && positions() == before, "닫은 뒤 줄이 밀림")
        await press(verse: 7)
        await press(verse: 8)
        check(reader.selection.sorted == [7, 8] && positions() == before, "다시 고른 뒤 줄이 밀림")
    }

    /// 9·10절을 칠한 바로 뒤: 메뉴가 내려가고 "칠했어요" 띠
    private func justPainted(screenY: CGFloat = 260) async {
        await scrollTo(verse: 9, screenY: screenY)
        await press(verse: 9)
        await press(verse: 10)
        press(reader.tray.paintButton)
        await wait(0.9)
        check(reader.page.highlighted == [9, 10], "칠이 안 남음")
        check(reader.paintedOpen && reader.tray.isHidden && reader.selection.isEmpty && root.barHidden, "칠한 뒤 띠가 아님")
    }

    /// 칠하고 한 줄과 메모를 붙인 뒤 말풍선까지
    private func painted() async {
        await justPainted()
        do {
            try model.write { store in
                try store.setLine(Ref(8, 1, 10), keptLine)
                try store.addMemo([Ref(8, 1, 9), Ref(8, 1, 10)], keptMemo)
            }
        } catch { check(false, "저장 실패") }
        await wait(0.5)
        check(reader.page.marks[10] == [.line, .memo], "말풍선·쪽지가 안 붙음")
        if let p = reader.page.point(ofMark: .line, verse: 10) {
            press(reader.page.convert(p, to: nil))
            await wait(0.3)
            check(!reader.bubble.isHidden, "말풍선을 눌러도 한 줄이 안 뜸")
        }
    }

    private func repick(_ n: Int) async {
        await painted()
        await press(verse: n)
        check(reader.selection.sorted == [n] && !reader.tray.isHidden, "칠한 절을 다시 못 고름")
    }

    private func openMemo() async {
        await press(verse: 9)
        await press(verse: 10)
        press(reader.tray.memoButton)
    }

    /// 첫 자판은 늦게 뜰 수 있어 10초까지 기다린다
    private func waitForKeyboard() async {
        for _ in 0..<40 where keyboard == nil { await wait(0.25) }
        await wait(0.5)
    }

    private func checkKeyboard() {
        guard let keyboard, let window = reader.view.window else { return check(false, "자판이 안 뜸") }
        let top = keyboard.minY
        check(window.bounds.height - top >= 200, "화면 자판이 아님(높이 \(Int(window.bounds.height - top)))")
        let text = reader.memo.textView
        let box = text.convert(text.bounds, to: nil)
        check(box.maxY <= top + 0.5 && box.height >= 28, "메모 칸이 자판에 가림")
        if let range = text.selectedTextRange {
            check(text.convert(text.caretRect(for: range.start), to: nil).maxY <= top, "쓰는 자리가 자판에 가림")
        } else {
            check(false, "커서 없음")
        }
    }

    private func memo() async {
        await scrollTo(verse: 9, screenY: 300)
        await openMemo()
        await waitForKeyboard()
        // 9·10절은 세 줄이 넘는다. 카드 = 세 줄 + 위아래 14 + "모두 보기"
        let card = reader.memo.card.bounds.height
        check(abs(card - (28 + 87 * Theme.scale + 30)) < 10, "성경 글 카드가 세 줄이 아님(높이 \(Int(card)))")     // 30은 "모두 보기" 줄
        reader.memo.textView.insertText("멀리서 온 아이에게 먼저 건넨 물 한 바가지. 기다린 시간이 길수록 목마름이 깊어진다는 말을 오래 생각했다. 나누어 마신 물이 마을을 바꾸었다.")
        await wait(1)
        checkKeyboard()
        check(model.store?.records.memos.count == 1, "메모가 저장되지 않음")
    }

    /// 움직이는 중에 닫으면 지금 자리에서 돌아가고, 자판이 뒤늦게 뜨지 않는다
    private func interrupt() async {
        await scrollTo(verse: 9, screenY: 300)
        await openMemo()
        await wait(0.18)
        press(reader.memo.doneButton)
        await wait(0.1)
        if let p = reader.page.point(ofVerse: 9) { press(reader.page.convert(p, to: nil)) }
        check(reader.selection.sorted == [9], "닫히는 중에 누른 절이 안 골라짐")
        await wait(2)
        check(reader.memo.isHidden && keyboard == nil && !reader.memo.textView.isFirstResponder, "닫은 뒤에 창이나 자판이 남음")
        check(model.store?.records.memos.isEmpty == true, "아무것도 안 쓴 메모가 남음")
        press(reader.tray.closeButton)
        await wait(0.9)
        await openMemo()
        await waitForKeyboard()
        checkKeyboard()
    }
}

// MARK: - 처음 화면, 설정, 본문과 글꼴 정보

extension Demo {
    private func chip(_ view: PositionView, _ chapter: Int) async {
        guard let book = view.books.openBook, let tile = view.books.grids[book]?.tile(chapter) else { return check(false, "\(chapter) 칸 없음") }
        press(tile)
        await wait(1)
    }

    private func title(_ view: PositionView) -> String { view.button.configuration?.title ?? "" }

    /// 펼친 권에서 읽음으로 보이는 장
    private func filled(_ view: PositionView) -> [Int] {
        (view.books.openBook.flatMap { view.books.grids[$0] }?.tiles ?? []).filter(\.isRead).map(\.number).sorted()
    }

    private func bordered(_ view: PositionView) -> [Int] {
        (view.books.openBook.flatMap { view.books.grids[$0] }?.tiles ?? []).filter(\.isHere).map(\.number)
    }

    private var readChapters: Int { model.store?.readCount ?? -1 }

    private func firstScreen() async {
        guard let view = root.position else { return check(false, "처음 화면이 안 뜸") }
        check(title(view) == "창세기 1장부터 시작" && view.books.openBook == 1 && filled(view).isEmpty && bordered(view).isEmpty,
              "여는 모습 \(title(view))")
        switch scene {
        case "first-picked":
            await chip(view, 11)
            check(title(view) == "창세기 12장부터 시작" && filled(view) == Array(1...11) && bordered(view) == [11], "고른 모습 \(title(view)) \(filled(view))")
            check(readChapters == 0 && model.startedAt == nil, "고르는 중에 저장됨")
        case "first-again":
            await chip(view, 11)
            await chip(view, 11)
            check(title(view) == "창세기 1장부터 시작" && filled(view).isEmpty && bordered(view).isEmpty, "다시 눌러도 안 풀림 \(filled(view))")
            await chip(view, 11)
            await chip(view, 5)
            check(title(view) == "창세기 6장부터 시작" && filled(view) == Array(1...5) && bordered(view) == [5], "앞 장으로 바꿈 \(filled(view))")
        case "first-single":
            view.books.list.contentOffset.y = view.books.rows[28].frame.minY
            await wait(0.5)
            press(view.books.rows[30])
            await wait(1)
            check(title(view) == "요나 1장부터 시작" && view.books.openBook == 1 && readChapters == 0, "한 장짜리 권 \(title(view))")
        case "first-start", "first-video":
            await chip(view, 11)
            press(view.button)
            check(root.plan.countText == "11장 읽음", "옛 상태로 들어옴 \(root.plan.countText)")
            await wait(1.5)
            check(root.position == nil && root.currentTab == .plan, "통독으로 안 감")
            check(readChapters == 11 && model.lastPlace == ChapterRef(1, 12) && model.startedAt != nil, "저장 \(readChapters) \(model.lastPlace.key)")
        case "first-start-one":
            press(view.button)
            await wait(1.5)
            check(root.position == nil && readChapters == 0 && model.lastPlace == ChapterRef(1, 1) && model.startedAt != nil, "1장부터 시작")
        default: break      // first, first-dark, first-big: 여는 모습
        }
    }

    /// 창세기 11장까지 읽고 오늘 오전 7:10에 백업한 기록(시안의 수)
    private func history(exported daysAgo: Double = 0) {
        try? model.write { try $0.correctPosition(through: ChapterRef(1, 11)) }
        let now = clock.now
        clock.now = now.addingTimeInterval(-daysAgo * 86400 - 9060)
        try? model.store?.didExport()
        clock.now = now
    }

    private func found<T: UIView>(_ type: T.Type, in view: UIView?) -> T? {
        guard let view else { return nil }
        if let hit = view as? T { return hit }
        for sub in view.subviews { if let hit = found(type, in: sub) { return hit } }
        return nil
    }

    private func fixScreen(_ panel: SettingsPanel) async -> PositionView? {
        press(panel.position)
        await wait(1.2)
        guard let view = root.position else { check(false, "읽은 곳 고치기가 안 뜸"); return nil }
        return view
    }

    private func settingsMenu() async {
        if scene == "settings-menu-due" { history(exported: 20) }
        else if scene != "settings-menu-none" { history() }
        if scene == "settings-menu-same" { try? model.write { try $0.setRead(ChapterRef(1, 20), true) } }
        await wait(0.5)
        root.openSettings()
        await wait(1.2)
        guard let panel = root.panel, let sheet = root.sheet else { return check(false, "설정이 안 뜸") }
        let values = [panel.position.valueText, panel.backup.valueText, panel.text.valueText]
        let want: [String]
        switch scene {
        case "settings-menu-none": want = ["아직 없음", "아직 없음", "아이폰대로"]
        case "settings-menu-due": want = ["창세기 11장까지", "2월 21일", "아이폰대로"]
        default: want = ["창세기 11장까지", "오늘 오전 7:10", "아이폰대로"]
        }
        check(values == want, "줄의 값 \(values)")
        check(!panel.minus.isEnabled && panel.plus.isEnabled, "1장의 − +")
        switch scene {
        case "settings-menu-step":
            check(panel.span.text == "남은 1,178장을 약 3년 3개월에 읽어요", "기간 \(panel.span.text ?? "")")
            press(panel.plus)
            await wait(0.5)
            check(model.store?.perDay == 2 && panel.span.text == "남은 1,178장을 약 1년 7개월에 읽어요", "2장 \(panel.span.text ?? "")")
            for _ in 0..<8 { press(panel.plus); await wait(0.2) }     // 흐려진 단추는 안 눌린다
            check(model.store?.perDay == 10 && !panel.plus.isEnabled && panel.minus.isEnabled, "10장에서 멈춤")
            press(panel.minus)
            await wait(0.5)
            check(model.store?.perDay == 9 && panel.plus.isEnabled, "9장")
        case "settings-menu-text":
            press(panel.text)
            await wait(1.2)
            guard let over = root.textSheet, over.isOpen, let choice = segments("화면", in: over) else { return check(false, "글자와 화면이 위에 안 뜸") }
            check(sheet.isOpen && sheet.accessibilityElementsHidden, "설정이 닫혔거나 아래가 읽힘")
            choice.select(1, notify: true)
            await wait(0.6)
            over.close()
            await wait(1)
            check(sheet.isOpen && !sheet.accessibilityElementsHidden && panel.text.valueText == "어둡게", "줄의 값 \(panel.text.valueText)")
        case "settings-menu-position":
            guard let view = await fixScreen(panel) else { return }
            check(title(view) == "창세기 12장부터 읽기" && view.books.openBook == 1 && filled(view) == Array(1...11) && bordered(view) == [11],
                  "고치기를 연 모습 \(title(view)) \(filled(view))")
        case "settings-menu-same":
            guard let view = await fixScreen(panel) else { return }
            check(filled(view) == Array(1...11) + [20], "실제 읽음이 아님 \(filled(view))")
            press(view.button)
            await wait(1.2)
            check(root.position == nil && sheet.isOpen && readChapters == 12, "안 누르고 단추: 바뀜 \(readChapters)")
        case "settings-menu-close":
            guard let view = await fixScreen(panel) else { return }
            check(sheet.accessibilityElementsHidden, "덮인 설정이 읽힘")
            await chip(view, 3)
            press(view.close)
            await wait(1.2)
            check(root.position == nil && sheet.isOpen && !sheet.accessibilityElementsHidden && readChapters == 11, "닫기: 바뀜 \(readChapters)")
        case "settings-menu-change":
            guard let view = await fixScreen(panel) else { return }
            await chip(view, 5)
            press(view.button)
            await wait(1.5)
            check(root.position == nil && !sheet.isOpen && root.currentTab == .plan && readChapters == 5, "고치고 통독으로 \(readChapters)")
            guard let toast = found(ToastView.self, in: root.view), let undo = found(UIButton.self, in: toast) else { return check(false, "띠 없음") }
            press(undo)
            await wait(1.2)
            check(readChapters == 11, "되돌리기 \(readChapters)")
        default: break
        }
    }

    private func infoScene() async {
        root.openSettings()
        await wait(1.2)
        guard let panel = root.panel, let sheet = root.sheet else { return check(false, "설정이 안 뜸") }
        press(panel.info)
        await wait(1)
        guard let page = found(InfoPage.self, in: sheet) else { return check(false, "정보 화면 없음") }
        let shown = scene == "info-empty" ? ["아직 본문이 없어요", ""] : ["지어낸 글 시험판", "© 시험용 2027"]
        check(page.texts == shown, "본문 이름 \(page.texts)")
        check(page.file.accessibilityLabel == (scene == "info-empty" ? "본문 파일 고르기" : "본문 파일 바꾸기"), "본문 줄")
        check(LicensePage.license.contains("SIL OPEN FONT LICENSE"), "라이선스 글이 앱에 없음")
        switch scene {
        case "info-license", "info-back":
            press(page.license)
            await wait(1)
            guard found(LicensePage.self, in: sheet) != nil else { return check(false, "전문 화면 없음") }
            guard scene == "info-back" else { return }
            _ = sheet.accessibilityPerformEscape()
            await wait(1)
            _ = sheet.accessibilityPerformEscape()
            await wait(1)
            check(sheet.isOpen && found(LicensePage.self, in: sheet) == nil && found(InfoPage.self, in: sheet) == nil, "설정으로 안 돌아옴")
        case "info-empty", "info-change":
            root.changeText(file(DemoText.data()))
            await wait(2)
            check(page.texts == [DemoText.credit, ""] && found(ToastView.self, in: root.view) != nil, "바꾼 본문 \(page.texts)")
            guard scene == "info-change" else { return }
            let before = model.scripture?.verseCount
            root.changeText(file(Data("{".utf8)))
            await wait(1.5)
            check(model.scripture?.verseCount == before && page.texts == [DemoText.credit, ""], "잘못된 파일이 본문을 바꿈")
            check(root.view.subviews.contains { $0 is BubbleView && !$0.isHidden } && root.view.subviews.last is BubbleView, "까닭이 창 위에 안 보임")
        default: break
        }
    }
}

// MARK: 백업과 되살리기

extension Demo {
    /// 두 쪽이 같이 가진 것: 메모 7, 칠 10, 창세기 9장까지
    nonisolated private static func common(_ store: Store) throws {
        for i in 1...7 { _ = try store.addMemo([Ref(1, 1, i)], "같이 \(i)") }
        try store.paint((1...10).map { Ref(2, 1, $0) })
        try store.correctPosition(through: ChapterRef(1, 9))
    }

    /// 이 폰 쪽에만: 메모 1, 칠 4, 10·11장 → 메모 8, 칠 14, 11장
    nonisolated private static func mine(_ store: Store) throws {
        _ = try store.addMemo([Ref(4, 1, 1)], "폰")
        try store.paint((1...4).map { Ref(4, 1, $0) })
        try store.setReads([ChapterRef(1, 10): true, ChapterRef(1, 11): true])
    }

    /// 백업 쪽에만: 메모 2, 칠 2 → 메모 9, 칠 12, 9장
    nonisolated private static func theirs(_ store: Store) throws {
        _ = try store.addMemo([Ref(3, 1, 1)], "백업 1")
        _ = try store.addMemo([Ref(3, 1, 2)], "백업 2")
        try store.paint([Ref(3, 1, 1), Ref(3, 1, 2)])
    }

    /// 멈춘 시계를 seconds만큼 앞으로 돌려 놓고 한다
    @discardableResult
    private func earlier<T>(_ seconds: Double, _ body: () throws -> T) rethrows -> T {
        let now = clock.now
        clock.now = now.addingTimeInterval(-seconds)
        defer { clock.now = now }
        return try body()
    }

    /// 두 쪽이 같이 가진 기록. 메모의 이름표가 같아야 해서 한 번만 만들어 두 쪽이 들여온다.
    private func commonData() throws -> Data {
        if let seed { return seed }
        let store = try Store(folder: tempFolder(), clock: { [clock] in clock.now }, calendar: model.store?.calendar ?? .current)
        let data = try earlier(100_000) { () -> Data in try Self.common(store); return try store.export() }
        seed = data
        return data
    }

    /// 이 폰의 기록: 공통(어제) + 폰 것(한 시간 전)
    private func phoneRecords() {
        do {
            let shared = try commonData()
            try earlier(100_000) { try model.write { try $0.importBackup(shared) } }
            try earlier(90_000) { try model.write { try $0.setReads([ChapterRef(1, 10): true, ChapterRef(1, 11): true]) } }
            try earlier(3600) { try model.write { try Self.mine($0) } }
        } catch { check(false, "기록을 못 만듦 \(error)") }
    }

    private func tempFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("demo-other-\(UUID().uuidString)")
    }

    /// 다른 폰에서 만든 백업 파일: 공통에 build를 더한 것. ago초 전에 내보냈다.
    private func backupFile(_ build: (Store) throws -> Void, ago: Double = 39_660) -> URL {
        do {
            let shared = try commonData()
            let other = try Store(folder: tempFolder(), clock: { [clock] in clock.now }, calendar: model.store?.calendar ?? .current)
            try earlier(100_000) { try other.importBackup(shared) }
            return try earlier(ago) {
                try build(other)
                let data = try other.export()
                return file(data)
            }
        } catch {
            check(false, "백업 파일을 못 만듦 \(error)")
            return file(Data())
        }
    }

    private var recordsBytes: Data? { model.store.flatMap { try? Data(contentsOf: $0.folder.appendingPathComponent("records.json")) } }

    private var tallies: [Int] {
        let c = model.store?.records.counts ?? Records.Counts()
        return [c.chapters, c.memos, c.highlights]
    }

    private var noteText: String? {
        root.view.subviews.compactMap { $0 as? BubbleView }.first { !$0.isHidden }.flatMap { found(UILabel.self, in: $0)?.attributedText?.string }
    }

    private var rootToast: ToastView? { found(ToastView.self, in: root.view) }

    private func count<T: UIView>(_ type: T.Type, in view: UIView) -> Int {
        view.subviews.reduce(view is T ? 1 : 0) { $0 + count(type, in: $1) }
    }

    private func pressUndo() async {
        guard let rootToast, let undo = found(UIButton.self, in: rootToast) else { return check(false, "되돌리기 띠 없음") }
        press(undo)
        await wait(1.2)
    }

    private func openBackupScreen() async -> BackupPage? {
        root.openSettings()
        await wait(1.2)
        guard let panel = root.panel else { check(false, "설정이 안 뜸"); return nil }
        press(panel.backup)
        await wait(1.2)
        guard let page = root.backupPage else { check(false, "백업 화면 없음"); return nil }
        return page
    }

    private func backupScene() async {
        if scene == "backup-ui" { return }                      // 손짓 시험이 누른다
        if scene == "backup-none" {
            guard let page = await openBackupScreen() else { return }
            check(page.texts == ["아직 백업이 없어요"] && !page.first.isHidden && page.export.isHidden, "백업 없는 모습 \(page.texts)")
            return
        }
        phoneRecords()
        if scene == "backup-due" || scene == "backup-done" {
            earlier(15 * 86400) { try? model.store?.didExport() }
            model.startedAt = (model.store?.now ?? 0) - 30 * 86_400_000
            root.plan.refreshDue()
            await wait(0.5)
            check(!root.plan.dueDot.isHidden, "2주가 지났는데 점이 없음")
            if scene == "backup-due" { return }
        } else if scene != "backup-round" {
            earlier(9060) { try? model.store?.didExport() }
        }
        let want = ["오늘 오전 7:10", "창세기 11장까지", "메모 8개, 칠한 절 14곳"]
        switch scene {
        case "backup-done":
            guard let page = await openBackupScreen() else { return }
            check(page.texts.first == "2월 26일", "옛 백업 때 \(page.texts)")
            let old = model.store?.lastExport
            // 고르기 창을 취소한 것: 때는 그대로, 임시 파일은 지움
            guard let temp = root.makeExportFile() else { return check(false, "내보낼 파일 없음") }
            check(temp.lastPathComponent == "성경 백업 2027-03-13 0941.json", "파일 이름 \(temp.lastPathComponent)")
            root.dropExportFile()
            check(model.store?.lastExport == old && !FileManager.default.fileExists(atPath: temp.path), "취소했는데 바뀜")
            // 저장에 성공한 것: 고른 뒤의 함수
            guard let saved = root.makeExportFile() else { return check(false, "내보낼 파일 없음") }
            root.exported()
            await wait(1)
            check(page.texts.first == "오늘 오전 9:41" && root.panel?.backup.valueText == "오늘 오전 9:41", "새로 고침 \(page.texts)")
            check(root.plan.dueDot.isHidden && !FileManager.default.fileExists(atPath: saved.path), "점이나 임시 파일이 남음")
        case "backup-same":
            guard await openBackupScreen() != nil, let data = try? model.store?.export() else { return check(false, "백업 화면 없음") }
            let bytes = recordsBytes
            root.pickedBackup(file(data))
            await wait(1)
            check(noteText == "이 폰과 백업이 같아요" && recordsBytes == bytes && root.restorePage == nil, "같은 백업 \(noteText ?? "없음")")
        case "backup-bad":
            guard await openBackupScreen() != nil else { return }
            let bytes = recordsBytes, last = model.store?.lastExport
            let bad: [(URL, String)] = [
                (file(Data("hello".utf8)), "백업 파일이 아니에요. 다른 파일을 골라 주세요."),
                (file(DemoText.data()), "백업 파일이 아니에요. 다른 파일을 골라 주세요."),
                (file(Data("{\"version\":99,\"savedAt\":0,\"records\":{}}".utf8)), "더 새로운 앱에서 만든 백업이에요. 앱을 먼저 새 판으로 바꿔 주세요."),
                (tempFolder(), "파일을 읽지 못했어요."),
            ]
            for (url, message) in bad {
                root.pickedBackup(url)
                await wait(0.5)
                check(noteText == message, "까닭 \(noteText ?? "없음")")
                check(recordsBytes == bytes && model.store?.lastExport == last && root.restorePage == nil, "잘못된 파일이 바꿈: \(message)")
            }
        case "backup-round":
            // 시연 나-6: 내보내기 → 비우기 → 되살리기 → 같음 → 되돌리기 → 빔
            try? model.write { try $0.setLine(Ref(2, 1, 1), "한 줄"); try $0.setPerDay(2) }
            guard await openBackupScreen() != nil, let temp = root.makeExportFile(), let data = try? Data(contentsOf: temp),
                  let made = model.store?.records, let calendar = model.store?.calendar,
                  let blank = try? Store(folder: tempFolder(), calendar: calendar).export() else { return check(false, "내보내기 실패") }
            let copy = file(data)
            root.exported()
            try? model.write { try $0.importBackup(blank, backupOnly: true) }
            await wait(0.5)
            check(tallies == [0, 0, 0] && model.store?.perDay == 1, "안 비워짐 \(tallies)")
            root.pickedBackup(copy)
            await wait(1)
            guard let page = root.restorePage as? RestorePage else { return check(false, "되살리기 화면 없음") }
            press(page.restore)
            await wait(1.5)
            let now = model.store?.records
            check(now?.reads == made.reads && now?.highlights == made.highlights && now?.lines == made.lines
                  && now?.memos == made.memos && model.store?.perDay == 2, "되살린 것이 다름 \(tallies)")
            await pressUndo()
            check(tallies == [0, 0, 0] && model.store?.perDay == 1, "되돌려도 안 비워짐 \(tallies)")
        case "backup-video":
            root.openSettings()
            await wait(1.5)
            guard let panel = root.panel else { return check(false, "설정이 안 뜸") }
            press(panel.backup)
            await wait(2)
            _ = root.sheet?.accessibilityPerformEscape()
            await wait(2)
        default:    // backup-page: 시안 04-백업
            guard let page = await openBackupScreen() else { return }
            check(page.texts == want && !page.export.isHidden && page.first.isHidden && root.plan.dueDot.isHidden, "백업 화면 \(page.texts)")
        }
    }

    /// 새로 깐 앱(처음 화면)에서 되살리기
    private func restoreScene() async {
        guard let view = root.position else { return check(false, "처음 화면이 안 뜸") }
        let url: URL
        if scene == "restore-copies" {
            // 기록 폴더의 사본(copies)도 같은 길로 되살아난다
            let folder = tempFolder()
            let other = try? Store(folder: folder, clock: { [clock] in clock.now }, calendar: model.store?.calendar ?? .current)
            if let other { try? Self.common(other); try? Self.mine(other) }
            let copies = folder.appendingPathComponent("copies")
            let names = (try? FileManager.default.contentsOfDirectory(atPath: copies.path)) ?? []
            guard let day = names.first(where: { $0.hasPrefix("day-") }) else { return check(false, "사본 없음 \(names)") }
            url = copies.appendingPathComponent(day)
        } else {
            url = backupFile(Self.mine)
        }
        let bytes = recordsBytes
        root.pickedBackup(url)
        await wait(1.2)
        guard let page = root.restorePage as? RestorePage else { return check(false, "되살리기 화면 없음") }
        check(page.tally.texts == ["창세기 11장까지", "메모 8개, 칠한 절 14곳"], "들어올 것 \(page.tally.texts)")
        check(recordsBytes == bytes && model.startedAt == nil && view.accessibilityElementsHidden, "고르기만 했는데 바뀜")
        check(page.cancel.title(for: .normal) == "새로 시작하기", "처음 화면의 단추")
        switch scene {
        case "restore-cancel":
            // "다른 백업 고르기"로 두 번째 파일을 고른 것: 새 화면 하나만 남는다
            root.pickedBackup(backupFile(Self.theirs))
            await wait(1.2)
            guard let again = root.restorePage as? RestorePage, again !== page else { return check(false, "다시 고른 화면 없음") }
            check(again.tally.texts == ["창세기 9장까지", "메모 9개, 칠한 절 12곳"] && count(RestorePage.self, in: root.view) == 1,
                  "다시 고른 것 \(again.tally.texts)")
            press(again.cancel)
            await wait(1.2)
            check(root.position === view && !view.accessibilityElementsHidden && root.sheet?.isOpen != true && tallies == [0, 0, 0], "처음 화면으로 안 돌아옴")
        case "restore-done", "restore-copies", "restore-undo", "restore-stale":
            press(page.restore)
            await wait(1.5)
            check(root.position == nil && root.currentTab == .plan && tallies == [11, 8, 14], "되살림 \(tallies)")
            check(model.lastPlace == ChapterRef(1, 12) && model.startedAt != nil, "자리 \(model.lastPlace.key)")
            check(rootToast != nil && model.store?.canUndoRestore == true, "되돌리기 띠가 없거나 이미 못 되돌림")
            if scene == "restore-undo" {
                await pressUndo()
                check(tallies == [0, 0, 0], "되돌리기 \(tallies)")
            } else if scene == "restore-stale" {
                try? model.write { try $0.setRead(ChapterRef(1, 12), true) }
                await wait(1)
                check(rootToast == nil && model.store?.canUndoRestore == false, "다른 저장 뒤에도 띠가 남음")
            }
        default: break      // restore-page: 시안 04-되살리기
        }
    }

    /// 이 폰과 백업이 다를 때(설정에서)
    /// 시안의 안내 글이 참이 아닌 세 경우(폰에서 지움, 백업에서 지움, 하루 분량만 다름)와 "바뀐 것이 없어요"
    private func guideScene() async {
        phoneRecords()
        let url: URL, expected: String
        do {
            guard let store = model.store else { return check(false, "기록 없음") }
            let mine = try store.export()
            if scene.hasPrefix("differ-later") || scene.hasPrefix("differ-perday") {
                let other = try Store(folder: tempFolder(), clock: { [clock] in clock.now }, calendar: store.calendar)
                try other.importBackup(mine, backupOnly: true)
                if scene.hasPrefix("differ-perday") {
                    try other.setPerDay(3)
                    expected = "하루에 읽을 분량만 달라요.\n이 폰은 1장, 백업은 3장, 합치면 3장이에요."
                } else {
                    try other.setMemo(other.records.memos.first { !$0.value.off }?.key ?? "", deleted: true)
                    expected = "합치면 양쪽 것을 모으고, 나중에 지운 것은 빼요.\n같은 메모를 서로 다르게 고쳤으면 둘 다 남겨요."
                }
                url = file(try other.export())
            } else {
                url = file(mine)
                try model.write { try $0.setMemo($0.records.memos.first { !$0.value.off }?.key ?? "", deleted: true) }
                expected = "이 폰에서 나중에 지운 것은 합쳐도 돌아오지 않아요.\n되찾으려면 백업 것만 남기기를 누르세요."
            }
        } catch { return check(false, "백업 파일을 못 만듦 \(error)") }
        guard await openBackupScreen() != nil else { return }
        root.pickedBackup(url)
        await wait(1.2)
        guard let page = root.restorePage as? DifferPage else { return check(false, "견주는 화면 없음") }
        check(page.guideText == expected, "안내 글 \(page.guideText)")
        guard scene.hasPrefix("differ-nochange") else { return }
        press(page.merge)
        await wait(1.5)
        let toast = rootToast
        check(toast.flatMap { found(UILabel.self, in: $0)?.text } == "바뀐 것이 없어요"
              && toast.flatMap { found(UIButton.self, in: $0) } == nil, "바뀐 것이 없다는 띠")
    }

    private func differScene() async {
        if ["differ-deleted", "differ-later", "differ-perday", "differ-nochange"].contains(where: scene.hasPrefix) {
            return await guideScene()
        }
        phoneRecords()
        let url = backupFile(Self.theirs)
        guard await openBackupScreen() != nil else { return }
        let bytes = recordsBytes
        root.pickedBackup(url)
        await wait(1.2)
        guard let page = root.restorePage as? DifferPage, let sheet = root.sheet else { return check(false, "견주는 화면 없음") }
        check(page.rows.prefix(3).map { $0.accessibilityLabel ?? "" } == [
            "읽은 곳, 이 폰 11장, 백업 9장, 합치면 11장", "메모, 이 폰 8개, 백업 9개, 합치면 10개", "칠한 절, 이 폰 14곳, 백업 12곳, 합치면 16곳",
        ] || Theme.scale > 1, "견주는 줄 \(page.rows.map { $0.accessibilityLabel ?? "" })")
        check(page.keepMine.accessibilityValue == "백업에만 있는 메모 2개, 칠한 절 2곳이 빠져요", "폰 것만 \(page.keepMine.accessibilityValue ?? "")")
        check(page.keepBackup.accessibilityValue == "이 폰에만 있는 읽은 장 2개, 메모 1개, 칠한 절 4곳이 빠져요", "백업 것만 \(page.keepBackup.accessibilityValue ?? "")")
        check(recordsBytes == bytes, "고르기만 했는데 바뀜")
        if scene == "differ-ui" { return }                      // 손짓 시험이 검사한다
        switch scene {
        case "differ-merge", "differ-theirs":
            press(scene == "differ-merge" ? page.merge : page.keepBackup)
            await wait(1.5)
            check(!sheet.isOpen && tallies == (scene == "differ-merge" ? [11, 10, 16] : [9, 9, 12]), "고른 뒤 \(tallies)")
            await pressUndo()
            check(tallies == [11, 8, 14], "되돌리기 \(tallies)")
        case "differ-mine":
            root.pickedBackup(url)                              // 다시 고르기
            await wait(1.2)
            guard let again = root.restorePage as? DifferPage, again !== page else { return check(false, "다시 고른 화면 없음") }
            check(count(DifferPage.self, in: root.view) == 1, "견주는 화면이 겹침")
            press(again.keepMine)
            await wait(1.2)
            check(sheet.isOpen && sheet.current === root.backupPage && recordsBytes == bytes, "이 폰 것만: 바뀌었거나 안 닫힘")
        default: break      // differ-page: 시안 04-서로다를때
        }
    }
}
