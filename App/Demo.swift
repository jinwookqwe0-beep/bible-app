import UIKit

/// 맥 시험 빌드에서 스스로 도는 시연. 화면 좌표를 진짜 누르기와 같은 함수에 넘기고,
/// 통과/실패를 Documents/result-<이름>.txt에 남긴다.
@MainActor
final class Demo {
    private let scene: String
    private let reader: ReaderController
    private var failures: [String] = []
    private var keyboard: CGRect?

    init(scene: String, reader: ReaderController) {
        self.scene = scene
        self.reader = reader
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { [weak self] note in
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            MainActor.assumeIsolated { self?.keyboard = frame }
        }
        center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.keyboard = nil }
        }
    }

    func start() {
        // Task가 self를 붙들어 시연이 끝날 때까지 산다
        Task {
            await wait(Double(Launch.value("-delay") ?? "") ?? 1.5)
            await run()
            finish()
        }
    }

    private func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    private func check(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }

    private func finish() {
        let size = reader.view.bounds.size
        let text = (failures.isEmpty ? "PASS" : "FAIL: " + failures.joined(separator: ", "))
            + "\n화면 \(Int(size.width))x\(Int(size.height))\n"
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
        check(reader.store != nil, "기록 폴더를 못 엶")
        switch scene {
        case "read": break
        case "before": await scrollTo(verse: 7, screenY: 200)      // picked와 겹쳐 볼 고르기 전 화면
        case "picked": await picked()
        case "painted": await painted()
        case "repick": await repick(9)          // 칠한 절을 다시 고른 메뉴(한 줄 없음)
        case "repick-line": await repick(10)    // 한 줄 있음
        case "memo": await memo()
        case "interrupt": await interrupt()
        default: check(false, "모르는 장면 \(scene)")
        }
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
            try reader.store?.setLine(Ref(Sample.book, Sample.chapter, 10), "먼저 온 사람보다 멀리서 온 사람")
            try reader.store?.addMemo([Ref(Sample.book, Sample.chapter, 9), Ref(Sample.book, Sample.chapter, 10)], "시연 메모")
        } catch { check(false, "저장 실패") }
        reader.rebuild()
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
        check(reader.store?.records.memos.count == 1, "메모가 저장되지 않음")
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
        check(reader.store?.records.memos.isEmpty == true, "아무것도 안 쓴 메모가 남음")
        press(reader.tray.closeButton)
        await wait(0.9)
        await openMemo()
        await waitForKeyboard()
        checkKeyboard()
    }
}
