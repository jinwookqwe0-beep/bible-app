import Foundation

/// 읽는 화면의 순수 계산: 낱말 단위 줄 배치(시안 도구.py의 flow), 칠 조각, 누른 자리, 고른 절.
/// 배치는 고른 절을 인자로 받지 않는다. 그래서 고르기로는 글이 밀리지 않는다.
enum PieceKind { case body, number }

enum MarkKind: Int, Comparable {
    case line, memo        // 표시 순서: 말풍선(한 줄)이 먼저, 쪽지(메모)가 다음
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

struct ReadMetrics {
    var lineHeight: Double = 34
    var gap: Double = 8          // 앞 절과 다음 절 번호 사이
    var numGap: Double = 3.5
    var zoom: Double = 1

    func tailWidth(_ marks: Int) -> Double { marks == 0 ? 0 : (22 + 30 * Double(marks - 1)) * zoom }
}

struct Flow {
    struct Word: Equatable { let verse: Int; let text: String; let x: Double; let line: Int }
    struct Number: Equatable { let verse: Int; let x: Double; let line: Int }
    struct Span: Equatable { let line: Int; var x0: Double; var x1: Double }
    struct Tail: Equatable { let x: Double; let line: Int; let marks: [MarkKind] }

    var words: [Word] = []
    var numbers: [Number] = []
    var spans: [Int: [Span]] = [:]
    var tails: [Int: Tail] = [:]
    var order: [Int] = []
    var lineCount = 1
    var ys: [Double] = [0]       // 줄마다 밑줄선의 y (첫 줄이 0)

    init(verses: [(number: Int, text: String)], width: Double, metrics m: ReadMetrics,
         marks: [Int: Set<MarkKind>] = [:], tight: Set<Int> = [], perLine: Bool = false,
         measure: (String, PieceKind) -> Double) {
        let space = measure(" ", .body)
        var x = 0.0, line = 0, extra = 0.0, ys = [0.0]
        // 줄 번호 × 줄 높이에 쌓인 틈을 더한다(이어서일 때는 틈이 없어 앞 판과 같다)
        func newLine(gap: Double = 0) { x = 0; line += 1; extra += gap; ys.append(Double(line) * m.lineHeight + extra) }
        for (n, raw) in verses {
            // 절마다 새 줄: 줄 높이의 0.32배만큼 더 내려간다. tight("상동")은 새 줄만 쓰고 벌리지 않는다.
            if perLine && x > 0 { newLine(gap: tight.contains(n) ? 0 : m.lineHeight * 0.32) }
            order.append(n)
            var words = raw.split(separator: " ").map(String.init)
            // 한 줄보다 긴 낱말(큰 글자)만 글자 단위로 끊는다
            let room = width - measure(String(n), .number) - m.numGap * m.zoom
            words = words.flatMap { w -> [String] in
                if measure(w, .body) <= room { return [w] }
                var parts: [String] = [""]
                for c in w {
                    if !parts[parts.count - 1].isEmpty && measure(parts[parts.count - 1] + String(c), .body) > room { parts.append("") }
                    parts[parts.count - 1].append(c)
                }
                return parts
            }
            for (j, word) in words.enumerated() {
                let w = measure(word, .body)
                let numberWidth = measure(String(n), .number) + m.numGap * m.zoom
                // tight("상동")은 앞 절에 묶어 보이게 절 사이를 벌리지 않는다
                var pre = j == 0 ? numberWidth + (x > 0 && !tight.contains(n) ? m.gap * m.zoom : 0) : 0
                if x > 0 && x + pre + w > width {
                    newLine()
                    pre = j == 0 ? numberWidth : 0
                }
                if j == 0 {
                    numbers.append(Number(verse: n, x: x + pre - numberWidth, line: line))
                    spans[n] = [Span(line: line, x0: x + pre - numberWidth, x1: 0)]
                }
                x += pre
                if spans[n]![spans[n]!.count - 1].line != line { spans[n]!.append(Span(line: line, x0: x, x1: 0)) }
                self.words.append(Word(verse: n, text: word, x: x, line: line))
                x += w
                spans[n]![spans[n]!.count - 1].x1 = x
                x += space
            }
            if let kinds = marks[n], !kinds.isEmpty, !words.isEmpty {
                let t = m.tailWidth(kinds.count)
                if x - space + t > width {
                    newLine()
                    tails[n] = Tail(x: 0, line: line, marks: kinds.sorted())
                    x = t + space
                } else {
                    tails[n] = Tail(x: x - space + 4, line: line, marks: kinds.sorted())
                    x += t
                }
            }
        }
        lineCount = line + 1
        self.ys = ys
    }

    /// 바로 다음 절도 같은 묶음(칠·고름)이고 같은 줄에서 이어지면 사이를 메운다
    func joined(_ verse: Int, in group: Set<Int>) -> [Span] {
        var out = spans[verse] ?? []
        guard let i = order.firstIndex(of: verse), i + 1 < order.count, group.contains(order[i + 1]),
              let next = spans[order[i + 1]]?.first, var last = out.last,
              next.line == last.line, tails[verse] == nil else { return out }
        last.x1 = next.x0
        out[out.count - 1] = last
        return out
    }

    enum Hit: Equatable { case verse(Int), mark(Int, MarkKind) }

    /// x, y는 배치 좌표. y는 첫 줄 밑줄선이 0. 표시를 절보다 먼저 본다(하나 44×34, 둘이면 각각 30×34).
    func hit(x: Double, y: Double, metrics m: ReadMetrics) -> Hit? {
        for n in order {
            guard let t = tails[n] else { continue }
            let cy = ys[t.line] - 6
            let half = t.marks.count > 1 ? 15.0 : 22.0
            for (i, k) in t.marks.enumerated() where abs(x - (t.x + (9 + 30 * Double(i)) * m.zoom)) <= half && abs(y - cy) <= 17 {
                return .mark(n, k)
            }
        }
        // 줄마다 (밑줄선 - 줄 높이의 7할)부터 한 줄 높이: 줄 사이에 안 눌리는 틈이 없다.
        // 절 사이를 벌린 곳은 가까운 줄이 받는다.
        let above = m.lineHeight * 0.7, below = m.lineHeight - above
        guard y >= -above, y < (ys.last ?? 0) + below else { return nil }
        var line = 0, nearest = Double.infinity
        for (i, base) in ys.enumerated() {
            let d = max(0, max(base - above - y, y - (base + below)))
            if d <= nearest { line = i; nearest = d }
        }
        var best: (distance: Double, verse: Int)?
        for n in order {
            for s in spans[n] ?? [] where s.line == line {
                let d = max(0, max(s.x0 - x, x - s.x1))
                if best == nil || d < best!.distance { best = (d, n) }
            }
        }
        guard let best, best.distance <= 12 else { return nil }
        return .verse(best.verse)
    }
}

extension Flow {
    /// 화면에 보이는 곳(배치 좌표 top~bottom)에서 읽던 자리.
    /// 위에서 처음으로 온전히 보이는 절, 없으면(긴 절, 큰 글자) 맨 위 줄의 절과 그 줄 첫 낱말.
    func anchor(top: Double, bottom: Double, metrics m: ReadMetrics) -> ReadAnchor? {
        let above = m.lineHeight * 0.7, below = m.lineHeight - above
        for n in order {
            guard let first = spans[n]?.first, let last = spans[n]?.last else { continue }
            if ys[first.line] - above >= top && ys[last.line] + below <= bottom { return ReadAnchor(verse: n) }
        }
        guard let w = words.first(where: { ys[$0.line] + below > top }) else { return nil }
        let index = words.filter { $0.verse == w.verse }.firstIndex { $0 == w } ?? 0
        return ReadAnchor(verse: w.verse, word: index)
    }

    /// 그 자리가 놓인 줄의 밑줄선 y
    func y(of a: ReadAnchor) -> Double? {
        let own = words.filter { $0.verse == a.verse }
        if own.isEmpty { return spans[a.verse]?.first.map { ys[$0.line] } }
        return ys[own[min(a.word, own.count - 1)].line]
    }
}

/// 고른 절 모음
struct VerseSelection: Equatable {
    private(set) var verses: Set<Int> = []
    var isEmpty: Bool { verses.isEmpty }
    var sorted: [Int] { verses.sorted() }
    mutating func toggle(_ n: Int) { if verses.remove(n) == nil { verses.insert(n) } }
    mutating func clear() { verses = [] }

    /// "1:16–17", 떨어져 있으면 "1:2, 4–5"
    func label(chapter: Int) -> String {
        var runs: [(Int, Int)] = []
        for n in sorted {
            if let last = runs.last, last.1 + 1 == n { runs[runs.count - 1].1 = n } else { runs.append((n, n)) }
        }
        return runs.isEmpty ? "" : "\(chapter):" + runs.map { $0.0 == $0.1 ? "\($0.0)" : "\($0.0)–\($0.1)" }.joined(separator: ", ")
    }
}

/// 절마다 붙는 표시. 메모가 여러 절이면 마지막 절에 하나, 여럿이어도 하나.
/// present는 지금 본문에 있는 절. 본문이 바뀌어 끝 절이 없어진 메모는 남은 마지막 절에 붙는다.
func verseMarks(book: Int, chapter: Int, records: Records, present: Set<Int>? = nil) -> [Int: Set<MarkKind>] {
    var out: [Int: Set<MarkKind>] = [:]
    for (key, line) in records.lines where !line.off {
        if let r = Ref(key: key), r.book == book, r.chapter == chapter { out[r.verse, default: []].insert(.line) }
    }
    for memo in records.memos.values where !memo.off {
        let here = memo.verses.filter { $0.book == book && $0.chapter == chapter && present?.contains($0.verse) != false }
        if let r = here.max() { out[r.verse, default: []].insert(.memo) }
    }
    return out
}
