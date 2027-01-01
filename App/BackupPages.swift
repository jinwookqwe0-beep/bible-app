import UIKit

/// 기록 한 벌을 한눈에(시안 tally): 이어 읽은 권의 알약, 자리, 메모와 칠한 절 수
final class TallyView: UIView {
    static let height: CGFloat = 92
    private let title = UILabel(), sub = UILabel()
    private var capsule: CapsuleView?

    /// position이 없는 옛 기록은 "읽은 장 N장"
    func set(_ position: Position?, _ counts: Records.Counts) {
        let zoom = Theme.scale
        capsule?.removeFromSuperview()
        let book = position?.book ?? 1
        let new = CapsuleView(tone: Canon.group(of: book).tone, fraction: CGFloat(position?.ratio ?? 0), abbr: Canon.books[book - 1].short)
        capsule = new
        title.font = TextStyle.title.font(zoom)
        title.textColor = Theme.ink
        title.adjustsFontSizeToFitWidth = true
        title.text = position.map(\.text) ?? "읽은 장 \(PlanLayout.number(counts.chapters))장"
        sub.font = TextStyle.text.font(zoom)
        sub.textColor = Theme.sub
        sub.adjustsFontSizeToFitWidth = true
        sub.text = "메모 \(counts.memos)개, 칠한 절 \(counts.highlights)곳"
        [new, title, sub].forEach(addSubview)
        isAccessibilityElement = true
        accessibilityLabel = "\(title.text ?? ""), \(sub.text ?? "")"
        setNeedsLayout()
    }

    var texts: [String] { [title.text ?? "", sub.text ?? ""] }      // 시연

    override func layoutSubviews() {
        super.layoutSubviews()
        let z = Theme.scale, y = bounds.midY, w = bounds.width - 58
        capsule?.frame = CGRect(x: 0, y: y - 46, width: 40, height: 92)
        title.frame = CGRect(x: 58, y: y - 15 - 12 * z, width: w, height: 24 * z)
        sub.frame = CGRect(x: 58, y: y + 13 - 10.5 * z + 5 * (z - 1), width: w, height: 21 * z)
    }
}

/// 백업 화면(시안 backup): 마지막 백업, 내보내기, 되살리기
final class BackupPage: SheetPage {
    let export = LongButton("파일로 내보내기", background: Theme.pale, foreground: Theme.ink)
    let first = LongButton("파일로 내보내기")      // 백업이 아직 없으면 파랑
    let restore = SettingRow("백업에서 되살리기", line: false)
    private let model: AppModel
    private let caption = UILabel(), when = UILabel(), note = UILabel(), tally = TallyView()
    private(set) var hasBackup = false

    init(model: AppModel) {
        self.model = model
        super.init(title: "백업")
        caption.font = TextStyle.smallStrong.font(zoom)
        caption.textColor = Theme.sub
        caption.text = "마지막 백업"
        when.font = TextStyle.now.font(zoom)
        when.textColor = Theme.ink
        when.adjustsFontSizeToFitWidth = true
        [caption, when, note, tally, export, first, restore].forEach(add)
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .modelChanged, object: model)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func changed() {
        refresh()
        onResize?()
    }

    func refresh() {
        let store = model.store
        let last = store?.lastExport
        hasBackup = last != nil
        if let store, let last {
            let now = Date(timeIntervalSince1970: Double(store.now) / 1000)
            when.text = BackupTime.text(last.at, now: now, calendar: store.calendar)
            tally.set(last.position, last.counts)
            note.attributedText = nil
        } else {
            when.text = "아직 백업이 없어요"
            note.setLines("지금은 이 폰에만 있어요. 앱을 지우면 읽은 곳과 메모도 함께 사라져요.", .text, color: Theme.sub, zoom: zoom)
        }
        caption.isHidden = !hasBackup
        tally.isHidden = !hasBackup
        note.isHidden = hasBackup
        export.isHidden = !hasBackup
        first.isHidden = hasBackup
        setNeedsLayout()
    }

    var texts: [String] { [when.text ?? ""] + (hasBackup ? tally.texts : []) }      // 시연

    override func layoutBody(_ w: CGFloat) -> CGFloat {
        var y: CGFloat
        if hasBackup {
            put(caption, 20, 100 - 9 * zoom, w - 40, 18 * zoom)
            put(when, 20, 100 + 34 * zoom - 18 * zoom, w - 40, 36 * zoom)
            y = 100 + 70 * zoom
            put(tally, 20, y, w - 40, TallyView.height)
            y += 116
        } else {
            put(when, 20, 104 - 18 * zoom, w - 40, 36 * zoom)
            y = lines(note, .text, 104 + 36 * zoom, w - 40) + 6
        }
        put(export, 20, y, w - 40, 50)
        put(first, 20, y, w - 40, 50)
        y += 66
        put(restore, 0, y, w, SettingRow.height)
        return y + SettingRow.height
    }

    /// 874 화면에서 백업이 있으면 352부터, 없으면 440부터
    func fitHeight(_ width: CGFloat) -> CGFloat { layoutBody(width) + (hasBackup ? 114 : 124) }
}

/// 새로 깐 앱(빈 폰)에서 되살리기 전에 무엇이 들어오는지 본다(시안 restore)
final class RestorePage: SheetPage {
    let restore = LongButton("되살리기")
    let again = PressButton(type: .system), cancel = PressButton(type: .system)
    let tally = TallyView()
    private let heading = UILabel(), when = UILabel()
    /// fromFirst: 처음 화면에서 열었으면 "새로 시작하기", 설정에서는 "취소"
    init(preview: Store.Preview, saved: String, fromFirst: Bool) {
        super.init(title: nil)
        heading.setLines("이 백업으로 되살릴까요?", .now, color: Theme.ink, zoom: zoom)
        heading.accessibilityTraits = .header
        when.setLines("\(saved)에 백업했어요", .text, color: Theme.sub, zoom: zoom)
        tally.set(preview.backupPosition, preview.backup)
        for (button, title) in [(again, "다른 백업 고르기"), (cancel, fromFirst ? "새로 시작하기" : "취소")] {
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = TextStyle.strong16.font(zoom)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.setTitleColor(Theme.accent, for: .normal)
        }
        [heading, when, tally, restore, again, cancel].forEach(add)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 874 화면에서 420부터(454). 큰 글자로 길어지면 그만큼 늘린다.
    func fitHeight(_ width: CGFloat) -> CGFloat { max(454, layoutBody(width) + 108) }

    override func layoutBody(_ w: CGFloat) -> CGFloat {
        var y = lines(heading, .now, 50, w - 40) - TextStyle.now.line * zoom + 34 * zoom
        y = lines(when, .text, y, w - 40) - TextStyle.text.line * zoom + 32
        put(tally, 20, y, w - 40, TallyView.height)
        y += 120
        put(restore, 20, y, w - 40, 54)
        y += 86
        put(again, w / 2 - 85 - 75, y - 24, 150, 48)
        put(cancel, w / 2 + 85 - 75, y - 24, 150, 48)
        return y + 24
    }
}

/// 이 폰과 백업이 다를 때: 셋을 나란히 견준다(시안 differ). 큰 글자에서는 알약을 뺀다.
final class DifferPage: SheetPage {
    /// 이 폰 것만, 백업 것만 남기는 줄
    final class Choice: UIControl {
        private let name = UILabel(), detail = UILabel(), chevron = UIImageView()
        let line = UIView()
        private let zoom = Theme.scale

        init(_ title: String, _ text: String) {
            super.init(frame: .zero)
            name.font = TextStyle.strong16.font(zoom)
            name.textColor = Theme.ink
            name.text = title
            // "4곳"처럼 숫자와 단위 사이에서 줄이 끊기지 않게
            detail.setLines(text.replacingOccurrences(of: "([0-9])([개곳])", with: "$1\u{2060}$2", options: .regularExpression),
                            .small, color: Theme.sub, zoom: zoom)
            chevron.image = Icon.right.image(size: 13, color: .black, width: 2.8).withRenderingMode(.alwaysTemplate)
            chevron.tintColor = Theme.sub
            line.backgroundColor = Theme.line
            for view in [name, detail, chevron, line] as [UIView] {
                view.isUserInteractionEnabled = false
                addSubview(view)
            }
            isAccessibilityElement = true
            accessibilityTraits = .button
            accessibilityLabel = title
            accessibilityValue = text
        }
        required init?(coder: NSCoder) { fatalError() }

        override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }

        /// 줄 높이. 설명은 첫 줄의 가운데가 46에 온다.
        func fitHeight(_ width: CGFloat) -> CGFloat {
            let detailHeight = detail.sizeThatFits(CGSize(width: width - 40 - 26, height: .greatestFiniteMagnitude)).height
            return 46 * zoom - TextStyle.small.line * zoom / 2 + detailHeight + 6 + TextStyle.small.line * zoom / 2
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let w = bounds.width
            name.frame = CGRect(x: 20, y: 24 * zoom - 11 * zoom, width: w - 66, height: 22 * zoom)
            let size = detail.sizeThatFits(CGSize(width: w - 66, height: .greatestFiniteMagnitude))
            detail.frame = CGRect(x: 20, y: 46 * zoom - TextStyle.small.line * zoom / 2, width: w - 66, height: size.height)
            chevron.sizeToFit()
            chevron.center = CGPoint(x: w - 27, y: bounds.midY)
            line.frame = CGRect(x: 20, y: bounds.height - 1, width: w - 40, height: 1)
        }
    }

    let merge = LongButton("합치기")
    let keepMine: Choice, keepBackup: Choice
    private let heading = UILabel(), guide = UILabel(), panel = UIView()
    private var columns: [(name: UILabel, capsule: CapsuleView, values: [UILabel], time: UILabel)] = []
    private var labels: [UILabel] = [], dividers: [UIView] = []
    private(set) var rows: [UIView] = []        // VoiceOver: 한 줄이 한 덩어리
    var guideText: String { guide.attributedText?.string ?? "" }    // 시연

    init(preview p: Store.Preview, mine: String, backup: String) {
        keepMine = Choice("이 폰 것만 남기기", Records.droppedText(p.droppedKeepingMine, lines: p.droppedLinesKeepingMine, only: "백업에만"))
        keepBackup = Choice("백업 것만 남기기", Records.droppedText(p.droppedKeepingBackup, lines: p.droppedLinesKeepingBackup, only: "이 폰에만"))
        keepBackup.line.isHidden = true
        super.init(title: nil)
        heading.setLines("이 폰과 백업이 달라요", .now, color: Theme.ink, zoom: zoom)
        heading.accessibilityTraits = .header
        guide.setLines(p.guide, .text, color: Theme.sub, zoom: zoom)
        panel.backgroundColor = Theme.panel
        panel.layer.cornerRadius = 20
        panel.layer.cornerCurve = .continuous
        [heading, guide, panel].forEach(add)

        let positions = [p.minePosition, p.backupPosition, p.mergedPosition]
        let counts = [p.mine, p.backup, p.merged]
        // 시안은 숫자만 적는다. 권이 서로 다를 때만 숫자가 헷갈리지 않게 권 이름을 같이 적는다
        let named = Set(positions.map(\.book)).count > 1
        let places = positions.map { position -> String in
            guard let last = position.last else { return "없음" }
            if last == Canon.chapters.last { return "모두" }
            let book = Canon.books[last.book - 1]
            return (named ? book.short + " " : "") + "\(last.chapter)\(book.unit)"
        }
        for (i, name) in ["이 폰", "백업", "합치면"].enumerated() {
            let head = label(name, .strong16, i == 2 ? Theme.accent : Theme.ink, .center)
            let book = positions[i].book
            let capsule = CapsuleView(tone: Canon.group(of: book).tone, fraction: CGFloat(positions[i].ratio), abbr: Canon.books[book - 1].short)
            capsule.isHidden = zoom > 1
            add(capsule)
            let values = [places[i], "\(counts[i].memos)개", "\(counts[i].highlights)곳"].map { label($0, i == 2 ? .title : .row, Theme.ink, .center) }
            let time = label([mine, backup, ""][i], .small, Theme.sub, .center)
            columns.append((head, capsule, values, time))
        }
        for (j, name) in ["읽은 곳", "메모", "칠한 절", "바뀐 때"].enumerated() {
            labels.append(label(name, .text, Theme.sub, .natural))
            if j < 3 {
                let divider = UIView()
                divider.backgroundColor = Theme.line
                add(divider)
                dividers.append(divider)
            }
            let row = UIView()
            row.isAccessibilityElement = true
            row.accessibilityLabel = j < 3
                ? "\(name), 이 폰 \(columns[0].values[j].text ?? ""), 백업 \(columns[1].values[j].text ?? ""), 합치면 \(columns[2].values[j].text ?? "")"
                : "\(name), 이 폰 \(mine), 백업 \(backup)"
            add(row)
            rows.append(row)
        }
        [merge, keepMine, keepBackup].forEach(add)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func label(_ text: String, _ style: TextStyle, _ color: UIColor, _ alignment: NSTextAlignment) -> UILabel {
        let label = style.label(text, color: color, zoom: zoom)
        label.textAlignment = alignment
        label.adjustsFontSizeToFitWidth = true
        label.isAccessibilityElement = false
        add(label)
        return label
    }

    override func layoutBody(_ w: CGFloat) -> CGFloat {
        var y = lines(heading, .now, 32 + 18 * zoom, w - 40)
        y = lines(guide, .text, y, w - 40)          // 시안: 제목 다음 줄 가운데가 설명 첫 줄의 가운데
        let top = y + 12
        let pill: CGFloat = zoom > 1 ? 0 : 100
        let step = 40 * max(1, 0.9 * zoom)
        let first = 26 + 34 * zoom + pill + 12
        let tall = first + 3 * step + 24
        let side = 74 * max(1, 0.9 * zoom)
        let column = (w - 40 - side) / 3
        put(panel, 20 + side + 2 * column, top, column, tall)
        for (i, item) in columns.enumerated() {
            let x = 20 + side + CGFloat(i) * column
            put(item.name, x, top + 26 - 11 * zoom, column, 22 * zoom)
            put(item.capsule, x + column / 2 - 20, top + 48, 40, 92)
            for (j, value) in item.values.enumerated() { put(value, x, top + first + CGFloat(j) * step - 12 * zoom, column, 24 * zoom) }
            put(item.time, x, top + first + 3 * step - 9 * zoom, column, 18 * zoom)
        }
        for (j, label) in labels.enumerated() {
            let center = top + first + CGFloat(j) * step
            put(label, 20, center - 10.5 * zoom, side, 21 * zoom)
            if j < dividers.count { put(dividers[j], 20, center + step / 2, w - 40 - column - 10, 1) }
            put(rows[j], 20, center - step / 2, w - 40, step)
        }
        y = top + tall + 22
        put(merge, 20, y, w - 40, 54)
        y += 66
        for choice in [keepMine, keepBackup] {
            let height = choice.fitHeight(w)
            put(choice, 0, y, w, height)
            y += height
        }
        return y
    }
}
