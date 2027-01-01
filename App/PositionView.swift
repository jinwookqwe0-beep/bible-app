import UIKit

/// 읽은 곳을 고르는 화면(시안 first): 처음 켰을 때와 설정의 "읽은 곳 고치기". 통독 화면을 통째로 덮는다.
/// 고르는 동안에는 저장하지 않고, 아래 단추에서 부모가 한 번 저장한다.
final class PositionView: UIView {
    var onDone: ((ChapterRef?) -> Void)?    // 이 장까지 읽음으로 저장(nil이면 모두 안 읽음)
    var onClose: (() -> Void)?              // 바꾸지 않고 닫기(고치기)
    var onRestore: (() -> Void)?            // 백업에서 되살리기(처음 켰을 때)
    let restore = PressButton(type: .system)

    private(set) var pick: PositionPick
    private let model: AppModel
    private let title = UILabel(), guide = UILabel()
    private let fade = CAGradientLayer()
    let button = LongButton(" ")
    let close = RoundButton(.close, label: "닫기", iconSize: 15)
    private(set) lazy var books = makeBooks()

    init(model: AppModel, fix: Bool) {
        self.model = model
        pick = PositionPick(fix: fix, opening: fix ? model.store?.records.position.last : nil)
        super.init(frame: .zero)
        backgroundColor = Theme.bg
        accessibilityViewIsModal = true
        let z = Theme.scale
        title.setLines("어디까지 읽으셨어요?", .big, color: Theme.ink, zoom: z)
        title.accessibilityTraits = .header
        guide.setLines("마지막으로 읽은 장을 누르세요.\n" + (fix ? "그 장까지 읽은 것으로, 뒤는 안 읽은 것으로 바꿔요." : "처음이면 그대로 시작하면 돼요."),
                       .text, color: Theme.sub, zoom: z)
        addSubview(books)
        layer.addSublayer(fade)
        [title, guide, button].forEach(addSubview)
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.pick.saves { self.onDone?(self.pick.through) } else { self.onClose?() }
        }, for: .touchUpInside)
        if fix {
            close.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
            addSubview(close)
        } else {
            restore.setTitle("백업에서 되살리기", for: .normal)
            restore.titleLabel?.font = TextStyle.strong16.font(z)
            restore.setTitleColor(Theme.accent, for: .normal)
            restore.addAction(UIAction { [weak self] _ in self?.onRestore?() }, for: .touchUpInside)
            addSubview(restore)
        }
        showButton()
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .modelChanged, object: model)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: PositionView, _: UITraitCollection) in
            self.setNeedsLayout()
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func makeBooks() -> BookList {
        let opening = pick.opening
        let list = BookList(start: (opening?.book ?? 1, opening?.chapter),
                            isRead: { [weak self, model] c in
                                self?.pick.shows(c, real: { model.store?.isRead($0) ?? false }) ?? false
                            },
                            here: { [weak self] in self?.pick.through }, menu: nil)     // 길게 누르기는 바로 저장돼서 끈다
        list.dress = { [weak self] tile, c in
            tile.plainWhenRead = true
            tile.spoken = { [weak self, weak tile] in
                Canon.title(c) + (self?.pick.chosen == c ? ", 고름" : tile?.isRead == true ? ", 읽음" : "")
            }
        }
        list.onChoose = { [weak self] in self?.tap($0) }
        return list
    }

    func tap(_ c: ChapterRef) {
        pick.tap(c)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        books.mark(pick.through)
        books.fill()
        showButton()
        UIAccessibility.post(notification: .announcement, argument: button.configuration?.title ?? "")
    }

    private func showButton() {
        button.configuration?.title = Position.startButton(through: pick.through, fix: pick.fix)
    }

    @objc private func changed() {
        books.reload()
        showButton()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height, z = Theme.scale
        let top = (window ?? self).safeAreaInsets.top + 16      // 올라오는 중(transform)에도 같은 값
        let room = w - 40 - (pick.fix ? 44 : 0)     // 닫기 단추 자리
        title.frame = CGRect(x: 20, y: top - 3 * z, width: room,
                             height: title.sizeThatFits(CGSize(width: room, height: h)).height)
        guide.frame = CGRect(x: 20, y: title.frame.maxY + 8.5 * z, width: w - 40,
                             height: guide.sizeThatFits(CGSize(width: w - 40, height: h)).height)
        let body = guide.frame.maxY + 10.5 * z + 8
        let by = h - (z > 1 ? 184 : 170)
        books.frame = CGRect(x: 0, y: body, width: w, height: max(0, h - body))
        books.inset = h - (by - 44)
        books.arrange()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let bg = Theme.bg.resolvedColor(with: traitCollection)
        fade.frame = CGRect(x: 0, y: by - 44, width: w, height: h - by + 44)
        fade.colors = [bg.withAlphaComponent(0).cgColor, bg.cgColor, bg.cgColor]
        fade.locations = [0, NSNumber(value: 38 / Double(max(38, h - by + 44))), 1]
        CATransaction.commit()
        button.frame = CGRect(x: 20, y: by, width: w - 40, height: 54)
        close.center = CGPoint(x: w - 38, y: top + 14)
        restore.bounds.size = CGSize(width: restore.intrinsicContentSize.width + 40, height: 48)
        restore.center = CGPoint(x: w / 2, y: by + 84)
    }

    override func accessibilityPerformEscape() -> Bool {
        guard pick.fix else { return false }
        onClose?()
        return true
    }
}
