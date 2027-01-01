import Foundation

/// 모든 기록 항목: 바뀐 시각(정수 밀리초)과 지움/꺼짐 상태. 지운 항목도 없애지 않는다(옛 백업이 못 되살리게).
protocol Item: Codable, Equatable {
    var at: Int { get }
    var off: Bool { get }
}

struct Flag: Item { var at: Int; var off: Bool }                                  // 칠, 읽음
struct Line: Item { var at: Int; var off: Bool; var text: String }                // 한 줄
struct Memo: Item {
    var at: Int; var off: Bool; var created: Int; var text: String; var verses: [Ref]
    var rev: String          // 이 내용의 판
    var history: [String]    // 거쳐 온 판(정렬). 옛 판인지 양쪽에서 따로 고쳤는지 이것으로 가른다

    /// 정해진 값(FNV-1a): 같은 부모에서 같게 고치면 같은 판이다
    static func revision(_ parent: String, _ text: String, _ verses: [Ref]) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in "\(parent)\u{1}\(text)\u{1}\(verses.map(\.key).joined(separator: ","))".utf8 {
            h = (h ^ UInt64(b)) &* 0x100_0000_01b3
        }
        return String(h, radix: 16)
    }

    /// 같은 id의 두 메모. copy는 양쪽에서 따로 고쳐 갈라진 다른 쪽.
    static func join(_ x: Memo, _ y: Memo) -> (keep: Memo, copy: Memo?) {
        var keep = Records.newer(x, y), copy: Memo? = nil
        var seen = Set(x.history).union(y.history)
        if x.rev != y.rev {
            let xAfter = x.history.contains(y.rev), yAfter = y.history.contains(x.rev)
            if x.text == y.text && x.verses == y.verses {
                seen.formUnion([x.rev, y.rev])
            } else if xAfter != yAfter {
                // 한쪽만 고침: 내용은 뒤 판, 지움/되살림은 늦은 쪽
                let late = keep
                keep = xAfter ? x : y
                if late.at > keep.at { keep.at = late.at; keep.off = late.off }
            } else {
                copy = keep == x ? y : x
                seen.insert(copy!.rev)   // 옛 백업을 다시 가져와도 또 갈라지지 않게
            }
        }
        seen.remove(keep.rev)
        keep.history = seen.sorted()
        return (keep, copy)
    }
}
struct PlanSetting: Item { var at: Int; var off: Bool; var perDay: Int }
struct DayPlan: Item { var at: Int; var off: Bool; var day: String; var chapters: [String] } // 그날의 몫. off면 다시 셈

struct Records: Codable, Equatable {
    var highlights: [String: Flag] = [:]   // "권.장.절"
    var lines: [String: Line] = [:]        // "권.장.절"
    var memos: [String: Memo] = [:]        // id
    var reads: [String: Flag] = [:]        // "권.장"
    var plan: PlanSetting?
    var today: DayPlan?

    static let maxAt = 1 << 53
    static let perDayRange = 1...10

    var isValid: Bool {
        func ok<T: Item>(_ items: some Sequence<T>) -> Bool { items.allSatisfy { (0...Self.maxAt).contains($0.at) } }
        return ok(highlights.values) && ok(lines.values) && ok(memos.values) && ok(reads.values)
            && ok([plan].compactMap { $0 }) && ok([today].compactMap { $0 })
            && highlights.keys.allSatisfy { Ref(key: $0) != nil }
            && lines.keys.allSatisfy { Ref(key: $0) != nil }
            && reads.keys.allSatisfy { ChapterRef(key: $0) != nil }
            && memos.values.allSatisfy { $0.verses.allSatisfy(\.isValid) }
            && (plan.map { Self.perDayRange.contains($0.perDay) } ?? true)
            && (today.map { $0.chapters.allSatisfy { ChapterRef(key: $0) != nil } } ?? true)
    }

    /// 항목마다 늦은 것이 남는다. 시각이 같으면 꺼진 쪽, 그다음 인코딩 순. 그래서 A+B = B+A.
    static func newer<T: Item>(_ a: T, _ b: T) -> T {
        if a.at != b.at { return a.at > b.at ? a : b }
        if a.off != b.off { return a.off ? a : b }
        if a == b { return a }
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        let x = (try? e.encode(a)) ?? Data(), y = (try? e.encode(b)) ?? Data()
        return x.lexicographicallyPrecedes(y) ? b : a
    }

    /// 갈라진 메모의 사본 id는 "원래id~판"이라 A+B = B+A, 두 번 가져와도 그대로
    private static func mergedMemos(_ a: [String: Memo], _ b: [String: Memo]) -> [String: Memo] {
        var out = a
        var work = b.map { ($0.key, $0.value) }
        while let (id, memo) = work.popLast() {
            guard let mine = out[id] else { out[id] = memo; continue }
            let (keep, copy) = Memo.join(mine, memo)
            out[id] = keep
            if let copy { work.append(("\(id)~\(copy.rev)", copy)) }
        }
        return out
    }

    struct Counts: Codable, Equatable { var chapters = 0, memos = 0, highlights = 0 }

    var counts: Counts {
        Counts(chapters: reads.values.filter { !$0.off }.count, memos: memos.values.filter { !$0.off }.count,
               highlights: highlights.values.filter { !$0.off }.count)
    }

    /// 여기(반대쪽)에는 살아 있는데 side만 남기면 없는 수. 메모는 판으로 센다(따로 고친 것도 빠지는 것).
    /// side의 산 메모가 거쳐 온 판은 빠지는 것이 아니다.
    func dropped(keeping side: Records) -> Counts {
        let kept = side.memos.values.filter { !$0.off }
        let revs = Set(kept.map(\.rev) + kept.flatMap(\.history))
        return Counts(chapters: reads.filter { !$0.value.off && side.reads[$0.key]?.off != false }.count,
                      memos: memos.values.filter { !$0.off && !revs.contains($0.rev) }.count,
                      highlights: highlights.filter { !$0.value.off && side.highlights[$0.key]?.off != false }.count)
    }

    func merged(with o: Records) -> Records {
        func one<T: Item>(_ a: T?, _ b: T?) -> T? {
            guard let a else { return b }
            guard let b else { return a }
            return Records.newer(a, b)
        }
        var r = self
        r.highlights.merge(o.highlights, uniquingKeysWith: Records.newer)
        r.lines.merge(o.lines, uniquingKeysWith: Records.newer)
        r.memos = Self.mergedMemos(memos, o.memos)
        r.reads.merge(o.reads, uniquingKeysWith: Records.newer)
        for (k, l) in r.lines where !l.off {
            if let h = r.highlights[k], h.off, l.at <= h.at { r.lines[k] = Line(at: h.at, off: true, text: l.text) }
            else if let h = r.highlights[k], h.off { r.highlights[k] = Flag(at: l.at, off: false) }
        }
        r.plan = one(plan, o.plan)
        r.today = one(today, o.today)
        return r
    }
}
