import UIKit

/// 누르면 "누름"으로 살짝 작아진다. 작게 그려도 누르는 자리는 44pt 이상.
class PressButton: UIButton {
    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            let down = isHighlighted
            Motion.press.run { self.transform = down && !Theme.reduceMotion ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity }
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: min(0, (bounds.width - 44) / 2), dy: min(0, (bounds.height - 44) / 2)).contains(point)
    }
}

/// 모양은 그대로 두고 누르는 자리만 44pt 이상으로
final class WideButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: min(0, (bounds.width - 44) / 2), dy: min(0, (bounds.height - 44) / 2)).contains(point)
    }
}

/// 둥근 단추(시안 roundbtn). 크기는 반지름의 두 배로 스스로 정한다.
final class RoundButton: PressButton {
    private var radius: CGFloat = 18

    convenience init(_ icon: Icon, label: String, radius: CGFloat = 18, iconSize: CGFloat = 18,
                     background: UIColor = Theme.pale, foreground: UIColor = Theme.ink, lift: Bool = false) {
        self.init(frame: .zero)     // 종류 생성자는 아래 저장 값을 안 채울 수 있다
        self.radius = radius
        frame = CGRect(x: 0, y: 0, width: 2 * radius, height: 2 * radius)
        if lift {
            ShadowView.lift(self, radius: radius, color: background)
        } else {
            backgroundColor = background
            layer.cornerRadius = radius
        }
        accessibilityLabel = label
        setIcon(icon, size: iconSize, color: foreground)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: RoundButton, _: UITraitCollection) in
            self.setIcon(icon, size: iconSize, color: foreground)
        }
    }

    private func setIcon(_ icon: Icon, size: CGFloat, color: UIColor) {
        setImage(icon.image(size: size, color: color.resolvedColor(with: traitCollection)), for: .normal)
        if let imageView { bringSubviewToFront(imageView) }
    }

    override var intrinsicContentSize: CGSize { CGSize(width: 2 * radius, height: 2 * radius) }
}

/// 긴 단추(시안 button). 알약 모양.
final class LongButton: PressButton {
    convenience init(_ title: String, background: UIColor = Theme.fill, foreground: UIColor = Theme.onFill,
                     icon: Icon? = nil, style: TextStyle = .button) {
        self.init(frame: .zero)
        let zoom = Theme.scale
        var c = UIButton.Configuration.plain()
        c.title = title
        c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var a = $0; a.font = style.font(zoom); return a
        }
        c.imagePadding = 8
        c.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
        c.baseForegroundColor = foreground
        c.background.backgroundColor = background
        c.cornerStyle = .capsule
        configuration = c
        if let icon {
            setIcon(icon, foreground)
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: LongButton, _: UITraitCollection) in
                self.setIcon(icon, foreground)
            }
        }
    }

    private func setIcon(_ icon: Icon, _ color: UIColor) {
        configuration?.image = icon.image(size: 18, color: color.resolvedColor(with: traitCollection), width: 2.6)
    }
}
