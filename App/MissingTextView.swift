import UIKit

/// 본문 파일이 없거나 잘못됐을 때(계획 10번). 시안 05-메모없음과 같은 틀.
final class MissingTextView: UIView {
    let pickButton = LongButton("본문 파일 고르기", background: Theme.pale, foreground: Theme.ink)
    private let title = TextStyle.title.label(color: Theme.ink)
    private let body = TextStyle.text.label(color: Theme.sub)
    private let reason = TextStyle.small.label(color: Theme.sub)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.bg
        for label in [title, body, reason] {
            label.textAlignment = .center
            label.numberOfLines = 0
            addSubview(label)
        }
        title.accessibilityTraits = .header
        addSubview(pickButton)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// invalid: 파일은 있는데 잘못됨. why: 까닭(있으면 아래에 작게)
    func show(invalid: Bool, why: String?) {
        title.text = invalid ? "본문 파일을 읽지 못했어요" : "아직 성경 본문이 없어요"
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = 21
        p.maximumLineHeight = 21
        p.alignment = .center
        body.attributedText = NSAttributedString(
            string: invalid ? "다른 파일을 골라 주세요.\n적어 둔 기록은 그대로 있어요" : "본문 파일을 고르면\n바로 읽을 수 있어요",
            attributes: [.paragraphStyle: p, .font: TextStyle.text.font(), .foregroundColor: Theme.sub])
        reason.text = why
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, y = bounds.midY - 65      // 시안: 874 화면에서 제목 가운데 372
        title.frame = CGRect(x: 20, y: y - 12, width: w - 40, height: 24)
        body.frame = CGRect(x: 20, y: y + 21.5, width: w - 40, height: 42)
        pickButton.frame = CGRect(x: w / 2 - 80, y: y + 80, width: 160, height: 48)
        let height = reason.sizeThatFits(CGSize(width: w - 60, height: .greatestFiniteMagnitude)).height
        reason.frame = CGRect(x: 30, y: y + 144, width: w - 60, height: height)
    }
}
