import Foundation

/// 고르기 목록의 자리(시안 book_row, grid, picker)와 펼치고 접을 때의 스크롤 셈. y는 목록의 맨 위부터.
/// viewport는 목록의 위에서 y800까지의 높이다.
struct PickLayout: Equatable {
    let rowHeight: Double, tileHeight: Double, columns: Int
    static let gap = 8.0

    init(scale: Double) {
        rowHeight = 54 * max(1, 0.92 * scale)
        tileHeight = 48 * max(1, 0.92 * scale)
        columns = scale >= 1.3 ? 4 : 5
    }

    func gridHeight(_ book: Int) -> Double {
        8 + Double((Canon.books[book - 1].chapters + columns - 1) / columns) * (tileHeight + Self.gap)
    }

    /// 권 줄의 위. open은 펼친 권.
    func top(_ book: Int, open: Int?) -> Double {
        Double(book - 1) * rowHeight + (open.map { $0 < book ? gridHeight($0) : 0 } ?? 0)
    }

    func height(open: Int?) -> Double { 66 * rowHeight + (open.map(gridHeight) ?? 0) }

    /// 펼친 권의 그 장 칸의 위
    func chipTop(_ book: Int, _ chapter: Int) -> Double {
        top(book, open: book) + rowHeight + 2 + Double((chapter - 1) / columns) * (tileHeight + Self.gap)
    }

    /// y에 걸린 권(줄이나 장 칸)
    func book(at y: Double, open: Int?) -> Int {
        var found = 1
        for book in 1...66 where top(book, open: open) <= y { found = book }
        return found
    }

    func clamp(_ offset: Double, open: Int?, viewport: Double) -> Double {
        min(max(0, offset), max(0, height(open: open) - viewport))
    }

    /// 여는 자리: 펼친 권의 두 권 앞이 맨 위. 지금 장 칸이 안 보이는 긴 권은 붙은 이름 아래 셋째 줄에.
    func openOffset(book: Int, chapter: Int?, viewport: Double) -> Double {
        var offset = top(max(1, book - 2), open: book)
        if let chapter, chipTop(book, chapter) + tileHeight > offset + viewport {
            offset = chipTop(book, chapter) - rowHeight - 2 * (tileHeight + Self.gap)
        }
        return clamp(offset, open: book, viewport: viewport)
    }

    /// 권 줄을 누름. screenY는 누른 줄이 지금 화면에 보이는 자리(목록 위에서).
    /// 그 자리에 두고, 장 칸이 아래로 넘치면 그만큼만 올리되 이름은 맨 위를 넘지 않는다.
    func toggle(_ book: Int, open: Int?, screenY: Double, viewport: Double) -> (open: Int?, offset: Double) {
        let next = open == book ? nil : book
        let newTop = top(book, open: next)
        var result = newTop - screenY
        if next != nil {
            result += max(0, screenY + rowHeight + gridHeight(book) - viewport)
            result = min(result, newTop)
        }
        return (next, clamp(result, open: next, viewport: viewport))
    }

    /// 붙은 이름을 누름: 접히고 그 권이 맨 위
    func collapse(_ book: Int, viewport: Double) -> Double { clamp(top(book, open: nil), open: nil, viewport: viewport) }

    /// 구약/신약 건너뛰기(거르기가 아니다)
    func jump(new: Bool, open: Int?, viewport: Double) -> Double {
        clamp(top(new ? 40 : 1, open: open), open: open, viewport: viewport)
    }

    /// 펼친 권의 이름이 위로 지나갔으면 붙는 자리(목록 위에서, 0 이하). 아니면 nil.
    func stuckY(open: Int?, offset: Double) -> Double? {
        guard let book = open else { return nil }
        let start = top(book, open: book), end = start + rowHeight + gridHeight(book)
        guard offset > start, offset < end else { return nil }
        return min(0, end - offset - rowHeight)
    }
}
