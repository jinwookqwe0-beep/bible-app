import UIKit

/// 안내와 칠한 절의 한 줄. 본문을 밀지 않고 위에 뜬다. tipX가 있으면 그 자리를 가리키는 꼬리를 단다.
/// 한 줄에만 "고치기", "한 줄 지우기"가 있고 그때만 누르기를 받는다.
final class BubbleView: UIView {
    private let label = UILabel()
    private let shape = CAShapeLayer()
    let editButton = UIButton(type: .system), deleteButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        shape.shadowOpacity = 0.2
        shape.shadowRadius = 14
        shape.shadowOffset = CGSize(width: 0, height: 8)
        layer.addSublayer(shape)
        label.numberOfLines = 0
        addSubview(label)
        editButton.setTitle("고치기", for: .normal)
        editButton.tintColor = Theme.accent
        deleteButton.setTitle("한 줄 지우기", for: .normal)
        deleteButton.tintColor = Theme.sub
        addSubview(editButton)
        addSubview(deleteButton)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// origin과 tipX는 부모 뷰의 좌표. 높이는 글에 맞춘다. flipAt이 있으면 그 아래로 넘칠 때
    /// 꼬리를 아래로 달고 above(꼬리 끝 y) 위에 놓는다.
    func show(_ text: String, at origin: CGPoint, width: CGFloat, tipX: CGFloat? = nil,
              buttons: Bool = false, flipAt: CGFloat? = nil, above: CGFloat = 0) {
        let zoom = Theme.scale
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 23 * zoom
        paragraph.maximumLineHeight = 23 * zoom
        paragraph.lineBreakStrategy = .hangulWordPriority
        paragraph.alignment = tipX == nil ? .center : .left
        let font = TextStyle.text16.font(zoom)
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: Theme.ink, .paragraphStyle: paragraph,
            .baselineOffset: (23 * zoom - font.lineHeight) / 2,
        ])
        for button in [editButton, deleteButton] {
            button.isHidden = !buttons
            button.titleLabel?.font = TextStyle.strong.font(min(zoom, 1.35))
        }
        isUserInteractionEnabled = buttons

        let textHeight = label.sizeThatFits(CGSize(width: width - 36, height: 10_000)).height.rounded(.up)
        let row = 44 * max(1, min(zoom, 1.35) * 0.9)
        // 시안: 20 + 줄 수×23 + 50 (단추 있음), 안내는 글 + 28
        let height = buttons ? textHeight + 20 + row + 6 : textHeight + 28
        var y = origin.y, flipped = false
        if let flipAt, y + height > flipAt {
            y = above - 10 - height
            flipped = true
        }
        frame = CGRect(x: origin.x, y: y, width: width, height: height)
        label.frame = CGRect(x: 18, y: buttons ? 18 : 14, width: width - 36, height: textHeight)
        if buttons {
            let by = height - 4 - row
            let edit = editButton.intrinsicContentSize.width, delete = deleteButton.intrinsicContentSize.width
            editButton.frame = CGRect(x: 10, y: by, width: edit + 16, height: row)
            deleteButton.frame = CGRect(x: editButton.frame.maxX + 8, y: by, width: delete + 16, height: row)
        }

        let path = UIBezierPath(roundedRect: bounds, cornerRadius: 22)
        if let tipX {
            let x = min(max(tipX - origin.x, 28), width - 28)
            let base = flipped ? height - 2 : 2, tip = flipped ? height + 10 : -10, bend = flipped ? height + 3 : -3
            let tail = UIBezierPath()
            tail.move(to: CGPoint(x: x - 11, y: base))
            tail.addQuadCurve(to: CGPoint(x: x, y: tip), controlPoint: CGPoint(x: x - 3, y: bend))
            tail.addQuadCurve(to: CGPoint(x: x + 11, y: base), controlPoint: CGPoint(x: x + 3, y: bend))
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
