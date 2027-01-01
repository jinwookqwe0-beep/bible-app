import UIKit

/// 모든 창에 쓰는 창 하나(시안 sheet). 아이폰 기본 시트를 쓰지 않는다.
/// 손가락으로 끌어 내려 닫기, 바깥 누르기, VoiceOver의 나가기. 창 안에서 다음 화면으로 넘어갈 수 있다.
final class SheetView: UIView, UIGestureRecognizerDelegate {
    private let dim = UIControl()
    private let panel = UIView()
    private let grabber = UIView()
    private var pages: [UIView] = []
    private var heights: [CGFloat?] = []        // 화면마다의 창 높이(없으면 topGap부터 끝까지)
    private let topGap: CGFloat?
    private let dimAmount: CGFloat
    private(set) var isOpen = false
    var onClose: (() -> Void)?
    var current: UIView? { pages.last }         // 지금 보이는 화면

    /// top: 창이 시작하는 화면 y(없으면 안전 영역 위). height를 주면 아래에서 그만큼만.
    @discardableResult
    static func present(_ content: UIView, in host: UIView, top: CGFloat? = nil, height: CGFloat? = nil,
                        dim: CGFloat = 0.28) -> SheetView {
        let sheet = SheetView(top: top, dim: dim)
        sheet.frame = host.bounds
        sheet.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(sheet)
        sheet.add(content, height: height)
        sheet.layoutIfNeeded()
        sheet.open()
        return sheet
    }

    private init(top: CGFloat?, dim amount: CGFloat) {
        topGap = top; dimAmount = amount
        super.init(frame: .zero)
        accessibilityViewIsModal = true
        dim.backgroundColor = .black
        dim.alpha = 0
        dim.isAccessibilityElement = false
        dim.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
        panel.backgroundColor = Theme.bg
        panel.layer.cornerRadius = 30
        panel.layer.cornerCurve = .continuous
        panel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        panel.clipsToBounds = true
        panel.accessibilityIdentifier = "sheet"
        grabber.backgroundColor = Theme.bar
        grabber.layer.cornerRadius = 2.5
        addSubview(dim)
        addSubview(panel)
        panel.addSubview(grabber)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        pan.delegate = self
        panel.addGestureRecognizer(pan)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func height(_ wanted: CGFloat?) -> CGFloat {
        wanted.map { min($0, bounds.height - safeAreaInsets.top) } ?? bounds.height - (topGap ?? safeAreaInsets.top)
    }
    private var panelHeight: CGFloat { height(heights.last ?? nil) }

    override func layoutSubviews() {
        super.layoutSubviews()
        dim.frame = bounds
        // frame 대신 크기와 가운데: 밀거나 끄는 중(transform)에도 그대로 놓인다
        panel.bounds.size = CGSize(width: bounds.width, height: panelHeight)
        panel.center = CGPoint(x: bounds.width / 2, y: bounds.height - panelHeight / 2)
        grabber.frame = CGRect(x: bounds.width / 2 - 18, y: 8, width: 36, height: 5)
        for (page, wanted) in zip(pages, heights) { place(page, height(wanted)) }
    }

    private func place(_ page: UIView, _ height: CGFloat) {
        page.bounds.size = CGSize(width: bounds.width, height: height)
        page.center = CGPoint(x: bounds.width / 2, y: height / 2)
    }

    private func add(_ page: UIView, height wanted: CGFloat?) {
        panel.insertSubview(page, belowSubview: grabber)
        pages.append(page)
        heights.append(wanted)
        setNeedsLayout()
    }

    private func open() {
        isOpen = true
        if Theme.reduceMotion { alpha = 0 } else { panel.transform = CGAffineTransform(translationX: 0, y: panelHeight) }
        Motion.sheet.run { self.alpha = 1; self.panel.transform = .identity; self.dim.alpha = self.dimAmount }
        UIAccessibility.post(notification: .screenChanged, argument: panel)
    }

    /// 위를 다 덮은 화면 뒤에서 움직임 없이 치운다
    func remove() {
        isOpen = false
        removeFromSuperview()
        onClose?()
    }

    func close(velocity: CGFloat = 0, motion: Motion = .sheet) {
        guard isOpen else { return }
        isOpen = false
        isUserInteractionEnabled = false
        motion.run(velocity: velocity, {
            if Theme.reduceMotion { self.alpha = 0 } else {
                self.panel.transform = CGAffineTransform(translationX: 0, y: self.panelHeight)
                self.dim.alpha = 0
            }
        }, done: { _ in
            self.removeFromSuperview()
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        })
        onClose?()
    }

    /// 창 안에서 다음 화면으로(설정 → 백업). height를 안 주면 지금 높이 그대로.
    func push(_ page: UIView, height wanted: CGFloat? = nil) {
        guard let current = pages.last else { return add(page, height: wanted) }
        let next = wanted ?? heights.last ?? nil
        page.backgroundColor = Theme.bg
        // 새 화면은 제 크기로 먼저 놓는다(속이 왼쪽 위에서 날아오지 않게)
        place(page, height(next))
        panel.insertSubview(page, belowSubview: grabber)
        pages.append(page)
        heights.append(next)
        page.layoutIfNeeded()
        if Theme.reduceMotion { page.isHidden = true } else { page.transform = CGAffineTransform(translationX: bounds.width, y: 0) }
        change({
            page.isHidden = false
            page.transform = .identity
            if !Theme.reduceMotion { current.transform = CGAffineTransform(translationX: -self.bounds.width / 3, y: 0) }
        }, done: {
            if self.pages.last === page { current.isHidden = true }
        })
        UIAccessibility.post(notification: .screenChanged, argument: page)
    }

    func pop() {
        guard pages.count > 1, let page = pages.popLast(), let back = pages.last else { return }
        heights.removeLast()
        back.isHidden = false
        change({
            if Theme.reduceMotion { page.isHidden = true } else { page.transform = CGAffineTransform(translationX: self.bounds.width, y: 0) }
            back.transform = .identity
        }, done: { page.removeFromSuperview() })
        UIAccessibility.post(notification: .screenChanged, argument: back)
    }

    /// 지금 화면의 내용이 바뀌어 창 높이가 달라질 때
    func resize(_ height: CGFloat) {
        guard let last = heights.indices.last, heights[last] != height else { return }
        heights[last] = height
        change({})
    }

    /// 창 높이는 "차분"으로 따라간다. 동작 줄이기면 미끄러지지 않고 옅게 바뀐다.
    private func change(_ changes: @escaping () -> Void, done: (() -> Void)? = nil) {
        let all = {
            changes()
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
        if Theme.reduceMotion {
            UIView.transition(with: self, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction],
                              animations: all) { _ in done?() }
        } else {
            Motion.calm.run(all) { _ in done?() }
        }
    }

    override func accessibilityPerformEscape() -> Bool {
        if pages.count > 1 { pop() } else { close() }
        return true
    }

    // 아래로 끄는 움직임만 받는다. 안에 스크롤이 있으면 맨 위일 때만.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return true }
        let v = pan.velocity(in: self)
        guard v.y > abs(v.x) else { return false }
        var view = panel.hitTest(pan.location(in: panel), with: nil)
        while let inner = view, inner !== panel {
            // 자판을 내리는 목록은 끌면 자판부터
            if let scroll = inner as? UIScrollView,
               scroll.contentOffset.y > -scroll.adjustedContentInset.top || scroll.keyboardDismissMode != .none { return false }
            view = inner.superview
        }
        return true
    }

    // 안의 스크롤은 창 끌기가 아니라고 정해진 뒤에 움직인다
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gesture.view === panel && other.view is UIScrollView
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        let y = max(0, pan.translation(in: self).y)
        switch pan.state {
        case .changed:
            panel.transform = CGAffineTransform(translationX: 0, y: y)
            dim.alpha = dimAmount * (1 - y / panelHeight)
        case .ended, .cancelled:
            let v = pan.velocity(in: self).y
            if pan.state == .ended && (y > panelHeight * 0.3 || v > 800) {
                close(velocity: max(0, v / max(1, panelHeight - y)))
            } else {
                Motion.sheet.run { self.panel.transform = .identity; self.dim.alpha = self.dimAmount }
            }
        default: break
        }
    }
}
