import Foundation

/// 이어 읽은 자리: 처음부터 센 첫 안 읽은 장의 바로 앞 장. 처음 화면, 설정, 백업, 되살리기, 견주기가 같이 쓴다.
struct Position: Equatable {
    let last: ChapterRef?       // 창세기 1장을 안 읽었으면 nil
    let read: Int               // 그 권에서 읽은 장 수

    var book: Int { last?.book ?? 1 }
    var ratio: Double { Double(read) / Double(Canon.books[book - 1].chapters) }

    /// "창세기 11장까지", "시편 62편까지", "아직 없음", "모두 읽음"
    var text: String {
        guard let last else { return "아직 없음" }
        return last == Canon.chapters.last ? "모두 읽음" : Canon.title(last) + "까지"
    }

    /// 남은 장을 하루 perDay장씩 읽을 때
    static func span(left: Int, perDay: Int) -> String {
        if left == 0 { return "모두 읽었어요" }
        let days = (left + perDay - 1) / perDay
        let months = max(1, Int((Double(days) / 30.44).rounded()))
        let parts = [months / 12 > 0 ? "\(months / 12)년" : nil, months % 12 > 0 ? "\(months % 12)개월" : nil]
        return "남은 \(PlanLayout.number(left))장을 약 \(parts.compactMap { $0 }.joined(separator: " "))에 읽어요"
    }

    /// through까지 읽었을 때 시작할 장. 다 읽었으면 nil.
    static func next(after through: ChapterRef?) -> ChapterRef? {
        let i = (through.flatMap { Canon.indexOfChapter[$0] } ?? -1) + 1
        return i < Canon.chapters.count ? Canon.chapters[i] : nil
    }

    /// 읽은 곳을 고르는 화면의 아래 단추. through는 마지막으로 읽었다고 고른 장.
    static func startButton(through: ChapterRef?, fix: Bool) -> String {
        guard let next = next(after: through) else { return fix ? "모두 읽은 것으로 바꾸기" : "모두 읽은 것으로 시작" }
        return Canon.title(next) + (fix ? "부터 읽기" : "부터 시작")
    }
}

/// 읽은 곳을 고르는 동안의 상태: 손댄 적 없음, 장을 고름, 고른 것을 풀었음. 여기서는 아무것도 저장하지 않는다.
struct PositionPick: Equatable {
    let fix: Bool                       // 설정의 "읽은 곳 고치기"(아니면 처음 켰을 때)
    let opening: ChapterRef?            // 열 때 이어 읽은 자리(처음 켰을 때는 nil)
    private(set) var touched = false
    private(set) var chosen: ChapterRef?

    init(fix: Bool, opening: ChapterRef? = nil) {
        self.fix = fix
        self.opening = opening
    }

    /// 고른 장을 다시 누르면 풀린다. 열 때의 테두리는 고른 것이 아니다.
    mutating func tap(_ c: ChapterRef) {
        chosen = chosen == c ? nil : c
        touched = true
    }

    /// 테두리를 두르고, 여기까지 읽은 것으로 보이는 장
    var through: ChapterRef? { touched ? chosen : opening }

    /// 고치기에서 손대지 않았으면 실제 읽음(건너뛰어 읽은 뒤쪽 장 포함)
    func shows(_ c: ChapterRef, real: (ChapterRef) -> Bool) -> Bool {
        if fix && !touched { return real(c) }
        guard let through, let i = Canon.indexOfChapter[c], let end = Canon.indexOfChapter[through] else { return false }
        return i <= end
    }

    /// 고치기에서 아무것도 안 누르고 단추를 누르면 바꾸지 않고 닫는다
    var saves: Bool { touched || !fix }
}

extension Records {
    var position: Position {
        func read(_ c: ChapterRef) -> Bool { reads[c.key]?.off == false }
        let last = Canon.chapters.prefix(while: read).last
        let count = last.map { l in (1...Canon.books[l.book - 1].chapters).filter { read(ChapterRef(l.book, $0)) }.count }
        return Position(last: last, read: count ?? 0)
    }
}

/// 백업한 때. MemoDate와 달리 하루를 달력 날짜로 가른다. at은 1970년부터의 밀리초.
enum BackupTime {
    /// "오늘 오전 7:10", "어제 오후 10:40", "12월 28일", "2026년 12월 28일". short는 견주는 표(시각을 뺌).
    static func text(_ at: Int, now: Date, calendar: Calendar, short: Bool = false) -> String {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = calendar.timeZone
        let date = Date(timeIntervalSince1970: Double(at) / 1000)
        let c = g.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let today = g.isDate(date, inSameDayAs: now)
        if today || g.date(byAdding: .day, value: -1, to: now).map({ g.isDate(date, inSameDayAs: $0) }) == true {
            let half = (today ? "오늘 " : "어제 ") + (c.hour! < 12 ? "오전" : "오후")
            return short ? half : half + String(format: " %d:%02d", (c.hour! + 11) % 12 + 1, c.minute!)
        }
        let day = "\(c.month!)월 \(c.day!)일"
        return c.year == g.component(.year, from: now) ? day : "\(c.year!)년 \(day)"
    }

    /// 내보낼 파일 이름: "성경 백업 2027-01-01 0710.json"
    static func fileName(now: Date, calendar: Calendar) -> String {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = calendar.timeZone
        let c = g.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        return String(format: "성경 백업 %04d-%02d-%02d %02d%02d.json", c.year!, c.month!, c.day!, c.hour!, c.minute!)
    }

    /// 마지막으로 내보낸 때(없으면 처음 시작한 때)부터 2주가 지났는가
    static func due(lastExport: Int?, started: Int?, now: Int) -> Bool {
        (lastExport ?? started).map { now - $0 >= 14 * 86_400_000 } ?? false
    }
}
