import UIKit

/// 칠한 바로 뒤의 낮은 띠(시안 painted_tray): "칠했어요", "되돌리기", "한 줄 붙이기"
final class PaintedBar: UIView {
    let undoButton = PressButton(type: .custom)
    let lineButton = PressButton(type: .custom)
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        ShadowView.lift(self, radius: 26, color: Theme.float, dy: 8, blur: 28, strength: 0.16, near: 0.08)
        label.text = "칠했어요"
        label.textColor = Theme.ink
        undoButton.setTitle("되돌리기", for: .normal)
        undoButton.setTitleColor(Theme.accent, for: .normal)
        lineButton.setTitle("한 줄 붙이기", for: .normal)
        lineButton.setTitleColor(Theme.ink, for: .normal)
        lineButton.backgroundColor = Theme.pale
        lineButton.layer.cornerRadius = 22
        addSubview(label)
        addSubview(undoButton)
        addSubview(lineButton)
    }
    required init?(coder: NSCoder) { fatalError() }

    private static var zoom: CGFloat { min(Theme.scale, 1.35) }
    /// 큰 글자에서는 두 줄
    private static var stacked: Bool { Theme.scale >= 1.2 }
    static var height: CGFloat { stacked ? 122 : 74 }

    /// 글자 크기가 바뀌었을 수 있어 띄울 때마다
    func prepare() {
        label.font = TextStyle.strong16.font(Self.zoom)
        undoButton.titleLabel?.font = TextStyle.strong.font(Self.zoom)
        lineButton.titleLabel?.font = TextStyle.strong.font(Self.zoom)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, line = max(118, lineButton.intrinsicContentSize.width + 30)
        let undo = max(76, undoButton.intrinsicContentSize.width + 16)
        let row: CGFloat = Self.stacked ? bounds.height - 36 : bounds.midY
        label.frame = CGRect(x: 22, y: (Self.stacked ? 34 : row) - 16, width: w - 44, height: 32)
        lineButton.bounds = CGRect(x: 0, y: 0, width: line, height: 44)
        lineButton.center = CGPoint(x: w - 14 - line / 2, y: row)
        undoButton.bounds = CGRect(x: 0, y: 0, width: undo, height: 44)
        undoButton.center = CGPoint(x: w - 14 - line - 10 - undo / 2, y: row)
        if !Self.stacked { label.frame.size.width = max(0, undoButton.center.x - undo / 2 - 30) }
    }
}
