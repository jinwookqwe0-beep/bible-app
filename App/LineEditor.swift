import UIKit

/// 한 줄 쓰는 칸(시안 one_line): 자판 위에 한 칸만. 본문과 칠은 그대로 보인다.
final class LineEditor: UIView, UITextFieldDelegate {
    static let height: CGFloat = 64
    let field = UITextField()
    let doneButton = UIButton(type: .system)
    private let panel = UIView(), pill = UIView(), under = UIView()
    private(set) var isOpen = false
    /// 끝낼 때 글을 넘긴다. false면(저장 실패) 닫지 않는다.
    var onEnd: ((String) -> Bool)?
    var onClosed: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        under.backgroundColor = Theme.bg        // 칸 아래부터 자판까지 막는다
        ShadowView.lift(panel, radius: 24, color: Theme.float, dy: 8, blur: 28, strength: 0.18, near: 0.08)
        pill.backgroundColor = Theme.button      // 시안: 밝게 panel, 어둡게 pale
        pill.layer.cornerRadius = 22
        field.textColor = Theme.ink
        field.tintColor = Theme.accent
        field.returnKeyType = .done
        field.delegate = self
        field.accessibilityLabel = "한 줄"
        doneButton.setTitle("완료", for: .normal)
        doneButton.tintColor = Theme.accent
        doneButton.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
        for v in [under, panel, pill, field, doneButton] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false }
        addSubview(under)
        addSubview(panel)
        panel.addSubview(pill)
        panel.addSubview(field)
        panel.addSubview(doneButton)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            panel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            panel.bottomAnchor.constraint(equalTo: keyboardLayoutGuide.topAnchor, constant: -12),
            panel.heightAnchor.constraint(equalToConstant: Self.height),
            under.topAnchor.constraint(equalTo: panel.centerYAnchor),
            under.bottomAnchor.constraint(equalTo: bottomAnchor),
            under.leadingAnchor.constraint(equalTo: leadingAnchor),
            under.trailingAnchor.constraint(equalTo: trailingAnchor),
            // 알약 x20 폭 W-106 높이 44, 글자 x38
            pill.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 10),
            pill.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -76),
            pill.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: 44),
            field.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 18),
            field.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -12),
            field.topAnchor.constraint(equalTo: pill.topAnchor),
            field.bottomAnchor.constraint(equalTo: pill.bottomAnchor),
            doneButton.centerXAnchor.constraint(equalTo: panel.trailingAnchor, constant: -36),
            doneButton.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
            doneButton.widthAnchor.constraint(equalToConstant: 56),
            doneButton.heightAnchor.constraint(equalToConstant: 44),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func open(_ text: String) {
        let zoom = min(Theme.scale, 1.35)
        field.font = TextStyle.text16.font(zoom)
        doneButton.titleLabel?.font = TextStyle.button.font(min(Theme.scale, 1.2))
        field.text = text
        isOpen = true
        isHidden = false
        alpha = 0
        layoutIfNeeded()
        field.becomeFirstResponder()
        Motion.brisk.run(fromCurrent: false) { self.alpha = 1 }
    }

    /// 저장하고 닫는다. 저장에 실패하면 쓴 글을 남긴 채 그대로.
    @discardableResult
    func finish() -> Bool {
        guard isOpen else { return true }
        if onEnd?(field.text ?? "") == false { return false }
        isOpen = false
        onClosed?()
        field.resignFirstResponder()
        Motion.brisk.run({ self.alpha = 0 }, done: { _ in if !self.isOpen { self.isHidden = true } })
        return true
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        finish()
        return false
    }

    /// 칸과 그 아래만 받는다. 위의 본문 누르기는 뒤로.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { isOpen && point.y >= panel.frame.minY }
}
