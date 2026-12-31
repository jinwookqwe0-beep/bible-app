import UIKit

/// 글자 크기 막대(15~25). 화면 읽어 주기에서는 올리고 내리는 막대로 읽힌다.
final class SizeSlider: UIControl {
    private let track = UIView(), filled = UIView(), knob = UIView()
    private(set) var value: Int
    private let range = ReadSettings.sizes
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    init(value: Int) {
        self.value = value
        super.init(frame: .zero)
        track.backgroundColor = Theme.pale
        filled.backgroundColor = Theme.fill
        knob.backgroundColor = .white
        knob.layer.shadowColor = UIColor.black.cgColor
        knob.layer.shadowOpacity = 0.2
        knob.layer.shadowRadius = 4
        knob.layer.shadowOffset = CGSize(width: 0, height: 2)
        for view in [track, filled, knob] {
            view.isUserInteractionEnabled = false
            view.layer.cornerRadius = view === knob ? 14 : 2
            addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityLabel = "글자 크기"
        accessibilityTraits = .adjustable
        accessibilityValue = "\(value)"
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ next: Int) {
        let next = min(range.upperBound, max(range.lowerBound, next))
        guard next != value else { return }
        value = next
        accessibilityValue = "\(value)"
        haptic.impactOccurred()
        setNeedsLayout()
        sendActions(for: .valueChanged)
    }

    override func accessibilityIncrement() { set(value + 1) }
    override func accessibilityDecrement() { set(value - 1) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let k = CGFloat(value - range.lowerBound) / CGFloat(range.count - 1), y = bounds.midY
        track.frame = CGRect(x: 0, y: y - 2, width: bounds.width, height: 4)
        filled.frame = CGRect(x: 0, y: y - 2, width: bounds.width * k, height: 4)
        knob.frame = CGRect(x: bounds.width * k - 14, y: y - 14, width: 28, height: 28)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { bounds.insetBy(dx: -14, dy: -6).contains(point) }

    private func pick(_ touch: UITouch) {
        let k = touch.location(in: self).x / max(1, bounds.width)
        set(range.lowerBound + Int((k * CGFloat(range.count - 1)).rounded()))
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool { pick(touch); return true }
    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool { pick(touch); return true }

    // 창을 끌어 내리는 손짓이 가로로 끄는 것을 가로채지 않게
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

/// 글자와 화면 창(시안 settings). 본문의 "가"와 설정(묶음 3)이 같은 창을 연다.
final class SettingsView: UIView {
    let slider: SizeSlider
    let flowChoice: SegmentsView, lineChoice: SegmentsView, themeChoice: SegmentsView
    private let smallGa = TextStyle.text.label("가", color: Theme.ink)
    private let bigGa = TextStyle.big.label("가", color: Theme.ink)
    private let names = ["이어 읽기", "줄 간격", "화면"].map { TextStyle.text16.label($0, color: Theme.ink, zoom: min(Theme.scale, 1.35)) }
    private let credit: UILabel
    var onChange: (() -> Void)?
    private let model: AppModel
    private var choices: [SegmentsView] { [flowChoice, lineChoice, themeChoice] }
    private static let themes: [AppModel.Appearance] = [.light, .dark, .system]
    /// 큰 글자에서는 이름 아래에 고르는 칸을 놓는다
    private static var stacked: Bool { Theme.scale >= 1.2 }

    init(model: AppModel, credit text: String) {
        self.model = model
        slider = SizeSlider(value: model.fontSize)
        flowChoice = SegmentsView(items: ["이어서", "절마다 새 줄"], selected: model.versePerLine ? 1 : 0)
        lineChoice = SegmentsView(items: ["좁게", "보통", "넓게"], selected: ReadSettings.lineHeights.firstIndex(of: model.lineHeight) ?? 1)
        themeChoice = SegmentsView(items: ["밝게", "어둡게", "아이폰대로"], selected: Self.themes.firstIndex(of: model.appearance) ?? 2)
        credit = TextStyle.credit.label(text, color: Theme.sub, zoom: min(Theme.scale, 1.35))
        super.init(frame: .zero)
        credit.numberOfLines = 0
        smallGa.isAccessibilityElement = false
        bigGa.isAccessibilityElement = false
        for view in [smallGa, bigGa, slider, credit] as [UIView] { addSubview(view) }
        names.forEach { addSubview($0) }
        choices.forEach { addSubview($0) }
        for (name, choice) in zip(names, choices) { choice.accessibilityLabel = name.text }
        slider.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.model.fontSize = self.slider.value
            self.onChange?()
        }, for: .valueChanged)
        flowChoice.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.model.versePerLine = self.flowChoice.selectedIndex == 1
            self.onChange?()
        }, for: .valueChanged)
        lineChoice.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.model.lineHeight = ReadSettings.lineHeights[self.lineChoice.selectedIndex]
            self.onChange?()
        }, for: .valueChanged)
        themeChoice.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.model.appearance = Self.themes[self.themeChoice.selectedIndex]
            self.onChange?()
        }, for: .valueChanged)
    }
    required init?(coder: NSCoder) { fatalError() }

    private static var rowStep: CGFloat { stacked ? 44 + 30 * min(Theme.scale, 1.35) : 60 }

    /// 창 높이는 내용에 맞춘다(안전 영역 아래 포함). 보통 글자에서 874 화면의 506부터.
    static var height: CGFloat { 58 + 62 + 3 * rowStep + (stacked ? 40 : 4) + 64 }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, r = w - 24, y: CGFloat = 58
        smallGa.sizeToFit()
        smallGa.center = CGPoint(x: 30, y: y)
        bigGa.sizeToFit()
        bigGa.center = CGPoint(x: r - 9, y: y)
        slider.frame = CGRect(x: 54, y: y - 22, width: r - 38 - 54, height: 44)
        var row = y + 62
        for (name, choice) in zip(names, choices) {
            name.sizeToFit()
            if Self.stacked {
                name.frame.origin = CGPoint(x: 24, y: row - 24)
                choice.frame = CGRect(x: 24, y: name.frame.maxY + 6, width: r - 24, height: 40)
            } else {
                name.frame.origin = CGPoint(x: 24, y: row - name.bounds.height / 2)
                choice.frame = CGRect(x: 126, y: row - 19, width: r - 126, height: 38)
            }
            row += Self.rowStep
        }
        let size = credit.sizeThatFits(CGSize(width: r - 24, height: 100))
        credit.frame = CGRect(x: 24, y: row - (Self.stacked ? 8 : 0) - size.height / 2, width: r - 24, height: size.height)
    }
}
