import UIKit

/// 통독 첫 화면(시안 화면.py home). 놓는 셈은 Core/PlanLayout이 하고 여기서는 놓기만 한다.
final class PlanController: UIViewController {
    enum Entrance { case tab, slide }      // 탭으로 돌아옴, "통독으로" 밀고 들어옴
    var onRead: ((ChapterRef) -> Void)?    // 통독으로 열기
    var onBook: ((Int) -> Void)?           // 권 줄
    var onSettings: (() -> Void)?
    var menu: ChipMenu?                    // 오늘 장 칸 길게 누르기

    private let model: AppModel
    private let scroll = DragScroll()
    private let content = UIView()
    private let headBack = UIView()
    private let topFade = CAGradientLayer(), bottomFade = CAGradientLayer()
    private var titleLabel = UILabel(), readCount = UILabel(), total = UILabel()
    private let gear = RoundButton(.gear, label: "설정", iconSize: 20)
    let dueDot = UIView()                   // 갈색 점: 백업한 지 2주가 지남
    private var tracks: [(back: UIView, fill: UIView)] = []

    private var rows: [Int: PlanRow] = [:]
    private var blocks: [PlanBlock] = []
    private var stems: [UIView] = []

    private(set) var drawn: PlanLayout?     // 지금 그려져 있는 상태. 안 보이는 동안에는 그대로 둔다.
    private(set) var buildSeconds = 0.0     // 처음 한 번 셈해 놓는 데 걸린 시간(시연)
    private var drawnDay = ""
    private var builtFor = CGRect.zero
    private var shown = true                // 켜면 통독 탭
    private var work: DispatchWorkItem?     // 들어온 뒤에 할 차오름

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.addSubview(content)
        view.addSubview(scroll)
        headBack.backgroundColor = Theme.bg
        view.addSubview(headBack)
        view.layer.addSublayer(topFade)
        view.layer.addSublayer(bottomFade)
        for _ in Canon.groups {
            let back = UIView(), fill = UIView()
            back.backgroundColor = Theme.pale
            back.clipsToBounds = true
            back.addSubview(fill)
            view.addSubview(back)
            tracks.append((back, fill))
        }
        for (tone, track) in zip(Canon.groups.map(\.tone), tracks) { track.fill.backgroundColor = Theme.tone(tone) }
        gear.addAction(UIAction { [weak self] _ in self?.onSettings?() }, for: .touchUpInside)
        view.addSubview(gear)
        dueDot.backgroundColor = Theme.markInk
        dueDot.layer.borderWidth = 2
        dueDot.bounds.size = CGSize(width: 14, height: 14)
        dueDot.layer.cornerRadius = 7
        dueDot.isUserInteractionEnabled = false
        view.addSubview(dueDot)
        makeHeadLabels()
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .modelChanged, object: model)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) {
            (self: PlanController, _: UITraitCollection) in
            self.builtFor = .zero
            self.makeHeadLabels()
            self.view.setNeedsLayout()
        }
    }

    private func makeHeadLabels() {
        [titleLabel, readCount, total].forEach { $0.removeFromSuperview() }
        let z = Theme.scale
        titleLabel = TextStyle.big.label("통독", color: Theme.ink, zoom: z)
        titleLabel.accessibilityTraits = .header
        readCount = TextStyle.small.label(color: Theme.ink, zoom: z)
        total = TextStyle.small.label("전체 \(PlanLayout.number(Canon.chapters.count))장", color: Theme.sub, zoom: z)
        [titleLabel, readCount, total].forEach(view.addSubview)
        fillCount()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size, safe = view.safeAreaInsets.top
        headBack.frame = CGRect(x: 0, y: 0, width: size.width, height: safe + 96)
        gear.center = CGPoint(x: size.width - 38, y: safe + 22)
        dueDot.center = CGPoint(x: gear.center.x + 14, y: gear.center.y - 13)
        dueDot.layer.borderColor = Theme.bg.resolvedColor(with: traitCollection).cgColor
        refreshDue()
        layoutHeadLabels()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let bg = Theme.bg.resolvedColor(with: traitCollection), clear = bg.withAlphaComponent(0).cgColor
        topFade.frame = CGRect(x: 0, y: safe + 96, width: size.width, height: 18)
        topFade.colors = [bg.cgColor, clear]
        bottomFade.frame = CGRect(x: 0, y: size.height - 130, width: size.width, height: 130)
        bottomFade.locations = [0, NSNumber(value: 48.0 / 130), 1]
        bottomFade.colors = [clear, bg.cgColor, bg.cgColor]
        CATransaction.commit()
        let key = CGRect(x: 0, y: safe, width: size.width, height: size.height)
        guard key != builtFor && size.width > 0 else { return }
        builtFor = key
        scroll.frame = view.bounds
        scroll.contentInset = UIEdgeInsets(top: safe + 114, left: 0, bottom: 134, right: 0)
        work?.cancel()
        let start = CFAbsoluteTimeGetCurrent()
        rebuild(layout())
        if buildSeconds == 0 { buildSeconds = CFAbsoluteTimeGetCurrent() - start }
        scrollToToday()
    }

    private func layoutHeadLabels() {
        let width = view.bounds.width, safe = view.safeAreaInsets.top
        [titleLabel, readCount, total].forEach { $0.sizeToFit() }
        titleLabel.center = CGPoint(x: 20 + titleLabel.bounds.width / 2, y: safe + 22)
        readCount.center = CGPoint(x: 20 + readCount.bounds.width / 2, y: safe + 82)
        total.center = CGPoint(x: width - 20 - total.bounds.width / 2, y: safe + 82)
        let room = Double(width) - 40 - 27
        var x: CGFloat = 20
        for (track, w) in zip(tracks, PlanLayout.stripWidths(room: room)) {
            track.back.frame = CGRect(x: x, y: safe + 56, width: CGFloat(w), height: 10)
            track.back.layer.cornerRadius = min(10, CGFloat(w)) / 2
            x += CGFloat(w) + 3
        }
        fillStrip()
    }

    private func fillStrip() {
        guard let drawn else { return }
        for (track, fraction) in zip(tracks, drawn.stripFractions) {
            track.fill.frame = CGRect(x: 0, y: 0, width: track.back.bounds.width * CGFloat(fraction), height: 10)
        }
    }

    private static let closed = "기록을 열지 못했어요"

    private func fillCount() {
        readCount.text = model.store == nil ? Self.closed : "\(PlanLayout.number(drawn?.total ?? 0))장 읽음"
        if isViewLoaded && view.bounds.width > 0 { layoutHeadLabels() }
    }

    // MARK: 상태

    private func layout() -> PlanLayout {
        let today = model.store?.today() ?? Store.Today(chapters: [], unread: [], next: nil)
        return PlanLayout(today: today, perDay: model.store?.perDay ?? 1, scale: Double(Theme.scale),
                          isRead: { model.store?.isRead($0) ?? false })
    }

    /// 안 보이는 동안에는 다시 그리지 않는다(들어올 때 앞 상태에서 움직인다)
    @objc private func changed() {
        refreshDue()
        // 못 열었던 기록을 다시 열었으면 통째로 다시 그린다
        if readCount.text == Self.closed && model.store != nil && drawn != nil { return redraw() }
        guard shown, drawn != nil else { return }
        work?.cancel()
        let newDay = drawnDay != model.store?.todayKey ?? ""
        apply(layout(), animated: !newDay)
        if newDay { scrollToToday() }
    }

    func refreshDue() {
        let due = model.store.map { BackupTime.due(lastExport: $0.lastExport?.at, started: model.startedAt, now: $0.now) } ?? false
        dueDot.isHidden = !due
        gear.accessibilityValue = due ? "백업할 때가 지났어요" : nil
    }

    func willShow(_ entrance: Entrance) {
        shown = true
        work?.cancel()
        guard let old = drawn else { return }
        let next = layout()
        // 자리 모양이 달라졌거나 하루가 바뀌었으면 움직이지 않고 새 모양으로 들어온다
        if !next.sameShape(as: old) || drawnDay != model.store?.todayKey ?? "" {
            rebuild(next)
            scrollToToday()
            return
        }
        fillVerses()
        if !todayVisible { scrollToToday() }
        guard next != old else { return }
        let item = DispatchWorkItem { [weak self] in self?.apply(next, animated: true) }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + (entrance == .slide ? 0.43 : 0.2), execute: item)
    }

    func didHide() {
        shown = false
        work?.cancel()
    }

    /// 덮인 동안 바꾼 기록을 움직임 없이 그린다. 읽은 곳을 고른 뒤에는 새 모양으로 들어온다.
    func redraw() {
        guard drawn != nil else { return }
        rebuild(layout())
        scrollToToday()
    }

    private func apply(_ next: PlanLayout, animated: Bool) {
        guard let old = drawn, next.sameShape(as: old) else { return rebuild(next) }
        if animated && Theme.reduceMotion {
            UIView.transition(with: view, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.update(next, animated: false)
            }
        } else {
            update(next, animated: animated)
        }
    }

    // MARK: 놓기

    private func rebuild(_ next: PlanLayout) {
        drawn = next
        drawnDay = model.store?.todayKey ?? ""
        content.subviews.forEach { $0.removeFromSuperview() }
        rows = [:]
        let width = view.bounds.width
        stems = next.stems.map { stem in
            let v = UIView(frame: CGRect(x: 44.5, y: CGFloat(stem.y0), width: 3, height: CGFloat(stem.y1 - stem.y0)))
            v.backgroundColor = stem.tone.map(Theme.tone) ?? Theme.pale
            content.addSubview(v)
            return v
        }
        for item in next.labels {
            let label = TextStyle.smallStrong.label(item.name, color: Theme.sub, zoom: Theme.scale)
            label.accessibilityTraits = .header
            label.sizeToFit()
            label.center = CGPoint(x: 92 + label.bounds.width / 2, y: CGFloat(item.y))
            content.addSubview(label)
        }
        for item in next.rows {
            let row = PlanRow(book: item.book, read: next.read[item.book - 1])
            row.frame = CGRect(x: 0, y: CGFloat(item.y), width: width, height: CGFloat(item.height))
            row.addAction(UIAction { [weak self] _ in self?.onBook?(item.book) }, for: .touchUpInside)
            content.addSubview(row)
            rows[item.book] = row
        }
        blocks = next.blocks.map { block in
            let v = PlanBlock(block, read: next.read[block.book - 1], width: width)
            for tile in v.chips { menu?.attach(tile, ChapterRef(block.book, tile.number)) }
            v.onButton = { [weak self] in self?.readToday() }
            v.onChip = { [weak self] chapter in self?.onRead?(ChapterRef(block.book, chapter)) }
            content.addSubview(v)
            return v
        }
        content.frame = CGRect(x: 0, y: 0, width: width, height: CGFloat(next.height))
        scroll.contentSize = content.bounds.size
        fillVerses()
        fillStrip()
        fillCount()
    }

    /// 자리는 그대로, 값만 바꾼다
    private func update(_ next: PlanLayout, animated: Bool) {
        drawn = next
        drawnDay = model.store?.todayKey ?? ""
        for (book, row) in rows { row.set(read: next.read[book - 1], animated: animated) }
        for (v, block) in zip(blocks, next.blocks) {
            v.set(block, read: next.read[block.book - 1], verse: firstVerse(block), animated: animated)
        }
        let paint = {
            for (v, stem) in zip(self.stems, next.stems) { v.backgroundColor = stem.tone.map(Theme.tone) ?? Theme.pale }
            self.fillStrip()
        }
        if animated {
            Motion.calm.run(paint)
            // 숫자는 차오름이 절반을 지날 때
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in self?.fillCount() }
        } else {
            paint()
            fillCount()
        }
    }

    /// 하루 1장 모양의 첫 절. 본문이 없으면 비운다(자리는 지킨다).
    private func firstVerse(_ block: PlanLayout.Block) -> String {
        block.first.flatMap { model.scripture?.chapter($0)?.verses.first { $0.kind == .normal }?.text } ?? ""
    }

    private func fillVerses() {
        for v in blocks { v.setVerse(firstVerse(v.block)) }
    }

    private func readToday() {
        guard let today = model.store?.today(), let c = today.unread.min() ?? today.next else { return }
        onRead?(c)
    }

    // MARK: 스크롤 자리

    private var viewport: CGFloat { view.bounds.height - 134 - scroll.contentInset.top }

    private var todayOffset: CGFloat {
        guard let drawn else { return 0 }
        let wanted = CGFloat(drawn.openOffset(viewport: Double(viewport), scale: Double(Theme.scale)))
        let most = content.bounds.height + scroll.contentInset.top + scroll.contentInset.bottom - scroll.bounds.height
        return min(wanted, max(0, most))
    }

    private var todayVisible: Bool {
        guard let block = drawn?.blocks.first else { return true }
        let top = scroll.contentOffset.y + scroll.contentInset.top
        return CGFloat(block.y + block.height) > top && CGFloat(block.y) < top + viewport
    }

    private func scrollToToday() {
        scroll.setContentOffset(CGPoint(x: 0, y: todayOffset - scroll.contentInset.top), animated: false)
    }

    /// 통독 탭에서 통독을 다시 누름
    func goToday() {
        guard drawn != nil else { return }
        let target = CGPoint(x: 0, y: todayOffset - scroll.contentInset.top)
        Motion.calm.run { self.scroll.contentOffset = target }
    }

    /// 견주는 사진: 이 권의 줄이 목록 맨 위에(시연)
    func scrollTo(book: Int) {
        guard let drawn, drawn.tops.indices.contains(book - 1) else { return }
        scroll.setContentOffset(CGPoint(x: 0, y: CGFloat(drawn.tops[book - 1]) - scroll.contentInset.top), animated: false)
    }

    var bookRows: [Int: PlanRow] { rows }
    var offset: CGFloat { scroll.contentOffset.y + scroll.contentInset.top }
    var todayBlocks: [PlanBlock] { blocks }
    var countText: String { readCount.text ?? "" }
}

/// 줄과 칸이 목록을 덮고 있어, 눌렀다가 끌어도 스크롤이 가져가야 한다
final class DragScroll: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool { true }
}

/// 권 줄: 알약, 이름, 장 수, 다 읽은 권의 체크
final class PlanRow: UIControl {
    private let book: Book
    private let tone: Tone
    private let capsule: CapsuleView
    private let name: UILabel, count: UILabel
    private let check = UIImageView()

    init(book number: Int, read: Int) {
        book = Canon.books[number - 1]
        tone = Canon.group(of: number).tone
        capsule = CapsuleView(tone: tone, fraction: CGFloat(read) / CGFloat(book.chapters), abbr: book.short)
        name = TextStyle.row.label(book.name, color: Theme.ink, zoom: Theme.scale)
        count = TextStyle.text.label("\(book.chapters)\(book.unit)", color: Theme.sub, zoom: Theme.scale)
        super.init(frame: .zero)
        [capsule, name, count, check].forEach(addSubview)
        [name, count, check].forEach { $0.isUserInteractionEnabled = false }
        isAccessibilityElement = true
        accessibilityTraits = .button
        mark(read)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func mark(_ read: Int) {
        let all = read == book.chapters, unit = book.unit
        check.isHidden = !all
        // 틴트로 칠해야 화면에 붙기 전에 만들어도 어두운 색이 맞는다
        check.image = Icon.check.image(size: 15, color: .black, width: 3).withRenderingMode(.alwaysTemplate)
        check.tintColor = Theme.toneInk(tone, 0.2)
        let state = all ? ", 다 읽음" : read > 0 ? " 가운데 \(read)\(unit) 읽음" : ""
        accessibilityLabel = "\(book.name), \(book.chapters)\(unit)\(state)"
    }

    func set(read: Int, animated: Bool) {
        capsule.setFraction(CGFloat(read) / CGFloat(book.chapters), animated: animated)
        mark(read)
    }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }

    override func layoutSubviews() {
        super.layoutSubviews()
        capsule.frame = CGRect(x: 26, y: 0, width: 40, height: bounds.height)
        name.sizeToFit()
        name.center = CGPoint(x: 92 + name.bounds.width / 2, y: bounds.midY)
        count.sizeToFit()
        count.center = CGPoint(x: 92 + name.bounds.width + 8 + count.bounds.width / 2, y: bounds.midY + 0.5)
        check.sizeToFit()
        check.center = CGPoint(x: bounds.width - 29, y: bounds.midY)
    }
}

/// 오늘 자리(시안 one_block, today_block). 위가 큰 알약의 위다.
final class PlanBlock: UIView {
    private(set) var block: PlanLayout.Block
    var onButton: (() -> Void)?
    var onChip: ((Int) -> Void)?

    private let tone: Tone
    private let capsule: CapsuleView
    private let heading: UILabel, name: UILabel, range: UILabel
    private let check = UIImageView()
    private let verse = UILabel()
    private(set) var button: PressButton?
    private let buttonTitle: UILabel
    private(set) var chips: [ChapterTile] = []
    private var verseText = ""

    init(_ block: PlanLayout.Block, read: Int, width: CGFloat) {
        let z = Theme.scale, book = Canon.books[block.book - 1]
        self.block = block
        tone = Canon.group(of: block.book).tone
        capsule = CapsuleView(tone: tone, fraction: CGFloat(read) / CGFloat(book.chapters), abbr: book.short)
        heading = TextStyle.smallStrong.label(color: Theme.accent, zoom: z)
        name = TextStyle.now.label(color: Theme.ink, zoom: z)
        range = TextStyle.row.label(color: Theme.sub, zoom: z)
        buttonTitle = TextStyle.button.label(color: Theme.onFill, zoom: z)
        super.init(frame: CGRect(x: 0, y: CGFloat(block.y), width: width, height: CGFloat(block.height)))
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.6
        verse.numberOfLines = 2
        [capsule, heading, name, range, check, verse].forEach(addSubview)
        capsule.frame = CGRect(x: 20, y: 0, width: 52, height: bounds.height)
        if block.button != nil {
            let b = PressButton(type: .custom)
            b.layer.cornerRadius = 25
            let top = block.range == nil ? CGFloat(PlanLayout.oneButtonTop(Double(z))) : CGFloat(72 + PlanLayout.chipsHeight(block.chips.count) + 12)
            b.frame = CGRect(x: 92, y: top, width: width - 112, height: 50)
            buttonTitle.textAlignment = .center
            buttonTitle.frame = b.bounds
            b.addSubview(buttonTitle)
            b.addAction(UIAction { [weak self] _ in self?.onButton?() }, for: .touchUpInside)
            addSubview(b)
            button = b
        }
        let columns = PlanLayout.columns, gap = CGFloat(PlanLayout.chipGap), h = CGFloat(PlanLayout.chipHeight)
        let chipWidth = (width - 112 - CGFloat(columns - 1) * gap) / CGFloat(columns)
        chips = block.chips.enumerated().map { i, chip in
            let tile = ChapterTile(number: chip.chapter, isRead: chip.isRead, isHere: chip.isHere, tone: tone, unit: book.unit)
            tile.frame = CGRect(x: 92 + CGFloat(i % columns) * (chipWidth + gap), y: 72 + CGFloat(i / columns) * (h + gap),
                                width: chipWidth, height: h)
            tile.addAction(UIAction { [weak self] _ in self?.onChip?(chip.chapter) }, for: .touchUpInside)
            addSubview(tile)
            return tile
        }
        fill(animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ next: PlanLayout.Block, read: Int, verse: String, animated: Bool) {
        block = next
        verseText = verse
        capsule.setFraction(CGFloat(read) / CGFloat(Canon.books[next.book - 1].chapters), animated: animated)
        for (tile, chip) in zip(chips, next.chips) where tile.isRead != chip.isRead || tile.isHere != chip.isHere {
            let change = { tile.isRead = chip.isRead; tile.isHere = chip.isHere }
            if animated {
                UIView.transition(with: tile, duration: Motion.calm.duration, options: [.transitionCrossDissolve, .allowUserInteraction], animations: change)
            } else {
                change()
            }
        }
        fill(animated: animated)
    }

    /// 옛 글은 0.075초까지 옅어지고 새 글은 0.11초부터 나타난다(겹쳐 보이지 않게, 움직임 8)
    private func swap(_ label: UILabel, to text: String, animated: Bool) {
        guard label.text != text else { return }
        if animated, let old = label.snapshotView(afterScreenUpdates: false) {
            old.frame = label.frame
            label.superview?.addSubview(old)
            UIView.animate(withDuration: 0.075, animations: { old.alpha = 0 }, completion: { _ in old.removeFromSuperview() })
            label.alpha = 0
            UIView.animate(withDuration: 0.14, delay: 0.11, options: .allowUserInteraction) { label.alpha = 1 }
        }
        label.text = text
    }

    private func fill(animated: Bool) {
        let z = Theme.scale, one = block.range == nil
        swap(heading, to: block.heading, animated: animated)
        swap(name, to: block.title, animated: animated)
        range.text = block.range
        if let b = block.button {
            swap(buttonTitle, to: b.title, animated: animated)
            button?.accessibilityLabel = b.title
            let colors = { () -> Void in self.button?.backgroundColor = b.quiet ? Theme.pale : Theme.fill }
            if animated { Motion.calm.run(colors) } else { colors() }
            buttonTitle.textColor = b.quiet ? Theme.ink : Theme.onFill
        }
        let y: CGFloat = one ? z : 1
        heading.sizeToFit()
        heading.center = CGPoint(x: 92 + heading.bounds.width / 2, y: 12 * y)
        name.sizeToFit()
        let most = bounds.width - 112 - (one ? 30 : 0)
        name.frame.size.width = min(name.bounds.width, most)
        name.center = CGPoint(x: 92 + name.bounds.width / 2, y: 42 * y)
        range.isHidden = one
        range.sizeToFit()
        range.center = CGPoint(x: 92 + name.bounds.width + 10 + range.bounds.width / 2, y: 45)
        let showCheck = one && block.done
        check.image = Icon.check.image(size: 19 * z, color: .black, width: 3).withRenderingMode(.alwaysTemplate)
        check.tintColor = Theme.toneInk(tone, 0.2)
        check.sizeToFit()
        check.center = CGPoint(x: 92 + name.bounds.width + 18, y: 43 * z)
        if animated && showCheck && check.alpha == 0 {
            UIView.animate(withDuration: 0.14, delay: 0.11, options: .allowUserInteraction) { self.check.alpha = 1 }
        } else {
            check.alpha = showCheck ? 1 : 0
        }
        verse.isHidden = !one
        paintVerse(animated: animated)
    }

    func setVerse(_ text: String) {
        guard text != verseText else { return }
        verseText = text
        paintVerse(animated: false)
    }

    private func paintVerse(animated: Bool) {
        guard !verse.isHidden else { return }
        let z = Theme.scale, font = TextStyle.quote.font(z), line = TextStyle.quote.line * z
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = line
        paragraph.maximumLineHeight = line
        paragraph.lineBreakStrategy = .hangulWordPriority
        let text = NSAttributedString(string: verseText, attributes: [
            .font: font, .foregroundColor: block.done ? Theme.sub : Theme.ink, .paragraphStyle: paragraph,
            .baselineOffset: (line - font.lineHeight) / 2])
        let change = { self.verse.attributedText = text; self.verse.lineBreakMode = .byTruncatingTail }
        if animated {
            UIView.transition(with: verse, duration: Motion.calm.duration, options: [.transitionCrossDissolve, .allowUserInteraction], animations: change)
        } else {
            change()
        }
        // 시안: 첫 줄의 가운데가 82z - 8(z-1). 두 줄 높이는 글이 없어도 지킨다.
        verse.frame = CGRect(x: 92, y: 82 * z - 8 * (z - 1) - line / 2, width: bounds.width - 112, height: 2 * line)
    }

    var verseShown: String { verse.attributedText?.string ?? "" }
    var headingText: String { heading.text ?? "" }
    var titleText: String { name.text ?? "" }
    var buttonText: String { buttonTitle.text ?? "" }
}
