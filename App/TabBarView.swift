import UIKit

enum Tab: Int, CaseIterable {
    case plan, bible, memo
    var title: String { ["통독", "성경", "메모"][rawValue] }
    var icon: Icon { [Icon.plan, .book, .note][rawValue] }
}

/// 아래 막대(시안 bar): 통독, 성경, 메모 + 둥근 찾기. 글자는 큰 글자에서도 안 커지고, 길게 누르면 크게 보인다.
final class TabBarView: UIView {
    var onSelect: ((Tab) -> Void)?
    var onSearch: (() -> Void)?
    private(set) var selected = Tab.plan
    private let pill = UIView()
    private let thumb = UIView()
    private var buttons: [UIButton] = []
    let searchButton = RoundButton(.find, label: "찾기", radius: 29, iconSize: 24, background: Theme.float, lift: true)

    /// 막대 높이 58, 화면 아래에서 26 위. 이 뷰는 화면 아래 84를 차지한다.
    static let height: CGFloat = 84

    override init(frame: CGRect) {
        super.init(frame: frame)
        ShadowView.lift(pill, radius: 29, color: Theme.float)
        thumb.backgroundColor = Theme.blend(Theme.panel, Theme.pale, 0, dark: 1)
        thumb.layer.cornerRadius = 24
        thumb.isUserInteractionEnabled = false
        pill.addSubview(thumb)
        for tab in Tab.allCases {
            let b = UIButton(type: .custom)
            b.accessibilityLabel = tab.title
            b.showsLargeContentViewer = true
            b.largeContentTitle = tab.title
            b.addInteraction(UILargeContentViewerInteraction())
            let icon = UIImageView()
            icon.tag = 1
            let label = TextStyle.tab.label(tab.title, color: Theme.ink)
            label.tag = 2
            label.textAlignment = .center
            b.addSubview(icon)
            b.addSubview(label)
            b.addAction(UIAction { [weak self] _ in self?.onSelect?(tab) }, for: .touchUpInside)
            pill.addSubview(b)
            buttons.append(b)
        }
        searchButton.showsLargeContentViewer = true
        searchButton.largeContentTitle = "찾기"
        searchButton.addInteraction(UILargeContentViewerInteraction())
        searchButton.addAction(UIAction { [weak self] _ in self?.onSearch?() }, for: .touchUpInside)
        addSubview(pill)
        addSubview(searchButton)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: TabBarView, _: UITraitCollection) in self.style() }
        style()
    }
    required init?(coder: NSCoder) { fatalError() }

    func select(_ tab: Tab, animated: Bool) {
        selected = tab
        style()
        if !animated { setNeedsLayout() }
        else if Theme.reduceMotion {                        // 알약은 미끄러지지 않고 새 자리에서 옅게 나타난다
            place()
            thumb.alpha = 0
            Motion.brisk.run(fromCurrent: false) { self.thumb.alpha = 1 }
        } else { Motion.brisk.run { self.place() } }
    }

    private func style() {
        for (tab, b) in zip(Tab.allCases, buttons) {
            let color = tab == selected ? Theme.accent : Theme.ink
            (b.viewWithTag(1) as? UIImageView)?.image = tab.icon.image(size: 22, color: color.resolvedColor(with: traitCollection))
            (b.viewWithTag(2) as? UILabel)?.textColor = color
            b.largeContentImage = tab.icon.image(size: 22, color: color.resolvedColor(with: traitCollection))
            b.accessibilityTraits = tab == selected ? [.button, .selected] : .button
        }
    }

    private var cell: CGFloat { (pill.bounds.width - 10) / 3 }

    private func place() {
        thumb.frame = CGRect(x: 5 + CGFloat(selected.rawValue) * cell, y: 5, width: cell, height: 48)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        pill.frame = CGRect(x: 20, y: 0, width: bounds.width - 140, height: 58)
        pill.layoutIfNeeded()
        place()
        for (i, b) in buttons.enumerated() {
            b.frame = CGRect(x: 5 + CGFloat(i) * cell, y: 0, width: cell, height: 58)
            if let icon = b.viewWithTag(1) as? UIImageView {
                icon.frame = CGRect(x: cell / 2 - 11, y: 10, width: 22, height: 22)
            }
            b.viewWithTag(2)?.frame = CGRect(x: 0, y: 35.5, width: cell, height: 14)
        }
        searchButton.center = CGPoint(x: bounds.width - 49, y: 29)
    }

    // 막대와 찾기 단추 밖의 빈자리는 뒤의 화면이 받는다
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        pill.frame.contains(point) || searchButton.frame.contains(point)
    }
}
