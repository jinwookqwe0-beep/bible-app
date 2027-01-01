import Foundation

var passed = 0, failed = 0
func check(_ ok: Bool, _ name: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("실패 (\(line)행): \(name)") }
}
@discardableResult
func must<T>(_ body: () throws -> T) -> T {
    do { return try body() } catch { print("예상 못 한 오류: \(error)"); exit(2) }
}
func throwsError(_ body: () throws -> Void) -> Bool { do { try body(); return false } catch { return true } }

let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent("bible-test-\(UUID().uuidString)")
must { try fm.createDirectory(at: root, withIntermediateDirectories: true) }
func dir(_ n: String) -> URL { root.appendingPathComponent(n) }

// MARK: 가짜 본문

typealias Edit = (_ b: Int, _ c: Int, _ verses: inout [[String: Any]]) -> Void
func fakeBible(verses count: Int = 20, long: Bool = false, edit: Edit = { _, _, _ in }) -> Data {
    let books: [[String: Any]] = Canon.books.map { b in
        let chapters: [[String: Any]] = (1...b.chapters).map { c in
            var vs: [[String: Any]] = (1...count).map { v in
                ["절": v, "글": "가짜 글 \(b.number)-\(c)-\(v)" + (long ? " 길이를 늘린 다른 판의 문장이 여기에 이어진다" : "")]
            }
            edit(b.number, c, &vs)
            return ["장": c, "절": vs]
        }
        return ["번호": b.number, "이름": b.name, "장": chapters]
    }
    return must { try JSONSerialization.data(withJSONObject: ["이름": "가짜", "저작자표시": "시험용", "책": books]) }
}

let special = fakeBible { b, c, v in
    guard b == 1, c == 1 else { return }
    v[1]["글"] = "(없음)"; v[2]["글"] = "[없음]"; v[3]["글"] = "상동"; v[4]["글"] = "4절과 상동"
    v[5]["글"] = "[1절과 같음]"; v[6]["글"] = "(앞절과 동일)"; v[7]["글"] = "8절과 같음"
    v[8]["글"] = "가짜 문장인데 끝이 동일하시니라"; v[9]["글"] = "(괄호로 싸인 진짜 절 없음을 보고)"
    v[10]["글"] = "이것은 없음 이라는 낱말".decomposedStringWithCanonicalMapping
    v.remove(at: 14)
}
let text = must { try Scripture(data: special) }

// MARK: 본문
do {
    check(Canon.books.count == 66 && Canon.chapters.count == 1189, "66권 1,189장")
    let ch = text.chapter(ChapterRef(1, 1))!
    func kind(_ n: Int) -> VerseKind { text.verse(Ref(1, 1, n))!.kind }
    check(kind(2) == .none && kind(3) == .none, "없음")
    check(kind(4) == .grouped(with: nil), "없음 절을 뿌리로 가리키는 상동")   // 3절이 없음
    check(kind(5) == .grouped(with: nil), "4절과 상동 → 4절의 뿌리를 따라감")
    check(kind(6) == .grouped(with: 1) && kind(7) == .grouped(with: 1), "묶임은 뿌리까지")
    check(kind(8) == .grouped(with: nil), "뒤 절을 가리키는 표시")
    check(kind(9) == .normal && kind(10) == .normal, "진짜 절은 보통")
    check(ch.verses.count == 19 && text.missing == [Ref(1, 1, 15)], "건너뛴 번호는 보고만")
    check(text.noneCount == 2 && text.groupedCount == 5 && text.verseCount == 1189 * 20 - 1, "절 수 보고")
}

func bad(_ name: String, _ data: Data) { check(throwsError { _ = try Scripture(data: data) }, "검사 탈락: \(name)") }
func broke(_ t: String) -> Data { fakeBible(verses: 2) { b, c, v in if b == 5 && c == 3 { v[0]["글"] = t } } }
bad("빈 절", broke("  "))
bad("U+FFFD", broke("깨\u{FFFD}짐"))
bad("제어 문자", broke("깨\u{0007}짐"))
bad("번호 중복", fakeBible(verses: 3) { b, _, v in if b == 2 { v[1]["절"] = 1 } })
bad("빈 장", fakeBible(verses: 2) { b, c, v in if b == 2 && c == 2 { v = [] } })
bad("잘린 파일", special.prefix(special.count / 2))
bad("0바이트", Data())
do {
    var json = must { try JSONSerialization.jsonObject(with: fakeBible(verses: 1)) } as! [String: Any]
    var books = json["책"] as! [[String: Any]]
    books.removeLast(); json["책"] = books
    bad("65권", must { try JSONSerialization.data(withJSONObject: json) })
    json = must { try JSONSerialization.jsonObject(with: fakeBible(verses: 1)) } as! [String: Any]
    books = json["책"] as! [[String: Any]]
    books[18]["장"] = Array((books[18]["장"] as! [Any]).dropLast()); json["책"] = books
    bad("장 수 모자람", must { try JSONSerialization.data(withJSONObject: json) })
}

do {
    let lib = TextLibrary(folder: dir("lib")), good = dir("good.json"), junk = dir("junk.json")
    must { try special.write(to: good); try Data("{".utf8).write(to: junk) }
    must { try lib.install(from: good) }
    check(throwsError { try lib.install(from: junk) }, "나쁜 본문 거절")
    check(must { try Data(contentsOf: lib.file) } == special, "쓰던 본문 그대로")
    must { try fakeBible(verses: 3, long: true).write(to: good); try lib.install(from: good) }
    check(must { try lib.current() }.verseCount == 1189 * 3, "바꿔 끼우기")
}

// MARK: 찾기
do {
    func s(_ q: String) -> SearchResult { text.search(q) }
    check(s("룻").books == [8] && s("룻기").books.first == 8, "권 이름")
    check(s("ㄹㄱ").books.first == 8 && s("ㄺ").books == s("ㄹㄱ").books, "첫소리와 붙은 자음")
    check(s("ㄹㄱ").verses.isEmpty, "첫소리는 권만")
    check(s("룻 1:16").place == .verse(Ref(8, 1, 16)), "룻 1:16")
    check(s("룻1장16절").place == .verse(Ref(8, 1, 16)), "장 절")
    check(s("룻기 1 16").place == .verse(Ref(8, 1, 16)), "빈칸")
    check(s("ㄹㄱ 2").place == .chapter(ChapterRef(8, 2)), "첫소리 자리")
    check(s("시 23편").place == .chapter(ChapterRef(19, 23)), "시 23편")
    check(s("요한1서 2:3").place == .verse(Ref(62, 2, 3)) && s("요한일서 2:3").place == s("요한1서 2:3").place, "요한1서=요한일서")
    check(s("요일 1").place == .chapter(ChapterRef(62, 1)) && s("요 3:16").place == .verse(Ref(43, 3, 16)), "약자")
    check(s("요한 1").place == .chapter(ChapterRef(43, 1)), "요한 1")
    check(s("요한일서").books == [62] && s("요한1서").books == [62], "권 이름 둘 다")
    check(s("마태 5").place == .chapter(ChapterRef(40, 5)), "마태")
    check(s("유 5").place == .verse(Ref(65, 1, 5)) && s("유 1").place == .chapter(ChapterRef(65, 1)), "한 장 권")
    for q in ["룻 0", "룻 5", "룻 1:99", "룻 1:0", "룻 99999999999999999999", "룻 1:99999999999999999999"] {
        check(s(q).place == .outOfRange(book: 8), "범위 밖: \(q)")
    }
    let none = s("없음").verses
    check(none.contains(Ref(1, 1, 11)) && none.contains(Ref(1, 1, 10)), "낱말 없음은 진짜 절에서 (NFD 본문 포함)")
    check(!none.contains(Ref(1, 1, 2)) && !none.contains(Ref(1, 1, 3)), "(없음) 표시는 안 나옴")
    check(!s("상동").verses.contains(Ref(1, 1, 4)), "묶임 표시는 안 나옴")
    check(s("낱말".decomposedStringWithCanonicalMapping).verses == [Ref(1, 1, 11)], "NFD 입력")
    check(s("   ").verses.isEmpty && s("").books.isEmpty, "빈 입력")
}

// MARK: 기록
var time = Date(timeIntervalSince1970: 1_800_000_000)
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
func open(_ n: String) -> Store { must { try Store(folder: dir(n), clock: { time }, calendar: cal) } }
func tick(_ s: Double = 1) { time += s }
func set(hour: Int, day: Int) { time = cal.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))! }

do {
    set(hour: 12, day: 1)
    let a = open("a")
    check(a.status == .firstRun, "처음 실행")
    let v = [Ref(8, 1, 16), Ref(8, 1, 18)]
    must { try a.paint(v); try a.setLine(v[0], "한 줄") }
    let memo = must { try a.addMemo([v[1], v[0], Ref(19, 23, 1)], "떨어진 절 메모") }!
    check(must { try a.addMemo(v, "  \n") } == nil, "빈 메모는 안 남김")
    check(a.highlighted == v && a.line(v[0]) == "한 줄", "칠과 한 줄")
    must { try a.erase([v[0]]) }
    check(a.highlighted == [v[1]] && a.line(v[0]) == nil, "칠 지우면 한 줄도")
    must { try a.unerase([v[0]]) }
    check(a.highlighted == v && a.line(v[0]) == "한 줄", "되돌리기")
    must { try a.erase([v[0]]); try a.paint([v[0]]) }
    check(a.line(v[0]) == nil, "새로 칠하면 옛 한 줄은 안 살아남")
    must { try a.setLine(v[0], "둘째") }

    // 시계가 뒤로 가도 새 시각은 이전보다 뒤
    let before = a.records.memos[memo]!.at
    time -= 100_000
    must { try a.setMemo(memo, deleted: true) }
    check(a.records.memos[memo]!.at == before + 1, "시각은 항상 뒤")
    time += 100_000
    must { try a.setMemo(memo, deleted: false) }
    check(a.records.memos[memo]!.off == false, "지운 메모 되돌리기")

    // 본문을 바꿔도 같은 절에 붙어 있고, 새 본문에 없는 절의 기록도 남는다
    must { try a.paint([Ref(8, 1, 999)]) }
    let other = must { try Scripture(data: fakeBible(long: true)) }
    for r in v {
        check(other.verse(r)!.number == r.verse && other.verse(r)!.text.contains("8-1-\(r.verse) "), "본문 바꿔도 같은 절")
    }
    check(open("a").records == a.records && other.verse(Ref(8, 1, 999)) == nil, "없는 절 기록 보존")

    // 내보내고 빈 곳에 가져오면 똑같다
    must { try a.setRead(ChapterRef(1, 1), true); try a.setPerDay(3) }
    let backup = must { try a.export() }
    let b = open("b")
    must { try b.importBackup(backup) }
    check(b.records == a.records, "내보내기 → 빈 곳")
    must { try b.importBackup(backup) }
    check(b.records == a.records, "두 번 가져와도 그대로")
    check((must { try fm.contentsOfDirectory(atPath: dir("b/copies").path) }).contains { $0.hasPrefix("import-") }, "가져오기 전 사본")

    // 지운 것은 옛 백업으로 되살아나지 않는다
    tick()
    must { try a.setMemo(memo, deleted: true); try a.erase(v); try a.setRead(ChapterRef(1, 1), false) }
    let kept = a.records
    must { try a.importBackup(backup) }
    check(a.records == kept, "옛 백업으로 안 되살아남")

    // 두 기록 합치기
    let c = open("c"), d = open("d")
    must { try c.importBackup(backup); try d.importBackup(backup) }
    tick()
    must { try c.paint([Ref(1, 2, 3)]); try c.editMemo(memo, text: "C가 고침") }
    let onlyC = must { try c.addMemo([Ref(2, 1, 1)], "C 메모") }!
    tick()
    let onlyD = must { try d.addMemo([Ref(3, 1, 1)], "D 메모") }!
    must { try d.editMemo(memo, text: "D가 늦게 고침"); try d.setRead(ChapterRef(1, 2), true) }
    let x = c.records.merged(with: d.records), y = d.records.merged(with: c.records)
    check(x == y, "A+B = B+A")
    check(x.merged(with: c.records) == x && x.merged(with: x) == x, "다시 합쳐도 그대로")
    check(x.memos[onlyC] != nil && x.memos[onlyD] != nil && x.highlights["1.2.3"] != nil && x.reads["1.2"] != nil, "잃는 것 없음")
    check(Set([x.memos[memo]!.text] + x.memos.filter { $0.key.hasPrefix("\(memo)~") }.values.map(\.text)) == ["C가 고침", "D가 늦게 고침"], "갈라진 메모는 둘 다")

    // 시각이 같고 내용이 다를 때도 순서가 정해짐
    var p = Records(), q = Records()
    p.lines["1.1.1"] = Line(at: 5, off: false, text: "가"); q.lines["1.1.1"] = Line(at: 5, off: false, text: "나")
    p.highlights["1.1.1"] = Flag(at: 5, off: false); q.highlights["1.1.1"] = Flag(at: 5, off: true)
    check(p.merged(with: q) == q.merged(with: p) && p.merged(with: q).highlights["1.1.1"]!.off, "동시각")

    // 가져오기 거절
    let was = d.records
    for (name, data) in [("0바이트", Data()), ("잘림", backup.prefix(backup.count / 2)),
                         ("새 판", Data(#"{"version":2,"items":[]}"#.utf8)),
                         ("큰 시각", Data(#"{"version":1,"savedAt":0,"records":{"highlights":{"1.1.1":{"at":9223372036854775807,"off":false}},"lines":{},"memos":{},"reads":{}}}"#.utf8))] {
        check(throwsError { try d.importBackup(data) }, "가져오기 거절: \(name)")
    }
    check(d.records == was && open("d").records == was, "거절 뒤 그대로")
}

// MARK: 안전
func mainFile(_ n: String) -> URL { dir(n).appendingPathComponent("records.json") }
func list(_ n: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: dir(n).path)) ?? []).sorted() }
func seeded(_ n: String) -> Records {
    let s = open(n)
    must { try s.paint([Ref(1, 1, 1)]) }
    return s.records
}
do {
    set(hour: 12, day: 1)
    let want = seeded("s1")
    check(list("s1/copies") == ["day-2027-03-01.json"], "첫 저장 뒤 사본")

    must { try fm.removeItem(at: mainFile("s1")) }
    var s = open("s1")
    check(s.status == .restoredMissing && s.records == want, "본 파일 없음 → 사본")

    for (name, data) in [("잘림", must { try s.export() }.prefix(40)), ("0바이트", Data())] {
        must { try data.write(to: mainFile("s1")) }
        s = open("s1")
        if case .restoredBroken(let url) = s.status {
            check(s.records == want && must { try Data(contentsOf: url) } == data, "\(name): 살리고 따로 남김")
        } else { check(false, "\(name): \(s.status)") }
    }
    check(list("s1/broken").count == 2, "깨진 파일 둘")

    // 새 판: 열지 않고 그대로
    let newer = Data(#"{"version":2,"savedAt":9999999999999,"x":1}"#.utf8)
    must { try newer.write(to: mainFile("s1")) }
    check(throwsError { _ = try Store(folder: dir("s1"), clock: { time }, calendar: cal) }, "새 판 거절")
    check(must { try Data(contentsOf: mainFile("s1")) } == newer, "새 판 그대로")
    // 본 파일이 없고 가장 새 사본이 새 판
    must { try fm.removeItem(at: mainFile("s1")); try newer.write(to: dir("s1/copies/day-2027-03-02.json")) }
    check(throwsError { _ = try Store(folder: dir("s1"), clock: { time }, calendar: cal) } && !fm.fileExists(atPath: mainFile("s1").path),
          "새 판 사본이면 옛 사본으로 안 내려감")

    // 읽기 오류: 읽을 수 없는 본 파일(폴더로 흉내)
    _ = seeded("s2")
    must { try fm.removeItem(at: mainFile("s2")); try fm.createDirectory(at: mainFile("s2"), withIntermediateDirectories: false) }
    let copy = must { try Data(contentsOf: dir("s2/copies/day-2027-03-01.json")) }
    do { _ = try Store(folder: dir("s2"), clock: { time }, calendar: cal); check(false, "읽기 오류") }
    catch StoreError.readFailed { check(true, "읽기 오류") } catch { check(false, "읽기 오류 종류: \(error)") }
    check(must { try Data(contentsOf: dir("s2/copies/day-2027-03-01.json")) } == copy, "읽기 오류 뒤 사본 그대로")

    // 사본 목록을 못 읽으면 처음 실행으로 보지 않는다
    must { try fm.createDirectory(at: dir("s3"), withIntermediateDirectories: true); try Data().write(to: dir("s3/copies")) }
    check(throwsError { _ = try Store(folder: dir("s3"), clock: { time }, calendar: cal) } && list("s3") == ["copies"], "사본 폴더 오류")

    // 깨졌고 사본도 없음
    must { try fm.createDirectory(at: dir("s4"), withIntermediateDirectories: true); try Data("??".utf8).write(to: mainFile("s4")) }
    if case .lost(let url?) = open("s4").status { check(must { try Data(contentsOf: url) } == Data("??".utf8), "살릴 것 없어도 남김") }
    else { check(false, "lost") }

    // 날마다 사본 정리, 최근 것이 다 깨져도 좋은 사본이 남음
    set(hour: 12, day: 1)
    let s5 = open("s5")
    for day in 1...20 { set(hour: 12, day: day); must { try s5.paint([Ref(1, 1, day)]) } }
    check(list("s5/copies").count == Store.keepDays && list("s5/copies").first == "day-2027-03-07.json", "14개만")
    for n in list("s5/copies").dropFirst() { must { try Data("x".utf8).write(to: dir("s5/copies/\(n)")) } }
    must { try Data("x".utf8).write(to: mainFile("s5")) }
    check(open("s5").highlighted.count == 7, "남은 좋은 사본으로 살림")
    // 시계가 뒤로 가도 방금 쓴 사본은 안 지움
    set(hour: 12, day: 1)
    let s6 = open("s5")
    must { try s6.paint([Ref(1, 2, 1)]) }
    check(list("s5/copies").contains("day-2027-03-01.json"), "방금 쓴 사본")

    // 저장 실패 뒤에는 메모리도 그대로
    let s7 = open("s7")
    must { try s7.paint([Ref(1, 1, 1)]); try fm.removeItem(at: mainFile("s7"))
           try fm.createDirectory(at: mainFile("s7").appendingPathComponent("x"), withIntermediateDirectories: true) }
    let was = s7.records
    check(throwsError { try s7.paint([Ref(1, 1, 2)]) } && s7.records == was, "저장 실패")
}

// MARK: 통독
do {
    set(hour: 12, day: 1)
    let s = open("p")
    func c(_ b: Int, _ n: Int) -> ChapterRef { ChapterRef(b, n) }
    func read(_ x: ChapterRef) { tick(); must { try s.setRead(x, true) } }
    check(s.today().chapters == [c(1, 1)] && !s.today().doneToday, "창 1장부터 하루 1장")
    read(c(1, 1))
    check(s.today().doneToday && s.today().chapters == [c(1, 1)] && s.today().next == c(1, 2), "끝낸 뒤 다음 몫이 안 옴")
    set(hour: 0, day: 2)
    check(s.today().doneToday, "자정이 지나도 전날")
    set(hour: 3, day: 2)
    check(s.today().doneToday, "새벽 3시는 전날")
    set(hour: 4, day: 2)
    check(s.today().unread == [c(1, 2)], "4시에 바뀜")
    set(hour: 12, day: 9)
    check(s.today().unread == [c(1, 2)], "쉬어도 밀린 것 없음")
    read(c(1, 2))
    check(s.records.reads["1.2"]!.at == s.now, "실제 때를 남김")
    must { try s.setRead(c(1, 2), false) }
    check(s.today().unread == [c(1, 2)] && !s.isRead(c(1, 2)) && s.records.reads["1.2"]!.off, "되돌리기(때와 함께 남김)")
    read(c(1, 2))
    must { try s.setPerDay(3) }
    check(s.today().chapters == [c(1, 2), c(1, 3), c(1, 4)] && s.today().unread.count == 2, "읽은 뒤 늘리기")
    read(c(1, 3))
    must { try s.setPerDay(1) }
    check(s.today().doneToday && s.today().chapters == [c(1, 2), c(1, 3)], "읽은 뒤 줄이기")
    must { try s.setPerDay(99) }
    check(s.perDay == 10, "분량 상한")
    must { try s.setPerDay(0) }
    check(s.perDay == 1, "분량 하한")

    set(hour: 12, day: 10)
    read(c(19, 23))                                 // 건너뛰어 읽기
    check(s.isRead(c(19, 23)) && s.today().unread == [c(1, 4)], "오늘은 앞에서부터 안 읽은 첫 장")

    set(hour: 12, day: 11)
    let undoThrough = must { try s.readThrough(c(2, 14)) }
    check((1...14).allSatisfy { s.isRead(c(2, $0)) } && !s.isRead(c(2, 15)) && !s.isRead(c(1, 4)), "14장까지(그 권)")
    must { try s.undo(undoThrough) }
    check(s.readCount == 4 && s.today().unread == [c(1, 4)], "14장까지 되돌리기")

    read(c(1, 4))
    let beforeFix = s.today()
    let undoFix = must { try s.correctPosition(through: c(1, 50)) }
    check(s.readCount == 50 && !s.isRead(c(19, 23)) && s.today().unread == [c(2, 1)], "읽은 곳 고치기: 권 경계, 오늘 몫 다시")
    must { try s.undo(undoFix) }
    check(s.readCount == 5 && s.isRead(c(19, 23)) && s.today() == beforeFix, "고치기 되돌리기")
    must { try s.correctPosition(through: nil) }
    check(s.readCount == 0 && s.today().unread == [c(1, 1)], "모두 안 읽음")

    set(hour: 12, day: 12)
    must { try s.setPerDay(2); try s.correctPosition(through: c(66, 20)) }
    check(s.today().chapters == [c(66, 21), c(66, 22)] && s.today().next == nil, "마지막 장")
    read(c(66, 21)); read(c(66, 22))
    check(s.today().allRead && s.readCount == 1189, "모두 읽음")
    set(hour: 12, day: 13)
    check(s.today().allRead && s.today().chapters.isEmpty, "다 읽은 뒤")
}

// MARK: 2차 저장 규칙 (합치기, 되살리기)
do {
    set(hour: 12, day: 1)
    let base = open("m0")
    let one = must { try base.addMemo([Ref(1, 1, 1)], "처음") }!
    let two = must { try base.addMemo([Ref(1, 1, 2)], "둘") }!
    must { try base.paint([Ref(1, 1, 1)]); try base.setRead(ChapterRef(1, 1), true) }
    let old = must { try base.export() }
    let a = open("ma"), b = open("mb")
    must { try a.importBackup(old); try b.importBackup(old) }

    // 한쪽만 고침 → 사본 없음
    tick(); must { try a.editMemo(one, text: "A가 고침"); try a.editMemo(one, text: "A가 또 고침") }
    check(a.records.memos[one]!.history.count == 1, "안 내보낸 판은 계보에 안 쌓음")
    var m = a.records.merged(with: b.records)
    check(m.memos.count == 2 && m.memos[one]!.text == "A가 또 고침" && m == b.records.merged(with: a.records), "한쪽만 고침")
    // 되돌려 쓴 글(A→B→A)도 뒤 판
    tick(); _ = must { try a.export() }
    must { try a.editMemo(one, text: "처음") }
    m = a.records.merged(with: b.records)
    check(m.memos.count == 2 && m == b.records.merged(with: a.records), "원래 글로 되돌려도 사본 없음")
    must { try a.editMemo(one, text: "A의 글") }

    // 양쪽에서 따로 고침 → 둘 다
    tick(); must { try b.editMemo(one, text: "B의 글") }
    m = a.records.merged(with: b.records)
    check(m == b.records.merged(with: a.records), "갈라진 A+B = B+A")
    check(Set(m.memos.values.map(\.text)) == ["A의 글", "B의 글", "둘"] && m.memos.count == 3, "둘 다 남김")
    check(m.merged(with: a.records) == m && m.merged(with: b.records) == m && m.merged(with: m) == m, "다시 합쳐도 그대로")
    let fromA = must { try a.export() }, fromB = must { try b.export() }
    let p = must { try b.preview(fromA) }
    check(p.mine.memos == 2 && p.backup.memos == 2 && p.merged.memos == 3, "미리 보는 수")
    check(p.droppedKeepingMine.memos == 1 && p.droppedKeepingBackup.memos == 1, "한쪽만 남길 때 빠지는 수")
    must { try b.importBackup(fromA) }
    let once = b.records
    must { try b.importBackup(fromA) }
    check(b.records == once, "두 번 가져와도 그대로(갈라진 것)")
    must { try a.importBackup(fromB) }
    check(a.records == b.records, "서로 가져오면 같음")

    // 지움과 고침: 나중에 지웠으면 빠지고, 지운 뒤 고친 것은 남는다
    let c = open("mc"), d = open("md")
    must { try c.importBackup(old); try d.importBackup(old) }
    tick(); must { try c.editMemo(two, text: "고친 뒤") }
    tick(); must { try d.setMemo(two, deleted: true); try d.erase([Ref(1, 1, 1)]); try d.setRead(ChapterRef(1, 1), false) }
    m = c.records.merged(with: d.records)
    check(m.memos[two]!.off && m.memos[two]!.text == "고친 뒤" && m == d.records.merged(with: c.records), "나중에 지움")
    check(m.highlights["1.1.1"]!.off && m.reads["1.1"]!.off, "나중에 지운 칠·안 읽음")
    check(d.records.merged(with: base.records).counts == d.records.counts, "옛 백업으로 안 되살아남")
    tick(); must { try c.editMemo(two, text: "지운 뒤에 고침") }
    check(!c.records.merged(with: d.records).memos[two]!.off, "지운 뒤 고친 것은 남음")

    // 되살리기 되돌리기 (앱을 다시 켜도), 백업만 남기기
    var e = open("me")
    must { try e.setRead(ChapterRef(5, 5), true); try e.addMemo([Ref(5, 5, 5)], "폰에만") }
    let phone = e.records
    must { try e.importBackup(old, backupOnly: true) }
    check(e.records == base.records, "백업 쪽만")
    e = open("me")
    check(e.canUndoRestore, "되돌릴 수 있음")
    must { try e.undoRestore() }
    check(e.records == phone && !e.canUndoRestore && open("me").records == phone, "되살리기 되돌리기")
    must { try e.importBackup(old) }
    check(e.records.counts == Records.Counts(chapters: 2, memos: 3, highlights: 1), "합치기")
    must { try e.undoRestore() }
    check(e.records == phone, "합치기 되돌리기")

    // 마지막 내보낸 때와 수
    check(e.lastExport == nil, "내보낸 적 없음")
    tick(); must { try e.export(to: dir("out.json")) }
    check(e.lastExport == Store.ExportInfo(at: e.now, counts: phone.counts), "마지막 내보내기")
}

// MARK: 검토에서 나온 것
do {
    check(text.search("ㅇㅎㅇㅅ").books.contains(62) && text.search("요한일").books == [62], "요한일서 첫소리와 치는 중")
    check(text.search("ㅇㅎ").books == [6, 43, 62, 63, 64, 66], "첫 글자부터 맞는 권이 있으면 그것만")
    check(text.search("ㅈㅅ").books == [46, 52, 54, 60], "첫 글자부터 맞는 권이 없으면 가운데")
    check(text.search("ㅇㅎㅇㅅ 2").place == .chapter(ChapterRef(62, 2)) || text.search("ㅇㅎㅇㅅ 2").place == .chapter(ChapterRef(63, 1)), "요한일서 첫소리 자리")

    // 되살리기 뒤에 쓴 기록은 되돌리기가 지우지 않는다
    set(hour: 12, day: 1)
    let src = open("u0"); must { try src.paint([Ref(1, 1, 1)]) }
    let backup = must { try src.export() }
    let u = open("u1")
    must { try u.importBackup(backup) }
    must { try u.importBackup(backup) }
    check(u.canUndoRestore, "되살린 직후(같은 것을 또 가져와도)")
    must { try u.addMemo([Ref(1, 1, 2)], "되살린 뒤") }
    check(!u.canUndoRestore, "다른 것을 쓰면 되돌리기 끝")
    must { try u.undoRestore() }
    check(u.records.memos.count == 1 && u.highlighted.count == 1, "뒤에 쓴 것 그대로")

    // 한 줄만 켜진 상태가 안 생긴다
    let a = open("l1"), b = open("l2"), r = Ref(2, 2, 2)
    must { try a.setLine(r, "처음") }
    let first = must { try a.export() }
    must { try b.importBackup(first) }
    tick(); must { try a.erase([r]) }
    tick(); must { try b.setLine(r, "B가 고침") }
    var m = a.records.merged(with: b.records)
    check(m == b.records.merged(with: a.records) && m.highlights[r.key]!.off == false && m.lines[r.key]!.text == "B가 고침", "나중에 고친 한 줄은 칠과 함께")
    check(m.merged(with: a.records) == m && m.merged(with: b.records) == m, "두 번 합치기")
    let c = open("l3"), d = open("l4"), q = Ref(3, 3, 3)
    must { try c.paint([q]); try d.importBackup(c.export()) }
    tick(); must { try d.setLine(q, "D만 아는 한 줄") }
    tick(); must { try c.erase([q]) }
    m = c.records.merged(with: d.records)
    check(m == d.records.merged(with: c.records) && m.highlights[q.key]!.off && m.lines[q.key]!.off, "모르는 한 줄도 칠과 함께 꺼짐")
    check(m.merged(with: d.records) == m, "두 번 합치기 2")

    // 1일에 쓰고 2일에 고친 뒤 1일 사본을 가져와도 메모 하나
    set(hour: 12, day: 1)
    let e = open("day")
    let id = must { try e.addMemo([r], "가") }!
    must { try e.editMemo(id, text: "가나") }
    set(hour: 12, day: 2)
    must { try e.editMemo(id, text: "가나다"); try e.editMemo(id, text: "가나다라") }
    must { try e.importBackup(Data(contentsOf: dir("day/copies/day-2027-03-01.json"))) }
    check(e.records.memos.count == 1 && e.records.memos[id]!.text == "가나다라", "지난 날 사본")

    // 양쪽에서 똑같이 고치면 중간 저장이 달라도 하나
    let f = open("same1"), g = open("same2")
    let sid = must { try f.addMemo([r], "원글") }!
    let exported = must { try f.export() }
    must { try g.importBackup(exported); try f.editMemo(sid, text: "결과"); _ = try f.export()
           try g.editMemo(sid, text: "중간"); _ = try g.export(); try g.editMemo(sid, text: "결과") }
    m = f.records.merged(with: g.records)
    check(m.memos.count == 1 && m == g.records.merged(with: f.records) && m.merged(with: g.records) == m, "같은 글은 하나")
}

// MARK: 읽는 화면의 순수 계산
do {
    // 글자 하나 10, 빈칸 5, 번호 글자 6
    let width: (String, PieceKind) -> Double = { s, k in k == .number ? Double(s.count) * 6 : s == " " ? 5 : Double(s.count) * 10 }
    let m = ReadMetrics()
    let verses = [(number: 1, text: "가나 다라"), (number: 2, text: "마바 사아자"), (number: 3, text: "차")]
    let f = Flow(verses: verses, width: 90, metrics: m, measure: width)
    check(f.numbers.map(\.line) == [0, 1, 2] && f.lineCount == 3, "줄 나눔")
    check(f.words.map(\.x) == [9.5, 34.5, 9.5, 34.5, 9.5], "번호 뒤 3.5")
    check(f.words.allSatisfy { $0.x + width($0.text, .body) <= 90 }, "폭 안")
    check(f.spans[1] == [Flow.Span(line: 0, x0: 0, x1: 54.5)], "절 조각")
    check(Flow(verses: verses, width: 90, metrics: m, measure: width).words == f.words, "같은 입력 같은 배치")

    let wide = Flow(verses: verses, width: 400, metrics: m, measure: width)
    check(wide.lineCount == 1 && wide.numbers[1].x == 54.5 + 5 + 8, "절 사이 8")
    check(wide.joined(1, in: [1, 2])[0].x1 == wide.spans[2]![0].x0, "이어진 칠은 사이를 메움")
    check(wide.joined(1, in: [1, 3]) == wide.spans[1]!, "떨어진 절은 안 메움")

    let marked = Flow(verses: verses, width: 400, metrics: m, marks: [1: [.memo, .line], 2: []], measure: width)
    check(marked.tails[1]!.marks == [.line, .memo] && marked.tails.count == 1, "말풍선이 먼저")
    check(marked.numbers[1].x == wide.numbers[1].x + m.tailWidth(2), "표시는 줄 자리를 차지")
    check(marked.joined(1, in: [1, 2]) == marked.spans[1]!, "표시가 있으면 안 메움")
    let t = marked.tails[1]!
    check(marked.hit(x: t.x + 9, y: -6, metrics: m) == .mark(1, .line) && marked.hit(x: t.x + 39, y: -6, metrics: m) == .mark(1, .memo), "표시 누르기")

    check(f.hit(x: 20, y: -5, metrics: m) == .verse(1) && f.hit(x: 20, y: 29, metrics: m) == .verse(2), "절 누르기")
    check(f.hit(x: 20, y: 10.1, metrics: m) == .verse(1) && f.hit(x: 20, y: 10.3, metrics: m) == .verse(2), "줄 사이에 틈 없음")
    check(f.hit(x: 99, y: -5, metrics: m) == nil && f.hit(x: 20, y: 500, metrics: m) == nil, "빈 곳")

    let long = Flow(verses: [(number: 1, text: "가나다라마바사아자차카타파하")], width: 60, metrics: m, measure: width)
    check(long.words.count > 1 && long.words.map(\.text).joined() == "가나다라마바사아자차카타파하", "긴 낱말은 글자 단위")
    check(long.words.allSatisfy { $0.x + width($0.text, .body) <= 60 }, "긴 낱말 폭 안")

    var sel = VerseSelection()
    for n in [5, 2, 4, 7] { sel.toggle(n) }
    check(sel.label(chapter: 1) == "1:2, 4–5, 7", "고른 절 이름")
    sel.toggle(4); check(sel.sorted == [2, 5, 7], "다시 누르면 빠짐")

    var r = Records()
    r.lines["8.1.3"] = Line(at: 1, off: false, text: "줄"); r.lines["8.1.4"] = Line(at: 1, off: true, text: "지움")
    r.memos["m"] = Memo(at: 1, off: false, created: 1, text: "메", verses: [Ref(8, 1, 1), Ref(8, 1, 3)], rev: "r", history: [])
    check(verseMarks(book: 8, chapter: 1, records: r) == [3: [.line, .memo]], "메모는 마지막 절, 지운 것은 없음")
}

// MARK: 장 넘기기, 장 끝, 막대 숨기기, 절마다 새 줄, 읽던 절
do {
    let w = 402.0
    func go(_ offset: Double, _ v: Double, prev: Bool = true, next: Bool = true) -> Int {
        Turn.settle(offset: offset, velocity: v, width: w, hasPrevious: prev, hasNext: next)
    }
    check(go(-200, 0) == 0 && go(-202, 0) == 1 && go(200, 0) == 0 && go(202, 0) == -1, "절반 바로 앞뒤")
    check(go(-201, 0) == 0, "딱 절반은 제자리")
    check(go(-50, -400) == 0 && go(-50, -401) == 1 && go(50, 400) == 0 && go(50, 401) == -1, "400pt/초 앞뒤")
    check(go(-300, 500) == 0 && go(300, -500) == 0, "자리와 빠르기가 반대면 빠르기가 이긴다")
    check(go(241, -500) == 0, "앞 장 쪽으로 끌고 반대로 튕기면 제자리(다음 장이 아님)")
    check(go(0, -500) == 1 && go(0, 500) == -1, "제자리에서 튕기기")
    check(go(300, 0, prev: false) == 0 && go(50, 900, prev: false) == 0 && go(-300, -900, next: false) == 0, "끝 장")
    check(Turn.rubber(0, width: w) == 0 && Turn.rubber(100, width: w) > 0 && Turn.rubber(100, width: w) < 55
          && Turn.rubber(-100, width: w) == -Turn.rubber(100, width: w), "버티기")
    check(Turn.rubber(4000, width: w) < w, "버티기는 화면 폭을 넘지 않음")
    check(Turn.follow(-90, width: w, hasPrevious: true, hasNext: true) == -90, "손가락을 그대로")
    check(Turn.follow(90, width: w, hasPrevious: false, hasNext: true) < 90 * 0.6, "첫 장에서 버팀")
    check(Turn.follow(-900, width: w, hasPrevious: true, hasNext: true) == -w, "한 번에 한 장")
    check(Turn.titleProgress(-w * 0.4, width: w) < 1e-9 && abs(Turn.titleProgress(w * 0.5, width: w) - 0.5) < 1e-9
          && Turn.titleProgress(w * 0.6, width: w) > 1 - 1e-9, "제목은 0.4~0.6")

    check(Canon.neighbor(ChapterRef(1, 1), -1) == nil && Canon.neighbor(ChapterRef(66, 22), 1) == nil, "성경의 양 끝")
    check(Canon.neighbor(ChapterRef(8, 1), -1) == ChapterRef(7, 21), "룻기 1장 앞은 사사기 21장")
    check(Canon.neighbor(ChapterRef(39, 4), 1) == ChapterRef(40, 1), "말라기 4장 뒤는 마태복음 1장")

    // 장 끝
    func end(_ c: ChapterRef, plan: Bool = true, share: [ChapterRef], next: ChapterRef?, read: Set<ChapterRef> = []) -> ChapterEnd {
        ChapterEnd(c, plan: plan, today: Store.Today(chapters: share, unread: share.filter { !read.contains($0) }, next: next),
                   isRead: { read.contains($0) })
    }
    let r = (1...4).map { ChapterRef(8, $0) }
    let free = end(r[0], plan: false, share: r, next: ChapterRef(9, 1))
    check(free.kind == .free(previous: ChapterRef(7, 21), next: r[1]) && free.header == nil, "자유")
    let first = end(r[0], share: r, next: ChapterRef(9, 1))
    check(first.kind == .mark(target: r[1]) && first.header == ChapterEnd.Header(title: "오늘 통독 1/4", fraction: 0), "몫의 안 읽은 장")
    let skipped = end(r[2], share: r, next: ChapterRef(9, 1), read: [r[1], r[3]])
    check(skipped.kind == .mark(target: r[0]) && skipped.header == ChapterEnd.Header(title: "오늘 통독 3/4", fraction: 0.5), "뒤에 없으면 첫 안 읽은 장")
    check(end(r[0], share: r, next: nil, read: [r[1]]).kind == .mark(target: r[2]), "건너뛰어 읽은 장은 넘어감")
    let apart = [ChapterRef(8, 3), ChapterRef(8, 4), ChapterRef(9, 2)]
    check(end(apart[1], share: apart, next: nil).kind == .mark(target: apart[2]), "떨어진 몫")
    check(end(r[3], share: r, next: ChapterRef(9, 1), read: [r[0], r[1], r[2]]).kind == .mark(target: nil), "마지막 안 읽은 장은 통독으로")
    let done = end(r[0], share: r, next: ChapterRef(9, 1), read: [r[0]])
    check(done.kind == .done(next: r[1]) && done.header?.title == "오늘 통독 1/4" && done.header?.fraction == 0.25, "읽은 장")
    let extra = end(ChapterRef(9, 1), share: r, next: ChapterRef(9, 1), read: Set(r))
    check(extra.kind == .mark(target: nil) && extra.header == ChapterEnd.Header(title: "오늘 통독", fraction: 0), "몫을 다 읽은 뒤의 다음 장")
    let other = end(ChapterRef(19, 1), share: r, next: ChapterRef(9, 1))
    check(other.kind == .free(previous: ChapterRef(18, 42), next: ChapterRef(19, 2)) && other.header == nil, "몫 밖의 안 읽은 장은 자유와 같음")
    check(end(ChapterRef(9, 1), share: r, next: ChapterRef(9, 1)).header == nil, "몫이 남았으면 다음 장은 몫 밖")
    let one = end(ChapterRef(1, 12), share: [ChapterRef(1, 12)], next: ChapterRef(1, 13), read: Set((1...11).map { ChapterRef(1, $0) }))
    check(one.kind == .mark(target: nil) && one.header?.title == "오늘 통독" && abs(one.header!.fraction - 11.0 / 50) < 1e-9, "하루 1장은 그 권의 진도")
    let outsideRead = end(ChapterRef(1, 3), share: r, next: nil, read: [ChapterRef(1, 3)])
    check(outsideRead.header?.title == "오늘 통독" && outsideRead.kind == .done(next: ChapterRef(1, 4)), "몫 밖의 읽은 장")
    check(end(ChapterRef(1, 1), plan: false, share: [], next: nil).kind == .free(previous: nil, next: ChapterRef(1, 2)), "창세기 1장 앞 단추 없음")
    check(ChapterEnd.readLabel(r[0]) == "1장 읽음" && ChapterEnd.readLabel(ChapterRef(19, 1)) == "1편 읽음", "읽음 글")
    check(ChapterEnd.goLabel(r[1], from: r[0]) == "2장으로" && ChapterEnd.goLabel(ChapterRef(19, 2), from: ChapterRef(19, 1)) == "2편으로", "다음 장 글")
    check(ChapterEnd.goLabel(ChapterRef(2, 1), from: ChapterRef(1, 50)) == "출애굽기 1장으로"
          && ChapterEnd.goLabel(ChapterRef(2, 1), from: ChapterRef(1, 50), short: true) == "출 1장으로", "다른 권")

    // 막대 숨기기
    var h = ScrollHide()
    h.scrolled(from: 0, to: 12, max: 1000); check(!h.hidden, "12pt까지는 그대로")
    h.scrolled(from: 12, to: 13, max: 1000); check(h.hidden, "12pt를 넘으면 숨김")
    h.scrolled(from: 13, to: 5, max: 1000); check(h.hidden, "위로 8pt는 그대로")
    h.scrolled(from: 5, to: 9, max: 1000); h.scrolled(from: 9, to: 1, max: 1000); check(h.hidden, "방향이 바뀌면 다시 셈")
    h.scrolled(from: 40, to: 28, max: 1000); check(!h.hidden, "위로 12pt면 다시")
    h.scrolled(from: 28, to: 48, max: 1000); check(h.hidden, "다시 숨김")
    h.scrolled(from: 48, to: -3, max: 1000); check(!h.hidden, "맨 위면 다시")
    h.scrolled(from: -3, to: -60, max: 1000); h.scrolled(from: -60, to: 0, max: 1000); check(!h.hidden, "위에서 튕김은 안 셈")
    h.scrolled(from: 900, to: 1000, max: 1000); check(h.hidden, "맨 아래까지")
    h.scrolled(from: 1000, to: 1070, max: 1000); h.scrolled(from: 1070, to: 1000, max: 1000); check(h.hidden, "아래에서 튕김은 안 셈")
    h.reset(); h.scrolled(from: 100, to: 108, max: 1000); check(!h.hidden, "처음부터 다시 셈")
    var short = ScrollHide()
    short.scrolled(from: 0, to: 40, max: -100); check(!short.hidden, "짧은 장은 튕겨도 안 숨김")

    // 본문 배율
    check(ReadSettings.zoom(size: 19, scale: 1) == 1 && abs(ReadSettings.zoom(size: 25, scale: 1) - 25.0 / 19) < 1e-9, "본문 배율")
    check(abs(ReadSettings.zoom(size: 25, scale: 1.42) - 27.0 / 19) < 1e-9, "27pt를 넘지 않음")
    check(LastVerse("8.1.16")?.verse(in: ChapterRef(8, 1)) == 16 && LastVerse("8.1.16")?.verse(in: ChapterRef(8, 2)) == nil
          && LastVerse("8.1") == nil && LastVerse(Ref(8, 1, 16)).text == "8.1.16", "마지막 읽던 절")

    // 절마다 새 줄
    let width: (String, PieceKind) -> Double = { s, k in k == .number ? Double(s.count) * 6 : s == " " ? 5 : Double(s.count) * 10 }
    let m = ReadMetrics()
    let verses = [(number: 1, text: "가나 다라"), (number: 2, text: "마바"), (number: 3, text: "상동"), (number: 4, text: "차카 타파 하")]
    let run = Flow(verses: verses, width: 200, metrics: m, measure: width)
    check(run.ys == (0..<run.lineCount).map { Double($0) * 34 }, "이어서는 줄 높이의 배수")
    let line = Flow(verses: verses, width: 200, metrics: m, tight: [3], perLine: true, measure: width)
    check(line.numbers.map(\.line) == [0, 1, 2, 3] && line.numbers.allSatisfy { $0.x == 0 }, "절마다 새 줄")
    let gap = 34 * 0.32
    check(line.ys == [0, 34 + gap, 68 + gap, 102 + 2 * gap], "틈은 줄 높이의 0.32배, 상동 앞은 없음")
    check(line.hit(x: 20, y: 34 + gap - 5, metrics: m) == .verse(2), "벌어진 곳의 절")
    check(line.hit(x: 20, y: 12, metrics: m) == .verse(1) && line.hit(x: 20, y: 20, metrics: m) == .verse(2), "틈은 가까운 절")
    check(line.hit(x: 20, y: 500, metrics: m) == nil, "아래 빈 곳")
    let marked = Flow(verses: verses, width: 200, metrics: m, marks: [2: [.line]], perLine: true, measure: width)
    let t = marked.tails[2]!
    check(marked.hit(x: t.x + 9, y: marked.ys[t.line] - 6, metrics: m) == .mark(2, .line), "벌어진 줄의 표시 누르기")

    // 읽던 자리
    let long = Flow(verses: (1...6).map { (number: $0, text: "가나다 라마바 사아자 차카타 파하") }, width: 100, metrics: m, perLine: true, measure: width)
    let third = long.ys[long.spans[3]![0].line]
    let a = long.anchor(top: third - 30, bottom: third + 400, metrics: m)
    check(a == ReadAnchor(verse: 3) && long.y(of: a!) == third, "처음으로 온전히 보이는 절")
    let inside = long.ys[long.spans[3]![1].line]
    let b = long.anchor(top: inside - 20, bottom: inside + 20, metrics: m)
    check(b?.verse == 3 && b!.word > 0 && long.y(of: b!) == inside, "온전한 절이 없으면 맨 위 줄의 첫 낱말")
    let wider = Flow(verses: (1...6).map { (number: $0, text: "가나다 라마바 사아자 차카타 파하") }, width: 400, metrics: m, perLine: true, measure: width)
    check(wider.y(of: b!) == wider.ys[wider.spans[3]![0].line], "폭이 바뀌어도 그 낱말의 줄")
    check(long.anchor(top: 10_000, bottom: 11_000, metrics: m) == nil, "본문 아래")
}

// MARK: 절 메뉴와 메모 (복사, 한 줄 절, 새로 칠한 절, 메모 고르기와 날짜)
do {
    var bar = ScrollHide()
    bar.holdHidden()
    bar.scrolled(from: 300, to: 400, max: 2000)
    check(bar.hidden, "띠: 더 내려가면 남음")
    bar.scrolled(from: 400, to: 390, max: 2000)
    check(bar.hidden, "띠: 11pt 안쪽은 남음")
    bar.scrolled(from: 390, to: 388, max: 2000)
    check(!bar.hidden, "띠: 위로 12pt 올리면 닫힘")
    var pick = VerseSelection()
    for n in [5, 2, 4] { pick.toggle(n) }
    let copied = VerseActions.copyText(ChapterRef(8, 1), pick) { "글\($0)" }
    check(copied == "글2 글4 글5\n룻기 1:2, 4–5", "복사 글")
    check(VerseActions.lineTarget([3, 1, 2]) { $0 < 3 } == 2, "한 줄이 있는 마지막 절")
    check(VerseActions.lineTarget([3, 1, 2]) { _ in false } == 3 && VerseActions.lineTarget([]) { _ in true } == nil, "없으면 마지막 절")
    check(VerseActions.cleanLine("  첫\n둘 \n") == "첫 둘", "한 줄 다듬기")

    set(hour: 12, day: 13)
    let a = open("actions")
    must { try a.paint([Ref(8, 1, 1)]) }
    let fresh = must { try a.paintNew([Ref(8, 1, 1), Ref(8, 1, 2)]) }
    check(fresh == [Ref(8, 1, 2)], "이번에 새로 칠한 절만")
    must { try a.erase(fresh) }
    check(a.highlighted == [Ref(8, 1, 1)], "되돌려도 먼저 칠한 절은 남음")

    let first = must { try a.addMemo([Ref(8, 1, 1)], "먼저") }!
    tick()
    let second = must { try a.addMemo([Ref(8, 1, 1), Ref(8, 1, 2)], "나중") }!
    check(a.memos(on: Ref(8, 1, 1)).map(\.id) == [second, first] && a.memos(on: Ref(8, 1, 2)).map(\.id) == [second], "최근에 고친 메모부터")
    must { try a.setMemo(second, deleted: true) }
    check(a.memos(on: Ref(8, 1, 1)).map(\.id) == [first], "지운 메모는 뺌")

    func ms(_ month: Int, _ day: Int, _ hour: Int, year: Int = 2027) -> Int {
        Int(cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!.timeIntervalSince1970) * 1000
    }
    let now = cal.date(from: DateComponents(year: 2027, month: 3, day: 13, hour: 9))!
    check(MemoDate.short(ms(3, 13, 5), now: now, calendar: cal) == "오늘", "오늘")
    check(MemoDate.short(ms(3, 13, 3), now: now, calendar: cal) == "3월 12일", "새벽 4시 전은 전날")
    check(MemoDate.short(ms(3, 7, 12, year: 2026), now: now, calendar: cal) == "2026년 3월 7일", "지난해")
    check(MemoDate.long(ms(3, 13, 12), calendar: cal) == "3월 13일 토요일" && MemoDate.long(ms(3, 14, 1), calendar: cal) == "3월 13일 토요일", "요일")
}

// MARK: 권 묶음, 지어낸 본문
do {
    let abbr = "창 출 레 민 신 수 삿 룻 삼상 삼하 왕상 왕하 대상 대하 스 느 에 욥 시 잠 전 아 사 렘 애 겔 단 호 욜 암 옵 욘 미 나 합 습 학 슥 말 마 막 눅 요 행 롬 고전 고후 갈 엡 빌 골 살전 살후 딤전 딤후 딛 몬 히 약 벧전 벧후 요일 요이 요삼 유 계"
    check(Canon.books.map(\.short).joined(separator: " ") == abbr, "줄임 이름이 시안과 같음")
    check(Canon.groups.map(\.count).reduce(0, +) == 66, "묶음의 권 수")
    check(Canon.group(of: 1).tone == .ochre && Canon.group(of: 8).name == "역사서" && Canon.group(of: 66).name == "예언서", "권의 묶음")
    check(Canon.title(ChapterRef(8, 1)) == "룻기 1장" && Canon.title(ChapterRef(19, 23)) == "시편 23편", "장과 편")

    let data = DemoText.data()
    check(data == DemoText.data(), "지어낸 글은 늘 같음")
    let t = must { try Scripture(data: data) }
    check(t.credit == DemoText.credit && t.warnings.isEmpty && t.missing.isEmpty, "지어낸 글 검사 통과")
    check(t.noneCount == 1 && t.groupedCount == 1, "없음과 상동 하나씩")
    check(t.verse(DemoText.noneVerse)?.kind == VerseKind.none && t.verse(DemoText.sameVerse)?.kind == .grouped(with: 12), "없음, 상동 자리")
    check(t.chapter(ChapterRef(19, 119))?.verses.count == 176 && t.chapter(ChapterRef(19, 23))?.title != nil, "시편 119편과 표제")
    check(t.chapter(ChapterRef(8, 1))?.verses.count == 22 && t.chapter(ChapterRef(1, 12))?.verses.count == 20, "시안과 같은 절 수")
    check(t.chapter(ChapterRef(8, 1))?.verses.prefix(20).map(\.text) == DemoText.opening, "룻기 1장 앞 20절")
    check(t.search(DemoText.word).verses == DemoText.wordPlaces.sorted(), "찾는 낱말 15곳: \(t.search(DemoText.word).verses.count)")
    check(DemoText.wordPlaces.count == 15, "15곳")
    check((t.verse(DemoText.longVerse)?.text.count ?? 0) > 200, "아주 긴 절")
    // 저장소 밖에 뽑아 진짜 본문과 겹치는지 본다
    if let path = ProcessInfo.processInfo.environment["DEMO_DUMP"] {
        let all = t.books.joined().flatMap { [$0.title ?? ""] + $0.verses.map(\.text) }.joined(separator: " ")
        must { try all.write(toFile: path, atomically: true, encoding: .utf8) }
    }

    let width: (String, PieceKind) -> Double = { s, k in k == .number ? Double(s.count) * 6 : s == " " ? 5 : Double(s.count) * 10 }
    let v = [(number: 1, text: "가나"), (number: 2, text: "상동")]
    let apart = Flow(verses: v, width: 400, metrics: ReadMetrics(), measure: width)
    let tight = Flow(verses: v, width: 400, metrics: ReadMetrics(), tight: [2], measure: width)
    check(apart.numbers[1].x - tight.numbers[1].x == 8, "상동은 앞 절에 붙음")
}

// MARK: 통독 첫 화면 놓기
do {
    func c(_ b: Int, _ n: Int) -> ChapterRef { ChapterRef(b, n) }
    func layout(_ s: Store, _ scale: Double = 1) -> PlanLayout {
        PlanLayout(today: s.today(), perDay: s.perDay, scale: scale, isRead: s.isRead)
    }
    func read(_ s: Store, _ x: ChapterRef) { tick(); must { try s.setRead(x, true) } }
    func fresh(_ name: String, through: ChapterRef? = nil, perDay: Int = 1) -> Store {
        set(hour: 12, day: 1)
        let s = open(name)
        tick(); must { try s.correctPosition(through: through) }
        tick(); must { try s.setPerDay(perDay) }
        return s
    }

    set(hour: 3, day: 2)
    let clock = open("l-clock")
    check(clock.secondsToNextDay == 3600, "새벽 3시에서 4시까지")
    set(hour: 4, day: 2)
    check(clock.secondsToNextDay == 86400, "4시 정각이면 다음 4시")

    check(PlanLayout.pillHeight(8) == 40 && PlanLayout.pillHeight(1) == 61 && PlanLayout.pillHeight(19) == 111, "알약 높이(최소 40)")
    check(PlanLayout.number(11) == "11" && PlanLayout.number(1005) == "1,005" && PlanLayout.number(1189) == "1,189", "읽은 장 수 글")
    check(PlanLayout.range([5, 3], unit: "장") == "3, 5장" && PlanLayout.range([3, 4, 6], unit: "장") == "3–4, 6장"
          && PlanLayout.range([62, 63, 64], unit: "편") == "62–64편" && PlanLayout.range([9], unit: "장") == "9장", "떨어진 몫의 범위 글")
    let widths = PlanLayout.stripWidths(room: 335)
    check(widths.count == 10 && abs(widths.reduce(0, +) - 335) < 0.001 && widths.allSatisfy { $0 >= 7 }, "머리 띠 열 칸")

    // 하루 1장: 안 읽음 → 읽음 → 더 읽음
    let a = fresh("l-a")
    var l = layout(a)
    var b = l.blocks[0]
    check(l.blocks.count == 1 && b.book == 1 && b.y == 30 && b.height == 190, "창세기 오늘 자리 \(b.y) \(b.height)")
    check(b.heading == "오늘" && b.title == "창세기 1장" && b.first == c(1, 1) && !b.done && b.chips.isEmpty && b.range == nil, "안 읽은 날의 글")
    check(b.button == PlanLayout.Button(title: "1장 읽기", target: c(1, 1), quiet: false), "안 읽은 날의 단추")
    check(l.labels[0] == PlanLayout.Label(name: "율법서", y: 10) && l.labels[1] == PlanLayout.Label(name: "역사서", y: 514.5), "묶음 이름 자리 \(l.labels[1].y)")
    check(l.rows.count == 65 && l.rows[0] == PlanLayout.Row(book: 2, y: 238, height: 56) && l.rows[4].y == 534.5, "권 줄 자리")
    check(l.stems.allSatisfy { $0.tone == nil } && l.total == 0, "아무것도 안 읽으면 회색 줄기")
    check(l.openOffset(viewport: 564, scale: 1) == 0, "창세기에서 열기")
    let before = l
    read(a, c(1, 1))
    l = layout(a); b = l.blocks[0]
    check(b.heading == "오늘 다 읽었어요" && b.title == "창세기 1장" && b.done && b.height == 190, "읽은 날은 높이 그대로")
    check(b.button == PlanLayout.Button(title: "이어서 2장 읽기", target: c(1, 2), quiet: true), "이어서 단추")
    check(l.sameShape(as: before) && l != before && l.total == 1, "자리가 같아 움직여 바꿈")
    read(a, c(1, 2))
    check(layout(a).blocks[0].title == "창세기 2장" && layout(a).blocks[0].button?.title == "이어서 3장 읽기", "더 읽으면 마지막 장")
    read(a, c(19, 23))
    check(layout(a).blocks[0].title == "창세기 2장" && layout(a).rows.first { $0.book == 19 } != nil, "먼 장을 읽음으로 해도 제목은 그대로")
    let big = layout(a, 1.35).blocks[0]
    check(abs(big.height - (132 * 1.35 + 58)) < 0.001, "큰 글자 하루 1장 높이")

    // next의 앞 장이 없을 때
    let n = fresh("l-n", through: c(1, 1))
    read(n, c(1, 2))
    tick(); must { try n.setRead(c(1, 1), false) }
    check(layout(n).blocks[0].title == "창세기 2장", "다음 장 앞이 없으면 오늘 몫의 마지막 장")

    // 권의 끝
    let e = fresh("l-e", through: c(1, 49))
    read(e, c(1, 50))
    check(layout(e).blocks[0].button?.title == "이어서 출애굽기 1장 읽기", "권의 끝")
    read(e, c(2, 1))
    check(layout(e).blocks[0].book == 2 && layout(e).blocks[0].title == "출애굽기 1장", "다른 권으로 자리를 옮김")

    // 2장 이상, 한 권
    let r = fresh("l-r", through: c(7, 21), perDay: 4)
    l = layout(r); b = l.blocks[0]
    check(b.book == 8 && b.y == 518 && b.height == 182 && b.heading == "오늘" && b.title == "룻기" && b.range == "1–4장", "룻기 몫 \(b.y) \(b.height)")
    check(b.chips.count == 4 && b.chips[0].isHere && !b.chips[1].isHere && b.button?.title == "1장 읽기", "장 칸과 단추")
    check(l.openOffset(viewport: 564, scale: 1) == l.tops[5] && l.tops[5] == 393.5, "두 권 앞(여호수아)에서 열기 \(l.tops[5])")
    check(l.openOffset(viewport: 200, scale: 1) == 518 + 182 - 200, "단추가 가리면 더 올림")
    check(l.stems.first?.tone == .ochre && l.read[0] == 50 && abs(l.stripFractions[0] - 1) < 0.001, "다 읽은 권의 줄기와 띠")
    let four = l
    read(r, c(8, 1))
    b = layout(r).blocks[0]
    check(b.chips[0].isRead && b.chips[1].isHere && b.button?.title == "2장 읽기" && layout(r).sameShape(as: four), "한 장 읽음")
    for i in 2...4 { read(r, c(8, i)) }
    b = layout(r).blocks[0]
    check(b.heading == "오늘 다 읽었어요" && b.button == PlanLayout.Button(title: "이어서 더 읽기", target: c(9, 1), quiet: true)
          && b.chips.allSatisfy { !$0.isHere } && layout(r).sameShape(as: four), "다 읽음")

    // 두 권에 걸친 날
    let t = fresh("l-t", through: c(8, 2), perDay: 4)
    l = layout(t)
    check(l.blocks.map(\.heading) == ["오늘", "오늘 이어서"] && l.blocks.map(\.range) == ["3–4장", "1–2장"], "두 권의 글")
    check(l.blocks[0].button?.title == "3장 읽기" && l.blocks[1].button == nil && l.blocks[0].height == 182 && l.blocks[1].height == 120, "단추는 하나")
    let two = l
    read(t, c(8, 3)); read(t, c(8, 4))
    l = layout(t)
    check(l.blocks[0].button == nil && l.blocks[1].button?.title == "1장 읽기" && l.blocks[1].chips[0].isHere && !l.sameShape(as: two), "단추가 다음 권으로")

    // 하루 10장이 오바댜 둘레에서 네 권
    let o = fresh("l-o", through: c(30, 8), perDay: 10)
    l = layout(o)
    check(l.blocks.map(\.book) == [30, 31, 32, 33] && l.blocks.map(\.range) == ["9장", "1장", "1–4장", "1–4장"], "네 권에 걸친 몫")
    check(l.blocks.filter { $0.button != nil }.map(\.book) == [30] && l.blocks[3].chips.count == 4 && l.rows.count == 62, "네 권의 단추")

    // 떨어진 몫, 시편
    let g = fresh("l-g", through: c(1, 2))
    read(g, c(1, 4))
    tick(); must { try g.setPerDay(2) }
    check(layout(g).blocks[0].range == "3, 5장" && layout(g).blocks[0].chips.map(\.chapter) == [3, 5], "떨어진 몫")
    let ps = fresh("l-ps", through: c(18, 42), perDay: 3)
    l = layout(ps)
    check(l.blocks[0].range == "1–3편" && l.blocks[0].button?.title == "1편 읽기", "시편은 편")
    check(l.openOffset(viewport: 564, scale: 1) == l.tops[16], "시편: 에스더에서 열기")
    let one = fresh("l-ps1", through: c(19, 62))
    check(layout(one).blocks[0].title == "시편 63편" && layout(one).blocks[0].button?.title == "63편 읽기", "시편 하루 1장")

    // 여는 자리(출애굽기, 요한계시록)
    check(layout(fresh("l-ex", through: c(1, 50))).openOffset(viewport: 564, scale: 1) == 0, "출애굽기는 창세기부터")
    check(layout(fresh("l-st1")).stems.count == 66 && layout(fresh("l-st2", through: c(1, 50))).stems.count == 67, "다른 권의 선 수는 전과 같음")
    let rev = fresh("l-rev", through: c(66, 21))
    l = layout(rev)
    check(l.openOffset(viewport: 564, scale: 1) == l.tops[63], "요한계시록: 요한3서에서 열기")
    b = l.blocks[0]
    check(l.stems.allSatisfy { $0.y1 <= b.y + b.height }, "요한계시록 읽는 중: 칸 아래로 선 없음")

    // 1,189장을 다 읽은 그날과 다음 날
    read(rev, c(66, 22))
    l = layout(rev); b = l.blocks[0]
    check(b.done && b.title == "요한계시록 22장" && b.button == nil && b.height == PlanLayout.oneButtonTop(1) && l.total == 1189, "다 읽은 그날")
    check(l.stems.allSatisfy { $0.y1 <= b.y + b.height }, "요한계시록 다 읽은 날: 칸 아래로 선 없음")
    set(hour: 12, day: 2)
    l = layout(rev)
    check(l.blocks.isEmpty && l.rows.count == 66 && l.openOffset(viewport: 564, scale: 1) == 0, "다음 날은 오늘 자리 없음")
    check(l.stems.allSatisfy { $0.tone != nil } && l.stripFractions.allSatisfy { $0 == 1 }, "다 찬 줄기")
}

// MARK: 고르기 목록의 자리
do {
    let p = PickLayout(scale: 1), view = 558.0
    check(p.columns == 5 && p.rowHeight == 54 && p.gridHeight(8) == 64 && p.gridHeight(19) == 1688, "줄과 장 칸 높이")
    check(p.top(8, open: 8) == 378 && p.top(9, open: 8) == 496 && p.height(open: nil) == 3564, "권 줄 자리")
    check(p.openOffset(book: 8, chapter: 1, viewport: view) == 270, "여는 자리: 두 권 앞")
    check(p.openOffset(book: 19, chapter: 62, viewport: view) == 1534, "긴 권: 붙은 이름 아래 셋째 줄 \(p.openOffset(book: 19, chapter: 62, viewport: view))")
    check(p.openOffset(book: 1, chapter: 1, viewport: view) == 0, "창세기에서 열기")
    // 시편이 펼쳐진 채 룻기: 누른 줄은 그대로
    func toggle(_ book: Int, open: Int?, offset: Double) -> (open: Int?, offset: Double) {
        p.toggle(book, open: open, screenY: p.top(book, open: open) - offset, viewport: view)
    }
    var t = toggle(8, open: 19, offset: 300)
    check(t.open == 8 && p.top(8, open: 8) - t.offset == p.top(8, open: 19) - 300, "누른 줄은 그 자리")
    // 룻기가 펼쳐진 채 아래의 시편: 넘치는 만큼 올리되 이름은 맨 위
    t = toggle(19, open: 8, offset: 928)
    check(t.open == 19 && t.offset == p.top(19, open: 19), "긴 권은 이름이 맨 위 \(t.offset)")
    // 창세기 50장까지 내려가서 출애굽기: 장 칸이 넘치는 만큼만 올린다
    t = toggle(2, open: 1, offset: p.chipTop(1, 50) - 200)
    check(t.open == 2 && t.offset == p.top(2, open: 2) + 54 + p.gridHeight(2) - view && t.offset >= 0, "출애굽기 \(t.offset)")
    // 창세기가 접혀 목록이 짧아지면: 그 자리를 지키려다 창세기 위에 빈 곳을 만들지 않는다
    t = toggle(8, open: 1, offset: p.top(8, open: 1) - 400)
    check(t.open == 8 && t.offset == 0, "빈 곳 없이 \(t.offset)")
    t = toggle(66, open: nil, offset: 3564 - view)
    check(t.open == 66 && t.offset == p.height(open: 66) - view, "맨 아래 요한계시록 \(t.offset)")
    t = toggle(8, open: 8, offset: 270)
    check(t.open == nil && p.top(8, open: nil) - t.offset == p.top(8, open: 8) - 270, "펼친 권을 누르면 접힘")
    check(p.collapse(19, viewport: view) == p.top(19, open: nil), "붙은 이름을 누르면 그 권이 맨 위")
    check(p.stuckY(open: 19, offset: 1534) == 0 && p.stuckY(open: 19, offset: 900) == nil && p.stuckY(open: nil, offset: 900) == nil, "붙는 이름")
    check(p.stuckY(open: 8, offset: p.top(9, open: 8) - 30) == -24, "다음 권에 밀려 올라감")
    check(p.book(at: 0, open: nil) == 1 && p.book(at: p.top(40, open: 19), open: 19) == 40 && p.book(at: 400, open: 8) == 8, "맨 위에 걸린 권")
    check(p.jump(new: true, open: nil, viewport: view) == p.top(40, open: nil) && p.jump(new: false, open: 8, viewport: view) == 0, "구약·신약 건너뛰기")
    let big = PickLayout(scale: 1.35)
    check(big.columns == 4 && abs(big.rowHeight - 54 * 1.242) < 0.001 && abs(big.gridHeight(8) - (8 + 48 * 1.242 + 8)) < 0.001, "큰 글자는 넷씩")
    check([31, 57, 63, 64, 65].allSatisfy { Canon.books[$0 - 1].chapters == 1 }, "한 장짜리 권 다섯")
}

// MARK: 본문 없이 찾기와 발췌
do {
    let none: Scripture? = nil
    check(Query.search("ㅇㅎ", in: none).books.contains(43), "본문 없이 첫소리")
    check(Query.search("룻 1:16", in: none).place == .chapter(ChapterRef(8, 1)), "본문 없이 절은 그 장으로")
    check(Query.search("룻 9", in: none).place == .outOfRange(book: 8), "본문 없이 없는 장")
    let word = Query.search("인애", in: none)
    check(word.needsText && word.verses.isEmpty, "본문 없이 낱말")
    check(!Query.search("요한", in: none).books.isEmpty, "본문 없이 권 이름")

    let fits: (String) -> Bool = { $0.count <= 12 }
    let s = "처음 줄의 말이 여기 있고 둘째 줄에는 다른 말이 있으며 셋째 줄에 인애와 성심 곧 믿음이 이어져 나온다"
    var e = Query.excerpt(s, find: "인애", fits: fits)
    check(e.count == 2 && e[0].text.hasPrefix("… ") && e.contains { !$0.marks.isEmpty }, "찾은 낱말이 든 줄부터 두 줄")
    for line in e { for m in line.marks { check(String(Array(line.text)[m]) == "인애", "파랗게 할 자리") } }
    e = Query.excerpt(s, find: "처음", fits: fits)
    check(e[0].text.hasPrefix("처음") && e[0].marks == [0..<2] && e[1].text.hasSuffix("…"), "앞은 그대로, 뒤는 …")
    e = Query.excerpt(s, find: "나온다", fits: fits)
    check(e.contains { !$0.marks.isEmpty } && e.count == 2, "마지막 낱말도 안 잘림")
    e = Query.excerpt("가나다 라마바 인애와 성심 사아자 차카타", find: "인애와 성심", fits: { $0.count <= 7 })
    check(e.map { $0.marks.count } == [1, 1] && e[0].text.contains("인애와") && e[1].text.contains("성심"), "두 줄에 걸친 글 \(e.map(\.text))")
    check(Query.excerpt("짧은 절", find: "절", fits: fits) == [ExcerptLine(text: "짧은 절", marks: [3..<4])], "한 줄")
}

// MARK: 장 칸 길게 누르기
do {
    func titles(_ c: ChapterRef, _ read: Bool) -> [String] { ChipAction.list(c, isRead: read).map(\.title) }
    check(titles(ChapterRef(1, 14), false) == ["14장만 읽음으로", "14장까지 모두 읽음으로"], "안 읽은 장")
    check(titles(ChapterRef(1, 1), false) == ["1장 읽음으로"] && titles(ChapterRef(19, 1), false) == ["1편 읽음으로"], "1장은 하나")
    check(titles(ChapterRef(1, 14), true) == ["안 읽음으로"], "읽은 장")
    check(ChipAction.list(ChapterRef(19, 14), isRead: false).map(\.done) == ["14편을 읽음으로 바꿨어요", "14편까지 읽음으로 바꿨어요"], "띠 글")
    check(ChipAction.list(ChapterRef(1, 14), isRead: true)[0].done == "14장을 안 읽음으로 바꿨어요", "안 읽음 띠 글")
    check(withTopic("룻기") == "룻기는" && withTopic("요한복음") == "요한복음은" && withTopic("시편") == "시편은" && withTopic("love") == "love는", "은·는")
}

// MARK: 메모 모아 보기의 목록
do {
    func ms(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0, year: Int = 2027) -> Int {
        Int(cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!.timeIntervalSince1970) * 1000
    }
    let now = cal.date(from: DateComponents(year: 2027, month: 3, day: 13, hour: 9))!
    func paint(_ r: inout Records, _ ref: Ref, _ at: Int, off: Bool = false) { r.highlights[ref.key] = Flag(at: at, off: off) }
    func memo(_ r: inout Records, _ id: String, _ ref: Ref, _ at: Int, off: Bool = false) {
        r.memos[id] = Memo(at: at, off: off, created: at, text: "글 \(id)", verses: [ref], rev: id, history: [])
    }
    var r = Records()
    for v in [1, 2, 3, 5] { paint(&r, Ref(8, 1, v), ms(3, 7, 10, v)) }
    var g = MemoList.paints(r, calendar: cal)
    check(g.map { $0.refs.map(\.verse) } == [[1, 2, 3], [5]] && g[0].at == ms(3, 7, 10, 3), "이어진 절은 한 항목, 떨어지면 따로")
    r.lines["8.1.2"] = Line(at: ms(3, 7, 11), off: false, text: "가운데 한 줄")
    g = MemoList.paints(r, calendar: cal)
    check(g.map { $0.refs.map(\.verse) } == [[1, 2], [3], [5]] && g[0].text == "가운데 한 줄" && g[1].text.isEmpty, "한 줄이 있는 절에서 끊음")
    r = Records()
    paint(&r, Ref(8, 1, 1), ms(3, 8, 3, 59)); paint(&r, Ref(8, 1, 2), ms(3, 8, 4, 0))
    check(MemoList.paints(r, calendar: cal).count == 2, "3시 59분과 4시는 다른 날")
    paint(&r, Ref(8, 1, 1), ms(3, 7, 23)); paint(&r, Ref(8, 1, 2), ms(3, 8, 3, 59))
    check(MemoList.paints(r, calendar: cal).count == 1, "자정 넘어 4시 전은 같은 날")
    paint(&r, Ref(8, 1, 2), ms(3, 8, 3, 59), off: true)
    check(MemoList.paints(r, calendar: cal).map { $0.refs.count } == [1], "지운 칠은 뺌")

    r = Records()
    paint(&r, Ref(8, 2, 1), ms(3, 1, 12))
    memo(&r, "a", Ref(19, 23, 1), ms(3, 1, 3))            // 4시 전이라 2월
    memo(&r, "b", Ref(1, 1, 1), ms(12, 31, 12, year: 2026))
    memo(&r, "c", Ref(43, 3, 16), ms(3, 5, 12))
    memo(&r, "d", Ref(8, 1, 16), ms(3, 5, 12))
    memo(&r, "x", Ref(8, 1, 1), ms(3, 9, 12), off: true)
    var s = MemoList.sections(r, filter: .all, bibleOrder: false, now: now, calendar: cal)
    check(s.map(\.title) == ["3월", "2월", "2026년 12월"], "달 머리 \(s.map(\.title))")
    check(s[0].items.map { $0.id ?? "칠" } == ["d", "c", "칠"] && s[0].book == nil, "늦은 것부터, 같으면 성경 순")
    s = MemoList.sections(r, filter: .all, bibleOrder: true, now: now, calendar: cal)
    check(s.map(\.title) == ["창세기", "룻기", "시편", "요한복음"] && s.map(\.book) == [1, 8, 19, 43], "성경 순 머리 \(s.map(\.title))")
    check(s[1].items.map { $0.id ?? "칠" } == ["d", "칠"], "권 안에서는 장, 절 순")
    check(MemoList.sections(r, filter: .memos, bibleOrder: false, now: now, calendar: cal).flatMap(\.items).allSatisfy(\.isMemo), "메모만")
    check(MemoList.sections(r, filter: .paints, bibleOrder: false, now: now, calendar: cal).flatMap(\.items).map(\.isMemo) == [false], "칠한 절만")
    memo(&r, "e", Ref(8, 2, 1), ms(3, 20, 12))
    s = MemoList.sections(r, filter: .all, bibleOrder: true, now: now, calendar: cal)
    check(s[1].items.map { $0.id ?? "칠" } == ["d", "e", "칠"], "같은 절은 늦은 것부터")
}

// MARK: 모양이 아닌 본문 파일의 글
do { _ = try Scripture(data: Data("{".utf8)); check(false, "잘못된 본문 파일을 읽음") }
catch { check("\(error)" == "본문 파일 모양이 아니에요", "잘못된 본문 파일의 글 \(error)") }

// MARK: 진짜 본문 (바깥 경로)
let realPath = ProcessInfo.processInfo.environment["BIBLE_JSON"]
if let path = realPath {
    let t = must { try Scripture(data: Data(contentsOf: URL(fileURLWithPath: path))) }
    print("진짜 본문: 절 \(t.verseCount), 없음 \(t.noneCount), 묶임 \(t.groupedCount), 건너뜀 \(t.missing.count), 경고 \(t.warnings)")
    print("  뿌리를 못 찾은 묶임: \(t.books.joined().flatMap(\.verses).filter { $0.kind == .grouped(with: nil) }.count)")
    check(!t.search("없음").verses.isEmpty, "진짜 본문 낱말")
}

// MARK: 메모 창 저장 규칙 (비워도 원문이 남는다)
do {
    set(hour: 12, day: 1)
    let s = open("draft")
    let v = [Ref(1, 1, 1)]
    let id = must { try s.addMemo(v, "원래 쓴 긴 메모") }!
    func text() -> String? { s.records.memos[id]?.text }
    func live() -> Int { s.records.memos.values.filter { !$0.off }.count }

    var d = MemoDraft(refs: v, id: id, original: "원래 쓴 긴 메모")
    must { try d.save("원래", to: s) }              // 지우는 중의 토막 저장
    must { try d.save("", to: s) }
    check(text() == "원래 쓴 긴 메모" && open("draft").records.memos[id]?.text == "원래 쓴 긴 메모", "비운 직후 꺼져도 원문")
    must { try d.save("원", to: s); try d.close(" \n ", to: s) }
    check(live() == 0 && text() == "원래 쓴 긴 메모", "비운 채 닫으면 원문을 남긴 채 지움")
    must { try s.setMemo(id, deleted: false) }
    check(live() == 1 && text() == "원래 쓴 긴 메모", "되돌리면 원문")

    var fresh = MemoDraft(refs: v)
    must { try fresh.save("  ", to: s); try fresh.close("", to: s) }
    check(fresh.id == nil && s.records.memos.count == 1, "안 쓴 새 메모는 안 남김")
    var typed = MemoDraft(refs: v)
    must { try typed.save("썼다", to: s); try typed.close("", to: s) }
    check(typed.id != nil && live() == 1, "썼다 비운 새 메모는 안 보임")
    var kept = MemoDraft(refs: v)
    must { try kept.save("처", to: s); try kept.close("처음 쓴 글", to: s) }
    check(live() == 2 && s.records.memos[kept.id!]?.text == "처음 쓴 글", "새 메모 저장")

    // 저장에 실패하면 던진다(창을 닫지 않는다)
    must { try fm.removeItem(at: mainFile("draft"))
           try fm.createDirectory(at: mainFile("draft").appendingPathComponent("x"), withIntermediateDirectories: true) }
    var fail = MemoDraft(refs: v, id: id, original: "원래 쓴 긴 메모")
    check(throwsError { try fail.close("고친 글", to: s) } && text() == "원래 쓴 긴 메모", "저장 실패는 던짐")
    check(throwsError { try fail.close("", to: s) } && live() == 2, "지움 실패도 던짐")
}

// MARK: 설정과 처음 화면의 셈
do {
    func c(_ b: Int, _ n: Int) -> ChapterRef { ChapterRef(b, n) }
    func records(_ chapters: [ChapterRef]) -> Records {
        var r = Records()
        for chapter in chapters { r.reads[chapter.key] = Flag(at: 1, off: false) }
        return r
    }
    let none = records([c(1, 3)]).position
    check(none == Position(last: nil, read: 0) && none.text == "아직 없음" && none.book == 1 && none.ratio == 0, "이어 읽은 자리가 없음")
    // 중간이 비면 그 앞까지. 알약은 그 권에서 읽은 장 수(빈 곳 뒤도 센다)
    let gap = records((1...11).map { c(1, $0) } + [c(1, 20)]).position
    check(gap.last == c(1, 11) && gap.text == "창세기 11장까지" && gap.read == 12 && gap.ratio == 12.0 / 50, "빈 곳 앞까지")
    let psalms = records(Array(Canon.chapters.prefix(through: Canon.indexOfChapter[c(19, 62)]!))).position
    check(psalms.text == "시편 62편까지", "편")
    check(records(Canon.chapters).position.text == "모두 읽음" && records(Canon.chapters).position.ratio == 1, "모두 읽음")

    let spans = [(1178, 1, "약 3년 3개월"), (1178, 2, "약 1년 7개월"), (1178, 3, "약 1년 1개월"), (1178, 4, "약 10개월"),
                 (1189, 1, "약 3년 3개월"), (1, 10, "약 1개월"), (365, 1, "약 1년")]
    for (left, per, want) in spans {
        check(Position.span(left: left, perDay: per) == "남은 \(PlanLayout.number(left))장을 \(want)에 읽어요", "기간 \(left) \(per): \(Position.span(left: left, perDay: per))")
    }
    check(Position.span(left: 0, perDay: 3) == "모두 읽었어요", "남은 장이 없음")

    check(Position.startButton(through: c(1, 11), fix: false) == "창세기 12장부터 시작", "처음 단추")
    check(Position.startButton(through: c(1, 11), fix: true) == "창세기 12장부터 읽기", "고치기 단추")
    check(Position.startButton(through: nil, fix: false) == "창세기 1장부터 시작" && Position.startButton(through: c(1, 50), fix: true) == "출애굽기 1장부터 읽기", "처음과 권의 끝")
    check(Position.startButton(through: c(66, 22), fix: false) == "모두 읽은 것으로 시작" && Position.startButton(through: c(66, 22), fix: true) == "모두 읽은 것으로 바꾸기", "마지막 장")

    // 고르는 동안의 상태
    let real: (ChapterRef) -> Bool = { $0 == c(1, 1) || $0 == c(1, 20) }
    var first = PositionPick(fix: false)
    check(first.through == nil && !first.shows(c(1, 1), real: real) && first.saves, "처음: 아무것도 안 고름")
    first.tap(c(1, 11))
    check(first.through == c(1, 11) && first.shows(c(1, 11), real: real) && !first.shows(c(1, 20), real: real), "고른 장까지")
    first.tap(c(1, 11))
    check(first.through == nil && first.touched && !first.shows(c(1, 1), real: real), "다시 누르면 풀림")
    var fixing = PositionPick(fix: true, opening: c(1, 1))
    check(!fixing.saves && fixing.through == c(1, 1) && fixing.shows(c(1, 20), real: real) && !fixing.shows(c(1, 2), real: real), "고치기를 열면 실제 읽음")
    fixing.tap(c(1, 1))
    check(fixing.saves && fixing.chosen == c(1, 1) && !fixing.shows(c(1, 20), real: real), "열 때의 테두리를 누르면 고르기")
    fixing.tap(c(1, 1))
    check(fixing.saves && fixing.through == nil && !fixing.shows(c(1, 1), real: real), "풀면 모두 안 읽음")

    func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    func text(_ at: Date, _ now: Date, short: Bool = false) -> String {
        BackupTime.text(Int(at.timeIntervalSince1970) * 1000, now: now, calendar: cal, short: short)
    }
    let now = day(2027, 1, 1, 9)
    check(text(day(2027, 1, 1, 7, 10), now) == "오늘 오전 7:10", "오늘")
    check(text(day(2027, 1, 1, 0, 0), now) == "오늘 오전 12:00", "자정")
    check(text(day(2027, 1, 1, 12, 5), day(2027, 1, 1, 13)) == "오늘 오후 12:05", "정오")
    check(text(day(2026, 12, 31, 23, 59), day(2027, 1, 1, 0, 1)) == "어제 오후 11:59", "자정과 해를 넘긴 어제")
    check(text(day(2026, 12, 31, 22, 40), now, short: true) == "어제 오후" && text(day(2027, 1, 1, 7), now, short: true) == "오늘 오전", "짧게")
    check(text(day(2026, 12, 28, 9), now) == "2026년 12월 28일" && text(day(2026, 12, 28, 9), day(2026, 12, 31, 9)) == "12월 28일", "올해와 지난해")

    check(BackupTime.fileName(now: day(2027, 1, 1, 7, 10), calendar: cal) == "성경 백업 2027-01-01 0710.json", "파일 이름")
    let two = 14 * 86_400_000
    check(!BackupTime.due(lastExport: 1000, started: 0, now: 999 + two) && BackupTime.due(lastExport: 1000, started: 0, now: 1000 + two), "2주(백업)")
    check(!BackupTime.due(lastExport: nil, started: 1000, now: 999 + two) && BackupTime.due(lastExport: nil, started: 1000, now: 1000 + two), "2주(처음부터)")
    check(!BackupTime.due(lastExport: nil, started: nil, now: two * 9), "시작 표시가 없으면 점도 없음")
}

// MARK: 백업 견주기
do {
    func c(_ b: Int, _ n: Int) -> ChapterRef { ChapterRef(b, n) }
    // 시안의 수: 같이 가진 메모 7, 칠 10. 폰에만 메모 1, 칠 4, 백업에만 메모 2, 칠 2. 읽은 장 11과 9.
    set(hour: 12, day: 1)
    let common = open("cmp0")
    must {
        for i in 1...7 { _ = try common.addMemo([Ref(1, 1, i)], "같이 \(i)") }
        try common.paint((1...10).map { Ref(2, 1, $0) })
        try common.correctPosition(through: c(1, 9))
    }
    let old = must { try common.export() }
    let phone = open("cmpP"), other = open("cmpB"), empty = open("cmpE")
    must { try phone.importBackup(old); try other.importBackup(old) }
    tick(3600)
    must {
        _ = try other.addMemo([Ref(3, 1, 1)], "백업 1")
        _ = try other.addMemo([Ref(3, 1, 2)], "백업 2")
        try other.paint([Ref(3, 1, 1), Ref(3, 1, 2)])
    }
    let file = must { try other.export() }
    let savedAt = other.now
    tick(3600)
    must {
        _ = try phone.addMemo([Ref(4, 1, 1)], "폰")
        try phone.paint((1...4).map { Ref(4, 1, $0) })
        try phone.setReads([c(1, 10): true, c(1, 11): true])
    }
    let p = must { try phone.preview(file) }
    // 숫자 배열끼리 견주면 컴파일러가 형을 못 정한다(IndexPath 등): 수 묶음으로 견준다
    check(p.kind == .differ && [p.mine, p.backup, p.merged]
          == [Records.Counts(chapters: 11, memos: 8, highlights: 14), Records.Counts(chapters: 9, memos: 9, highlights: 12),
              Records.Counts(chapters: 11, memos: 10, highlights: 16)], "견주는 수")
    check([p.minePosition.text, p.backupPosition.text, p.mergedPosition.text] == ["창세기 11장까지", "창세기 9장까지", "창세기 11장까지"], "견주는 자리")
    check(p.savedAt == savedAt && p.mineChanged == phone.now && p.backupChanged! < p.mineChanged!, "백업한 때와 바뀐 때")
    check(Records.droppedText(p.droppedKeepingMine, lines: p.droppedLinesKeepingMine, only: "백업에만")
          == "백업에만 있는 메모 2개, 칠한 절 2곳이 빠져요", "폰 것만 남기면")
    check(Records.droppedText(p.droppedKeepingBackup, lines: p.droppedLinesKeepingBackup, only: "이 폰에만")
          == "이 폰에만 있는 읽은 장 2개, 메모 1개, 칠한 절 4곳이 빠져요", "백업 것만 남기면")
    check(Records.droppedText(Records.Counts(), lines: 0, only: "백업에만") == "빠지는 것이 없어요", "빠지는 것이 없음")
    // 한 줄만 다른 경우: 수에는 안 잡혀도 빠진다고 말한다
    let l1 = open("cmpL1"), l2 = open("cmpL2")
    must { try l1.setLine(Ref(1, 1, 1), "폰의 줄") }
    tick()
    must { try l2.setLine(Ref(1, 1, 1), "백업의 줄") }
    let lp = must { try l1.preview(l2.export()) }
    check(lp.kind == .differ && Records.droppedText(lp.droppedKeepingMine, lines: lp.droppedLinesKeepingMine, only: "백업에만")
          == "백업에만 있는 한 줄 1개가 빠져요", "한 줄만 다름")

    // 네 갈림
    check(must { try empty.preview(file) }.kind == .empty, "폰이 비었음")
    check(must { try other.preview(file) }.kind == .same, "같음")
    check(must { try open("cmpE2").preview(empty.export()) }.kind == .same, "둘 다 비었으면 같음")
    must { try empty.setRead(c(1, 1), true); try empty.setRead(c(1, 1), false) }
    check(must { try empty.preview(file) }.kind == .empty, "지운 것만 남은 폰은 빈 폰")
    check(throwsError { _ = try phone.preview(Data("{".utf8)) } && throwsError { _ = try phone.preview(Data(#"{"version":99}"#.utf8)) }, "못 읽는 파일")

    // 마지막 내보내기: 옛 꼴도 읽힌다
    let was = try? JSONDecoder().decode(Store.ExportInfo.self, from: Data(#"{"at":1,"counts":{"chapters":11,"memos":0,"highlights":0}}"#.utf8))
    check(was?.counts.chapters == 11 && was?.position == nil, "옛 last-export.json")
    must { try phone.didExport() }
    check(phone.lastExport?.position?.text == "창세기 11장까지" && phone.lastExport?.position?.read == 11, "내보낼 때의 자리")
}

// MARK: 지운 것이 있을 때의 빠지는 수와 안내 글
do {
    let none = Records.Counts()
    let keepText = "합치면 양쪽에 있는 것이 모두 남아요.\n같은 메모를 서로 다르게 고쳤으면 둘 다 남겨요."
    let goneText = "이 폰에서 나중에 지운 것은 합쳐도 돌아오지 않아요.\n되찾으려면 백업 것만 남기기를 누르세요."
    let mixText = "합치면 양쪽 것을 모으고, 나중에 지운 것은 빼요.\n같은 메모를 서로 다르게 고쳤으면 둘 다 남겨요."
    let lineText = "합치면 양쪽 것을 모으고, 나중에 지운 것은 빼요.\n메모가 다르면 둘 다, 한 줄이 다르면 나중 것을 남겨요."
    set(hour: 12, day: 1)
    // 내보낸 뒤 이 폰에서 하나 지움: 메모, 칠, 한 줄, 읽음
    let kinds: [(String, (Store) throws -> Void, (Store) throws -> Void, Records.Counts, Int)] = [
        ("메모", { _ = try $0.addMemo([Ref(1, 1, 1)], "남긴 말") }, { try $0.setMemo($0.records.memos.keys.first!, deleted: true) },
         Records.Counts(chapters: 0, memos: 1, highlights: 0), 0),
        ("칠", { try $0.paint([Ref(1, 1, 1)]) }, { try $0.erase([Ref(1, 1, 1)]) }, Records.Counts(chapters: 0, memos: 0, highlights: 1), 0),
        ("한 줄", { try $0.setLine(Ref(1, 1, 1), "한 줄") }, { try $0.setLine(Ref(1, 1, 1), "") }, none, 1),
        ("읽음", { try $0.setRead(ChapterRef(1, 1), true) }, { try $0.setRead(ChapterRef(1, 1), false) },
         Records.Counts(chapters: 1, memos: 0, highlights: 0), 0),
    ]
    for (i, kind) in kinds.enumerated() {
        let (name, make, remove, counts, lineCount) = kind
        let s = open("gone\(i)")
        must { try make(s) }
        let file = must { try s.export() }
        tick()
        must { try remove(s) }
        let p = must { try s.preview(file) }
        check(p.kind != .same && p.droppedKeepingMine == counts && p.droppedLinesKeepingMine == lineCount, "\(name) 지움: 이 폰 것만")
        check(p.droppedKeepingBackup == none && p.droppedLinesKeepingBackup == 0, "\(name) 지움: 백업 것만")
        let before = s.records.content
        must { try s.importBackup(file) }
        check(s.records.content == before, "\(name) 지움: 합쳐도 산 내용 그대로")
        must { try s.importBackup(file, backupOnly: true) }
        check(s.records.content != before, "\(name) 지움: 백업 것만 남기면 돌아옴")
        // 폰이 비면 empty로 갈리므로 안내 글은 남는 것이 있는 폰에서 본다
        let t = open("goneT\(i)")
        must { try make(t); try t.paint([Ref(2, 2, 2)]) }
        let other = must { try t.export() }
        tick()
        must { try remove(t) }
        check(must { try t.preview(other) }.guide == goneText, "\(name) 지움: 안내 글")
        // 거꾸로: 백업 쪽에서 나중에 지움
        let here = open("goneH\(i)"), there = open("goneB\(i)")
        must { try make(here); try here.paint([Ref(2, 2, 2)]) }
        must { try there.importBackup(here.export(), backupOnly: true) }
        tick()
        must { try remove(there) }
        let back = must { try here.preview(there.export()) }
        check(back.droppedKeepingBackup == counts && back.droppedLinesKeepingBackup == lineCount && back.droppedKeepingMine == none
              && back.droppedLinesKeepingMine == 0, "\(name) 백업에서 지움: 수")
        check(back.guide == mixText, "\(name) 백업에서 지움: 안내 글")
    }
    // 같은 절의 한 줄이 다름: 양쪽 1개, 폰이 더 새것이어도 "지운 것" 글이 아니다
    let l1 = open("guideL1"), l2 = open("guideL2")
    must { try l1.setLine(Ref(1, 1, 1), "폰의 줄") }
    tick()
    must { try l2.setLine(Ref(1, 1, 1), "백업의 줄") }
    for (mine, theirs, name) in [(l1, l2, "폰이 옛것"), (l2, l1, "폰이 새것")] {
        let p = must { try mine.preview(theirs.export()) }
        check(p.droppedLinesKeepingMine == 1 && p.droppedLinesKeepingBackup == 1 && p.guide == lineText, "한 줄이 다름: \(name)")
    }
    // 메모를 폰에서만 고침: 옛 판은 빠지는 것이 아니다
    let m = open("guideM"), n = open("guideN")
    must { _ = try m.addMemo([Ref(1, 1, 1)], "처음") }
    let id = m.records.memos.keys.first!
    must { try n.importBackup(m.export(), backupOnly: true) }
    let old = must { try n.export() }
    tick()
    must { try m.editMemo(id, text: "폰에서 고침") }
    let only = must { try m.preview(old) }
    check(only.droppedKeepingMine == none && only.droppedKeepingBackup.memos == 1 && only.guide == keepText, "폰에서만 고친 메모")
    // 양쪽에서 따로 고침
    tick()
    must { try n.editMemo(id, text: "백업에서 고침") }
    let both = must { try m.preview(n.export()) }
    check(both.droppedKeepingMine.memos == 1 && both.droppedKeepingBackup.memos == 1 && both.guide == keepText, "따로 고친 메모")
    // 하루 분량만 다름
    let d1 = open("guideD1"), d2 = open("guideD2")
    must { try d1.paint([Ref(1, 1, 1)]); try d2.importBackup(d1.export(), backupOnly: true); try d2.setPerDay(3) }
    check(must { try d1.preview(d2.export()) }.guide == "하루에 읽을 분량만 달라요.\n이 폰은 1장, 백업은 3장, 합치면 3장이에요.", "하루 분량만 다름")
    // 이 폰에서 나중에 정함: 합치면 이 폰의 수
    let d3 = open("guideD3"), d4 = open("guideD4")
    must { try d4.setPerDay(3) }
    tick()
    must { try d3.setPerDay(2) }
    check(must { try d3.preview(d4.export()) }.guide == "하루에 읽을 분량만 달라요.\n이 폰은 2장, 백업은 3장, 합치면 2장이에요.", "하루 분량만 다름: 폰이 나중")
}

// MARK: 되살리기 되돌리기 파일과 가져온 파일의 꼴
do {
    set(hour: 12, day: 1)
    let s = open("aside"), o = open("asideO")
    must { try s.paint([Ref(1, 1, 1)]); try o.paint([Ref(1, 1, 2)]) }
    tick()
    let file = must { try o.export() }
    let before = s.records
    must { try s.importBackup(file) }
    let after = s.records
    let main = dir("aside").appendingPathComponent("records.json")
    must { try fm.removeItem(at: main); try fm.createDirectory(at: main, withIntermediateDirectories: true)
           try Data().write(to: main.appendingPathComponent("x")) }
    check(throwsError { try s.undoRestore() } && s.records == after && s.canUndoRestore, "쓰기에 실패하면 되돌리기가 남음")
    must { try fm.removeItem(at: main); try s.undoRestore() }
    check(s.records == before && !s.canUndoRestore, "다시 누르면 되돌아감")
    let aside = dir("aside").appendingPathComponent("before-restore.aside")
    must { try Data("{}".utf8).write(to: aside) }
    _ = open("aside")
    check(!fm.fileExists(atPath: aside.path), "남은 옆 파일은 열 때 지움")

    func refusal(_ text: String) -> StoreError? {
        do { _ = try s.preview(Data(text.utf8)); return nil } catch { return error as? StoreError }
    }
    func newer(_ e: StoreError?) -> Bool { if case .newerVersion? = e { return true }; return false }
    func invalid(_ e: StoreError?) -> Bool { if case .invalid? = e { return true }; return false }
    check(newer(refusal(#"{"version":99,"savedAt":0,"records":{}}"#)), "새 판의 백업")
    check(invalid(refusal(#"{"version":99}"#)) && invalid(refusal(#"{"version":2,"name":"x"}"#))
          && invalid(refusal(#"{"version":2,"savedAt":1,"records":[]}"#)), "판 번호만 있는 다른 JSON")

    // 본문에서 없어진 절: 메모 표시는 남은 마지막 절에
    var r = Records()
    r.memos["a"] = Memo(at: 1, off: false, created: 1, text: "글", verses: [Ref(1, 1, 1), Ref(1, 1, 5)], rev: "r", history: [])
    check(verseMarks(book: 1, chapter: 1, records: r, present: [1, 2, 3]) == [1: [.memo]], "남은 마지막 절")
    check(verseMarks(book: 1, chapter: 1, records: r, present: [2, 3]).isEmpty, "남은 절이 없으면 표시 없음")
    check(verseMarks(book: 1, chapter: 1, records: r) == [5: [.memo]], "절 목록 없이는 끝 절")
}

// MARK: 되돌리기가 새로 쓴 글을 덮지 않는다
do {
    set(hour: 12, day: 1)
    let s = open("undo-line")
    let v = Ref(8, 1, 16)
    must { try s.setLine(v, "옛 글"); try s.setLine(v, ""); try s.restoreLine(v, "옛 글") }
    check(s.line(v) == "옛 글", "한 줄 지움 → 되돌림이면 살아남")
    must { try s.setLine(v, ""); try s.setLine(v, "새 글"); try s.restoreLine(v, "옛 글") }
    check(s.line(v) == "새 글", "한 줄 지움 → 새로 씀 → 되돌림이면 새 글")

    var gone = must { try s.erase([v]) }
    check(gone == [v], "함께 지운 한 줄의 절")
    must { try s.paint([v]); try s.unerase([v], lines: gone) }
    check(s.line(v) == "새 글", "칠 지움 → 칠함 → 되돌림이면 한 줄 살아남")
    gone = must { try s.erase([v]) }
    must { try s.paint([v]); try s.setLine(v, "셋째"); try s.unerase([v], lines: gone) }
    check(s.line(v) == "셋째", "칠 지움 → 칠함 → 새 한 줄 → 되돌림이면 새 글")
    gone = must { try s.erase([v]) }
    must { try s.paint([v]); try s.erase([v]); try s.unerase([v], lines: gone) }      // 칠하기를 되돌려 다시 지운 뒤
    check(s.line(v) == "셋째", "다시 지운 뒤에 되돌려도 한 줄 살아남")
    must { try s.setLine(v, "") }
    gone = must { try s.erase([v]) }
    must { try s.unerase([v], lines: gone) }
    check(gone.isEmpty && s.line(v) == nil && s.highlighted.contains(v), "먼저 지운 한 줄은 칠을 되돌려도 안 살아남")
}

// MARK: "…까지 모두 읽음으로"를 누른 날의 오늘 몫
do {
    set(hour: 12, day: 1)
    let s = open("through")
    func c(_ n: Int) -> ChapterRef { ChapterRef(1, n) }
    must { try s.correctPosition(through: c(11)) }
    let before = s.today()
    check(before.chapters == [c(12)] && !before.doneToday, "오늘은 12장")
    let undo = must { try s.readThrough(c(20)) }
    check(s.today().chapters == [c(21)] && !s.today().doneToday, "안 읽고 20장까지 → 오늘은 21장, 안 끝남")
    must { try s.undo(undo) }
    check(s.today() == before && s.readCount == 11, "되돌리면 누르기 전과 같음")
    tick(); must { try s.setRead(c(12), true); try s.readThrough(c(20)) }
    check(s.today().chapters == [c(12)] && s.today().doneToday, "12장을 읽은 뒤 20장까지 → 끝남 그대로")

    let two = open("through2")
    must { try two.correctPosition(through: c(11)); try two.setPerDay(2); try two.setRead(c(12), true); try two.readThrough(c(20)) }
    check(two.today().chapters == [c(12), c(21)] && two.today().unread == [c(21)], "하루 2장에 하나 읽고 → 읽은 것과 21장")
}

// MARK: 찾기: 장은 있고 절이 없다
do {
    let t = must { try Scripture(data: fakeBible()) }
    let r = Query.search("창 1:99", in: t)
    check(r.place == .outOfRange(book: 1) && r.shortChapter == ChapterRef(1, 1) && r.lastVerse == 20, "없는 절: 그 장의 절 수")
    check(Query.search("창 99", in: t).shortChapter == nil && Query.search("창 1:99", in: nil).shortChapter == nil, "없는 장과 본문 없음")
}

// MARK: 시간 재기
if CommandLine.arguments.contains("--perf") {
    func ms(_ name: String, _ body: () -> Void) {
        let times = (0..<5).map { _ -> Double in
            let t = Date(); body(); return Date().timeIntervalSince(t) * 1000
        }.sorted()
        print(String(format: "  %@: 중간값 %.0f ms (5번, %.0f~%.0f)", name as NSString, times[2], times[0], times[4]))
    }
    time = Date()
    var r = Records()
    for c in Canon.chapters { r.reads[c.key] = Flag(at: 1, off: false) }
    for i in 0..<3000 { r.highlights[Ref(1 + i % 66, 1, 1 + i / 66).key] = Flag(at: 1, off: false) }
    for i in 0..<500 {
        r.memos["m\(i)"] = Memo(at: 1, off: false, created: 1, text: String(repeating: "메모 글입니다. ", count: 30),
                                verses: [Ref(1 + i % 66, 1, 1), Ref(1 + i % 66, 1, 3)], rev: "r\(i)", history: [])
    }
    struct F: Encodable { let version = 1, savedAt = 1; let records: Records }
    let seed = open("perf")
    must { try seed.importBackup(JSONEncoder().encode(F(records: r))) }
    print("PC 값이며 아이폰 값이 아님. 기록 파일 \(must { try seed.export() }.count / 1024) KB")
    ms("기록 열기") { _ = open("perf") }
    var n = 0
    ms("기록 저장(칠 하나, 사본 포함)") { n += 1; must { try seed.paint([Ref(2, 2, n)]) } }
    let data = realPath.map { p in must { try Data(contentsOf: URL(fileURLWithPath: p)) } } ?? fakeBible(verses: 26)
    var t = text
    ms(realPath == nil ? "본문 열기(가짜)" : "본문 열기(진짜)") { t = must { try Scripture(data: data) } }
    ms("낱말 찾기(흔함)") { _ = t.search(realPath == nil ? "가짜" : "하나님") }
    ms("한 글자 찾기") { _ = t.search(realPath == nil ? "글" : "하") }
    ms("낱말 찾기(없는 말)") { _ = t.search("컴퓨터") }
    ms("자리 찾기") { _ = t.search("룻 1:16") }
}

try? fm.removeItem(at: root)
print("통과 \(passed), 실패 \(failed)")
exit(failed == 0 ? 0 : 1)
