import Foundation

/// 통독 첫 화면에 놓을 것과 자리(시안 화면.py home·one_block·today_block). 화면은 이것을 놓기만 한다.
/// y는 목록의 맨 위(시안 y176)부터.
struct PlanLayout: Equatable {
    /// tone이 nil이면 회색
    struct Stem: Equatable { let y0, y1: Double; let tone: Tone? }
    struct Label: Equatable { let name: String; let y: Double }          // 글의 가운데
    struct Row: Equatable { let book: Int; let y, height: Double }
    struct Chip: Equatable { let chapter: Int; let isRead, isHere: Bool }
    struct Button: Equatable { let title: String; let target: ChapterRef; let quiet: Bool }
    /// 오늘 자리 하나(권 하나)
    struct Block: Equatable {
        let book: Int
        let y, height: Double               // 큰 알약의 위와 높이
        let heading: String                 // "오늘", "오늘 이어서", "오늘 다 읽었어요"
        let title: String                   // "창세기 12장"(하루 1장) 또는 권 이름
        let range: String?                  // "1–4장". 하루 1장 모양이면 없다
        let chips: [Chip]
        let first: ChapterRef?              // 첫 절을 보일 장(하루 1장 모양)
        let done: Bool                      // 하루 1장 모양에서 다 읽음
        let button: Button?
    }

    let read: [Int]                         // 권마다 읽은 장 수
    private(set) var labels: [Label] = []
    private(set) var stems: [Stem] = []
    private(set) var rows: [Row] = []       // 오늘 자리가 아닌 권
    private(set) var blocks: [Block] = []
    private(set) var tops: [Double] = []    // 66권의 줄(또는 오늘 자리)의 위
    private(set) var height = 0.0

    static let gap = 12.0, label = 36.0
    static let chipHeight = 48.0, chipGap = 8.0, columns = 4

    static func pillHeight(_ book: Int) -> Double { max(40, 36 + Double(Canon.books[book - 1].chapters) * 0.5) }

    /// 하루 1장 모양에서 단추의 위(알약 위부터)
    static func oneButtonTop(_ scale: Double) -> Double { 74 * scale + 2 * 29 * scale + 8 }
    static func chipsHeight(_ count: Int) -> Double { Double((count + columns - 1) / columns) * (chipHeight + chipGap) - chipGap }

    var total: Int { read.reduce(0, +) }

    static func counts(_ isRead: (ChapterRef) -> Bool) -> [Int] {
        var n = [Int](repeating: 0, count: 66)
        for c in Canon.chapters where isRead(c) { n[c.book - 1] += 1 }
        return n
    }

    /// "1,005"
    static func number(_ n: Int) -> String { n < 1000 ? "\(n)" : "\(n / 1000)," + String(format: "%03d", n % 1000) }

    /// "3장", "1–4장", "3–4, 6장"
    static func range(_ numbers: [Int], unit: String) -> String {
        var runs: [(Int, Int)] = []
        for n in numbers.sorted() {
            if let last = runs.last, last.1 + 1 == n { runs[runs.count - 1].1 = n } else { runs.append((n, n)) }
        }
        return runs.map { $0.0 == $0.1 ? "\($0.0)" : "\($0.0)–\($0.1)" }.joined(separator: ", ") + unit
    }

    /// 머리 띠 열 칸의 폭(시안 strip): 작은 묶음도 7pt는 되고, 넘친 만큼은 넓은 칸에서 덜어 낸다
    static func stripWidths(room: Double) -> [Double] {
        var at = 0
        var widths = Canon.groups.map { g -> Double in
            let n = Canon.books[at..<at + g.count].reduce(0) { $0 + $1.chapters }
            at += g.count
            return max(7, Double(n) / Double(Canon.chapters.count) * room)
        }
        let over = widths.reduce(0, +) - room
        let big = widths.filter { $0 > 20 }.reduce(0, +)
        widths = widths.map { $0 > 20 ? $0 - over * $0 / big : $0 }
        return widths
    }

    /// 묶음마다 찬 비율
    var stripFractions: [Double] {
        var at = 0
        return Canon.groups.map { g in
            let n = Canon.books[at..<at + g.count].reduce(0) { $0 + $1.chapters }
            let done = read[at..<at + g.count].reduce(0, +)
            at += g.count
            return Double(done) / Double(n)
        }
    }

    /// 여는 자리: 오늘 권의 두 권 앞이 맨 위. 그래도 단추가 viewport 아래로 가면 그만큼 더 올린다.
    func openOffset(viewport: Double, scale: Double) -> Double {
        guard let block = blocks.first(where: { $0.button != nil }) ?? blocks.first, let first = blocks.first else { return 0 }
        let start = first.book - 3
        var offset = start <= 0 ? 0 : tops[start]
        let bottom = block.y + buttonBottom(block, scale: scale)
        if bottom - offset > viewport { offset = bottom - viewport }
        return offset
    }

    /// 단추의 아래(없으면 자리의 아래)
    private func buttonBottom(_ block: Block, scale: Double) -> Double {
        guard block.button != nil else { return block.height }
        return block.range == nil ? Self.oneButtonTop(scale) + 50 : block.height
    }

    /// 자리(줄, 알약, 단추 유무)가 같으면 움직여 바꿀 수 있다
    func sameShape(as other: PlanLayout) -> Bool {
        labels == other.labels && rows == other.rows && blocks.count == other.blocks.count
            && zip(blocks, other.blocks).allSatisfy {
                $0.book == $1.book && $0.y == $1.y && $0.height == $1.height && $0.chips.map(\.chapter) == $1.chips.map(\.chapter)
                    && ($0.button == nil) == ($1.button == nil)
            }
    }

    private struct Spec {
        let book: Int, height: Double
        let make: (Double) -> Block
    }

    private static func specs(today: Store.Today, perDay: Int, scale: Double, read isRead: (ChapterRef) -> Bool) -> [Spec] {
        let share = today.chapters.sorted()
        guard let last = share.last else { return [] }
        let unread = today.unread.min()

        if perDay == 1 && share.count == 1 {
            // 다 읽었으면 제목은 다음에 읽을 장의 바로 앞 장. 앞이 없거나 다음이 없으면 오늘 몫의 마지막 장.
            let shown = unread ?? today.next.flatMap { Canon.neighbor($0, -1) } ?? last
            let unit = Canon.books[shown.book - 1].unit
            var button: Button?
            if unread != nil {
                button = Button(title: "\(shown.chapter)\(unit) 읽기", target: shown, quiet: false)
            } else if let next = today.next {
                let b = Canon.books[next.book - 1]
                let name = next.book == shown.book ? "" : b.name + " "
                button = Button(title: "이어서 \(name)\(next.chapter)\(b.unit) 읽기", target: next, quiet: true)
            }
            let height = oneButtonTop(scale) + (button == nil ? 0 : 50)
            return [Spec(book: shown.book, height: height) { y in
                Block(book: shown.book, y: y, height: height, heading: unread == nil ? "오늘 다 읽었어요" : "오늘",
                      title: Canon.title(shown), range: nil, chips: [], first: shown, done: unread == nil, button: button)
            }]
        }

        var books: [(book: Int, chapters: [ChapterRef])] = []
        for c in share {
            if books.last?.book == c.book { books[books.count - 1].chapters.append(c) } else { books.append((c.book, [c])) }
        }
        return books.enumerated().map { i, part in
            let book = Canon.books[part.book - 1]
            var button: Button?
            if let unread {
                if unread.book == part.book { button = Button(title: "\(unread.chapter)\(book.unit) 읽기", target: unread, quiet: false) }
            } else if i == books.count - 1, let next = today.next {
                button = Button(title: "이어서 더 읽기", target: next, quiet: true)
            }
            let chips = part.chapters.map { Chip(chapter: $0.chapter, isRead: isRead($0), isHere: $0 == unread) }
            let height = 72 + chipsHeight(chips.count) + (button == nil ? 0 : 62)
            let heading = i > 0 ? "오늘 이어서" : unread == nil ? "오늘 다 읽었어요" : "오늘"
            return Spec(book: part.book, height: height) { y in
                Block(book: part.book, y: y, height: height, heading: heading, title: book.name,
                      range: range(chips.map(\.chapter), unit: book.unit), chips: chips, first: nil, done: unread == nil, button: button)
            }
        }
    }

    init(today: Store.Today, perDay: Int, scale: Double, isRead: (ChapterRef) -> Bool) {
        read = Self.counts(isRead)
        let specs = Self.specs(today: today, perDay: perDay, scale: scale, read: isRead)
        var y = 0.0, group = "", above: Tone?? = .none     // above: 바로 위 줄의 줄기 색(줄이 없으면 .none)
        func stem(_ y0: Double, _ y1: Double, _ tone: Tone?) { stems.append(Stem(y0: y0, y1: y1, tone: tone)) }
        for book in 1...66 {
            let g = Canon.group(of: book)
            if book == 1 {
                labels.append(Label(name: g.name, y: y + Self.label / 2 - 8))
                y += Self.label - Self.gap
            } else if g.name != group {
                if let tone = above { stem(y - Self.gap, y + Self.label, tone) }
                labels.append(Label(name: g.name, y: y + Self.label / 2 - 2))
                y += Self.label
            } else if let tone = above {
                stem(y - Self.gap, y, tone)
            }
            group = g.name
            let tone: Tone? = read[book - 1] == Canon.books[book - 1].chapters ? g.tone : nil
            if let spec = specs.first(where: { $0.book == book }) {
                if let previous = above { stem(y - 2, y + 8, previous) }
                tops.append(y)
                y += 6
                blocks.append(spec.make(y))
                y += spec.height + 6
                if book < 66 { stem(y - 8, y + 2, tone) }     // 다음 권으로 잇는 선
            } else {
                let h = Self.pillHeight(book)
                rows.append(Row(book: book, y: y, height: h))
                tops.append(y)
                y += h
            }
            above = .some(tone)
            y += Self.gap
        }
        height = y - Self.gap
    }
}
