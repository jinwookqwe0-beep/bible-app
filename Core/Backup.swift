import Foundation

/// 백업 파일과 이 폰의 기록을 견주는 셈. 기록의 꼴과 합치기 규칙은 Records 그대로다.
enum RestoreCase: Equatable {
    case empty          // 이 폰에 살아 있는 것이 없다: 백업 것을 그대로 들인다(backupOnly)
    case same           // 살아 있는 내용이 같다: 아무것도 안 바꾼다
    case differ         // 견주어 고른다

    /// 둘 다 비었고 하루 분량도 같으면 "같아요"가 먼저다
    static func of(mine: Records, backup: Records) -> RestoreCase {
        let here = mine.content
        if here == backup.content { return .same }
        return here.isEmpty ? .empty : .differ
    }
}

extension Records {
    /// 살아 있는 내용: 읽은 장, 칠한 절, 한 줄의 글, 메모의 글과 절, 하루 분량
    struct Content: Equatable {
        let reads, highlights: Set<String>
        let lines: [String: String]
        let memos: [String]
        let perDay: Int
        var isEmpty: Bool { reads.isEmpty && highlights.isEmpty && lines.isEmpty && memos.isEmpty }
        /// 하루 분량만 빼고 같음
        func sameItems(as o: Content) -> Bool { reads == o.reads && highlights == o.highlights && lines == o.lines && memos == o.memos }
    }

    var content: Content {
        Content(reads: Set(reads.filter { !$0.value.off }.keys),
                highlights: Set(highlights.filter { !$0.value.off }.keys),
                lines: lines.filter { !$0.value.off }.mapValues(\.text),
                memos: memos.values.filter { !$0.off }.map { $0.verses.map(\.key).joined(separator: ",") + "\u{1}" + $0.text }.sorted(),
                perDay: plan?.perDay ?? 1)
    }

    /// 기록에서 가장 늦게 바뀐 때("바뀐 때"). 아무것도 없으면 nil.
    var lastChange: Int? {
        let all = [highlights.values.map(\.at), lines.values.map(\.at), memos.values.map(\.at), reads.values.map(\.at),
                   [plan?.at, today?.at].compactMap { $0 }]
        return all.joined().max()
    }

    /// side만 남기면 합친 결과(self)에서 빠지는 한 줄 수. 글이 다른 한 줄도 빠지는 것이다.
    func droppedLines(keeping side: Records) -> Int {
        let kept = side.content.lines
        return content.lines.filter { kept[$0.key] != $0.value }.count
    }

    /// 고르는 화면의 안내 글. 시안의 글은 합쳐서 빠지는 것이 없을 때만 참이다.
    static func guideText(mine: Records, backup: Records) -> String {
        let here = mine.content, there = backup.content, merged = mine.merged(with: backup)
        let split = "같은 메모를 서로 다르게 고쳤으면 둘 다 남겨요."
        if here.sameItems(as: there) { return "하루에 읽을 분량만 달라요.\n이 폰은 \(here.perDay)장, 백업은 \(there.perDay)장, 합치면 \(merged.content.perDay)장이에요." }
        func kept(_ side: Records) -> Bool { side.dropped(keeping: merged) == Counts() && side.droppedLines(keeping: merged) == 0 }
        if kept(mine) && kept(backup) { return "합치면 양쪽에 있는 것이 모두 남아요.\n" + split }
        // 이 폰에 아예 없는 것. 한 줄은 글만 다른 것(더 옛 글)을 치지 않는다.
        let gone = backup.dropped(keeping: mine) != Counts() || there.lines.keys.contains { here.lines[$0] == nil }
        if merged.content.sameItems(as: here) && gone {
            return "이 폰에서 나중에 지운 것은 합쳐도 돌아오지 않아요.\n되찾으려면 백업 것만 남기기를 누르세요."
        }
        let clash = here.lines.contains { there.lines[$0.key] != nil && there.lines[$0.key] != $0.value }
        return "합치면 양쪽 것을 모으고, 나중에 지운 것은 빼요.\n" + (clash ? "메모가 다르면 둘 다, 한 줄이 다르면 나중 것을 남겨요." : split)
    }

    /// "백업에만 있는 메모 2개, 칠한 절 2곳이 빠져요". only는 "백업에만"이나 "이 폰에만".
    static func droppedText(_ counts: Counts, lines: Int, only: String) -> String {
        let parts = [(counts.chapters, "읽은 장", "개"), (counts.memos, "메모", "개"),
                     (counts.highlights, "칠한 절", "곳"), (lines, "한 줄", "개")]
            .filter { $0.0 > 0 }.map { "\($0.1) \($0.0)\($0.2)" }
        guard let last = parts.last else { return "빠지는 것이 없어요" }
        return "\(only) 있는 \(parts.joined(separator: ", "))\(last.hasSuffix("개") ? "가" : "이") 빠져요"
    }
}
