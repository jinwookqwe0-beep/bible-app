import UIKit

/// 메모 모아 보기(시안 memos, memo_item, memos_bible, memos_empty). 목록 셈은 Core/MemoList.
/// 이 탭 뒤에는 본문이 없어서 메모 창을 쓰는 MemoHost를 따로 두고, 창은 아래 막대 위(root.view)에 띄운다.
final class MemoController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    struct Entry: Equatable {
        let item: MemoItem
        let lines: [String]     // 메모 글, 또는 칠한 성경 글(두 줄까지)
        let verse: String       // 메모 아래의 회색 성경 글 한 줄
        let place: String, date: String
    }
    enum Row: Equatable {
        case header(title: String, book: Int?, read: Int)
        case item(Entry)

        var key: String {
            switch self {
            case .header(let title, _, _): return "h:" + title
            case .item(let e): return e.item.id.map { "m:" + $0 } ?? "p:" + e.item.refs.map(\.key).joined(separator: ",")
            }
        }
    }

    var onRead: ((Ref) -> Void)?        // 칠한 절: 그 절을 본문에서
    var onBible: (() -> Void)?          // "성경 펴기"

    private let model: AppModel
    private(set) var host: MemoHost!
    let table = UITableView(frame: .zero, style: .plain)
    private(set) var rows: [Row] = []
    let segments = SegmentsView(items: ["모두", "메모", "칠한 절"])
    let orderButton = WideButton(type: .custom)
    private let orderLabel = UILabel(), orderIcon = UIImageView()
    private var titleLabel = UILabel()
    private let headBack = UIView()
    private let topFade = CAGradientLayer(), bottomFade = CAGradientLayer()
    private var empty: UIView?
    private(set) var emptyTitle: String?
    private(set) var emptyButton: UIButton?
    private var shown = false

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 창과 띠를 올릴 곳(아래 막대보다 위). 한 번만.
    func attach(to root: UIView) {
        host = MemoHost(model: model, host: root)
        host.overlay.frame = root.bounds
        host.overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.addSubview(host.overlay)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        table.backgroundColor = Theme.bg
        table.separatorStyle = .none
        table.showsVerticalScrollIndicator = false
        table.contentInsetAdjustmentBehavior = .never
        table.sectionHeaderTopPadding = 0
        table.estimatedRowHeight = 0        // 높이를 다 알고 있어야 지우고 돌아와도 보던 자리가 안 밀린다
        table.dataSource = self
        table.delegate = self
        table.register(MemoItemCell.self, forCellReuseIdentifier: "item")
        table.register(MemoHeaderCell.self, forCellReuseIdentifier: "header")
        view.addSubview(table)
        headBack.backgroundColor = Theme.bg
        view.addSubview(headBack)
        view.layer.addSublayer(topFade)
        view.layer.addSublayer(bottomFade)
        segments.addAction(UIAction { [weak self] _ in self?.filtered() }, for: .valueChanged)
        view.addSubview(segments)
        orderIcon.image = Icon.down.image(size: 12, color: .black, width: 3).withRenderingMode(.alwaysTemplate)
        orderIcon.tintColor = Theme.sub
        [orderLabel, orderIcon].forEach {
            $0.isUserInteractionEnabled = false
            orderButton.addSubview($0)
        }
        orderButton.showsMenuAsPrimaryAction = true
        view.addSubview(orderButton)
        makeLabels()
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .modelChanged, object: model)
        NotificationCenter.default.addObserver(self, selector: #selector(resigning),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) {
            (self: MemoController, _: UITraitCollection) in
            self.makeLabels()
            self.view.setNeedsLayout()
            self.reload(animated: false)
        }
    }

    private func makeLabels() {
        titleLabel.removeFromSuperview()
        titleLabel = TextStyle.big.label("메모", color: Theme.ink, zoom: Theme.scale)
        titleLabel.accessibilityTraits = .header
        view.addSubview(titleLabel)
        orderLabel.font = TextStyle.text.font(Theme.scale)
        orderLabel.textColor = Theme.ink
        fillOrder()
    }

    private func fillOrder() {
        let order = model.memoOrder
        orderLabel.text = order == .recent ? "최근 순" : "성경 순"
        orderButton.accessibilityLabel = "순서, " + (orderLabel.text ?? "")
        orderButton.menu = UIMenu(children: [(AppModel.MemoOrder.recent, "최근 순"), (.bible, "성경 순")].map { value, title in
            UIAction(title: title, state: value == order ? .on : .off) { [weak self] _ in self?.setOrder(value) }
        })
        if isViewLoaded { view.setNeedsLayout() }
    }

    func setOrder(_ order: AppModel.MemoOrder) {
        model.memoOrder = order
        fillOrder()
        reload(animated: false)
        scrollToTop()
    }

    private func filtered() {
        reload(animated: false)
        scrollToTop()
    }

    private func scrollToTop() { table.setContentOffset(CGPoint(x: 0, y: -table.contentInset.top), animated: false) }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width, h = view.bounds.height, safe = view.safeAreaInsets.top
        let resized = table.frame.width != w
        table.frame = view.bounds
        if table.contentInset.top != safe + 102 {
            table.contentInset = UIEdgeInsets(top: safe + 102, left: 0, bottom: 134, right: 0)
            scrollToTop()
        }
        headBack.frame = CGRect(x: 0, y: 0, width: w, height: safe + 92)
        titleLabel.sizeToFit()
        titleLabel.center = CGPoint(x: 20 + titleLabel.bounds.width / 2, y: safe + 22)
        orderLabel.sizeToFit()
        let text = orderLabel.bounds.width
        orderButton.frame = CGRect(x: w - 37 - text - 8, y: safe + 4, width: text + 8 + 17 + 8, height: 36)
        orderLabel.center = CGPoint(x: 8 + text / 2, y: 18)
        orderIcon.sizeToFit()
        orderIcon.center = CGPoint(x: 8 + text + 11, y: 19)
        segments.frame = CGRect(x: 20, y: safe + 50, width: w - 40, height: 36)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let bg = Theme.bg.resolvedColor(with: traitCollection), clear = bg.withAlphaComponent(0).cgColor
        topFade.frame = CGRect(x: 0, y: safe + 92, width: w, height: 10)
        topFade.colors = [bg.cgColor, clear]
        bottomFade.frame = CGRect(x: 0, y: h - 130, width: w, height: 130)
        bottomFade.locations = [0, NSNumber(value: 48.0 / 130), 1]
        bottomFade.colors = [clear, bg.cgColor, bg.cgColor]
        CATransaction.commit()
        if resized { reload(animated: false) }
    }

    // MARK: 탭

    func willShow() {
        shown = true
        reload(animated: false)
    }

    /// 다른 탭으로: 쓰던 것을 저장한다
    func leave() {
        shown = false
        host.save()
    }

    @objc private func resigning() { host?.save() }

    @objc private func changed() {
        if shown { reload(animated: true) }
    }

    // MARK: 목록

    private var filter: MemoList.Filter { MemoList.Filter(rawValue: segments.selectedIndex) ?? .all }

    func reload(animated: Bool) {
        guard isViewLoaded, view.bounds.width > 0 else { return }
        var next: [Row] = []
        var any = false
        if let store = model.store {
            let now = Date(timeIntervalSince1970: Double(store.now) / 1000)
            let bible = model.memoOrder == .bible
            let sections = MemoList.sections(store.records, filter: filter, bibleOrder: bible, now: now, calendar: store.calendar)
            any = !MemoList.sections(store.records, filter: .all, bibleOrder: bible, now: now, calendar: store.calendar).isEmpty
            for section in sections {
                let read = section.book.map { book in
                    (1...Canon.books[book - 1].chapters).filter { store.isRead(ChapterRef(book, $0)) }.count
                } ?? 0
                next.append(.header(title: section.title, book: section.book, read: read))
                next += section.items.map { .item(entry($0, now: now, calendar: store.calendar)) }
            }
        }
        showEmpty(next.isEmpty ? (!any ? "아직 적은 것이 없어요" : filter == .memos ? "아직 적은 메모가 없어요" : "아직 칠한 절이 없어요") : nil,
                  controls: any)
        let changes = next.map(\.key).difference(from: rows.map(\.key))
        rows = next
        guard animated, !changes.isEmpty, table.window != nil else { return table.reloadData() }
        table.performBatchUpdates({
            for change in changes {
                switch change {
                case .remove(let i, _, _): table.deleteRows(at: [IndexPath(row: i, section: 0)], with: .fade)
                case .insert(let i, _, _): table.insertRows(at: [IndexPath(row: i, section: 0)], with: .fade)
                }
            }
        }, completion: { [weak self] _ in self?.table.reloadData() })
    }

    private func width(_ s: String, _ font: UIFont, _ kern: CGFloat) -> CGFloat { (s as NSString).size(withAttributes: [.font: font, .kern: kern]).width }

    private func entry(_ item: MemoItem, now: Date, calendar: Calendar) -> Entry {
        let z = Theme.scale, room = view.bounds.width - 40
        let verses = item.refs.compactMap { ref in
            model.scripture?.chapter(ChapterRef(ref.book, ref.chapter))?.verses.first { $0.number == ref.verse }?.text
        }.joined(separator: " ")
        func wrap(_ s: String, _ font: UIFont, _ most: Int, _ room: CGFloat, kern: CGFloat = 0) -> [String] {
            s.isEmpty ? [] : Query.wrap(s, most: most) { width($0, font, kern) <= room }
        }
        return Entry(item: item,
                     lines: item.isMemo ? wrap(VerseActions.cleanLine(item.text), TextStyle.text17.font(z), 2, room, kern: Theme.tracking)
                                        : wrap(verses, TextStyle.quote.font(z), 2, room - 4),
                     verse: item.isMemo ? wrap(verses, TextStyle.verse1.font(z), 1, room).first ?? "" : "",
                     place: MemoList.title(item.refs), date: MemoDate.short(item.at, now: now, calendar: calendar))
    }

    private func showEmpty(_ title: String?, controls: Bool) {
        segments.isHidden = !controls
        orderButton.isHidden = !controls
        table.isHidden = title != nil
        emptyTitle = title
        empty?.removeFromSuperview()
        empty = nil
        emptyButton = nil
        guard let title else { return }
        let z = Theme.scale, w = view.bounds.width, safe = view.safeAreaInsets.top
        let box = UIView(frame: CGRect(x: 0, y: safe + 290, width: w, height: 160 + 48 * z))
        // 기록을 못 열었으면 없는 것처럼 말하지 않는다
        let closed = model.store == nil
        let texts: [(String, TextStyle, UIColor, CGFloat)] = closed
            ? [("기록을 열지 못했어요", .title, Theme.ink, 20), ("적어 둔 기록은 그대로 있어요", .text, Theme.sub, 52)]
            : [(title, .title, Theme.ink, 20), ("본문에서 절을 누르면", .text, Theme.sub, 52), ("칠하거나 메모로 뺄 수 있어요.", .text, Theme.sub, 73)]
        for (i, (text, style, color, y)) in texts.enumerated() {
            let label = style.label(text, color: color, zoom: z)
            label.tighten()
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            if i == 0 { label.accessibilityTraits = .header }
            label.frame = CGRect(x: 20, y: y * z - 14 * z, width: w - 40, height: 28 * z)
            box.addSubview(label)
        }
        let button = LongButton("성경 펴기", background: Theme.pale, foreground: Theme.ink)
        button.frame = CGRect(x: w / 2 - 80 * z, y: 100 * z, width: 160 * z, height: 48 * z)
        button.addAction(UIAction { [weak self] _ in self?.onBible?() }, for: .touchUpInside)
        box.addSubview(button)
        box.frame.size.height = button.frame.maxY
        view.insertSubview(box, aboveSubview: table)
        empty = box
        emptyButton = button
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        switch rows[indexPath.row] {
        case .header(_, let book, _):
            return book == nil ? (indexPath.row == 0 ? 32 : 38) * Theme.scale : 44 * max(1, Theme.scale)
        case .item(let e):
            return MemoItemCell.height(e) * Theme.scale
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch rows[indexPath.row] {
        case .header(let title, let book, let read):
            let cell = tableView.dequeueReusableCell(withIdentifier: "header", for: indexPath) as! MemoHeaderCell
            cell.fill(title: title, book: book, read: read, first: indexPath.row == 0)
            return cell
        case .item(let e):
            let cell = tableView.dequeueReusableCell(withIdentifier: "item", for: indexPath) as! MemoItemCell
            cell.fill(e)
            return cell
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard case .item(let e) = rows[indexPath.row] else { return }
        if let id = e.item.id { host.show(id) } else { onRead?(e.item.refs[0]) }
    }
}

/// 목록의 머리: 최근 순은 달, 성경 순은 알약과 권 이름
final class MemoHeaderCell: UITableViewCell {
    private let label = UILabel()
    private var capsule: CapsuleView?
    private var first = false

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        contentView.addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .header
    }
    required init?(coder: NSCoder) { fatalError() }

    func fill(title: String, book: Int?, read: Int, first: Bool) {
        self.first = first
        capsule?.removeFromSuperview()
        capsule = book.map { CapsuleView(tone: Canon.group(of: $0).tone, fraction: CGFloat(read) / CGFloat(Canon.books[$0 - 1].chapters)) }
        if let capsule { contentView.addSubview(capsule) }
        label.font = (book == nil ? TextStyle.smallStrong : TextStyle.strong16).font(Theme.scale)
        label.textColor = book == nil ? Theme.sub : Theme.ink
        label.text = title
        accessibilityLabel = title
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.sizeToFit()
        let z = Theme.scale
        if let capsule {
            let middle = contentView.bounds.height - 16 * max(1, z)
            capsule.frame = CGRect(x: 20, y: middle - 14, width: 11, height: 28)
            label.center = CGPoint(x: 42 + label.bounds.width / 2, y: middle)
        } else {
            label.center = CGPoint(x: 20 + label.bounds.width / 2, y: (first ? 18 : 26) * z)
        }
    }
}

/// 목록의 한 항목. 메모는 내 글 두 줄과 회색 성경 글 한 줄, 칠한 절은 노란 성경 글 두 줄과 한 줄.
final class MemoItemCell: UITableViewCell {
    private let backs = [UIView(), UIView()]
    private let texts = [UILabel(), UILabel()]
    private let verse = UILabel(), lineIcon = UIImageView(), line = UILabel()
    private let icon = UIImageView(), square = UIView()
    private let place = UILabel(), date = UILabel(), divider = UIView()
    private var entry: MemoController.Entry?

    /// 배율 1에서의 높이
    static func height(_ e: MemoController.Entry) -> CGFloat {
        let n = CGFloat(e.lines.count)
        if e.item.isMemo { return 22 + 25 * n + (e.verse.isEmpty ? 1 : 27) + 22 }
        return 22 + 29 * n + 1 + (e.item.text.isEmpty ? 0 : 26) + 22
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        for back in backs {
            back.backgroundColor = Theme.mark
            back.layer.cornerRadius = 3
        }
        verse.textColor = Theme.sub
        line.textColor = Theme.ink
        lineIcon.image = Icon.line.image(size: 15, color: .black).withRenderingMode(.alwaysTemplate)
        lineIcon.tintColor = Theme.markInk
        icon.image = Icon.note.image(size: 15, color: .black).withRenderingMode(.alwaysTemplate)
        icon.tintColor = Theme.accent
        // 시안: 칠한 절의 네모는 밝게 노랑, 어둡게 진한 노랑 글자색
        square.backgroundColor = UIColor { traits in
            (traits.userInterfaceStyle == .dark ? Theme.markInk : Theme.mark).resolvedColor(with: traits)
        }
        square.layer.cornerRadius = 3
        place.textColor = Theme.ink
        date.textColor = Theme.sub
        divider.backgroundColor = Theme.line
        (backs + texts + [verse, lineIcon, line, icon, square, place, date, divider]).forEach(contentView.addSubview)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    func fill(_ e: MemoController.Entry) {
        entry = e
        let z = Theme.scale, memo = e.item.isMemo
        for (i, label) in texts.enumerated() {
            label.font = (memo ? TextStyle.text17 : TextStyle.quote).font(z)
            label.textColor = Theme.ink
            label.attributedText = nil
            label.text = i < e.lines.count ? e.lines[i] : nil
            if memo { label.tighten() }
        }
        backs.enumerated().forEach { $1.isHidden = memo || $0 >= e.lines.count }
        verse.font = TextStyle.verse1.font(z)
        verse.text = e.verse
        verse.isHidden = !memo || e.verse.isEmpty
        line.font = TextStyle.text.font(z)
        line.text = e.item.text
        line.isHidden = memo || e.item.text.isEmpty
        lineIcon.isHidden = line.isHidden
        icon.isHidden = !memo
        square.isHidden = memo
        place.font = TextStyle.smallStrong.font(z)
        place.text = e.place
        date.font = TextStyle.small.font(z)
        date.text = e.date
        let body = memo ? "메모. " + VerseActions.cleanLine(e.item.text)
            : "칠한 절. " + e.lines.joined(separator: " ") + (e.item.text.isEmpty ? "" : " 한 줄. " + e.item.text)
        accessibilityLabel = "\(body). \(e.place), \(e.date)"
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let e = entry else { return }
        let z = Theme.scale, w = contentView.bounds.width, memo = e.item.isMemo
        let step: CGFloat = memo ? 25 : 29
        for (i, label) in texts.enumerated() where i < e.lines.count {
            let y = (22 + (memo ? 0 : 2) + step * CGFloat(i)) * z
            label.sizeToFit()
            label.frame = CGRect(x: 20, y: y - step * z / 2, width: min(label.bounds.width, w - 40), height: step * z)
            backs[i].frame = CGRect(x: 18, y: y - 12.5 * z, width: label.frame.width + 4, height: 25 * z)
        }
        let after = (22 + step * CGFloat(e.lines.count) + 1) * z
        verse.frame = CGRect(x: 20, y: after - 12 * z, width: w - 40, height: 24 * z)
        lineIcon.sizeToFit()
        lineIcon.center = CGPoint(x: 27, y: after + z)
        line.frame = CGRect(x: 40, y: after - 10.5 * z, width: w - 60, height: 21 * z)
        let foot = contentView.bounds.height - 22 * z
        icon.sizeToFit()
        icon.center = CGPoint(x: 27, y: foot)
        square.frame = CGRect(x: 21, y: foot - 6, width: 12, height: 12)
        date.sizeToFit()
        date.center = CGPoint(x: w - 20 - date.bounds.width / 2, y: foot)
        place.sizeToFit()
        place.frame = CGRect(x: 40, y: foot - place.bounds.height / 2,
                             width: min(place.bounds.width, w - 60 - date.bounds.width - 8), height: place.bounds.height)
        divider.frame = CGRect(x: 20, y: contentView.bounds.height - 0.5, width: w - 40, height: 1)
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        contentView.alpha = highlighted ? 0.6 : 1
    }
}
