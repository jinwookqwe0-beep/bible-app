import UIKit

/// 권 줄 66개, 펼친 권의 장 칸, 위에 붙는 권 이름. 고르기 창과 읽은 곳을 고르는 화면이 같이 쓴다.
/// 셈은 Core/PickLayout. 부모는 frame을 정한 다음 arrange()를 부른다.
final class BookList: UIView, UIScrollViewDelegate {
    var onChoose: ((ChapterRef) -> Void)?
    /// 멈춘 자리의 맨 위 권
    var onSettle: ((Int) -> Void)?
    /// 위 끝 옅어짐의 진하기(0~1)
    var onTopFade: ((Float) -> Void)?
    /// 아래에 가리는 높이: 목록이 이만큼 더 올라간다
    var inset: CGFloat = 74

    let isRead: (ChapterRef) -> Bool
    let here: () -> ChapterRef?             // 테두리를 두를 장
    private let menu: ChipMenu?             // 길게 누르기. 없으면 끔
    var dress: ((ChapterTile, ChapterRef) -> Void)?     // 만든 장 칸에 더할 것(읽은 곳 고르기)
    private let start: (book: Int, chapter: Int?)
    let pick = PickLayout(scale: Double(Theme.scale))

    let list = DragScroll()
    private let content = BookContent()
    private(set) var rows: [BookRow] = []
    private(set) var grids: [Int: ChipGrid] = [:]
    private(set) var openBook: Int?
    private let sticky = StickyBook()
    private var built = false
    private var moving = 0                  // 움직이는 중인 펼치기의 번호(0이면 멈춤)
    private var generation = 0
    private var filling = 0                 // 차례로 채우는 중인 번호
    // 시연이 결과 파일에 적는 시간(초)
    private(set) var gridSeconds: (first: Double, total: Double) = (0, 0)

    init(start: (book: Int, chapter: Int?), isRead: @escaping (ChapterRef) -> Bool,
         here: @escaping () -> ChapterRef?, menu: ChipMenu?) {
        self.start = start
        self.isRead = isRead
        self.here = here
        self.menu = menu
        super.init(frame: .zero)
        clipsToBounds = true
        list.contentInsetAdjustmentBehavior = .never
        list.showsVerticalScrollIndicator = false
        list.alwaysBounceVertical = true
        list.delegate = self
        list.addSubview(content)
        addSubview(list)
        sticky.isHidden = true
        sticky.onTap = { [weak self] in self?.collapse() }
        addSubview(sticky)

        for book in 1...66 {
            let row = BookRow(book: book, read: readCount(book), later: true)
            row.addAction(UIAction { [weak self] _ in self?.toggle(book) }, for: .touchUpInside)
            content.addSubview(row)
            rows.append(row)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func readCount(_ book: Int) -> Int {
        (1...Canon.books[book - 1].chapters).reduce(0) { $0 + (isRead(ChapterRef(book, $1)) ? 1 : 0) }
    }

    /// 처음 한 번은 여는 자리를 만들고 true
    @discardableResult
    func arrange() -> Bool {
        list.frame = bounds
        list.contentInset.bottom = inset
        if moving == 0 { content.frame = CGRect(x: 0, y: 0, width: bounds.width, height: CGFloat(pick.height(open: openBook))) }
        guard !built && bounds.width > 0 && bounds.height > inset else { return false }
        built = true
        openAtStart()
        return true
    }

    /// 가리지 않은 높이(고르기 창에서는 y800까지)
    private var viewport: Double { Double(bounds.height - inset) }

    /// 여는 자리: 그 권이 펼쳐지고 두 권 앞이 맨 위
    private func openAtStart() {
        let book = start.book
        let offset: Double
        if Canon.books[book - 1].chapters == 1 {
            offset = pick.clamp(pick.top(max(1, book - 2), open: nil), open: nil, viewport: viewport)
        } else {
            openBook = book
            offset = pick.openOffset(book: book, chapter: start.chapter, viewport: viewport)
            makeGrid(book, offset: offset)
        }
        place()
        content.frame.size.height = CGFloat(pick.height(open: openBook))
        list.contentSize = content.frame.size
        list.contentOffset.y = CGFloat(offset)
        let seen = CGRect(x: 0, y: CGFloat(offset), width: bounds.width, height: bounds.height)
        buildRows { $0.frame.intersects(seen) }
        settle()
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.sheet.duration) { [weak self] in self?.buildRows() }
    }

    // 만들자마자 놓는다. 펼치는 움직임 안에서 처음 놓이면 속이 왼쪽 위에서 날아온다.
    private func buildRows(_ wanted: (BookRow) -> Bool = { _ in true }) {
        UIView.performWithoutAnimation {
            for row in rows where wanted(row) {
                row.build()
                row.layoutIfNeeded()
            }
        }
    }

    /// 지금 펼친 권대로 줄과 칸을 놓는다
    private func place() {
        let h = CGFloat(pick.rowHeight), w = bounds.width
        for (i, row) in rows.enumerated() {
            row.frame = CGRect(x: 0, y: CGFloat(pick.top(i + 1, open: openBook)), width: w, height: h)
            row.setOpen(openBook == i + 1)
            row.layoutIfNeeded()
        }
        if let book = openBook, let grid = grids[book] {
            grid.frame = gridFrame(book, open: openBook)
            grid.alpha = 1
        }
    }

    private func gridFrame(_ book: Int, open: Int?) -> CGRect {
        CGRect(x: 0, y: CGFloat(pick.top(book, open: open) + pick.rowHeight), width: bounds.width,
               height: open == book ? CGFloat(pick.gridHeight(book)) : 0)
    }

    @discardableResult
    private func makeGrid(_ book: Int, offset: Double) -> ChipGrid {
        grids[book]?.removeFromSuperview()
        // 보이는 줄부터 만들고 나머지는 다음 차례에
        let start = CFAbsoluteTimeGetCurrent()
        let grid = ChipGrid(book: book, width: bounds.width, layout: pick, isRead: isRead, here: here, menu: menu) { [weak self] in self?.onChoose?($0) }
        grid.dress = dress
        let step = pick.tileHeight + PickLayout.gap
        let firstRow = Int((offset - pick.top(book, open: book) - pick.rowHeight) / step)
        grid.build(rows: max(0, firstRow - 1)..<max(0, firstRow) + Int(viewport / step) + 3)
        let first = CFAbsoluteTimeGetCurrent() - start
        gridSeconds = (first, first)
        content.addSubview(grid)
        grids[book] = grid
        DispatchQueue.main.async { [weak self, weak grid] in
            let start = CFAbsoluteTimeGetCurrent()
            grid?.buildAll()
            self?.gridSeconds.total = first + CFAbsoluteTimeGetCurrent() - start
        }
        return grid
    }

    // MARK: 펼치고 접기

    func toggle(_ book: Int) {
        if Canon.books[book - 1].chapters == 1 { onChoose?(ChapterRef(book, 1)); return }
        let row = rows[book - 1]
        // 움직이는 중이면 화면에 보이는 자리에서 잰다
        let rowLayer = moving == 0 ? row.layer : row.layer.presentation() ?? row.layer
        let listLayer = moving == 0 ? list.layer : list.layer.presentation() ?? list.layer
        let shownY = rowLayer.frame.minY - listLayer.bounds.minY
        let next = pick.toggle(book, open: openBook, screenY: Double(shownY), viewport: viewport)
        move(to: next.open, offset: next.offset)
    }

    /// 붙은 이름을 누름
    func collapse() {
        guard let book = openBook else { return }
        move(to: nil, offset: pick.collapse(book, viewport: viewport))
    }

    /// 남은 움직임이 새 움직임에 겹치면 누른 줄이 밀렸다 돌아온다. 보이는 자리에 멈춰 놓고 새로 간다.
    private func freeze() {
        guard moving != 0 else { return }
        for view in [list] + content.subviews {
            guard let shown = view.layer.presentation() else { continue }
            let frame = shown.frame, offset = shown.bounds.minY, alpha = CGFloat(shown.opacity)
            view.layer.removeAllAnimations()
            if view === list {
                list.contentOffset.y = offset
            } else {
                view.frame = frame
                view.alpha = alpha
            }
        }
    }

    /// 접히다가 남은 칸을 치운다
    private func dropStaleGrids() {
        for case let grid as ChipGrid in content.subviews where grids[grid.book] !== grid { grid.removeFromSuperview() }
    }

    private func move(to next: Int?, offset: Double) {
        buildRows()
        freeze()
        let old = openBook
        if old != next, let old { grids[old] = nil }
        var entering: ChipGrid?
        if let next, next != old {
            // 접히던 권을 다시 누르면 보이던 칸을 이어서 편다
            if let back = content.subviews.compactMap({ $0 as? ChipGrid }).first(where: { $0.book == next }) {
                grids[next] = back
                entering = back
            } else {
                let grid = makeGrid(next, offset: offset)
                grid.frame = CGRect(x: 0, y: rows[next - 1].frame.maxY, width: bounds.width, height: 0)
                grid.alpha = 0
                entering = grid
            }
        }
        openBook = next
        generation += 1
        let mine = generation
        moving = mine
        sticky.isHidden = true
        tellTopFade()
        let height = CGFloat(pick.height(open: next))
        let done = { [weak self] in
            guard let self, mine == self.generation else { return }
            self.dropStaleGrids()
            self.moving = 0
            self.content.frame.size.height = height
            self.list.contentSize.height = height
            self.settle()
        }
        let changes = {
            self.place()
            for case let grid as ChipGrid in self.content.subviews where self.grids[grid.book] !== grid {
                grid.frame = self.gridFrame(grid.book, open: next)
                grid.alpha = 0
            }
            self.list.contentOffset.y = CGFloat(offset)
        }
        // 움직이는 동안은 둘 중 긴 쪽만큼
        content.frame.size.height = max(height, content.frame.height)
        list.contentSize.height = content.frame.height
        if Theme.reduceMotion {
            UIView.transition(with: self, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction], animations: {
                changes()
            }, completion: { _ in done() })
            return
        }
        let from = entering?.alpha ?? 0
        Motion.calm.run(changes) { _ in done() }
        if let entering {       // 장 칸은 0.15 지점부터 옅게 나타난다(이어서 펴는 칸은 지금 진하기부터)
            entering.alpha = from
            UIView.animate(springDuration: Motion.calm.duration, bounce: 0, initialSpringVelocity: 0, delay: 0.04,
                           options: .allowUserInteraction) { entering.alpha = 1 }
        }
    }

    /// 구약(창세기)이나 신약(마태복음)으로 건너뛴다
    func jump(new: Bool) {
        buildRows()
        let offset = pick.jump(new: new, open: openBook, viewport: viewport)
        generation += 1
        let mine = generation
        moving = mine
        sticky.isHidden = true
        tellTopFade()
        Motion.calm.run({ self.list.contentOffset.y = CGFloat(offset) }, done: { [weak self] _ in
            guard let self, mine == self.generation else { return }
            self.dropStaleGrids()
            self.moving = 0
            self.settle()
        })
    }

    /// 멈춘 자리에 맞춰 붙는 이름
    private func settle() {
        guard moving == 0 else { return }
        let offset = Double(list.contentOffset.y)
        onSettle?(pick.book(at: offset + 1, open: openBook))
        guard let book = openBook, let y = pick.stuckY(open: openBook, offset: offset) else {
            sticky.isHidden = true
            tellTopFade()
            return
        }
        if sticky.row?.book != book { sticky.show(BookRow(book: book, read: readCount(book))) }
        sticky.frame = CGRect(x: 0, y: CGFloat(y), width: bounds.width, height: CGFloat(pick.rowHeight) + 14)
        sticky.isHidden = false
        tellTopFade()
    }

    /// 맨 위에서는 첫 줄을 가리지 않고, 붙는 이름이 보이면 그쪽이 옅어지므로 0
    private func tellTopFade() {
        onTopFade?(sticky.isHidden ? Float(min(1, max(0, list.contentOffset.y / 14))) : 0)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        settle()
        tellTopFade()       // 펼치거나 건너뛰는 중에는 settle이 바로 나간다
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        buildRows()
        guard moving != 0 else { return }
        moving = 0
        settle()
    }

    // MARK: 표시

    /// 테두리를 옮긴다
    func mark(_ chapter: ChapterRef?) {
        for grid in grids.values { grid.tiles.forEach { $0.isHere = $0.chapter == chapter } }
    }

    /// 읽은 곳을 고를 때(움직임 9): 보이는 칸만 차례로 "차분"하게 바뀌고 나머지는 바로. 다시 부르면 지금 모습에서 잇는다.
    func fill() {
        filling += 1
        let mine = filling
        let seen = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - inset)
        func shows(_ view: UIView) -> Bool { !view.isHidden && view.window != nil && seen.intersects(view.convert(view.bounds, to: self)) }
        var waiting: [ChapterTile] = []
        for tile in grids.values.flatMap(\.tiles) {
            guard let c = tile.chapter, tile.isRead != isRead(c) else { continue }
            if shows(tile) { waiting.append(tile) } else { tile.isRead = isRead(c) }
        }
        // 채울 때는 앞에서부터, 비울 때는 뒤에서부터
        waiting.sort { $0.number < $1.number }
        if waiting.first?.isRead == true { waiting.reverse() }
        let step = Theme.reduceMotion ? 0 : Motion.calm.duration / Double(max(1, waiting.count))
        for (i, tile) in waiting.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + step * Double(i)) { [weak self, weak tile] in
                guard let self, let tile, mine == self.filling, let c = tile.chapter else { return }
                UIView.transition(with: tile, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                    tile.isRead = self.isRead(c)
                }
            }
        }
        for row in rows { row.set(read: readCount(row.book), animated: shows(row)) }
        if let row = sticky.row { row.set(read: readCount(row.book), animated: shows(row)) }
    }

    /// 읽음이 바뀜. more는 목록 밖의 칸(찾기 결과)
    func reload(and more: [ChapterTile] = []) {
        for row in rows { row.set(read: readCount(row.book), animated: true) }
        if let row = sticky.row { row.set(read: readCount(row.book), animated: false) }
        for tile in grids.values.flatMap(\.tiles) + more {
            guard let c = tile.chapter, tile.isRead != isRead(c) else { continue }
            let read = isRead(c)
            UIView.transition(with: tile, duration: Motion.calm.fade, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                tile.isRead = read
            }
        }
    }
}
