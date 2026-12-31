import UIKit

/// 권 하나 = 알약 하나. 읽은 만큼 위에서부터 찬다(시안 화면.py capsule).
/// 찬 곳에서는 글자가 흰색으로 갈린다.
final class CapsuleView: UIView {
    private let colored = UILabel(), white = UILabel()
    private let filled = UIView()
    private(set) var fraction: CGFloat

    init(tone: Tone, fraction: CGFloat, abbr: String? = nil) {
        self.fraction = min(1, max(0, fraction))
        super.init(frame: .zero)
        backgroundColor = Theme.pale
        clipsToBounds = true
        isUserInteractionEnabled = false
        filled.backgroundColor = Theme.tone(tone)
        filled.clipsToBounds = true
        for label in [colored, white] {
            label.text = abbr
            label.font = ((abbr?.count ?? 0) > 1 ? TextStyle.abbr2 : TextStyle.abbr).font(Theme.scale)
            label.textAlignment = .center
        }
        colored.textColor = Theme.toneInk(tone)
        white.textColor = .white
        addSubview(colored)
        addSubview(filled)
        filled.addSubview(white)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width / 2
        colored.frame = bounds
        white.frame = bounds
        filled.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height * fraction)
    }

    /// 움직여 바꿀 때는 "차분"
    func setFraction(_ value: CGFloat, animated: Bool) {
        fraction = min(1, max(0, value))
        setNeedsLayout()
        if animated { Motion.calm.run { self.layoutIfNeeded() } }
    }
}
