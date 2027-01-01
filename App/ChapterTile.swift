import UIKit

/// 장 칸(시안 chapter_tile). 읽음은 묶음 색 바탕과 체크, 지금 자리는 검은 테두리.
final class ChapterTile: UIControl {
    let number: Int
    private let tone: Tone
    private let unit: String            // 시편은 "편"
    private let label = UILabel()
    private let check = UIImageView()
    var isRead: Bool { didSet { style() } }
    var isHere: Bool { didSet { style() } }

    init(number: Int, isRead: Bool, isHere: Bool, tone: Tone, unit: String = "장") {
        self.number = number; self.isRead = isRead; self.isHere = isHere; self.tone = tone; self.unit = unit
        super.init(frame: .zero)
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        label.textAlignment = .center
        label.text = "\(number)"
        addSubview(label)
        addSubview(check)
        isAccessibilityElement = true
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: ChapterTile, _: UITraitCollection) in self.style() }
        style()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func style() {
        backgroundColor = isRead ? Theme.blend(Theme.bg, Theme.tone(tone), 0.2, dark: 0.34) : isHere ? Theme.bg : Theme.pale
        layer.borderWidth = isHere ? 2 : 0
        layer.borderColor = Theme.ink.resolvedColor(with: traitCollection).cgColor
        label.font = (isHere ? TextStyle.tileOn : TextStyle.tile).font(Theme.scale)
        label.textColor = Theme.ink
        check.image = Icon.check.image(size: 13, color: Theme.toneInk(tone).resolvedColor(with: traitCollection), width: 3.4)
        accessibilityLabel = "\(number)\(unit)" + (isRead ? ", 읽음" : "")
        accessibilityTraits = isHere ? [.button, .selected] : .button
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds
        // 칸이 좁으면 체크는 빼고 바탕색으로만 알린다
        check.isHidden = !(isRead && bounds.width > 56 * Theme.scale)
        let width = label.intrinsicContentSize.width
        check.sizeToFit()
        check.center = CGPoint(x: bounds.midX + width / 2 + 11, y: bounds.midY + 0.5)
    }
}
