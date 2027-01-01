import Foundation

/// 절 메뉴와 메모의 셈: 복사 글, 한 줄이 걸리는 절, 새로 칠한 절, 메모 고르기와 날짜 글.
/// 장 칸을 길게 눌렀을 때 하는 일
struct ChipAction: Equatable {
    enum Kind: Equatable { case only, through, unread }
    let kind: Kind
    let title: String       // 메뉴 글
    let done: String        // 바꾼 뒤의 띠 글

    /// 안 읽은 장: "14장만 읽음으로", "14장까지 모두 읽음으로"(1장은 "1장 읽음으로" 하나). 읽은 장: "안 읽음으로".
    static func list(_ c: ChapterRef, isRead: Bool) -> [ChipAction] {
        let n = "\(c.chapter)\(Canon.books[c.book - 1].unit)"
        if isRead { return [ChipAction(kind: .unread, title: "안 읽음으로", done: "\(n)을 안 읽음으로 바꿨어요")] }
        let only = ChipAction(kind: .only, title: c.chapter == 1 ? "\(n) 읽음으로" : "\(n)만 읽음으로", done: "\(n)을 읽음으로 바꿨어요")
        if c.chapter == 1 { return [only] }
        return [only, ChipAction(kind: .through, title: "\(n)까지 모두 읽음으로", done: "\(n)까지 읽음으로 바꿨어요")]
    }
}

/// "룻기는", "요한복음은"
func withTopic(_ word: String) -> String {
    let last = word.unicodeScalars.last?.value ?? 0
    return word + ((0xAC00...0xD7A3).contains(last) && (last - 0xAC00) % 28 != 0 ? "은" : "는")
}

enum VerseActions {
    /// 고른 절의 글(빈칸 하나로), 줄바꿈, "룻기 1:2, 4–5"
    static func copyText(_ c: ChapterRef, _ selection: VerseSelection, text: (Int) -> String?) -> String {
        selection.sorted.compactMap(text).joined(separator: " ")
            + "\n\(Canon.books[c.book - 1].name) \(selection.label(chapter: c.chapter))"
    }

    /// 한 줄이 있는 마지막 절, 하나도 없으면 고른 마지막 절
    static func lineTarget(_ selected: [Int], hasLine: (Int) -> Bool) -> Int? {
        let sorted = selected.sorted()
        return sorted.last(where: hasLine) ?? sorted.last
    }

    /// 앞뒤 빈칸은 떼고 줄바꿈은 빈칸으로
    static func cleanLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}

extension Store {
    /// 칠하고 이번에 새로 칠한 절만 돌려준다(되돌리기는 이것만 지운다)
    func paintNew(_ refs: [Ref]) throws -> [Ref] {
        let before = Set(highlighted)
        try paint(refs)
        return refs.filter { !before.contains($0) }
    }

    /// 그 절에 걸린 지우지 않은 메모. 고친 때가 최근인 것부터.
    func memos(on ref: Ref) -> [(id: String, memo: Memo)] {
        records.memos.filter { !$0.value.off && $0.value.verses.contains(ref) }
            .map { (id: $0.key, memo: $0.value) }
            .sorted { $0.memo.at != $1.memo.at ? $0.memo.at > $1.memo.at : $0.id < $1.id }
    }
}

/// 메모 날짜. 하루는 새벽 4시에 바뀐다. at은 1970년부터의 밀리초.
enum MemoDate {
    private static func parts(_ date: Date, _ calendar: Calendar) -> DateComponents {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = calendar.timeZone
        let shifted = g.date(byAdding: .hour, value: -Store.dayStartHour, to: date) ?? date
        return g.dateComponents([.year, .month, .day, .weekday], from: shifted)
    }

    private static func date(_ at: Int) -> Date { Date(timeIntervalSince1970: Double(at) / 1000) }

    /// "오늘", "3월 7일", "2026년 3월 7일"
    static func short(_ at: Int, now: Date, calendar: Calendar) -> String {
        let d = parts(date(at), calendar), today = parts(now, calendar)
        if d.year == today.year && d.month == today.month && d.day == today.day { return "오늘" }
        let day = "\(d.month!)월 \(d.day!)일"
        return d.year == today.year ? day : "\(d.year!)년 \(day)"
    }

    /// 같은 날(새벽 4시 기준)인지 가르는 값
    static func day(_ at: Int, calendar: Calendar) -> Int {
        let d = parts(date(at), calendar)
        return d.year! * 10000 + d.month! * 100 + d.day!
    }

    /// 목록의 머리: "3월", 지난해부터는 "2026년 12월"
    static func month(_ at: Int, now: Date, calendar: Calendar) -> String {
        let d = parts(date(at), calendar)
        return d.year == parts(now, calendar).year ? "\(d.month!)월" : "\(d.year!)년 \(d.month!)월"
    }

    /// "3월 13일 토요일"
    static func long(_ at: Int, calendar: Calendar) -> String {
        let d = parts(date(at), calendar)
        return "\(d.month!)월 \(d.day!)일 \(["일", "월", "화", "수", "목", "금", "토"][d.weekday! - 1])요일"
    }
}
