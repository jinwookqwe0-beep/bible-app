import UIKit

/// 고르는 칸(시안 segments). 고른 칸이 "산뜻"으로 옮겨 간다. 바뀌면 .valueChanged,
/// 누를 때마다(이미 고른 칸이어도) .primaryActionTriggered.
final class SegmentsView: UIControl {
    private let thumb = UIView()
    private var buttons: [UIButton] = []
    private(set) var selectedIndex: Int
    private let zoom: CGFloat?          // 큰 글자에서도 안 커지는 곳은 1

    init(items: [String], selected: Int = 0, zoom: CGFloat? = nil) {
        selectedIndex = selected
        self.zoom = zoom
        super.init(frame: .zero)
        backgroundColor = Theme.pale
        thumb.isUserInteractionEnabled = false
        ShadowView.lift(thumb, radius: 15, color: Theme.segmentOn, dy: 1, blur: 4, strength: 0.1, near: 0)
        addSubview(thumb)
        for (i, item) in items.enumerated() {
            let b = WideButton(type: .custom)
            b.setTitle(item, for: .normal)
            b.setTitleColor(Theme.ink, for: .normal)
            b.addAction(UIAction { [weak self] _ in
                self?.select(i)
                self?.sendActions(for: .primaryActionTriggered)
            }, for: .touchUpInside)
            addSubview(b)
            buttons.append(b)
        }
        style()
    }
    required init?(coder: NSCoder) { fatalError() }

    func button(_ index: Int) -> UIButton { buttons[index] }

    func select(_ index: Int, notify: Bool = true) {
        guard index != selectedIndex, buttons.indices.contains(index) else { return }
        selectedIndex = index
        style()
        if Theme.reduceMotion {                             // 알약은 미끄러지지 않고 새 자리에서 옅게 나타난다
            place()
            thumb.alpha = 0
            Motion.brisk.run(fromCurrent: false) { self.thumb.alpha = 1 }
        } else { Motion.brisk.run { self.place() } }
        if notify { sendActions(for: .valueChanged) }
    }

    private func style() {
        for (i, b) in buttons.enumerated() {
            b.titleLabel?.font = (i == selectedIndex ? TextStyle.strong : TextStyle.text).font(zoom ?? Theme.scale)
            b.accessibilityTraits = i == selectedIndex ? [.button, .selected] : .button
        }
    }

    private var cell: CGFloat { (bounds.width - 6) / CGFloat(max(1, buttons.count)) }

    private func place() {
        thumb.frame = CGRect(x: 3 + CGFloat(selectedIndex) * cell, y: 3, width: cell, height: bounds.height - 6)
        thumb.layoutIfNeeded()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: 0, dy: min(0, (bounds.height - 44) / 2)).contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        place()
        thumb.subviews.forEach { $0.layer.cornerRadius = (bounds.height - 6) / 2 }
        for (i, b) in buttons.enumerated() {
            b.frame = CGRect(x: 3 + CGFloat(i) * cell, y: 0, width: cell, height: bounds.height)
        }
    }
}
