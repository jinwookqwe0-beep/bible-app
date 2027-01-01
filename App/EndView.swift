import UIKit

/// 장 끝(시안 end_plan, end_done, end_free, credit). 무엇을 보일지는 ChapterEnd가 정한다.
final class EndView: UIView {
    var onRead: (() -> Void)?
    var onUndo: (() -> Void)?
    var onGo: ((ChapterRef) -> Void)?
    /// 읽음을 누른 뒤 다음 화면이 올 때까지 체크된 큰 단추를 그대로 둔다
    var hold = false
    private var shown: (end: ChapterEnd, chapter: ChapterRef, credit: String, scale: CGFloat)?
    private(set) var readButton: ReadButton?
    private(set) var undoButton: UIButton?
    private(set) var goButtons: [UIButton] = []
    private let credit = TextStyle.credit.label(color: Theme.sub)
    private var built: CGFloat = 0         // 마지막으로 잰 폭
    private var bottom: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        credit.textAlignment = .center
        credit.numberOfLines = 0
        addSubview(credit)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var zoom: CGFloat { min(Theme.scale, 1.35) }

    func show(_ end: ChapterEnd, chapter: ChapterRef, credit text: String) {
        if hold { return }
        if let shown, shown.end == end, shown.chapter == chapter, shown.credit == text, shown.scale == Theme.scale { return }
        shown = (end, chapter, text, Theme.scale)
        subviews.filter { $0 !== credit }.forEach { $0.removeFromSuperview() }
        readButton = nil
        undoButton = nil
        goButtons = []
        credit.text = text
        credit.font = TextStyle.credit.font(zoom)

        switch end.kind {
        case .mark(let target):
            let button = ReadButton(title: ChapterEnd.readLabel(chapter),
                                    next: target.map { ChapterEnd.goLabel($0, from: chapter) } ?? "통독으로", zoom: zoom)
            button.addAction(UIAction { [weak self] _ in self?.onRead?() }, for: .touchUpInside)
            readButton = button
            addSubview(button)
        case .done(let next):
            let undo = done(chapter)
            undoButton = undo
            addSubview(undo)
            if let next {
                let go = pill(ChapterEnd.goLabel(next, from: chapter, short: true), background: Theme.fill, foreground: Theme.onFill,
                              after: .right) { [weak self] in self?.onGo?(next) }
                goButtons = [go]
                addSubview(go)
            }
        case .free(let previous, let next):
            goButtons = [(previous, Icon.left), (next, Icon.right)].compactMap { target, arrow in
                guard let target else { return nil }
                let button = pill(Canon.title(target), background: Theme.pale, foreground: Theme.ink,
                                  before: arrow == .left ? .left : nil, after: arrow == .right ? .right : nil,
                                  iconColor: Theme.sub) { [weak self] in self?.onGo?(target) }
                button.tag = arrow == .left ? 0 : 1
                addSubview(button)
                return button
            }
        }
        built = 0
        setNeedsLayout()
    }

    private func pill(_ title: String, background: UIColor, foreground: UIColor, before: Icon? = nil, after: Icon? = nil,
                      iconColor: UIColor? = nil, action: @escaping () -> Void) -> UIButton {
        let button = PillButton(title: title, before: before, after: after, color: foreground,
                                iconColor: iconColor ?? foreground, zoom: zoom)
        button.backgroundColor = background
        button.tight = background == Theme.fill
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func done(_ chapter: ChapterRef) -> UIButton {
        let tone = Canon.group(of: chapter.book).tone
        let button = DoneButton(title: ChapterEnd.readLabel(chapter), tone: tone == .teal ? Theme.tone(tone) : Theme.toneInk(tone, 0.2), zoom: zoom)
        button.addAction(UIAction { [weak self] _ in self?.onUndo?() }, for: .touchUpInside)
        return button
    }

    /// 폭이 정해지면 단추를 놓고 전체 높이를 돌려준다
    func height(width: CGFloat) -> CGFloat {
        if width != built { place(width) }
        return bottom
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > 0 { place(bounds.width) }
    }

    private func place(_ width: CGFloat) {
        built = width
        let side: CGFloat = 20, full = width - 2 * side, high = 50 * max(1, zoom * 0.9)
        var y: CGFloat = 0, big = false

        if let readButton {
            big = true
            readButton.frame = CGRect(x: side, y: 0, width: full, height: max(58, 58 * zoom * 0.9))
            y = readButton.frame.maxY
        } else if let undo = undoButton as? DoneButton {
            let go = goButtons.first as? PillButton
            // 되돌리기 236, 다음 116. 글이 안 들어가면 위아래로 놓는다
            let narrow = full - 236 - 10
            if let go, undo.fits(236), go.fits(narrow) {
                undo.frame = CGRect(x: side, y: 0, width: 236, height: high)
                go.frame = CGRect(x: side + 246, y: 0, width: narrow, height: high)
                y = high
            } else {
                undo.frame = CGRect(x: side, y: 0, width: go == nil && undo.fits(236) ? 236 : full, height: high)
                y = high
                if let go {
                    go.frame = CGRect(x: side, y: y + 10, width: full, height: high)
                    y = go.frame.maxY
                }
            }
        } else {
            let half = (full - 10) / 2
            if goButtons.allSatisfy({ ($0 as? PillButton)?.fits(half) ?? true }) {
                // 한쪽이 없어도 남은 단추는 제자리에
                for button in goButtons { button.frame = CGRect(x: side + CGFloat(button.tag) * (half + 10), y: 0, width: half, height: high) }
                y = high
            } else {
                for button in goButtons {
                    button.frame = CGRect(x: side, y: y, width: full, height: high)
                    y += high + 10
                }
                y -= 10
            }
        }

        let size = credit.sizeThatFits(CGSize(width: full, height: .greatestFiniteMagnitude))
        // 저작권 줄 가운데: 큰 단추 위에서 88, 나머지는 80 (위아래로 놓였으면 아래 단추에서 30)
        let center = big ? max(88, y + 30) : max(80, y + 30)
        credit.frame = CGRect(x: side, y: center - size.height / 2, width: full, height: size.height)
        bottom = credit.frame.maxY
    }
}

/// 안의 그림과 글을 손으로 놓는 알약 단추
class PillButton: PressButton {
    private let label = UILabel()
    private var before: UIImageView?, after: UIImageView?
    private var icons: [(UIImageView, Icon)] = []
    private var iconColor = Theme.ink
    var tight = false      // 채운 "N장으로" 단추(시안 end_done)는 글과 화살표가 조금 가깝다

    convenience init(title: String, before: Icon?, after: Icon?, color: UIColor, iconColor: UIColor, zoom: CGFloat) {
        self.init(frame: .zero)
        self.iconColor = iconColor
        label.text = title
        label.font = TextStyle.strong.font(zoom)
        label.textColor = color
        addSubview(label)
        self.before = before.map { image($0) }
        self.after = after.map { image($0) }
        accessibilityLabel = title
        paint()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: PillButton, _: UITraitCollection) in self.paint() }
    }

    private func image(_ icon: Icon) -> UIImageView {
        let view = UIImageView()
        addSubview(view)
        icons.append((view, icon))
        return view
    }

    private func paint() {
        for (view, icon) in icons { view.image = icon.image(size: 12, color: iconColor.resolvedColor(with: traitCollection), width: 3) }
    }

    func fits(_ width: CGFloat) -> Bool { label.intrinsicContentSize.width + 40 <= width }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        let n = min(label.intrinsicContentSize.width, bounds.width - 32)
        // 화살표가 있는 쪽만큼 글을 비킨다(시안 end_free: 글 ±7, 화살표 가운데는 글 끝에서 14. end_done: 글 -8)
        let shift: CGFloat = before != nil ? 7 : after != nil ? (tight ? -8 : -7) : 0
        label.frame = CGRect(x: bounds.midX - n / 2 + shift, y: 0, width: n, height: bounds.height)
        before?.frame = CGRect(x: label.frame.minX - 20, y: bounds.midY - 5.5, width: 12, height: 12)
        // 채운 "N장으로"의 화살표는 글 길이와 상관없이 가운데에서 28(시안 end_done). 세 자리 장은 글을 비킨다
        let tip = tight ? max(bounds.midX + 28, label.frame.maxX + 7) : label.frame.maxX + 14
        after?.frame = CGRect(x: tip - 6, y: bounds.midY - 5.5, width: 12, height: 12)
    }
}

/// 읽은 장: 체크와 "1장 읽음", 오른쪽에 "되돌리기"
final class DoneButton: PressButton {
    private let label = UILabel(), undo = UILabel()
    private let check = UIImageView()
    private var tone = Theme.ink

    convenience init(title: String, tone: UIColor, zoom: CGFloat) {
        self.init(frame: .zero)
        self.tone = tone
        backgroundColor = Theme.pale
        for (l, text) in [(label, title), (undo, "되돌리기")] {
            l.text = text
            l.font = TextStyle.strong.font(zoom)
            l.textColor = Theme.ink
            addSubview(l)
        }
        addSubview(check)
        accessibilityLabel = "되돌리기"
        accessibilityValue = title
        paint()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: DoneButton, _: UITraitCollection) in self.paint() }
    }

    private func paint() { check.image = Icon.check.image(size: 17, color: tone.resolvedColor(with: traitCollection), width: 3.4) }

    func fits(_ width: CGFloat) -> Bool { 44 + label.intrinsicContentSize.width + 16 + undo.intrinsicContentSize.width + 20 <= width }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        check.frame = CGRect(x: 26 - 8.5, y: bounds.midY - 8.5, width: 17, height: 17)
        let u = undo.intrinsicContentSize.width
        undo.frame = CGRect(x: bounds.width - 20 - u, y: 0, width: u, height: bounds.height)
        label.frame = CGRect(x: 44, y: 0, width: undo.frame.minX - 52, height: bounds.height)
    }
}

/// 읽음 큰 단추: 빈 동그라미, "1장 읽음", "2장으로". 누르면 체크가 왼쪽부터 그어진다.
final class ReadButton: PressButton {
    private let label = UILabel(), goText = UILabel()
    private let ring = CAShapeLayer()
    private let check = UIImageView(), arrow = UIImageView()
    private let reveal = UIView()

    convenience init(title: String, next target: String, zoom: CGFloat) {
        self.init(frame: .zero)
        backgroundColor = Theme.fill
        for (l, text) in [(label, title), (goText, target)] {
            l.text = text
            l.font = TextStyle.button.font(min(zoom, 1.25))
            l.textColor = Theme.onFill
            l.adjustsFontSizeToFitWidth = true
            l.minimumScaleFactor = 0.7
            addSubview(l)
        }
        ring.fillColor = nil
        ring.strokeColor = UIColor.white.cgColor
        ring.lineWidth = 2
        layer.addSublayer(ring)
        check.image = Icon.check.image(size: 15, color: .white, width: 3.6)
        arrow.image = Icon.right.image(size: 14, color: .white, width: 3)
        reveal.backgroundColor = .black
        reveal.frame = CGRect(x: 0, y: 0, width: 0, height: 15)     // 높이는 다 두고 너비만 늘려 왼쪽부터
        check.mask = reveal
        addSubview(check)
        addSubview(arrow)
        accessibilityLabel = title
        accessibilityValue = target
    }

    /// 체크를 긋는다("산뜻")
    func drawCheck() {
        Motion.brisk.run { self.reveal.frame = CGRect(x: 0, y: 0, width: 15, height: 15) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        let y = bounds.midY
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.path = UIBezierPath(ovalIn: CGRect(x: 34 - 12, y: y - 12, width: 24, height: 24)).cgPath
        CATransaction.commit()
        check.frame = CGRect(x: 34 - 7.5, y: y - 7, width: 15, height: 15)
        arrow.frame = CGRect(x: bounds.width - 26 - 7, y: y - 6.5, width: 14, height: 14)
        let left = min(label.intrinsicContentSize.width, bounds.width / 2 - 40)
        label.frame = CGRect(x: 58, y: 0, width: left, height: bounds.height)
        let right = min(goText.intrinsicContentSize.width, bounds.width - 58 - left - 12 - 40)
        goText.frame = CGRect(x: bounds.width - 40 - right, y: 0, width: right, height: bounds.height)
    }
}
