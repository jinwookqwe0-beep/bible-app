import UIKit

/// 절 메뉴: 그 자리에 칠하기 / 메모로 빼기
final class TrayView: UIView {
    let titleLabel = UILabel()
    let closeButton = WideButton(type: .system)
    let paintButton = UIButton(type: .system)
    let memoButton = UIButton(type: .system)
    let copyButton = WideButton(type: .system)
    let lineButton = PressButton(type: .custom)       // 칠한 절만 골랐을 때 맨 아래 "한 줄" 자리
    private let lineIcon = UIImageView(), lineText = UILabel(), lineAction = UILabel()
    private let choices = UIStackView()
    private var heights: [NSLayoutConstraint] = []
    private var bottomGap: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.float
        layer.cornerRadius = 30
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 15
        layer.shadowOffset = CGSize(width: 0, height: 8)

        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = Theme.ink
        closeButton.backgroundColor = Theme.pale
        closeButton.layer.cornerRadius = 16
        closeButton.accessibilityLabel = "닫기"
        copyButton.backgroundColor = Theme.pale
        copyButton.layer.cornerRadius = 16
        copyButton.accessibilityLabel = "복사"
        lineText.textColor = Theme.ink
        lineText.lineBreakMode = .byTruncatingTail
        lineAction.textColor = Theme.accent
        lineAction.setContentCompressionResistancePriority(.required, for: .horizontal)
        lineText.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for v in [lineIcon, lineText, lineAction] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.isUserInteractionEnabled = false
            lineButton.addSubview(v)
        }

        choices.spacing = 10
        choices.distribution = .fillEqually
        choices.addArrangedSubview(paintButton)
        choices.addArrangedSubview(memoButton)

        for v in [titleLabel, closeButton, copyButton, choices, lineButton] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        heights = [paintButton, memoButton].map { $0.heightAnchor.constraint(equalToConstant: 80) }
        bottomGap = choices.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14)
        NSLayoutConstraint.activate(heights + [
            bottomGap,
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            titleLabel.centerYAnchor.constraint(equalTo: topAnchor, constant: 31),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 32),
            closeButton.heightAnchor.constraint(equalToConstant: 32),
            copyButton.centerXAnchor.constraint(equalTo: closeButton.centerXAnchor, constant: -48),
            copyButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            copyButton.widthAnchor.constraint(equalToConstant: 32),
            copyButton.heightAnchor.constraint(equalToConstant: 32),
            // 한 줄 자리: 가운데가 메뉴 바닥에서 34, 그림 가운데 x42, 글 x65, 오른쪽 말 끝은 28 안
            lineButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            lineButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            lineButton.centerYAnchor.constraint(equalTo: bottomAnchor, constant: -34),
            lineButton.heightAnchor.constraint(equalToConstant: 44),
            lineIcon.centerXAnchor.constraint(equalTo: lineButton.leadingAnchor, constant: 28),
            lineIcon.centerYAnchor.constraint(equalTo: lineButton.centerYAnchor),
            lineText.leadingAnchor.constraint(equalTo: lineButton.leadingAnchor, constant: 51),
            lineText.centerYAnchor.constraint(equalTo: lineButton.centerYAnchor),
            lineText.trailingAnchor.constraint(lessThanOrEqualTo: lineAction.leadingAnchor, constant: -10),
            lineAction.trailingAnchor.constraint(equalTo: lineButton.trailingAnchor, constant: -14),
            lineAction.centerYAnchor.constraint(equalTo: lineButton.centerYAnchor),
            choices.topAnchor.constraint(equalTo: topAnchor, constant: 62),
            choices.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            choices.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    private func style(_ button: UIButton, _ title: String, _ detail: String, _ image: UIImage, scale z: CGFloat) {
        var c = UIButton.Configuration.plain()
        c.title = title
        c.subtitle = detail
        c.image = image
        c.imagePadding = 10
        c.titlePadding = 5 * z
        c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 15, bottom: 8, trailing: 6)
        let sub = Theme.sub
        c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var a = $0; a.font = .systemFont(ofSize: 16 * z, weight: .semibold); return a
        }
        c.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var a = $0; a.font = .systemFont(ofSize: 13 * z, weight: .medium); a.foregroundColor = sub; return a
        }
        c.baseForegroundColor = Theme.ink
        c.background.backgroundColor = Theme.button
        c.background.cornerRadius = 20
        button.configuration = c
        button.contentHorizontalAlignment = .leading
    }

    /// line은 고른 절에 걸린 한 줄(없으면 nil). 칠한 절만 골랐을 때 맨 아래에 보인다.
    func show(title: String, painted: Bool, line: String?) {
        let hasLine = line != nil
        titleLabel.text = title
        copyButton.setImage(Icon.copy.image(size: 17, color: Theme.ink.resolvedColor(with: traitCollection)), for: .normal)
        closeButton.setImage(Icon.close.image(size: 15, color: Theme.ink.resolvedColor(with: traitCollection)), for: .normal)
        let big = Theme.scale >= 1.3
        choices.axis = big ? .vertical : .horizontal
        choices.spacing = big ? 8 : 10
        heights.forEach { $0.constant = big ? 84 : 80 }
        bottomGap.constant = (big ? -18 : -14) - (painted ? 54 : 0)
        lineButton.isHidden = !painted
        let row = min(Theme.scale, 1.35)
        lineIcon.image = Icon.line.image(size: 20 * row, color: Theme.markInk.resolvedColor(with: traitCollection))
        lineText.text = line ?? "한 줄"
        lineText.font = TextStyle.text16.font(row)
        lineAction.text = hasLine ? "고치기" : "붙이기"
        lineAction.font = TextStyle.strong.font(row)
        lineButton.accessibilityLabel = hasLine ? "한 줄 고치기" : "한 줄 붙이기"
        lineButton.accessibilityValue = line
        // 큰 글자: 위아래로 놓이면 시안처럼 1.35배까지, 나란히면 1.15배까지
        let z = big ? min(Theme.scale, 1.35) : min(max(Theme.scale, 1), 1.15)
        titleLabel.font = .systemFont(ofSize: 17 * z, weight: .semibold)
        style(paintButton, painted ? "칠 지우기" : "칠하기",
              painted ? (hasLine ? "한 줄도 지워져요" : "노란 표시만 없애요") : "본문에 바로 표시",
              swatch(scale: z), scale: z)
        style(memoButton, "메모로 빼기", "따로 길게 쓰기",
              Icon.note.image(size: 27, color: Theme.accent.resolvedColor(with: traitCollection), canvas: 26), scale: z)
    }

    /// 그림은 만드는 순간의 색으로 굳으므로 이 화면의 밝게/어둡게를 따른다
    private func swatch(scale: CGFloat) -> UIImage {
        let fill = Theme.mark.resolvedColor(with: traitCollection), ink = Theme.ink.resolvedColor(with: traitCollection)
        return UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { context in
            fill.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 26, height: 26), cornerRadius: 5).fill()
            Ga.draw(in: context.cgContext, center: CGPoint(x: 13, y: 13), size: 16 * scale, color: ink)
        }.withRenderingMode(.alwaysOriginal)
    }
}
