import UIKit

/// 고정한 줄 높이 28이 통째로 커서가 되지 않게, 시안처럼 글자 가운데에 22 높이로
private final class MemoTextView: UITextView {
    override func caretRect(for position: UITextPosition) -> CGRect {
        var r = super.caretRect(for: position)
        let z = Theme.scale, height = 22 * z
        r.origin.y = r.maxY - UIFont.systemFont(ofSize: 17 * z).lineHeight / 2 - height / 2
        r.size.height = height
        return r
    }
}

/// 메모 창. 아이폰 기본 창이 아니라 같은 화면 위의 덮개다(카드가 본문에서 창으로 이어지게).
final class MemoOverlay: UIView {
    private let dim = UIView()
    private let sheet = UIView()
    private let header = UIView()
    private let titleLabel = UILabel()
    let doneButton = UIButton(type: .system)
    let textView: UITextView = MemoTextView()
    let card = UIView()                 // 본문에서 떠올라 창의 성경 글 칸이 된다. 처음부터 끝까지 이 뷰 하나
    private let quote = UILabel()
    private var cardHeight: CGFloat = 115
    private var textTop: NSLayoutConstraint!
    private var keyboardWork: DispatchWorkItem?
    private(set) var isOpen = false
    var onClose: (() -> Bool)?          // false면 닫지 않는다

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        accessibilityViewIsModal = true

        dim.backgroundColor = .black
        dim.alpha = 0
        sheet.backgroundColor = Theme.bg
        sheet.layer.cornerRadius = 30
        sheet.layer.cornerCurve = .continuous
        sheet.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        let grabber = UIView()
        grabber.backgroundColor = Theme.bar
        grabber.layer.cornerRadius = 2.5
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = Theme.ink
        doneButton.setTitle("완료", for: .normal)
        doneButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        doneButton.tintColor = Theme.accent
        doneButton.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 0, left: 0, bottom: 8, right: 0)
        textView.accessibilityLabel = "메모"

        card.backgroundColor = Theme.panel
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowRadius = 17
        card.layer.shadowOffset = CGSize(width: 0, height: 10)
        card.isUserInteractionEnabled = false
        quote.numberOfLines = 3
        card.addSubview(quote)

        for v in [dim, sheet] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        for v in [grabber, header, textView] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; sheet.addSubview(v) }
        for v in [titleLabel, doneButton] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; header.addSubview(v) }
        addSubview(card)

        textTop = textView.topAnchor.constraint(equalTo: sheet.topAnchor, constant: 70 + cardHeight + 16)
        NSLayoutConstraint.activate([
            dim.topAnchor.constraint(equalTo: topAnchor), dim.bottomAnchor.constraint(equalTo: bottomAnchor),
            dim.leadingAnchor.constraint(equalTo: leadingAnchor), dim.trailingAnchor.constraint(equalTo: trailingAnchor),
            sheet.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor), sheet.bottomAnchor.constraint(equalTo: bottomAnchor),
            sheet.leadingAnchor.constraint(equalTo: leadingAnchor), sheet.trailingAnchor.constraint(equalTo: trailingAnchor),
            grabber.topAnchor.constraint(equalTo: sheet.topAnchor, constant: 8),
            grabber.centerXAnchor.constraint(equalTo: sheet.centerXAnchor),
            grabber.widthAnchor.constraint(equalToConstant: 36), grabber.heightAnchor.constraint(equalToConstant: 5),
            header.topAnchor.constraint(equalTo: sheet.topAnchor, constant: 18),
            header.leadingAnchor.constraint(equalTo: sheet.leadingAnchor), header.trailingAnchor.constraint(equalTo: sheet.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 44),
            titleLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor), titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            doneButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -24),
            doneButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            doneButton.heightAnchor.constraint(equalToConstant: 44),
            textTop,
            textView.leadingAnchor.constraint(equalTo: sheet.leadingAnchor, constant: 21),
            textView.trailingAnchor.constraint(equalTo: sheet.trailingAnchor, constant: -21),
            // 자판이 올라와도 쓰는 칸이 가리지 않는다
            textView.bottomAnchor.constraint(equalTo: keyboardLayoutGuide.topAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    private static func paragraph(_ lineHeight: CGFloat, _ mode: NSLineBreakMode) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = lineHeight
        p.maximumLineHeight = lineHeight
        p.lineBreakMode = mode
        p.lineBreakStrategy = .hangulWordPriority
        return p
    }

    /// startY: 카드가 떠오를 자리(고른 첫 줄). nil이면 카드 없이 창과 함께 올라온다(대신할 방법).
    func open(title: String, verseText: String, memo: String, startY: CGFloat?, keyboard: Bool) {
        let z = Theme.scale
        titleLabel.text = title
        // UIKit은 고정한 줄 높이의 남는 자리를 글 위에 몰아 준다. 반만큼 올려 가운데 둔다
        // 쓰는 칸(UITextView)은 baselineOffset이 줄마다 쌓여, 글이 아니라 칸을 올린다
        let quoteFont = Theme.maru(17 * z), writingFont = UIFont.systemFont(ofSize: 17 * z)
        quote.attributedText = NSAttributedString(string: verseText, attributes: [
            .font: quoteFont, .foregroundColor: Theme.ink, .baselineOffset: (29 * z - quoteFont.lineHeight) / 2,
            .paragraphStyle: Self.paragraph(29 * z, .byWordWrapping),
        ])
        quote.lineBreakMode = .byTruncatingTail    // 문단 모양에 넣으면 한 줄로 잘린다
        let writing: [NSAttributedString.Key: Any] = [
            .font: writingFont, .foregroundColor: Theme.ink,
            .paragraphStyle: Self.paragraph(28 * z, .byWordWrapping),
        ]
        textView.attributedText = NSAttributedString(string: memo, attributes: writing)
        textView.typingAttributes = writing
        textView.tintColor = Theme.accent

        let fresh = isHidden
        isOpen = true
        isHidden = false
        isUserInteractionEnabled = true
        let width = bounds.width - 40
        let textHeight = quote.sizeThatFits(CGSize(width: width - 36, height: .greatestFiniteMagnitude)).height
        cardHeight = textHeight + 28
        textTop.constant = 70 + cardHeight + 18 - (28 * z - writingFont.lineHeight) / 2
        layoutIfNeeded()
        let sheetTop = safeAreaInsets.top
        let down = CGAffineTransform(translationX: 0, y: bounds.height - sheetTop)
        let finalY = sheetTop + 70

        if fresh {
            UIView.performWithoutAnimation {
                card.transform = .identity
                card.frame = CGRect(x: 20, y: finalY, width: width, height: cardHeight)
                quote.frame = CGRect(x: 18, y: 14, width: width - 36, height: textHeight)
                if Theme.reduceMotion {
                    alpha = 0
                    sheet.transform = .identity
                    dim.alpha = 0.28
                    header.alpha = 1
                    card.alpha = 1
                } else {
                    alpha = 1
                    sheet.transform = down
                    dim.alpha = 0
                    header.alpha = startY == nil ? 1 : 0
                    card.alpha = startY == nil ? 1 : 0
                    card.transform = startY.map { (y: CGFloat) -> CGAffineTransform in
                        let clamped = min(max(y, sheetTop + 20), bounds.height - cardHeight - 40)
                        return CGAffineTransform(translationX: 0, y: clamped - finalY)
                    } ?? down
                }
            }
        } else {
            // 닫히는 중에 다시 열면 지금 자리에서 잇고, 카드 크기만 새 글에 맞춘다
            UIView.performWithoutAnimation {
                card.bounds.size = CGSize(width: width, height: cardHeight)
                card.center = CGPoint(x: 20 + width / 2, y: finalY + cardHeight / 2)
                quote.frame = CGRect(x: 18, y: 14, width: width - 36, height: textHeight)
            }
        }

        if Theme.reduceMotion {
            Motion.calm.run { self.alpha = 1 }
        } else if fresh && startY != nil {
            // 방금 0으로 둔 값에서 시작해야 해서 .beginFromCurrentState를 쓰지 않는다(쓰면 화면의 옛 값 1에서 시작한다)
            UIView.animate(withDuration: 0.12, delay: 0, options: .allowUserInteraction,      // 시안처럼 금방 불투명하게
                           animations: { self.card.alpha = 1 })       // 떠오름
            Motion.calm.run(delay: 0.12) {                            // 창이 올라와 카드를 받는다
                self.sheet.transform = .identity
                self.card.transform = .identity
                self.dim.alpha = 0.28
            }
            UIView.animate(withDuration: 0.1, delay: 0.38, options: .allowUserInteraction,
                           animations: { self.header.alpha = 1 })     // 머리글은 카드가 지나간 뒤에
            let shadow = CAKeyframeAnimation(keyPath: "shadowOpacity")
            shadow.values = [0, 0.22, 0.22, 0]
            shadow.keyTimes = [0, 0.3, 0.6, 1]
            shadow.duration = 0.6
            card.layer.add(shadow, forKey: "lift")
        } else {
            Motion.calm.run {
                self.sheet.transform = .identity
                self.card.transform = .identity
                self.dim.alpha = 0.28
                self.header.alpha = 1
                self.card.alpha = 1
            }
        }

        keyboardWork?.cancel()
        if keyboard {
            let work = DispatchWorkItem { [weak self] in _ = self?.textView.becomeFirstResponder() }
            keyboardWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        }
    }

    func close() {
        guard isOpen, onClose?() != false else { return }      // 저장에 실패하면 글을 남긴 채 열어 둔다
        isOpen = false
        isUserInteractionEnabled = false        // 닫히는 중에도 본문이 눌리게
        keyboardWork?.cancel()          // 닫은 뒤에 자판이 뒤늦게 뜨지 않게
        textView.resignFirstResponder()
        let down = CGAffineTransform(translationX: 0, y: bounds.height - safeAreaInsets.top)
        Motion.calm.run({
            if Theme.reduceMotion {
                self.alpha = 0
            } else {
                self.sheet.transform = down
                self.card.transform = down
                self.dim.alpha = 0
            }
        }, done: { _ in
            if !self.isOpen { self.isHidden = true }      // 움직임이 끊겨도 덮개를 남기지 않는다
        })
    }
}
