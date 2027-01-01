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

    /// "백업에만 있는 메모 2개, 칠한 절 2곳이 빠져요". only는 "백업에만"이나 "이 폰에만".
    static func droppedText(_ counts: Counts, lines: Int, only: String) -> String {
        let parts = [(counts.chapters, "읽은 장", "개"), (counts.memos, "메모", "개"),
                     (counts.highlights, "칠한 절", "곳"), (lines, "한 줄", "개")]
            .filter { $0.0 > 0 }.map { "\($0.1) \($0.0)\($0.2)" }
        guard let last = parts.last else { return "빠지는 것이 없어요" }
        return "\(only) 있는 \(parts.joined(separator: ", "))\(last.hasSuffix("개") ? "가" : "이") 빠져요"
    }
}
