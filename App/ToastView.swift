import UIKit

/// 지우거나 바꾼 바로 뒤 막대 위에 뜨는 띠(시안 화면2.py toast). 6초 뒤 사라지고,
/// VoiceOver가 켜져 있으면 닫을 때까지 남는다. undo가 실패(false)하면 띠가 남아 다시 누를 수 있다.
final class ToastView: UIView {
    private let label: UILabel
    private var undoButton: UIButton?
    private var work: DispatchWorkItem?

    /// undo가 없으면 되돌리기 없는 모양. stays면 닫을 때까지 남긴다(부품 사진).
    @discardableResult
    static func show(_ text: String, in host: UIView, stays: Bool = false, undo: (() -> Bool)? = nil) -> ToastView {
        host.subviews.compactMap { $0 as? ToastView }.forEach { $0.removeFromSuperview() }
        let toast = ToastView(text, undo: undo)
        let labelWidth = toast.label.intrinsicContentSize.width
        let undoWidth = toast.undoButton?.intrinsicContentSize.width ?? 0
        let width = min(host.bounds.width - 24, labelWidth + (undo == nil ? 48 : undoWidth + 82))
        // 시안: 874 화면에서 위 722, 높이 50
        toast.frame = CGRect(x: (host.bounds.width - width) / 2, y: host.bounds.height - 152, width: width, height: 50)
        toast.autoresizingMask = [.flexibleTopMargin]
        host.addSubview(toast)
        toast.layoutIfNeeded()
        toast.alpha = 0
        if !Theme.reduceMotion { toast.transform = CGAffineTransform(translationX: 0, y: 12) }
        Motion.brisk.run { toast.alpha = 1; toast.transform = .identity }
        UIAccessibility.post(notification: .announcement, argument: text)
        if !stays { toast.countDown() }
        return toast
    }

    static var seconds: Double = 6      // 시연이 사진에 띠를 남길 때만 늘린다

    /// 6초 뒤에 사라진다. 다시 부르면 처음부터 센다.
    private func countDown() {
        work?.cancel()
        if UIAccessibility.isVoiceOverRunning { return }
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        self.work = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.seconds, execute: work)
    }

    private init(_ text: String, undo: (() -> Bool)?) {
        label = TextStyle.strong16.label(text, color: Theme.ink, zoom: Theme.scale)
        super.init(frame: .zero)
        ShadowView.lift(self, radius: 25, color: Theme.float, dy: 8, blur: 28, strength: 0.2, near: 0.1)
        addSubview(label)
        if let undo {
            let b = UIButton(type: .system)
            b.setTitle("되돌리기", for: .normal)
            b.titleLabel?.font = TextStyle.strong.font(Theme.scale)
            b.tintColor = Theme.accent
            b.addAction(UIAction { [weak self] _ in if undo() { self?.dismiss() } else { self?.countDown() } }, for: .touchUpInside)
            addSubview(b)
            undoButton = b
        }
        label.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "닫기") { [weak self] _ in self?.dismiss(); return true }]
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 남은 시간과 되돌리기는 그대로, 다른 화면으로 옮긴다
    func move(to host: UIView) {
        host.subviews.compactMap { $0 as? ToastView }.forEach { $0.removeFromSuperview() }
        frame = CGRect(x: (host.bounds.width - bounds.width) / 2, y: host.bounds.height - 152, width: bounds.width, height: bounds.height)
        host.addSubview(self)
    }

    func dismiss() {
        work?.cancel()
        Motion.brisk.run({ self.alpha = 0 }, done: { _ in self.removeFromSuperview() })
    }

    override func accessibilityPerformEscape() -> Bool { dismiss(); return true }

    override func layoutSubviews() {
        super.layoutSubviews()
        let undoWidth = undoButton?.intrinsicContentSize.width ?? 0
        label.frame = CGRect(x: 24, y: 0, width: bounds.width - 48 - (undoButton == nil ? 0 : undoWidth + 34), height: bounds.height)
        undoButton?.frame = CGRect(x: bounds.width - 24 - undoWidth, y: 0, width: undoWidth, height: bounds.height)
    }
}
