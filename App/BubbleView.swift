import UIKit

/// 안내와 칠한 절의 한 줄. 본문을 밀지 않고 위에 뜬다. tipX가 있으면 그 자리를 가리키는 꼬리를 단다.
final class BubbleView: UIView {
    private let label = UILabel()
    private let shape = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        shape.shadowOpacity = 0.2
        shape.shadowRadius = 14
        shape.shadowOffset = CGSize(width: 0, height: 8)
        layer.addSublayer(shape)
        label.numberOfLines = 0
        label.font = .systemFont(ofSize: 16, weight: .medium)
        label.textColor = Theme.ink
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// origin과 tipX는 부모 뷰의 좌표
    func show(_ text: String, at origin: CGPoint, width: CGFloat, tipX: CGFloat? = nil) {
        label.text = text
        label.textAlignment = tipX == nil ? .center : .left
        let height = label.sizeThatFits(CGSize(width: width - 36, height: 1000)).height + 28
        frame = CGRect(origin: origin, size: CGSize(width: width, height: height))
        label.frame = bounds.insetBy(dx: 18, dy: 14)
        let path = UIBezierPath(roundedRect: bounds, cornerRadius: 22)
        if let tipX {
            let x = min(max(tipX - origin.x, 28), width - 28)
            let tail = UIBezierPath()
            tail.move(to: CGPoint(x: x - 11, y: 2))
            tail.addQuadCurve(to: CGPoint(x: x, y: -10), controlPoint: CGPoint(x: x - 3, y: -3))
            tail.addQuadCurve(to: CGPoint(x: x + 11, y: 2), controlPoint: CGPoint(x: x + 3, y: -3))
            tail.close()
            path.append(tail)
        }
        // 끄지 않으면 기본색(검정)에서 바뀌며 처음에 검게 보인다
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.path = path.cgPath
        shape.fillColor = Theme.float.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
        isHidden = false
    }
}
