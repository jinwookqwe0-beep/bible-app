import UIKit

/// 줄 하나(시안 화면2.py row): 제목, 오른쪽 값, 갈색 경고. 폭은 좌우 20pt 안쪽에 놓는다.
final class RowView: UIControl {
    private let titleLabel: UILabel
    private let valueLabel: UILabel
    private let chevron = UIImageView()
    private let alertIcon = UIImageView()
    private let divider = UIView()
    private let showsChevron: Bool

    @MainActor static var height: CGFloat { 56 * max(1, 0.9 * Theme.scale) }

    init(_ title: String, value: String = "", warn: Bool = false, chevron showsChevron: Bool = true, line: Bool = true) {
        let z = Theme.scale
        titleLabel = TextStyle.text17.label(title, color: Theme.ink, zoom: z)
        valueLabel = (warn ? TextStyle.strong : TextStyle.text).label(value, color: warn ? Theme.markInk : Theme.sub, zoom: z)
        self.showsChevron = showsChevron
        super.init(frame: .zero)
        chevron.isHidden = !showsChevron
        alertIcon.isHidden = !warn
        divider.backgroundColor = Theme.line
        divider.isHidden = !line
        [titleLabel, valueLabel, chevron, alertIcon, divider].forEach(addSubview)
        isAccessibilityElement = true
        accessibilityLabel = value.isEmpty ? title : "\(title), \(value)" + (warn ? ", 주의" : "")
        accessibilityTraits = .button
        icons()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: RowView, _: UITraitCollection) in self.icons() }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func icons() {
        chevron.image = Icon.right.image(size: 13, color: Theme.sub.resolvedColor(with: traitCollection), width: 2.8)
        alertIcon.image = Icon.alert.image(size: 17, color: Theme.markInk.resolvedColor(with: traitCollection))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, y = bounds.midY
        titleLabel.sizeToFit()
        titleLabel.center = CGPoint(x: titleLabel.bounds.width / 2, y: y)
        let right = w - (showsChevron ? 22 : 0)
        valueLabel.sizeToFit()
        valueLabel.center = CGPoint(x: right - valueLabel.bounds.width / 2, y: y)
        chevron.sizeToFit()
        chevron.center = CGPoint(x: w - 7, y: y)
        alertIcon.sizeToFit()
        alertIcon.center = CGPoint(x: right - valueLabel.bounds.width - 13, y: y)
        divider.frame = CGRect(x: 0, y: bounds.height - 0.5, width: w, height: 1)
    }
}
