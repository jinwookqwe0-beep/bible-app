import Foundation

/// 절 메뉴와 메모의 셈: 복사 글, 한 줄이 걸리는 절, 새로 칠한 절, 메모 고르기와 날짜 글.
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

    /// "3월 13일 토요일"
    static func long(_ at: Int, calendar: Calendar) -> String {
        let d = parts(date(at), calendar)
        return "\(d.month!)월 \(d.day!)일 \(["일", "월", "화", "수", "목", "금", "토"][d.weekday! - 1])요일"
    }
}
