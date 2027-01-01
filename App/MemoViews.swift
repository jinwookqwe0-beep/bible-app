import UIKit

private func paragraph(_ lineHeight: CGFloat, font: UIFont, color: UIColor, gap: CGFloat = 0) -> [NSAttributedString.Key: Any] {
    let p = NSMutableParagraphStyle()
    p.minimumLineHeight = lineHeight
    p.maximumLineHeight = lineHeight
    p.paragraphSpacing = gap
    p.lineBreakStrategy = .hangulWordPriority
    return [.font: font, .foregroundColor: color, .paragraphStyle: p, .baselineOffset: (lineHeight - font.lineHeight) / 2]
}

/// 쓴 메모 다시 보기(시안 memo_view): 창의 속. 메모 탭에서도 같은 것을 쓴다.
final class MemoReadView: UIView {
    let openButton = WideButton(type: .system), closeButton = WideButton(type: .system)
    let editButton: LongButton
    let trashButton = RoundButton(.trash, label: "지우기", radius: 22, iconSize: 20)
    private let title = UILabel(), quote = UILabel(), text = UILabel(), date = UILabel()
    private let moreButton = UIButton(type: .system)     // 성경 글 "접기" / "모두 보기"
    private var folded = false                            // 처음에는 펼친 모양
    private let card = UIView()
    private let scroll = UIScrollView()

    init(title name: String, quote verse: String, memo: String, date day: String) {
        editButton = LongButton("이어 쓰기", background: Theme.pale, foreground: Theme.ink)
        super.init(frame: .zero)
        let z = Theme.scale, bar = min(z, 1.2)
        title.text = name
        title.font = TextStyle.button.font(bar)
        title.textColor = Theme.ink
        title.textAlignment = .center
        title.adjustsFontSizeToFitWidth = true
        openButton.setTitle("본문 열기", for: .normal)
        openButton.titleLabel?.font = TextStyle.text16.font(bar)
        openButton.tintColor = Theme.accent
        closeButton.setTitle("닫기", for: .normal)
        closeButton.titleLabel?.font = TextStyle.button.font(bar)
        closeButton.tintColor = Theme.accent
        card.backgroundColor = Theme.panel
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        quote.numberOfLines = 0
        quote.attributedText = NSAttributedString(string: verse, attributes: paragraph(29 * z, font: Theme.maru(17 * z), color: Theme.ink))
        text.numberOfLines = 0
        text.attributedText = NSAttributedString(string: memo, attributes: paragraph(28 * z, font: TextStyle.write.font(z), color: Theme.ink, gap: 12 * z))
        date.text = day
        date.font = TextStyle.small.font(z)
        date.textColor = Theme.sub
        card.addSubview(quote)
        moreButton.titleLabel?.font = TextStyle.smallStrong.font(min(z, 1.35))
        moreButton.tintColor = Theme.accent
        moreButton.contentHorizontalAlignment = .leading
        moreButton.addAction(UIAction { [weak self] _ in self?.toggleQuote() }, for: .touchUpInside)
        card.addSubview(moreButton)
        for v in [card, text, date] as [UIView] { scroll.addSubview(v) }
        for v in [title, openButton, closeButton, scroll, editButton, trashButton] as [UIView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func toggleQuote() {
        folded.toggle()
        scroll.contentOffset = .zero
        setNeedsLayout()
        Motion.brisk.run { self.layoutIfNeeded() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        let open = openButton.intrinsicContentSize.width, close = closeButton.intrinsicContentSize.width
        openButton.frame = CGRect(x: 24, y: 18, width: open, height: 44)
        closeButton.frame = CGRect(x: w - 24 - close, y: 18, width: close, height: 44)
        let side = max(24 + open, 24 + close) + 8
        title.frame = CGRect(x: side, y: 18, width: w - 2 * side, height: 44)
        // 아래: 이어 쓰기(x20, 폭 W-94, 바닥에서 90~46)와 휴지통(가운데 W-42, 바닥에서 68)
        let high = 44 * max(1, min(Theme.scale, 1.3) * 0.9)
        editButton.frame = CGRect(x: 20, y: h - 46 - high, width: w - 94, height: high)
        trashButton.center = CGPoint(x: w - 42, y: editButton.center.y)
        scroll.frame = CGRect(x: 0, y: 70, width: w, height: max(0, editButton.frame.minY - 12 - 70))
        let wide = w - 40
        let z = Theme.scale, three = (29 * z * 3).rounded(.up)
        quote.numberOfLines = 0
        let full = quote.sizeThatFits(CGSize(width: wide - 36, height: .greatestFiniteMagnitude)).height
        let more = full > three + 1
        quote.numberOfLines = folded ? 3 : 0
        quote.lineBreakMode = .byTruncatingTail
        let q = folded && more ? three : full
        moreButton.isHidden = !more
        moreButton.setTitle(folded ? "모두 보기" : "접기", for: .normal)
        card.frame = CGRect(x: 20, y: 0, width: wide, height: q + 28 + (more ? 30 : 0))
        quote.frame = CGRect(x: 18, y: 14, width: wide - 36, height: q)
        moreButton.frame = CGRect(x: 18, y: 14 + q - 7, width: 90, height: 44)
        let t = text.sizeThatFits(CGSize(width: w - 52, height: .greatestFiniteMagnitude)).height
        text.frame = CGRect(x: 26, y: card.frame.maxY + 18, width: w - 52, height: t)
        let d = date.sizeThatFits(CGSize(width: w - 52, height: .greatestFiniteMagnitude)).height
        date.frame = CGRect(x: 26, y: text.frame.maxY + 34 * z - d / 2, width: w - 52, height: d)   // 시안: 끝 줄 가운데에서 48 아래
        scroll.contentSize = CGSize(width: w, height: date.frame.maxY + 16)
    }
}

/// 목록의 한 줄: 메모 두 줄, 아래에 자리와 날짜
private final class MemoRow: UIControl {
    private let text = UILabel(), place = UILabel(), date = UILabel()
    let line = UIView()                  // 마지막 줄에는 금이 없다(시안 many)

    init(memo: String, place where_: String, date day: String) {
        super.init(frame: .zero)
        let z = Theme.scale
        text.numberOfLines = 2
        text.attributedText = NSAttributedString(string: memo, attributes: paragraph(25 * z, font: TextStyle.text17.font(z), color: Theme.ink))
        text.lineBreakMode = .byTruncatingTail
        place.text = where_
        place.font = TextStyle.smallStrong.font(z)
        place.textColor = Theme.sub
        date.text = day
        date.font = TextStyle.small.font(z)
        date.textColor = Theme.sub
        line.backgroundColor = Theme.line
        for v in [text, place, date, line] as [UIView] {
            v.isUserInteractionEnabled = false
            addSubview(v)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "\(memo), \(where_), \(day)"
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 폭에 맞춘 높이를 돌려주며 놓는다
    func arrange(width: CGFloat) -> CGFloat {
        let t = text.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        text.frame = CGRect(x: 0, y: 10, width: width, height: t)
        // 시안: 자리와 날짜의 가운데는 끝 줄 가운데에서 26 아래, 금은 거기서 22 아래
        let z = Theme.scale, middle = text.frame.maxY + 13.5 * z
        let d = date.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        date.frame = CGRect(x: width - d.width, y: middle - d.height / 2, width: d.width, height: d.height)
        let p = place.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        place.frame = CGRect(x: 0, y: middle - p.height / 2, width: min(p.width, width - d.width - 8), height: p.height)
        let height = middle + 22 * z
        line.frame = CGRect(x: 0, y: height - 0.5, width: width, height: 1)
        return height
    }
}

/// 한 절에 메모가 여럿일 때의 목록(시안 many)
final class MemoListView: UIView {
    let closeButton = RoundButton(.close, label: "닫기", iconSize: 15)
    let newButton = LongButton("새로 쓰기", background: Theme.pale, foreground: Theme.ink)
    var onPick: ((Int) -> Void)?
    private(set) var rows: [UIControl] = []
    private let title = UILabel(), count = UILabel()
    private let scroll = UIScrollView()

    init(title name: String, items: [(memo: String, place: String, date: String)]) {
        super.init(frame: .zero)
        let z = min(Theme.scale, 1.35)
        title.text = name
        title.font = TextStyle.title.font(z)
        title.textColor = Theme.ink
        title.accessibilityTraits = .header
        count.text = "메모 \(items.count)개"
        count.font = TextStyle.text.font(z)
        count.textColor = Theme.sub
        for (i, item) in items.enumerated() {
            let row = MemoRow(memo: item.memo, place: item.place, date: item.date)
            row.addAction(UIAction { [weak self] _ in self?.onPick?(i) }, for: .touchUpInside)
            row.line.isHidden = i == items.count - 1
            rows.append(row)
            scroll.addSubview(row)
        }
        for v in [title, count, closeButton, scroll, newButton] as [UIView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        let t = title.intrinsicContentSize, c = count.intrinsicContentSize
        title.frame = CGRect(x: 20, y: 44 - t.height / 2, width: t.width, height: t.height)
        count.frame = CGRect(x: title.frame.maxX + 10, y: 44.5 - c.height / 2, width: c.width, height: c.height)
        closeButton.center = CGPoint(x: w - 38, y: 44)
        let high = 50 * max(1, min(Theme.scale, 1.3) * 0.9)
        newButton.frame = CGRect(x: 20, y: h - 34 - high, width: w - 40, height: high)
        scroll.frame = CGRect(x: 0, y: 78, width: w, height: max(0, newButton.frame.minY - 8 - 78))
        var y: CGFloat = 0
        for case let row as MemoRow in rows {
            let height = row.arrange(width: w - 40)
            row.frame = CGRect(x: 20, y: y, width: w - 40, height: height)
            y += height
        }
        scroll.contentSize = CGSize(width: w, height: y)
    }
}
