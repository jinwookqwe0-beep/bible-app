import UIKit

/// 고정한 줄 높이 28이 통째로 커서가 되지 않게, 시안처럼 글자 가운데에 22 높이로
private final class MemoTextView: UITextView {
    private var lastHeight: CGFloat = 0

    // 칸 높이가 바뀌면(본문 보기, 자판) 쓰는 자리가 다시 보이게
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.height != lastHeight else { return }
        lastHeight = bounds.height
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isFirstResponder else { return }
            self.scrollRangeToVisible(self.selectedRange)
        }
    }

    override func caretRect(for position: UITextPosition) -> CGRect {
        var r = super.caretRect(for: position)
        let z = Theme.scale, height = 22 * z
        // 줄 위에서 잰다: 문단 끝 줄은 아래에 문단 사이가 붙을 수 있다
        r.origin.y = r.minY + min(r.height, 28 * z) - UIFont.systemFont(ofSize: 17 * z).lineHeight / 2 - height / 2
        r.size.height = height
        return r
    }
}

/// 메모 창. 아이폰 기본 창이 아니라 같은 화면 위의 덮개다(카드가 본문에서 창으로 이어지게).
/// "본문 보기"를 누르면 창이 내려가 뒤 본문이 보이고 스크롤된다.
final class MemoOverlay: UIView {
    private let dim = UIView()
    private let sheet = UIView()
    private let header = UIView()
    private let titleLabel = UILabel()
    let doneButton = WideButton(type: .system)
    let bodyButton = WideButton(type: .system)     // "본문 보기" / "넓게 쓰기"
    let moreButton = WideButton(type: .system)     // 성경 글 "모두 보기" / "접기"
    private let quoteScroll = UIScrollView()
    let textView: UITextView = MemoTextView()
    let card = UIView()                 // 본문에서 떠올라 창의 성경 글 칸이 된다. 처음부터 끝까지 이 뷰 하나
    private let quote = UILabel()
    private var cardHeight: CGFloat = 115
    private var textTop: NSLayoutConstraint!
    private var sheetTop: NSLayoutConstraint!
    private(set) var isHalf = false
    private(set) var isExpanded = false
    var onHalf: ((Bool) -> Void)?       // 본문 보기로 가고 옴
    var onBody: (() -> Void)?           // 뒤에 본문이 없는 곳(메모 탭)의 "본문 보기"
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
        doneButton.addAction(UIAction { [weak self] _ in Trace.log("완료 단추"); self?.close() }, for: .touchUpInside)
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 0, left: 0, bottom: 8, right: 0)
        textView.accessibilityLabel = "메모"

        card.backgroundColor = Theme.panel
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowRadius = 17
        card.layer.shadowOffset = CGSize(width: 0, height: 10)
        quote.numberOfLines = 3
        card.addSubview(quoteScroll)
        quoteScroll.addSubview(quote)
        card.addSubview(moreButton)
        moreButton.titleLabel?.font = TextStyle.smallStrong.font(min(Theme.scale, 1.35))
        moreButton.tintColor = Theme.accent
        moreButton.contentHorizontalAlignment = .leading
        moreButton.addAction(UIAction { [weak self] _ in self?.toggleQuote() }, for: .touchUpInside)
        bodyButton.titleLabel?.font = TextStyle.text16.font(min(Theme.scale, 1.2))
        bodyButton.tintColor = Theme.accent
        bodyButton.addAction(UIAction { [weak self] _ in
            Trace.log("본문 보기 단추 onBody=\(self?.onBody != nil) open=\(self?.isOpen == true) half=\(self?.isHalf == true)")
            if let onBody = self?.onBody { onBody() } else { self?.setHalf(!(self?.isHalf ?? false)) }
        }, for: .touchUpInside)

        for v in [dim, sheet] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        for v in [grabber, header, textView] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; sheet.addSubview(v) }
        for v in [titleLabel, doneButton, bodyButton] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; header.addSubview(v) }
        addSubview(card)

        textTop = textView.topAnchor.constraint(equalTo: sheet.topAnchor, constant: 70 + cardHeight + 16)
        sheetTop = sheet.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor)
        NSLayoutConstraint.activate([
            dim.topAnchor.constraint(equalTo: topAnchor), dim.bottomAnchor.constraint(equalTo: bottomAnchor),
            dim.leadingAnchor.constraint(equalTo: leadingAnchor), dim.trailingAnchor.constraint(equalTo: trailingAnchor),
            sheetTop, sheet.bottomAnchor.constraint(equalTo: bottomAnchor),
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
            bodyButton.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 24),
            bodyButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            bodyButton.heightAnchor.constraint(equalToConstant: 44),
            textTop,
            textView.leadingAnchor.constraint(equalTo: sheet.leadingAnchor, constant: 21),
            textView.trailingAnchor.constraint(equalTo: sheet.trailingAnchor, constant: -21),
            // 자판이 올라와도 쓰는 칸이 가리지 않는다
            textView.bottomAnchor.constraint(equalTo: keyboardLayoutGuide.topAnchor),
        ])
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
        let outside = UITapGestureRecognizer(target: self, action: #selector(close))
        outside.cancelsTouchesInView = false
        outside.addTarget(self, action: #selector(traceOutside))
        addGestureRecognizer(outside)
    }
    required init?(coder: NSCoder) { fatalError() }

    private static func paragraph(_ lineHeight: CGFloat, _ mode: NSLineBreakMode, gap: CGFloat = 0) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = lineHeight
        p.maximumLineHeight = lineHeight
        p.paragraphSpacing = gap
        p.lineBreakMode = mode
        p.lineBreakStrategy = .hangulWordPriority
        return p
    }

    /// startY: 카드가 떠오를 자리(고른 첫 줄). nil이면 카드 없이 창과 함께 올라온다(대신할 방법).
    /// animated가 false면 그 자리에 바로 있다("이어 쓰기").
    func open(title: String, verseText: String, memo: String, startY: CGFloat?, keyboard: Bool, animated: Bool = true) {
        let z = Theme.scale
        titleLabel.text = title
        isHalf = false
        isExpanded = false
        sheetTop.constant = 0
        accessibilityViewIsModal = true
        bodyButton.setTitle("본문 보기", for: .normal)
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
            .paragraphStyle: Self.paragraph(28 * z, .byWordWrapping, gap: 12 * z),
        ]
        textView.attributedText = NSAttributedString(string: memo, attributes: writing)
        textView.typingAttributes = writing
        textView.tintColor = Theme.accent
        textView.selectedRange = NSRange(location: textView.textStorage.length, length: 0)

        let fresh = isHidden
        isOpen = true
        isHidden = false
        isUserInteractionEnabled = true
        let width = bounds.width - 40
        let textHeight = measureCard()
        layoutIfNeeded()
        let sheetTop = safeAreaInsets.top
        let down = CGAffineTransform(translationX: 0, y: bounds.height - sheetTop)
        let finalY = sheetTop + 70

        if fresh {
            UIView.performWithoutAnimation {
                card.transform = .identity
                card.frame = CGRect(x: 20, y: finalY, width: width, height: cardHeight)
                layoutCard(textHeight)
                if Theme.reduceMotion || !animated {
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
                card.alpha = 1
                layoutCard(textHeight)
            }
        }

        if !animated {
            alpha = 1
            sheet.transform = .identity
            card.transform = .identity
            dim.alpha = 0.28
            header.alpha = 1
            card.alpha = 1
        } else if Theme.reduceMotion {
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
            DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.25 : 0), execute: work)
        }
    }

    // MARK: 성경 글 칸

    /// 카드와 글 칸의 자리를 셈하고 글 전체 높이를 돌려준다. 접으면 세 줄, 펴면 쓰는 칸 세 줄을 남기는 데까지.
    @discardableResult
    private func measureCard() -> CGFloat {
        let z = Theme.scale, width = bounds.width - 40
        quote.numberOfLines = 0
        let full = quote.sizeThatFits(CGSize(width: width - 36, height: .greatestFiniteMagnitude)).height
        let folded = min(full, (29 * z * 3).rounded(.up))
        let more = full > folded + 1
        quote.numberOfLines = isExpanded ? 0 : 3
        var shown = isExpanded ? full : folded
        if isExpanded {
            let keyboardTop = keyboardLayoutGuide.layoutFrame.minY
            let room = max(folded, keyboardTop - safeAreaInsets.top - 70 - 28 - 30 - 28 * z * 3 - 24)
            shown = min(full, room)
        }
        moreButton.isHidden = !more
        moreButton.setTitle(isExpanded ? "접기" : "모두 보기", for: .normal)
        cardHeight = shown + 28 + (more ? 30 : 0)
        textTop.constant = 70 + cardHeight + 18 - (28 * z - UIFont.systemFont(ofSize: 17 * z).lineHeight) / 2
        return isExpanded ? full : folded
    }

    private func layoutCard(_ textHeight: CGFloat) {
        let width = bounds.width - 40, shown = cardHeight - 28 - (moreButton.isHidden ? 0 : 30)
        quoteScroll.frame = CGRect(x: 18, y: 14, width: width - 36, height: shown)
        quoteScroll.contentSize = CGSize(width: width - 36, height: textHeight)
        quoteScroll.contentOffset = .zero
        quote.frame = CGRect(x: 0, y: 0, width: width - 36, height: textHeight)
        moreButton.frame = CGRect(x: 18, y: 14 + shown, width: 120, height: 30)
    }

    func toggleQuote() {
        isExpanded.toggle()
        Motion.brisk.run {
            let textHeight = self.measureCard()
            let top = self.sheetTop.constant + self.safeAreaInsets.top + 70
            self.card.frame = CGRect(x: 20, y: top, width: self.bounds.width - 40, height: self.cardHeight)
            self.layoutCard(textHeight)
            self.layoutIfNeeded()
        }
    }

    // MARK: 본문 보기

    /// 창을 y300까지 내린다. 자판이 커서 쓰는 칸이 세 줄보다 좁으면 그만큼 더 올린다.
    func setHalf(_ on: Bool) {
        guard isOpen, on != isHalf else { return }
        isHalf = on
        let z = Theme.scale, safe = safeAreaInsets.top
        bodyButton.setTitle(on ? "넓게 쓰기" : "본문 보기", for: .normal)
        accessibilityViewIsModal = !on
        // 본문 위에 뜬 창의 위쪽 그림자(시안 memo_half: -2, 30, .16)
        sheet.layer.shadowColor = Theme.shadow.resolvedColor(with: traitCollection).cgColor
        sheet.layer.shadowOffset = CGSize(width: 0, height: -2)
        sheet.layer.shadowRadius = 15
        sheet.layer.shadowOpacity = on ? (traitCollection.userInterfaceStyle == .dark ? 0.42 : 0.16) : 0
        onHalf?(on)
        if on {
            let y = min(300, keyboardLayoutGuide.layoutFrame.minY - 78 - 28 * z * 3)
            sheetTop.constant = max(0, y - safe)
            textTop.constant = 78 - (28 * z - UIFont.systemFont(ofSize: 17 * z).lineHeight) / 2
        } else {
            sheetTop.constant = 0
        }
        let textHeight = on ? 0 : measureCard()
        Motion.calm.run {
            self.dim.alpha = on ? 0 : 0.28
            self.card.alpha = on ? 0 : 1
            if !on {
                self.card.frame = CGRect(x: 20, y: safe + 70, width: self.bounds.width - 40, height: self.cardHeight)
                self.layoutCard(textHeight)
            }
            self.layoutIfNeeded()
        }
    }

    /// 본문 보기에서는 창 위의 손짓이 뒤 본문으로 간다
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        isHalf ? point.y >= sheet.frame.minY : super.point(inside: point, with: event)
    }

    /// 다른 창이 이어받아 바로 치운다(저장도 지우기도 하지 않는다)
    func dismissNow() {
        Trace.log("dismissNow open=\(isOpen) half=\(isHalf) body=\(onBody != nil)")
        keyboardWork?.cancel()
        isOpen = false
        isHidden = true
        textView.resignFirstResponder()
    }

    // MARK: 닫는 다른 길. 모두 "완료"와 같이 close()로 저장한다

    /// 끌기는 창의 머리 부분(글 칸 위)에서 아래로, 누르기는 어두운 바깥만(본문 보기의 바깥은 본문)
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture.view === self else {
            let answer = super.gestureRecognizerShouldBegin(gesture)
            let on = gesture.view.map { String(describing: type(of: $0)) } ?? "-"
            Trace.log("손짓 남의것 \(type(of: gesture)) view=\(on) 답=\(answer)")
            return answer
        }
        let at = gesture.location(in: self)
        Trace.log("손짓 \(type(of: gesture)) y=\(Int(at.y)) sheetMinY=\(Int(sheet.frame.minY)) open=\(isOpen) half=\(isHalf)")
        guard let pan = gesture as? UIPanGestureRecognizer else {
            let answer = isOpen && !isHalf && at.y < sheet.frame.minY
            Trace.log("  누르기 답=\(answer)")
            return answer
        }
        let v = pan.velocity(in: self)
        guard isOpen, v.y > abs(v.x), at.y >= sheet.frame.minY, at.y < textView.convert(textView.bounds, to: self).minY else { return false }
        // 펼친 성경 글이 맨 위가 아니면 글부터 올린다
        return !(quoteScroll.contentOffset.y > 0 && quoteScroll.bounds.contains(pan.location(in: quoteScroll)))
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        let y = max(0, pan.translation(in: self).y), height = sheet.bounds.height
        switch pan.state {
        case .changed:
            sheet.transform = CGAffineTransform(translationX: 0, y: y)
            card.transform = sheet.transform
            if !isHalf { dim.alpha = 0.28 * (1 - y / height) }
        case .ended, .cancelled:
            // 놓는 기준은 SheetView와 같다
            if pan.state == .ended && (y > height * 0.3 || pan.velocity(in: self).y > 800) { Trace.log("끌어 닫기"); close() }
            if isOpen {          // 덜 끌었거나 저장에 실패하면 제자리로
                Motion.sheet.run {
                    self.sheet.transform = .identity
                    self.card.transform = .identity
                    if !self.isHalf { self.dim.alpha = 0.28 }
                }
            }
        default: break
        }
    }

    @objc private func traceOutside() { Trace.log("바깥 누르기 동작") }

    override func accessibilityPerformEscape() -> Bool {
        guard isOpen else { return false }
        Trace.log("나가기 동작")
        close()
        return true
    }

    @objc func close() {
        Trace.log("close open=\(isOpen) half=\(isHalf) body=\(onBody != nil)")
        Trace.log("  부른 곳 " + Trace.callers)
        guard isOpen, onClose?() != false else { return }      // 저장에 실패하면 글을 남긴 채 열어 둔다
        isOpen = false
        isUserInteractionEnabled = false        // 닫히는 중에도 본문이 눌리게
        keyboardWork?.cancel()          // 닫은 뒤에 자판이 뒤늦게 뜨지 않게
        textView.resignFirstResponder()
        if isHalf {
            isHalf = false
            onHalf?(false)
        }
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
