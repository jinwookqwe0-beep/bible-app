import UIKit

/// 권·장 고르기와 찾기 창의 속(시안 picker, search_*). 고르는 셈은 Core/PickLayout, 찾는 셈은 Core/Search.
/// 좌표는 창의 맨 위(화면 y62)부터다.
final class FindView: UIView, UITextFieldDelegate, UIScrollViewDelegate, UITableViewDataSource, UITableViewDelegate {
    enum Item: Equatable {
        case header(total: Int, old: Int)
        case message(String, [String])
        case book(Int, last: Bool)
        case grid(Int)
        case verse(Ref)
        case chapter(ChapterRef, fromTop: Bool)
        case result(Ref)
    }

    /// 본문 열기(창 뒤에서): 장, 절, 처음부터
    var onPick: ((ChapterRef, Int?, Bool) -> Void)?
    var onClose: (() -> Void)?

    private let model: AppModel
    private let menu: ChipMenu
    private let zoom: CGFloat

    // 머리
    private let pill = UIView()
    private let glass = UIImageView(), clear = PressButton(type: .custom)
    let field = UITextField()
    private let close = RoundButton(.close, label: "닫기", radius: 22, iconSize: 17)
    let segments = SegmentsView(items: ["구약", "신약"], zoom: 1)
    private let recentLabel: UILabel
    private(set) var recentButtons: [PressButton] = []

    // 고르기 목록
    let books: BookList
    private let fade = CAGradientLayer()
    private let topFade = CAGradientLayer()     // 목록의 위 끝
    var topFadeOpacity: Float { topFade.opacity }
    // 시연이 보는 것
    var list: DragScroll { books.list }
    var rows: [BookRow] { books.rows }
    var grids: [Int: ChipGrid] { books.grids }
    var openBook: Int? { books.openBook }
    var gridSeconds: (first: Double, total: Double) { books.gridSeconds }

    // 찾기
    let table = UITableView(frame: .zero, style: .plain)
    private(set) var items: [Item] = []
    private var query = ""
    private var asked = 0
    private var pending: DispatchWorkItem?

    private(set) var chosen = false
    // 시연이 결과 파일에 적는 시간(초)
    private(set) var openSeconds = 0.0
    private(set) var buildNote = ""
    private(set) var searchSeconds = 0.0

    /// book: 통독의 권 줄로 열었으면 그 권
    init(model: AppModel, menu: ChipMenu, book: Int? = nil) {
        self.model = model
        self.menu = menu
        zoom = Theme.scale
        let begun = CFAbsoluteTimeGetCurrent()
        let opening = book ?? model.lastPlace.book
        books = BookList(start: (opening, opening == model.lastPlace.book ? model.lastPlace.chapter : nil),
                         isRead: { model.store?.isRead($0) ?? false }, here: { model.lastPlace }, menu: menu)
        let listed = CFAbsoluteTimeGetCurrent() - begun
        recentLabel = TextStyle.small.label("최근", color: Theme.sub)
        super.init(frame: .zero)
        backgroundColor = Theme.bg
        var marks = [CFAbsoluteTimeGetCurrent()]
        makeHead()
        marks.append(CFAbsoluteTimeGetCurrent())
        makeLists()
        marks.append(CFAbsoluteTimeGetCurrent())
        buildNote = String(format: "머리 %.0f, 목록 %.0f", (marks[1] - marks[0]) * 1000, (listed + marks[2] - marks[1]) * 1000)
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .modelChanged, object: model)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: FindView, _: UITraitCollection) in
            self.colors()
        }
        colors()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: 놓기

    private func makeHead() {
        pill.backgroundColor = Theme.pale
        pill.layer.cornerRadius = 22
        glass.image = Icon.find.image(size: 18, color: .black, width: 2.4).withRenderingMode(.alwaysTemplate)
        glass.tintColor = Theme.sub
        field.font = TextStyle.text17.font()
        field.textColor = Theme.ink
        field.tintColor = Theme.accent
        field.defaultTextAttributes.updateValue(Theme.tracking, forKey: .kern)
        field.attributedPlaceholder = NSAttributedString(string: "권 이름, ㄹㄱ, 룻 1:16, 낱말",
            attributes: [.foregroundColor: Theme.sub, .font: TextStyle.text17.font(), .kern: Theme.tracking])
        field.returnKeyType = .search
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.autocapitalizationType = .none
        field.delegate = self
        field.accessibilityLabel = "찾기"
        field.accessibilityIdentifier = "find-field"
        field.addTarget(self, action: #selector(typed), for: .editingChanged)
        clear.setImage(Icon.clear.image(size: 19, color: .black).withRenderingMode(.alwaysTemplate), for: .normal)
        clear.tintColor = Theme.quiet
        clear.accessibilityLabel = "지우기"
        clear.isHidden = true
        clear.addAction(UIAction { [weak self] _ in self?.setQuery("") }, for: .touchUpInside)
        close.addAction(UIAction { [weak self] _ in
            self?.field.resignFirstResponder()
            self?.onClose?()
        }, for: .touchUpInside)
        // 건너뛰기라서 이미 고른 쪽을 다시 눌러도 간다
        segments.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.books.jump(new: self.segments.selectedIndex == 1)
        }, for: .primaryActionTriggered)
        [pill, glass, field, clear, close, segments, recentLabel].forEach(addSubview)

        for c in model.recent where c != model.lastPlace {
            let book = Canon.books[c.book - 1]
            let b = PressButton(type: .custom)
            b.setAttributedTitle(NSAttributedString(string: "\(book.name) \(c.chapter)\(book.unit)",
                attributes: [.font: TextStyle.text.font(), .foregroundColor: Theme.ink, .kern: Theme.tracking]), for: .normal)
            b.backgroundColor = Theme.button
            b.layer.cornerRadius = 16
            b.addAction(UIAction { [weak self] _ in self?.choose(c) }, for: .touchUpInside)
            recentButtons.append(b)
            if recentButtons.count == 3 { break }
        }
    }

    private func makeLists() {
        books.onChoose = { [weak self] in self?.choose($0) }
        books.onSettle = { [weak self] in self?.segments.select($0 >= 40 ? 1 : 0, notify: false) }
        books.onTopFade = { [weak self] opacity in
            CATransaction.begin()
            CATransaction.setDisableActions(true)      // 손가락을 늦게 따라오지 않게
            self?.topFade.opacity = opacity
            CATransaction.commit()
        }
        insertSubview(books, at: 0)

        table.isHidden = true
        table.backgroundColor = Theme.bg
        table.separatorStyle = .none
        table.showsVerticalScrollIndicator = false
        table.contentInsetAdjustmentBehavior = .never
        table.sectionHeaderTopPadding = 0
        table.estimatedRowHeight = 114       // 보이는 줄만 높이를 셈하게
        table.dataSource = self
        table.delegate = self
        table.register(ResultCell.self, forCellReuseIdentifier: "result")
        table.translatesAutoresizingMaskIntoConstraints = false
        addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: topAnchor, constant: 78),
            table.leadingAnchor.constraint(equalTo: leadingAnchor),
            table.trailingAnchor.constraint(equalTo: trailingAnchor),
            table.bottomAnchor.constraint(equalTo: keyboardLayoutGuide.topAnchor),
        ])
        layer.addSublayer(fade)
        topFade.opacity = 0
        layer.addSublayer(topFade)
    }

    private func colors() {
        let bg = Theme.bg.resolvedColor(with: traitCollection)
        fade.colors = [bg.withAlphaComponent(0).cgColor, bg.cgColor, bg.cgColor]
        fade.locations = [0, NSNumber(value: 46.0 / 74), 1]
        topFade.colors = [bg.cgColor, bg.withAlphaComponent(0).cgColor]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        pill.frame = CGRect(x: 20, y: 22, width: w - 92, height: 44)
        glass.sizeToFit()
        glass.center = CGPoint(x: 42, y: 44)
        field.frame = CGRect(x: 60, y: 22, width: w - 92 - 40 - 44, height: 44)
        clear.frame = CGRect(x: pill.frame.maxX - 44, y: 22, width: 44, height: 44)
        close.bounds.size = CGSize(width: 44, height: 44)
        close.center = CGPoint(x: w - 42, y: 44)
        segments.frame = CGRect(x: 20, y: 78, width: w - 40, height: 36)
        recentLabel.sizeToFit()
        recentLabel.center = CGPoint(x: 20 + recentLabel.bounds.width / 2, y: 142)
        var x: CGFloat = 54, shown = 0
        for b in recentButtons {
            let width = ceil(b.attributedTitle(for: .normal)?.size().width ?? 0) + 24
            let fits = x + width <= w - 20 && shown == recentButtons.firstIndex(of: b)
            if fits {
                b.frame = CGRect(x: x, y: 126, width: width, height: 32)
                if b.superview == nil { addSubview(b) }
                x += width + 8
                shown += 1
            } else {
                b.removeFromSuperview()
            }
        }
        recentLabel.isHidden = shown == 0 || !table.isHidden

        let top: CGFloat = shown == 0 ? 128 : 180
        books.frame = CGRect(x: 0, y: top, width: w, height: max(0, bounds.height - top))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = CGRect(x: 0, y: bounds.height - 74, width: w, height: 74)
        topFade.frame = CGRect(x: 0, y: top, width: w, height: 14)
        CATransaction.commit()
        fade.isHidden = !table.isHidden
        topFade.isHidden = !table.isHidden
        let start = CFAbsoluteTimeGetCurrent()
        if books.arrange() { buildNote += String(format: ", 놓기 %.0f", (CFAbsoluteTimeGetCurrent() - start) * 1000) }
    }

    // MARK: 고르기

    /// 테두리가 옮겨 가고, 창 뒤에서 본문을 연 다음 0.15초 뒤 창이 내려간다. 두 번 눌러도 한 번만.
    func choose(_ chapter: ChapterRef, verse: Int? = nil, fromTop: Bool = false) {
        guard !chosen else { return }
        chosen = true
        field.resignFirstResponder()
        if verse == nil {
            books.mark(chapter)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let start = CFAbsoluteTimeGetCurrent()
        onPick?(chapter, verse, fromTop)
        openSeconds = CFAbsoluteTimeGetCurrent() - start
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.onClose?() }
    }

    /// 읽음이 바뀜(길게 누르기와 되돌리기)
    @objc private func changed() {
        books.reload(and: foundTiles)
        // 본문을 읽는 중에 친 낱말은 본문이 준비되면 다시 찾는다
        if searchedWithoutText && model.scripture != nil { typed() }
    }

    private var searchedWithoutText = false

    private var foundTiles: [ChapterTile] {
        table.visibleCells.compactMap { ($0 as? HostCell)?.hosted as? ChipGrid }.flatMap(\.tiles)
    }

    // MARK: 찾기

    /// 칸에 글을 넣고 찾는다(시연과 ×)
    func setQuery(_ text: String) {
        field.text = text
        typed()
    }

    // 자리를 쳤으면 "이동", 아니면 "검색". 한글 바로 뒤에서는 바꾸지 않는다(조합이 끊긴다).
    private func setReturnKey(_ text: String) {
        if let last = text.unicodeScalars.last?.value,
           (0x1100...0x11FF).contains(last) || (0x3131...0x318E).contains(last) || (0xAC00...0xD7A3).contains(last) { return }
        let key: UIReturnKeyType
        switch Query.place(Query.normalize(text), in: model.scripture) {
        case .verse?, .chapter?: key = .go
        default: key = .search
        }
        guard key != field.returnKeyType else { return }
        field.returnKeyType = key
        field.reloadInputViews()
    }

    @objc private func typed() {
        let text = field.text ?? ""
        clear.isHidden = text.isEmpty
        setReturnKey(text)
        asked += 1
        pending?.cancel()
        searchedWithoutText = false
        if Query.bookName(text).isEmpty { return show([], query: "") }      // 고르기 목록으로(보던 자리 그대로)
        let mine = asked, scripture = model.scripture
        searchedWithoutText = scripture == nil
        // 0.15초 모아서 화면 스레드 밖에서. 늦게 온 옛 결과는 버린다.
        let item = DispatchWorkItem { [weak self] in
            DispatchQueue.global(qos: .userInitiated).async {
                let start = CFAbsoluteTimeGetCurrent()
                let result = Query.search(text, in: scripture)
                let found = Self.items(for: result, query: Query.normalize(text))
                let seconds = CFAbsoluteTimeGetCurrent() - start
                DispatchQueue.main.async {
                    guard let self, mine == self.asked else { return }
                    self.searchSeconds = seconds
                    self.show(found, query: Query.normalize(text))
                }
            }
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    nonisolated private static func items(for result: SearchResult, query: String) -> [Item] {
        var items: [Item] = []
        switch result.place {
        case .verse(let ref)?:
            return [.verse(ref), .chapter(ChapterRef(ref.book, ref.chapter), fromTop: true)]
        case .chapter(let c)?:
            return [.chapter(c, fromTop: false)]
        case .outOfRange(let number)?:
            if let c = result.shortChapter {
                return [.message("그 자리를 찾지 못했어요", ["\(withTopic(Canon.title(c))) \(result.lastVerse)절까지 있어요"])]
            }
            let book = Canon.books[number - 1]
            return [.message("그 자리를 찾지 못했어요", ["\(withTopic(book.name)) \(book.chapters)\(book.unit)까지 있어요"])]
        case nil:
            break
        }
        items = result.books.map { .book($0, last: $0 == result.books.last) }
        if result.needsText {
            items.append(.message("본문 파일이 있어야 낱말을 찾을 수 있어요", []))
        } else if !result.verses.isEmpty {
            items.append(.header(total: result.verses.count, old: result.verses.filter { $0.book <= 39 }.count))
            items += result.verses.map { .result($0) }
        } else if items.isEmpty {
            let topic = String(withTopic(query).suffix(1))
            items = [.message("‘\(query)’\(topic) 본문에 없어요",
                              ["낱말을 줄여 보세요. 개역한글은 옛 말투라", "‘말씀하시되’가 ‘가라사대’로 적혀 있기도 해요."])]
        }
        return items
    }

    private func show(_ found: [Item], query: String) {
        self.query = query
        items = found
        let searching = !found.isEmpty
        table.isHidden = !searching
        books.isHidden = searching
        segments.isHidden = searching
        recentButtons.forEach { $0.isHidden = searching }
        table.reloadData()
        table.contentOffset = .zero
        setNeedsLayout()
    }

    /// 찾은 권 줄: 그 자리에서 펼치고 접는다
    func toggleFound(_ book: Int) {
        if Canon.books[book - 1].chapters == 1 { return choose(ChapterRef(book, 1)) }
        guard let at = items.firstIndex(where: { if case .book(book, _) = $0 { return true }; return false }) else { return }
        let isOpen = at + 1 < items.count && items[at + 1] == .grid(book)
        var removed: [IndexPath] = []
        for (i, item) in items.enumerated() {
            if case .grid = item { removed.append(IndexPath(row: i, section: 0)) }
        }
        for path in removed.reversed() { items.remove(at: path.row) }
        var added: [IndexPath] = []
        if !isOpen, let now = items.firstIndex(where: { if case .book(book, _) = $0 { return true }; return false }) {
            items.insert(.grid(book), at: now + 1)
            added = [IndexPath(row: now + 1, section: 0)]
        }
        table.performBatchUpdates {
            table.deleteRows(at: removed, with: .fade)
            table.insertRows(at: added, with: .fade)
        }
        for cell in table.visibleCells {
            if let row = (cell as? HostCell)?.hosted as? BookRow { row.setOpen(!isOpen && row.book == book) }
        }
    }

    /// 자리를 쳤으면 첫 카드를 열고, 아니면 자판만 내린다.
    /// 화면의 결과는 한 박자 늦을 수 있어 지금 친 글로 다시 셈한다.
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        switch Query.place(Query.normalize(textField.text ?? ""), in: model.scripture) {
        case .verse(let ref)?: choose(ChapterRef(ref.book, ref.chapter), verse: ref.verse)
        case .chapter(let c)?: choose(c)
        default: break
        }
        return false
    }

    // 자판이 있을 때 목록을 끌면 창이 아니라 자판이 내려간다
    func textFieldDidBeginEditing(_ textField: UITextField) {
        table.keyboardDismissMode = .onDrag
        list.keyboardDismissMode = .onDrag
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        table.keyboardDismissMode = .none
        list.keyboardDismissMode = .none
    }

    // MARK: 결과 줄

    private func verseText(_ ref: Ref) -> String {
        model.scripture?.chapter(ChapterRef(ref.book, ref.chapter))?.verses.first { $0.number == ref.verse }?.text ?? ""
    }

    private var lineWidth: CGFloat { bounds.width - 40 }

    /// 찾은 낱말은 파랑 굵은 글자(노랑은 칠한 절에만)
    private func styled(_ line: String, marks: [Range<Int>]) -> NSAttributedString {
        let s = NSMutableAttributedString(string: line, attributes: [.font: TextStyle.quote.font(zoom), .foregroundColor: Theme.ink])
        for mark in marks {
            let from = line.index(line.startIndex, offsetBy: mark.lowerBound)
            let to = line.index(line.startIndex, offsetBy: mark.upperBound)
            s.addAttributes([.font: TextStyle.quoteOn.font(zoom), .foregroundColor: Theme.accent], range: NSRange(from..<to, in: line))
        }
        return s
    }

    private func excerpt(_ ref: Ref) -> [NSAttributedString] {
        let q = query
        let lines = Query.excerpt(verseText(ref), find: q) { line in
            let s = NSMutableAttributedString(string: line, attributes: [.font: TextStyle.quote.font(zoom)])
            var from = line.startIndex
            while let r = line.range(of: q, options: .literal, range: from..<line.endIndex), !r.isEmpty {
                s.addAttribute(.font, value: TextStyle.quoteOn.font(zoom), range: NSRange(r, in: line))
                from = r.upperBound
            }
            return s.size().width <= lineWidth
        }
        return lines.map { styled($0.text, marks: $0.marks) }
    }

    private func cardLines(_ ref: Ref) -> [String] {
        let font = TextStyle.quote.font(zoom)
        return Query.wrap(verseText(ref), most: 3) { ($0 as NSString).size(withAttributes: [.font: font]).width <= lineWidth - 36 }
    }

    private func title(_ c: ChapterRef) -> String {
        let book = Canon.books[c.book - 1]
        return "\(book.name) \(c.chapter)\(book.unit)"
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        switch items[indexPath.row] {
        case .header: return 38 * zoom
        case .message(_, let lines): return (130 + CGFloat(lines.count) * 21) * zoom
        case .book: return CGFloat(books.pick.rowHeight)
        case .grid(let book): return CGFloat(books.pick.gridHeight(book))
        case .verse(let ref): return (58 + CGFloat(cardLines(ref).count) * 29) * zoom + 8 + 12
        case .chapter: return 52 * zoom + 12
        case .result(let ref): return (36 + CGFloat(excerpt(ref).count) * 29) * zoom + 20
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if case .result(let ref) = items[indexPath.row] {
            let cell = tableView.dequeueReusableCell(withIdentifier: "result", for: indexPath) as! ResultCell
            let book = Canon.books[ref.book - 1]
            cell.fill(title: "\(book.name) \(ref.chapter):\(ref.verse)", lines: excerpt(ref), zoom: zoom)
            return cell
        }
        let cell = HostCell(style: .default, reuseIdentifier: nil)
        let w = bounds.width
        switch items[indexPath.row] {
        case .header(let total, let old):
            let view = UIView(frame: CGRect(x: 0, y: 0, width: w, height: 38 * zoom))
            let count = TextStyle.strong.label("본문 \(PlanLayout.number(total))곳", color: Theme.ink, zoom: zoom)
            let split = TextStyle.small.label("구약 \(PlanLayout.number(old)) · 신약 \(PlanLayout.number(total - old))", color: Theme.sub, zoom: zoom)
            count.tighten()
            [count, split].forEach { $0.sizeToFit(); view.addSubview($0) }
            count.center = CGPoint(x: 20 + count.bounds.width / 2, y: 18 * zoom)
            split.center = CGPoint(x: w - 20 - split.bounds.width / 2, y: 18 * zoom)
            cell.host(view)
        case .message(let title, let lines):
            let view = UIView()
            let head = TextStyle.title.label(title, color: Theme.ink, zoom: zoom)
            head.textAlignment = .center
            head.adjustsFontSizeToFitWidth = true
            head.accessibilityTraits = .header
            head.frame = CGRect(x: 20, y: 96 * zoom - 12 * zoom, width: w - 40, height: 24 * zoom)
            view.addSubview(head)
            for (i, line) in lines.enumerated() {
                let label = TextStyle.text.label(line, color: Theme.sub, zoom: zoom)
                label.tighten()
                label.textAlignment = .center
                label.adjustsFontSizeToFitWidth = true
                label.frame = CGRect(x: 20, y: (130 + CGFloat(i) * 21) * zoom - 10.5 * zoom, width: w - 40, height: 21 * zoom)
                view.addSubview(label)
            }
            cell.host(view)
        case .book(let number, let last):
            let row = BookRow(book: number, read: books.readCount(number))
            row.setOpen(items.contains(.grid(number)))
            row.isLast = last
            row.addAction(UIAction { [weak self] _ in self?.toggleFound(number) }, for: .touchUpInside)
            cell.host(row)
        case .grid(let number):
            let grid = ChipGrid(book: number, width: w, layout: books.pick, isRead: books.isRead, here: books.here, menu: menu) { [weak self] in self?.choose($0) }
            grid.buildAll()
            cell.host(grid)
        case .verse(let ref):
            let lines = cardLines(ref)
            let card = CardView(frame: CGRect(x: 20, y: 4, width: w - 40, height: (58 + CGFloat(lines.count) * 29) * zoom + 8))
            let c = ChapterRef(ref.book, ref.chapter)
            card.fill(title: "\(title(c)) \(ref.verse)절", style: .button, titleY: 28 * zoom, zoom: zoom)
            for (i, line) in lines.enumerated() {
                card.add(TextStyle.quote.label(line, color: Theme.ink, zoom: zoom), x: 18, y: (62 + CGFloat(i) * 29) * zoom)
            }
            card.accessibilityLabel = "\(title(c)) \(ref.verse)절, \(verseText(ref))"
            card.addAction(UIAction { [weak self] _ in self?.choose(c, verse: ref.verse) }, for: .touchUpInside)
            cell.host(card, keepsFrame: true)
        case .chapter(let c, let fromTop):
            let card = CardView(frame: CGRect(x: 20, y: 4, width: w - 40, height: 52 * zoom))
            let text = title(c) + (fromTop ? " 처음부터" : "")
            card.fill(title: text, style: .text17, titleY: 26 * zoom, zoom: zoom)
            card.accessibilityLabel = text
            card.addAction(UIAction { [weak self] _ in self?.choose(c, fromTop: fromTop) }, for: .touchUpInside)
            cell.host(card, keepsFrame: true)
        case .result:
            break
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard case .result(let ref) = items[indexPath.row] else { return }
        choose(ChapterRef(ref.book, ref.chapter), verse: ref.verse)
    }
}

/// 권 줄(시안 book_row): 알약, 이름, 장 수, 펼침 표시
final class BookRow: UIControl {
    let book: Int
    // 속은 build()에서 만든다. 고르기 목록은 보이는 줄만 먼저 만들고 나머지는 창이 올라온 뒤에.
    private var capsule: CapsuleView!, count: UILabel!
    private let name = UILabel()
    private let chevron = UIImageView()
    private let line = UIView()
    private var built: Bool { capsule != nil }
    private var read: Int
    private static let down = Icon.down.image(size: 14, color: .black, width: 2.8).withRenderingMode(.alwaysTemplate)
    private static let right = Icon.right.image(size: 14, color: .black, width: 2.8).withRenderingMode(.alwaysTemplate)
    private(set) var isOpen = false
    var isLast = false { didSet { setNeedsLayout() } }

    init(book number: Int, read: Int, later: Bool = false) {
        book = number
        self.read = read
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityTraits = .button
        set(read: read, animated: false)
        style()
        if !later { build() }
    }
    required init?(coder: NSCoder) { fatalError() }

    func build() {
        guard !built else { return }
        let info = Canon.books[book - 1]
        let capsule = CapsuleView(tone: Canon.group(of: book).tone, fraction: CGFloat(read) / CGFloat(info.chapters))
        let count = TextStyle.text.label("\(info.chapters)\(info.unit)", color: Theme.sub, zoom: Theme.scale)
        self.capsule = capsule
        self.count = count
        name.text = info.name
        name.textColor = Theme.ink
        chevron.image = info.chapters > 1 ? Self.down : Self.right
        chevron.tintColor = Theme.sub
        line.backgroundColor = Theme.line
        [capsule, name, count, chevron, line].forEach {
            $0.isUserInteractionEnabled = false
            addSubview($0)
        }
        setNeedsLayout()
    }

    func set(read: Int, animated: Bool) {
        let info = Canon.books[book - 1]
        self.read = read
        capsule?.setFraction(CGFloat(read) / CGFloat(info.chapters), animated: animated)
        let state = read == info.chapters ? ", 다 읽음" : read > 0 ? " 가운데 \(read)\(info.unit) 읽음" : ""
        accessibilityLabel = "\(info.name), \(info.chapters)\(info.unit)\(state)"
    }

    private func style() {
        name.font = (isOpen ? TextStyle.rowOn : TextStyle.row).font(Theme.scale)
        let single = Canon.books[book - 1].chapters == 1
        accessibilityValue = single ? nil : isOpen ? "펼침" : "접힘"
    }

    /// 움직임 블록 안에서 부르면 표시가 돌고 구분선이 옅어진다
    func setOpen(_ open: Bool) {
        if open != isOpen {
            isOpen = open
            style()
            setNeedsLayout()
        }
        if Canon.books[book - 1].chapters > 1 {
            chevron.transform = open ? CGAffineTransform(rotationAngle: .pi * 0.999) : .identity
        }
        line.alpha = open || isLast ? 0 : 1
    }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }

    // 움직이는 중에 시작한 누름. UIControl은 옮겨 간 배치 자리로 안팎을 보므로 창 좌표로 직접 본다.
    fileprivate var startedMoving = false
    private var pressed: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        pressed = startedMoving ? touches.first?.location(in: nil) : nil
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let start = pressed, let end = touches.first?.location(in: nil) else { return super.touchesEnded(touches, with: event) }
        pressed = nil
        super.touchesCancelled(touches, with: event)        // UIControl의 판정은 버린다
        release(from: start, to: end)
    }

    /// 10pt 안에서 떼면 누른 것. 스크롤이 되면 touchesCancelled라 여기 오지 않는다.
    func release(from start: CGPoint, to end: CGPoint) {
        if hypot(end.x - start.x, end.y - start.y) <= 10 { sendActions(for: .touchUpInside) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard built else { return }
        let y = bounds.midY, w = bounds.width
        capsule.frame = CGRect(x: 22, y: y - 14, width: 11, height: 28)
        name.sizeToFit()
        name.center = CGPoint(x: 48 + name.bounds.width / 2, y: y)
        count.sizeToFit()
        count.center = CGPoint(x: w - 48 - count.bounds.width / 2, y: y + 0.5)
        chevron.bounds.size = chevron.image?.size ?? .zero
        chevron.center = CGPoint(x: w - 29, y: y)
        line.frame = CGRect(x: 48, y: bounds.height - 1, width: w - 68, height: 1)     // 줄 안에 두어야 목록 맨 위에 새지 않는다
        line.alpha = isOpen || isLast ? 0 : 1
    }
}

/// 펼친 권의 장 칸. 높이가 줄면 잘려서 접힌다.
final class ChipGrid: UIView {
    private(set) var tiles: [ChapterTile] = []
    let book: Int
    private let layout: PickLayout, width: CGFloat
    private let isRead: (ChapterRef) -> Bool, here: () -> ChapterRef?
    private let menu: ChipMenu?
    var dress: ((ChapterTile, ChapterRef) -> Void)?
    private let onTap: (ChapterRef) -> Void
    private var made: Set<Int> = []

    init(book: Int, width: CGFloat, layout: PickLayout, isRead: @escaping (ChapterRef) -> Bool,
         here: @escaping () -> ChapterRef?, menu: ChipMenu?, onTap: @escaping (ChapterRef) -> Void) {
        self.book = book; self.width = width; self.layout = layout
        self.isRead = isRead; self.here = here; self.menu = menu; self.onTap = onTap
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: CGFloat(layout.gridHeight(book))))
        clipsToBounds = true
    }
    required init?(coder: NSCoder) { fatalError() }

    func build(rows: Range<Int>) {
        let count = Canon.books[book - 1].chapters, columns = layout.columns
        let low = min(count, rows.lowerBound * columns), high = min(count, rows.upperBound * columns)
        for i in low..<high { make(i) }
    }

    func buildAll() {
        for i in 0..<Canon.books[book - 1].chapters { make(i) }
    }

    private func make(_ i: Int) {
        guard made.insert(i).inserted else { return }
        let info = Canon.books[book - 1], c = ChapterRef(book, i + 1)
        let tile = ChapterTile(number: c.chapter, isRead: isRead(c), isHere: here() == c,
                               tone: Canon.group(of: book).tone, unit: info.unit)
        let gap = CGFloat(PickLayout.gap), h = CGFloat(layout.tileHeight), columns = layout.columns
        let w = (width - 40 - CGFloat(columns - 1) * gap) / CGFloat(columns)
        tile.frame = CGRect(x: 20 + CGFloat(i % columns) * (w + gap), y: 2 + CGFloat(i / columns) * (h + gap), width: w, height: h)
        tile.chapter = c
        dress?(tile, c)
        menu?.attach(tile, c)
        tile.addAction(UIAction { [weak self] _ in self?.onTap(c) }, for: .touchUpInside)
        addSubview(tile)
        tiles.append(tile)
    }

    func tile(_ chapter: Int) -> ChapterTile? { tiles.first { $0.number == chapter } }
}

/// 위에 붙은 권 이름: 바탕 위에 줄, 아래 14pt는 옅어진다
final class StickyBook: UIView {
    private(set) var row: BookRow?
    var onTap: (() -> Void)?
    private let back = UIView()
    private let fade = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        back.backgroundColor = Theme.bg
        addSubview(back)
        layer.addSublayer(fade)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 다른 권이 붙으면 줄을 바꾼다
    func show(_ next: BookRow) {
        next.addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)
        row?.removeFromSuperview()
        row = next
        next.setOpen(true)
        addSubview(next)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height - 14
        back.frame = CGRect(x: 0, y: 0, width: bounds.width, height: h)
        row?.frame = back.frame
        let bg = Theme.bg.resolvedColor(with: traitCollection)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.colors = [bg.cgColor, bg.withAlphaComponent(0).cgColor]
        fade.frame = CGRect(x: 0, y: h, width: bounds.width, height: 14)
        CATransaction.commit()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { point.y >= 0 && point.y < bounds.height - 14 }
}

/// 줄과 칸을 담는 판. 움직이는 중에는 화면에 보이는 자리로 누른 것을 가린다.
final class BookContent: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let list = superview as? UIScrollView
        let moving = list?.layer.animationKeys()?.isEmpty == false
            || subviews.contains { $0.layer.animationKeys()?.isEmpty == false }
        if moving, let list, let shown = list.layer.presentation() {
            let y = point.y - list.bounds.minY + shown.bounds.minY
            for case let row as BookRow in subviews where row.layer.presentation()?.frame.contains(CGPoint(x: point.x, y: y)) == true {
                row.startedMoving = true
                return row
            }
        }
        let hit = super.hitTest(point, with: event)
        if moving, hit is BookRow || hit is ChapterTile { return self }       // 옮겨 간 배치 자리의 줄·칸은 잡지 않는다
        (hit as? BookRow)?.startedMoving = false
        return hit
    }
}

/// 결과를 담는 줄
final class HostCell: UITableViewCell {
    private(set) var hosted: UIView?
    private var keepsFrame = false

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }

    func host(_ view: UIView, keepsFrame: Bool = false) {
        hosted = view
        self.keepsFrame = keepsFrame
        contentView.addSubview(view)
        contentView.clipsToBounds = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !keepsFrame { hosted?.frame = contentView.bounds }
    }
}

/// 찾은 절 한 줄: 자리, 발췌 두 줄, 구분선
final class ResultCell: UITableViewCell {
    private let place = UILabel()
    private let lines = [UILabel(), UILabel()]
    private let line = UIView()
    private var zoom: CGFloat = 1

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        place.textColor = Theme.sub
        line.backgroundColor = Theme.line
        ([place, line] + lines).forEach(contentView.addSubview)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    func fill(title: String, lines texts: [NSAttributedString], zoom: CGFloat) {
        self.zoom = zoom
        place.font = TextStyle.smallStrong.font(zoom)
        place.text = title
        for (i, label) in lines.enumerated() { label.attributedText = i < texts.count ? texts[i] : nil }
        accessibilityLabel = title + ". " + texts.map(\.string).joined(separator: " ")
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = contentView.bounds.width
        place.frame = CGRect(x: 20, y: 22 * zoom - 9 * zoom, width: w - 40, height: 18 * zoom)
        for (i, label) in lines.enumerated() {
            label.frame = CGRect(x: 20, y: (50 + CGFloat(i) * 29) * zoom - 14.5 * zoom, width: w - 40 + 4, height: 29 * zoom)
        }
        line.frame = CGRect(x: 20, y: contentView.bounds.height - 1, width: w - 40, height: 1)
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        contentView.alpha = highlighted ? 0.6 : 1
    }
}

/// 찾은 자리의 카드
final class CardView: UIControl {
    private let chevron = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.panel
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        chevron.image = Icon.right.image(size: 15, color: .black, width: 2.8).withRenderingMode(.alwaysTemplate)
        chevron.tintColor = Theme.sub
        addSubview(chevron)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    func fill(title: String, style: TextStyle, titleY: CGFloat, zoom: CGFloat) {
        let label = style.label(title, color: Theme.ink, zoom: zoom)
        label.tighten()
        add(label, x: 18, y: titleY)
        chevron.sizeToFit()
        chevron.center = CGPoint(x: bounds.width - 24, y: titleY)
    }

    /// y는 글 줄의 가운데
    func add(_ label: UILabel, x: CGFloat, y: CGFloat) {
        label.sizeToFit()
        label.frame.origin = CGPoint(x: x, y: y - label.bounds.height / 2)
        label.isUserInteractionEnabled = false
        addSubview(label)
    }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }
}
