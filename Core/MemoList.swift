import Foundation

/// 메모 탭의 목록 셈: 지우지 않은 메모와 칠한 절을 거르고, 묶고, 줄 세운다.
struct MemoItem: Equatable {
    let id: String?             // 메모의 id. 칠한 절이면 nil
    let refs: [Ref]             // 칠한 절 묶음은 한 장 안에서 이어진 절
    let text: String            // 메모 글, 또는 한 줄(없으면 빈 글)
    let at: Int
    var isMemo: Bool { id != nil }
}

struct MemoSection: Equatable {
    let title: String           // 최근 순은 달, 성경 순은 권 이름
    let book: Int?              // 성경 순의 머리에는 그 권의 알약
    var items: [MemoItem]
}

enum MemoList {
    enum Filter: Int { case all, memos, paints }

    /// "룻기 1:16–17". 여러 장에 걸리면 첫 장의 절만 적는다.
    static func title(_ refs: [Ref]) -> String {
        guard let first = refs.first else { return "" }
        var picked = VerseSelection()
        refs.filter { $0.book == first.book && $0.chapter == first.chapter }.forEach { picked.toggle($0.verse) }
        return "\(Canon.books[first.book - 1].name) \(picked.label(chapter: first.chapter))"
    }

    /// 같은 장에서 이어진 절이고 칠한 날이 같으면 한 항목. 한 줄이 있는 절에서 끊는다.
    static func paints(_ r: Records, calendar: Calendar) -> [MemoItem] {
        var out: [MemoItem] = []
        var group: [Ref] = [], line = "", at = 0, day = 0
        func flush() {
            if !group.isEmpty { out.append(MemoItem(id: nil, refs: group, text: line, at: at)) }
            group = []; line = ""; at = 0
        }
        let painted = r.highlights.compactMap { key, flag in flag.off ? nil : Ref(key: key).map { ($0, flag.at) } }
        for (ref, time) in painted.sorted(by: { $0.0 < $1.0 }) {
            let d = MemoDate.day(time, calendar: calendar)
            if let last = group.last,
               !line.isEmpty || last.book != ref.book || last.chapter != ref.chapter || last.verse + 1 != ref.verse || d != day {
                flush()
            }
            group.append(ref)
            day = d
            at = max(at, time)
            if let l = r.lines[ref.key], !l.off { line = l.text }
        }
        flush()
        return out
    }

    static func sections(_ r: Records, filter: Filter, bibleOrder: Bool, now: Date, calendar: Calendar) -> [MemoSection] {
        var items: [MemoItem] = []
        if filter != .paints {
            items += r.memos.filter { !$0.value.off && !$0.value.verses.isEmpty }
                .map { MemoItem(id: $0.key, refs: $0.value.verses, text: $0.value.text, at: $0.value.at) }
        }
        if filter != .memos { items += paints(r, calendar: calendar) }
        items.sort { a, b in
            let x = a.refs[0], y = b.refs[0]
            if bibleOrder, (x.book, x.chapter, x.verse) != (y.book, y.chapter, y.verse) { return x < y }
            if a.at != b.at { return a.at > b.at }
            if x != y { return x < y }
            return (a.id ?? "") < (b.id ?? "")
        }
        var out: [MemoSection] = []
        for item in items {
            let book = bibleOrder ? item.refs[0].book : nil
            let title = book.map { Canon.books[$0 - 1].name } ?? MemoDate.month(item.at, now: now, calendar: calendar)
            if out.last?.title == title { out[out.count - 1].items.append(item) }
            else { out.append(MemoSection(title: title, book: book, items: [item])) }
        }
        return out
    }
}
