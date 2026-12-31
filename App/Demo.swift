import UIKit

/// 맥 시험 빌드에서 스스로 도는 시연. 화면 좌표를 진짜 누르기와 같은 함수에 넘기고,
/// 통과/실패를 Documents/result-<이름>.txt에 남긴다.
@MainActor
final class Demo {
    private let scene: String
    private let model: AppModel
    private let root: RootController
    private var reader: ReaderController { root.reader }
    private var failures: [String] = []
    private var keyboard: CGRect?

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
        let model = AppModel(records: records, text: textFolder, defaults: defaults, clock: { now }, calendar: seoul)
        if !keep { model.lastPlace = ChapterRef(8, 1) }
        let library = model.library
        model.loadText {
            if scene == "loading" { Thread.sleep(forTimeInterval: 6) }
            if scene.hasPrefix("missing") || scene == "install-good" { return }
            try? FileManager.default.createDirectory(at: library.folder, withIntermediateDirectories: true)
            try? (scene.hasPrefix("invalid") ? Data("{".utf8) : DemoText.data()).write(to: library.file)
        }
        let root = RootController(model: model)
        window.rootViewController = scene == "parts" ? PartsController() : root
        Demo(scene: scene, model: model, root: root).start()
    }

    private init(scene: String, model: AppModel, root: RootController) {
        self.scene = scene
        self.model = model
        self.root = root
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { [weak self] note in
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            MainActor.assumeIsolated { self?.keyboard = frame }
        }
        center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.keyboard = nil }
        }
    }

    private func start() {
        // Task가 self를 붙들어 시연이 끝날 때까지 산다
        Task {
            if scene == "loading" {
                await loading()
            } else {
                await waitForText()
                if !["parts", "tab-plan", "tab-memo", "sheet", "sheet-push"].contains(scene) { root.select(.bible) }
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

    private func finish() {
        let size = root.view.window?.bounds.size ?? UIScreen.main.bounds.size
        let text = (failures.isEmpty ? "PASS" : "FAIL: " + failures.joined(separator: ", "))
            + "\n화면 \(Int(size.width))x\(Int(size.height))\n"
            + String(format: "본문 읽기 %.2f초, 띠 최대 %d, 지금 장 배치 %.1fms\n", model.loadSeconds,
                     reader.isViewLoaded ? reader.page.maxStrips : 0, reader.isViewLoaded ? reader.page.layoutMillis : 0)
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

    // MARK: 장면

    private func run() async {
        check(Theme.fontsLoaded, "마루 부리를 못 읽음")
        check(model.store != nil, "기록 폴더를 못 엶")
        switch scene {
        case "parts", "idle", "read", "tab-plan": break
        case "tab-memo": press(root.bar, label: "메모"); await wait(0.6); check(root.currentTab == .memo, "메모 탭이 안 열림")
        case "bar-hidden":
            reader.fingerScroll(by: 300)
            await wait(0.6)
            check(root.barHidden && reader.head.compact, "읽어 내려가도 막대가 안 숨음")
        case "before": await scrollTo(verse: 7, screenY: 200)      // picked와 겹쳐 볼 고르기 전 화면
        case "picked": await picked()
        case "painted": await painted()
        case "repick": await repick(9)          // 칠한 절을 다시 고른 메뉴(한 줄 없음)
        case "repick-line": await repick(10)    // 한 줄 있음
        case "memo": await memo()
        case "interrupt": await interrupt()
        case "sheet": await searchSheet()
        case "sheet-push": await settingsSheet()
        case "toast": await toastLeaves(); ToastView.show("메모를 지웠어요", in: root.view, stays: true, undo: {})
        case "toast-plain": ToastView.show("복사했어요", in: root.view, stays: true)
        case "missing", "invalid": await noText()
        case "install-bad": await installBad()
        case "missing-bad": await missingBad()
        case "install-good": await installGood()
        case "psalm-top": await open(19, 119)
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
        case "bar-video": await barMoves()
        case "settings": await openSettings()
        case "settings-keep": await settingsKeep()
        case "per-line": await reshape { self.model.versePerLine = true }
        case "wide": await reshape { self.model.lineHeight = 38 }
        case "narrow": await reshape { self.model.lineHeight = 30 }
        default: check(false, "모르는 장면 \(scene)")
        }
    }

    private func press(_ view: UIView, label: String) {
        func find(_ v: UIView) -> UIControl? {
            if let c = v as? UIControl, c.accessibilityLabel == label { return c }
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

    private func turns() async {
        await swipe(-120)
        at(8, 1, "짧게 밀었는데 넘어감")
        await swipe(-260, velocity: -600)
        at(8, 2, "다음 장으로 안 감")
        check(reader.scroll.contentOffset.y == 0 && !root.barHidden, "새 장이 맨 위·막대 있음이 아님")
        await swipe(260, velocity: 600)
        at(8, 1, "앞 장으로 안 감")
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
        await chooseDark()
        await open(19, 119)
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

    private func painted() async {
        await scrollTo(verse: 9, screenY: 260)
        await press(verse: 9)
        await press(verse: 10)
        press(reader.tray.paintButton)
        await wait(0.9)
        check(reader.page.highlighted == [9, 10], "칠이 안 남음")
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
        // 9·10절은 세 줄이 넘는다. 카드 = 세 줄 + 위아래 14
        let card = reader.memo.card.bounds.height
        check(abs(card - (28 + 87 * Theme.scale)) < 10, "성경 글 카드가 세 줄이 아님(높이 \(Int(card)))")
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
