import UIKit

/// 설정 창 안의 화면 하나(시안 화면2.py top): 머리는 붙어 있고 아래는 길면 스크롤한다. 좌표는 창 맨 위부터.
class SheetPage: UIView {
    var onBack: (() -> Void)?
    var onClose: (() -> Void)?
    var onResize: (() -> Void)?             // 내용이 바뀌어 높이가 달라졌을 수 있다
    let zoom = Theme.scale
    private let scroll = DragScroll()
    private let heading = UILabel()
    private let back: RoundButton
    private let close = RoundButton(.close, label: "닫기", iconSize: 15)
    private let isFirst: Bool, headless: Bool

    /// first: 설정의 첫 화면(돌아가는 단추 없이 큰 제목). backName: 돌아가는 단추를 읽는 말. title이 없으면 머리도 없다(되살리기).
    init(title: String?, first: Bool = false, backName: String = "설정으로") {
        isFirst = first
        headless = title == nil
        back = RoundButton(.left, label: backName, iconSize: 16)
        super.init(frame: .zero)
        backgroundColor = Theme.bg
        heading.font = (first ? TextStyle.big : TextStyle.title).font(zoom)
        heading.textColor = Theme.ink
        heading.text = title
        heading.adjustsFontSizeToFitWidth = true
        heading.textAlignment = first ? .natural : .center
        heading.accessibilityTraits = .header
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        if !headless {
            addSubview(heading)
            if !first {
                back.addAction(UIAction { [weak self] _ in self?.onBack?() }, for: .touchUpInside)
                addSubview(back)
            }
            close.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
            addSubview(close)
        }
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 머리 아래, 스크롤이 시작하는 y
    private var top: CGFloat { headless ? 20 : 45 + 17 * zoom }

    func add(_ view: UIView) { scroll.addSubview(view) }

    /// 창 좌표로 놓는다
    func put(_ view: UIView, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
        view.frame = CGRect(x: x, y: y - top, width: width, height: height)
    }

    /// 여러 줄 글을 첫 줄의 가운데 y에 놓고, 다음 줄의 가운데 y를 돌려준다
    func lines(_ label: UILabel, _ style: TextStyle, _ y: CGFloat, _ width: CGFloat) -> CGFloat {
        let line = style.line * zoom
        let height = label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        put(label, 20, y - line / 2, width, height)
        return y + height
    }

    /// 내용을 놓고 끝 y(창 좌표)를 돌려준다
    func layoutBody(_ width: CGFloat) -> CGFloat { top }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        heading.frame = isFirst ? CGRect(x: 20, y: 44 - 17 * zoom, width: w - 80, height: 34 * zoom)
                                : CGRect(x: 64, y: 44 - 12 * zoom, width: w - 128, height: 24 * zoom)
        back.center = CGPoint(x: 38, y: 44)
        close.center = CGPoint(x: w - 38, y: 44)
        scroll.frame = CGRect(x: 0, y: top, width: w, height: max(0, bounds.height - top))
        scroll.contentSize = CGSize(width: w, height: layoutBody(w) - top + safeAreaInsets.bottom)
    }
}

/// 설정의 한 줄(시안 row): 이름, 값, 꺾쇠
final class SettingRow: UIControl {
    private let name = UILabel(), value = UILabel()
    private let chevron = UIImageView(), alert = UIImageView(), line = UIView()
    private let zoom = Theme.scale
    static var height: CGFloat { 56 * max(1, 0.9 * Theme.scale) }

    init(_ title: String, line drawn: Bool = true) {
        super.init(frame: .zero)
        name.font = TextStyle.text17.font(zoom)
        name.textColor = Theme.ink
        value.textAlignment = .right
        value.adjustsFontSizeToFitWidth = true
        chevron.image = Icon.right.image(size: 13, color: .black, width: 2.8).withRenderingMode(.alwaysTemplate)
        chevron.tintColor = Theme.sub
        alert.image = Icon.alert.image(size: 17, color: .black).withRenderingMode(.alwaysTemplate)
        alert.tintColor = Theme.markInk
        line.backgroundColor = Theme.line
        line.isHidden = !drawn
        for view in [name, value, chevron, alert, line] as [UIView] {
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        set(title: title)
        set("")
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(title: String) {
        name.text = title
        accessibilityLabel = title
        setNeedsLayout()
    }

    func set(_ text: String, warn: Bool = false) {
        value.font = (warn ? TextStyle.strong : TextStyle.text).font(zoom)
        value.textColor = warn ? Theme.markInk : Theme.sub
        value.text = text
        alert.isHidden = !warn
        accessibilityValue = text.isEmpty ? nil : text
        accessibilityHint = warn ? "백업한 지 2주가 지났어요" : nil
        setNeedsLayout()
    }

    var valueText: String { value.text ?? "" }      // 시연

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }

    override func layoutSubviews() {
        super.layoutSubviews()
        let y = bounds.midY, r = bounds.width - 20
        name.sizeToFit()
        name.center = CGPoint(x: 20 + name.bounds.width / 2, y: y)
        chevron.sizeToFit()
        chevron.center = CGPoint(x: r - 7, y: y)
        value.sizeToFit()
        let width = min(value.bounds.width, max(0, r - 22 - name.frame.maxX - 8))
        value.frame = CGRect(x: r - 22 - width, y: y - value.bounds.height / 2, width: width, height: value.bounds.height)
        alert.bounds.size = CGSize(width: 17, height: 17)
        alert.center = CGPoint(x: value.frame.minX - 13, y: y)
        line.frame = CGRect(x: 20, y: bounds.height - 1, width: bounds.width - 40, height: 1)
    }
}

/// 설정(시안 app): 하루 분량, 줄 넷, 저작권 줄
final class SettingsPanel: SheetPage {
    var onFail: ((String) -> Void)?
    let minus = RoundButton(.minus, label: "하루에 읽을 분량 줄이기", radius: 22)
    let plus = RoundButton(.plus, label: "하루에 읽을 분량 늘리기", radius: 22)
    let position = SettingRow("읽은 곳 고치기"), backup = SettingRow("백업")
    let text = SettingRow("글자와 화면"), info = SettingRow("본문과 글꼴 정보", line: false)
    private let model: AppModel
    let span = UILabel()                // 시연
    private let caption = UILabel(), amount = UILabel(), credit = UILabel(), divider = UIView()

    /// 874 화면의 318부터
    static var height: CGFloat {
        let z = Theme.scale
        return 318 + 238 * max(1, 0.9 * z) + 90 * (z - 1)
    }

    init(model: AppModel) {
        self.model = model
        super.init(title: "설정", first: true)
        caption.font = TextStyle.smallStrong.font(zoom)
        caption.textColor = Theme.sub
        caption.text = "하루에 읽을 분량"
        amount.font = TextStyle.now.font(zoom)
        amount.textColor = Theme.ink
        divider.backgroundColor = Theme.line
        [caption, amount, span, minus, plus, divider, position, backup, text, info, credit].forEach(add)
        minus.addAction(UIAction { [weak self] _ in self?.step(-1) }, for: .touchUpInside)
        plus.addAction(UIAction { [weak self] _ in self?.step(1) }, for: .touchUpInside)
        dim()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: SettingsPanel, _: UITraitCollection) in self.dim() }
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .modelChanged, object: model)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 1장의 −, 10장의 +는 흐린 모양
    private func dim() {
        for (button, icon) in [(minus, Icon.minus), (plus, Icon.plus)] {
            button.setImage(icon.image(size: 18, color: Theme.quiet.resolvedColor(with: traitCollection)), for: .disabled)
        }
    }

    private func step(_ by: Int) {
        do { try model.write { try $0.setPerDay($0.perDay + by) } }
        catch { onFail?("저장하지 못했어요") }
    }

    @objc private func changed() { refresh() }

    func refresh() {
        let store = model.store
        let perDay = store?.perDay ?? 1
        let closed = store == nil                // 기록을 못 열었으면 값이 있는 척하지 않는다
        amount.text = closed ? "" : "\(perDay)장"
        minus.isEnabled = !closed && perDay > Records.perDayRange.lowerBound
        plus.isEnabled = !closed && perDay < Records.perDayRange.upperBound
        for button in [minus, plus] {
            button.backgroundColor = button.isEnabled ? Theme.pale : Theme.panel
            button.accessibilityValue = closed ? nil : "\(perDay)장"
        }
        span.setLines(closed ? "" : Position.span(left: Canon.chapters.count - (store?.readCount ?? 0), perDay: perDay),
                      .text, color: Theme.sub, zoom: zoom)
        position.set(store?.records.position.text ?? "기록을 열지 못했어요")
        let last = store?.lastExport?.at
        let due = store.map { BackupTime.due(lastExport: last, started: model.startedAt, now: $0.now) } ?? false
        if let store, let last {
            let now = Date(timeIntervalSince1970: Double(store.now) / 1000)
            backup.set(BackupTime.text(last, now: now, calendar: store.calendar), warn: due)
        } else {
            backup.set(closed ? "기록을 열지 못했어요" : "아직 없음", warn: due)
        }
        switch model.appearance {
        case .light: text.set("밝게")
        case .dark: text.set("어둡게")
        case .system: text.set("아이폰대로")
        }
        credit.setLines(model.scripture?.credit ?? "", .credit, color: Theme.sub, zoom: zoom)
        setNeedsLayout()
    }

    override func layoutBody(_ w: CGFloat) -> CGFloat {
        var y = 92 + 10 * (zoom - 1)
        put(caption, 20, y - 9 * zoom, w - 40, 18 * zoom)
        y += 34 * zoom
        put(amount, 20, y - 18 * zoom, w - 150, 36 * zoom)
        put(minus, w - 98 - 22, y - 22, 44, 44)
        put(plus, w - 42 - 22, y - 22, 44, 44)
        y = lines(span, .text, y + 32 * zoom, w - 40) + 8
        put(divider, 20, y, w - 40, 1)
        for row in [position, backup, text, info] {
            put(row, 0, y, w, SettingRow.height)
            y += SettingRow.height
        }
        return lines(credit, .credit, y + 16, w - 40)
    }
}

/// 본문과 글꼴 정보(시안 info)
final class InfoPage: SheetPage {
    var onFile: (() -> Void)?
    var onLicense: (() -> Void)?
    let file = SettingRow("본문 파일 바꾸기"), license = SettingRow("SIL 오픈 폰트 라이선스 1.1", line: false)
    private let model: AppModel
    private let bodyCaption = UILabel(), name = UILabel(), owner = UILabel()
    private let fontCaption = UILabel(), fontName = UILabel(), fontOwner = UILabel(), divider = UIView()

    init(model: AppModel) {
        self.model = model
        super.init(title: "본문과 글꼴 정보")
        for (label, style, color, text) in [(bodyCaption, TextStyle.smallStrong, Theme.sub, "성경 본문"),
                                            (fontCaption, .smallStrong, Theme.sub, "글꼴"), (fontName, .title, Theme.ink, "마루 부리")] {
            label.font = style.font(zoom)
            label.textColor = color
            label.text = text
        }
        license.set("전문 보기")
        divider.backgroundColor = Theme.line
        [bodyCaption, name, owner, file, fontCaption, fontName, fontOwner, divider, license].forEach(add)
        file.addAction(UIAction { [weak self] _ in self?.onFile?() }, for: .touchUpInside)
        license.addAction(UIAction { [weak self] _ in self?.onLicense?() }, for: .touchUpInside)
        fontOwner.setLines("© NAVER Corp. © NAVER Cultural Foundation Corp.", .text, color: Theme.sub, zoom: zoom)
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .modelChanged, object: model)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func changed() {
        refresh()
        onResize?()
    }

    /// 저작권 줄은 본문 파일의 것. "©"부터는 작은 줄.
    private func refresh() {
        let credit = model.scripture?.credit
        var big = credit ?? "아직 본문이 없어요", small = ""
        if let credit, let mark = credit.firstIndex(of: "©") {
            big = credit[..<mark].trimmingCharacters(in: .whitespaces)
            small = String(credit[mark...])
        }
        name.setLines(big, .title, color: Theme.ink, zoom: zoom)
        owner.setLines(small, .text, color: Theme.sub, zoom: zoom)
        owner.isHidden = small.isEmpty
        file.set(title: model.scripture == nil ? "본문 파일 고르기" : "본문 파일 바꾸기")
        setNeedsLayout()
    }

    var texts: [String] { [name.text ?? "", owner.text ?? ""] }      // 시연

    override func layoutBody(_ w: CGFloat) -> CGFloat {
        put(bodyCaption, 20, 104 - 9 * zoom, w - 40, 18 * zoom)
        var next = lines(name, .title, 104 + 28 * zoom, w - 40)
        var last = next - TextStyle.title.line * zoom                  // 마지막 글줄의 가운데
        if !owner.isHidden {
            next = lines(owner, .text, next + 4 * zoom, w - 40)
            last = next - TextStyle.text.line * zoom
        }
        var y = last + 16 * zoom
        put(file, 0, y, w, SettingRow.height)
        y += SettingRow.height + 32
        put(fontCaption, 20, y - 9 * zoom, w - 40, 18 * zoom)
        put(fontName, 20, y + 28 * zoom - 12 * zoom, w - 40, 24 * zoom)
        y = lines(fontOwner, .text, y + 56 * zoom, w - 40) + 15
        put(divider, 20, y, w - 40, 1)
        put(license, 0, y, w, SettingRow.height)
        return y + SettingRow.height
    }

    /// 창 높이: 내용에 맞추고 마지막 줄 아래 여백은 시안과 같게(874 화면에서 352부터)
    func fitHeight(_ width: CGFloat) -> CGFloat { layoutBody(width) + 111 }
}

/// 글꼴 라이선스 전문
final class LicensePage: SheetPage {
    private let label = UILabel()
    static var license: String {
        Bundle.main.url(forResource: "OFL-MaruBuri", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    init() {
        super.init(title: "SIL 오픈 폰트 라이선스", backName: "본문과 글꼴 정보로")
        label.setLines(Self.license, .small, color: Theme.sub, zoom: zoom)
        add(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutBody(_ w: CGFloat) -> CGFloat { lines(label, .small, 92, w - 40) + 24 }
}
