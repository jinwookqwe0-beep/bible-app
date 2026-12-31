import UIKit

/// 절 메뉴: 그 자리에 칠하기 / 메모로 빼기
final class TrayView: UIView {
    let titleLabel = UILabel()
    let closeButton = UIButton(type: .system)
    let paintButton = UIButton(type: .system)
    let memoButton = UIButton(type: .system)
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
        closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .medium)), for: .normal)
        closeButton.tintColor = Theme.ink
        closeButton.backgroundColor = Theme.pale
        closeButton.layer.cornerRadius = 16
        closeButton.accessibilityLabel = "닫기"

        choices.spacing = 10
        choices.distribution = .fillEqually
        choices.addArrangedSubview(paintButton)
        choices.addArrangedSubview(memoButton)

        for v in [titleLabel, closeButton, choices] as [UIView] {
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

    func show(title: String, painted: Bool, hasLine: Bool) {
        titleLabel.text = title
        let big = Theme.scale >= 1.3
        choices.axis = big ? .vertical : .horizontal
        choices.spacing = big ? 8 : 10
        heights.forEach { $0.constant = big ? 84 : 80 }
        bottomGap.constant = big ? -18 : -14
        // 큰 글자: 위아래로 놓이면 시안처럼 1.35배까지, 나란히면 1.15배까지
        let z = big ? min(Theme.scale, 1.35) : min(max(Theme.scale, 1), 1.15)
        titleLabel.font = .systemFont(ofSize: 17 * z, weight: .semibold)
        style(paintButton, painted ? "칠 지우기" : "칠하기",
              painted ? (hasLine ? "한 줄도 지워져요" : "노란 표시만 없애요") : "본문에 바로 표시",
              swatch(scale: z), scale: z)
        style(memoButton, "메모로 빼기", "따로 길게 쓰기",
              NoteIcon.image(size: 27, canvas: 26, color: Theme.accent.resolvedColor(with: traitCollection)), scale: z)
    }

    /// 그림은 만드는 순간의 색으로 굳으므로 이 화면의 밝게/어둡게를 따른다
    private func swatch(scale: CGFloat) -> UIImage {
        let fill = Theme.mark.resolvedColor(with: traitCollection), ink = Theme.ink.resolvedColor(with: traitCollection)
        return UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { _ in
            fill.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 26, height: 26), cornerRadius: 5).fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: Theme.maru(16 * scale), .foregroundColor: ink]
            let size = ("가" as NSString).size(withAttributes: attributes)
            ("가" as NSString).draw(at: CGPoint(x: 13 - size.width / 2, y: 13 - size.height / 2), withAttributes: attributes)
        }.withRenderingMode(.alwaysOriginal)
    }
}
