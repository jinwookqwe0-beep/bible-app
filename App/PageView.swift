import UIKit

private final class VerseElement: UIAccessibilityElement {
    var activate: (() -> Void)?
    override func accessibilityActivate() -> Bool { activate?(); return activate != nil }

    // 칠·한 줄·메모는 읽는 순간의 것을 묻는다
    var state: (() -> String?)?
    var actions: (() -> [UIAccessibilityCustomAction])?
    override var accessibilityValue: String? {
        get { state?() }
        set {}
    }
    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get { actions?() }
        set {}
    }
}

/// 긴 장을 나눠 그리는 띠 하나. 누르기는 받지 않는다(PageView가 받는다).
private final class StripView: UIView {
    static let height: CGFloat = 900
    private unowned let page: PageView

    init(page: PageView, frame: CGRect) {
        self.page = page
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        c.translateBy(x: 0, y: -frame.minY)
        page.drawContent(rect.offsetBy(dx: 0, dy: frame.minY))
    }
}

/// 글자 설정에서 온 본문 모양
struct Typeset: Equatable {
    var zoom = 1.0           // 19pt 기준 본문 배율
    var line = 34.0          // 19pt일 때의 줄 높이
    var perLine = false      // 절마다 새 줄
}

/// 한 장의 본문. 낱말, 칠, 절 번호, 말풍선·쪽지를 배치(Flow) 좌표에 직접 그린다.
/// 그림은 보이는 곳과 위아래 하나씩의 띠만 둔다(시편 119편은 한 뷰에 못 그린다).
final class PageView: UIView {
    private(set) var chapter = ChapterRef(1, 1)
    private(set) var verses: [Verse] = []
    private var title: String?                 // 시편 표제
    private var titleHeight: CGFloat = 0
    private(set) var flow: Flow?
    private(set) var metrics = ReadMetrics()
    private var top: CGFloat = 0               // 시안(안전 영역 62)보다 더 내려야 하는 만큼
    var marks: [Int: Set<MarkKind>] = [:]
    var highlighted: Set<Int> = []
    var selected: Set<Int> = [] { didSet { updateAccessibility() } }
    var onActivate: ((Int) -> Void)?
    var onMark: ((Int, MarkKind) -> Void)?
    var lineText: ((Int) -> String?)?
    private var strips: [Int: StripView] = [:]
    private var visible = CGRect.zero
    private(set) var maxStrips = 0             // 시연에서 센다
    private(set) var layoutMillis = 0.0        // 마지막 배치를 만든 시간(시연에서 적는다)
    private(set) var typeset = Typeset()
    private var builtKey: Key?

    /// 배치를 다시 만들어야 하는지 가르는 것. 같으면 다시 그리기만 한다.
    fileprivate struct Key: Equatable {
        let chapter: ChapterRef, width: CGFloat, safeTop: CGFloat, typeset: Typeset
        let marks: [Int: Set<MarkKind>], texts: [String], title: String?
    }

    nonisolated static let side: CGFloat = 26

    /// 화면 스레드 밖에서 만든 배치. 다음 rebuild의 조건이 같으면 이것을 쓴다.
    struct Prepared {
        fileprivate let key: Key
        fileprivate let flow: Flow
        fileprivate let millis: Double
    }
    var prepared: Prepared?
    private(set) var offMain = false           // 지금 배치를 화면 스레드 밖에서 만들었는지(시연에서 본다)
    private var zoom: CGFloat { CGFloat(metrics.zoom) }
    private var bodyFont: UIFont { TextStyle.body.font(zoom) }
    private var numberFont: UIFont { TextStyle.num.font(zoom) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ chapter: ChapterRef, _ content: Chapter) {
        if chapter != self.chapter { maxStrips = 0 }
        self.chapter = chapter
        verses = content.verses
        title = content.title.flatMap { $0.isEmpty ? nil : $0 }
    }

    nonisolated private static func metrics(_ t: Typeset) -> ReadMetrics {
        ReadMetrics(lineHeight: t.line * t.zoom, gap: 8, numGap: 3.5, zoom: t.zoom)
    }

    /// 낱말 폭 재기와 배치 만들기. 아무 스레드에서나 부른다.
    nonisolated private static func layout(_ verses: [Verse], width: CGFloat, metrics: ReadMetrics,
                                           marks: [Int: Set<MarkKind>], perLine: Bool, body: UIFont, number: UIFont) -> Flow {
        let tight = Set(verses.filter { if case .grouped = $0.kind { return true }; return false }.map(\.number))
        // 같은 낱말과 절 번호를 여러 번 재지 않는다(시편 119편)
        var words: [String: Double] = [:], numbers: [String: Double] = [:]
        return Flow(verses: verses.map { ($0.number, $0.text) }, width: Double(width - 2 * side), metrics: metrics,
                    marks: marks, tight: tight, perLine: perLine) { s, kind in
            if let known = kind == .body ? words[s] : numbers[s] { return known }
            let w = Double((s as NSString).size(withAttributes: [.font: kind == .body ? body : number]).width)
            if kind == .body { words[s] = w } else { numbers[s] = w }
            return w
        }
    }

    /// 배치를 새로 만들어야 하면 그 일을 돌려준다(그대로면 nil). 돌려받은 일은 아무 스레드에서나 돌리고 prepared에 넣는다.
    func layoutJob(_ chapter: ChapterRef, _ content: Chapter, marks: [Int: Set<MarkKind>], width: CGFloat,
                   safeTop: CGFloat, typeset next: Typeset) -> (@Sendable () -> Prepared)? {
        let title = content.title.flatMap { $0.isEmpty ? nil : $0 }
        let key = Key(chapter: chapter, width: width, safeTop: safeTop, typeset: next,
                      marks: marks, texts: content.verses.map(\.text), title: title)
        guard key != builtKey else { return nil }
        let zoom = CGFloat(next.zoom), body = TextStyle.body.font(zoom), number = TextStyle.num.font(zoom)
        let verses = content.verses
        return {
            let start = CACurrentMediaTime()
            let flow = PageView.layout(verses, width: width, metrics: PageView.metrics(next), marks: marks,
                                       perLine: next.perLine, body: body, number: number)
            return Prepared(key: key, flow: flow, millis: (CACurrentMediaTime() - start) * 1000)
        }
    }

    private var titleAttributes: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = 24 * zoom
        p.maximumLineHeight = 24 * zoom
        p.lineBreakStrategy = .hangulWordPriority
        return [.font: TextStyle.verse1.font(zoom), .foregroundColor: Theme.sub, .paragraphStyle: p]
    }

    /// 첫 표제 줄의 밑줄선은 212. 1절은 표제 줄 수만큼 내려간다.
    private var titleRect: CGRect {
        let font = TextStyle.verse1.font(zoom)
        let y = 212 + (zoom - 1) * 22 + top - (24 * zoom + font.descender)
        return CGRect(x: Self.side, y: y, width: bounds.width - 2 * Self.side, height: titleHeight)
    }

    func rebuild(width: CGFloat, safeTop: CGFloat, typeset next: Typeset) {
        top = safeTop - 62
        typeset = next
        metrics = Self.metrics(next)
        let key = Key(chapter: chapter, width: width, safeTop: safeTop, typeset: next,
                      marks: marks, texts: verses.map(\.text), title: title)
        if key != builtKey {
            builtKey = key
            let start = CACurrentMediaTime()
            titleHeight = title.map {
                ($0 as NSString).boundingRect(with: CGSize(width: width - 2 * Self.side, height: .greatestFiniteMagnitude),
                                              options: .usesLineFragmentOrigin, attributes: titleAttributes, context: nil).height.rounded(.up)
            } ?? 0
            let f: Flow
            if let made = prepared, made.key == key {
                f = made.flow
                layoutMillis = made.millis
                offMain = true
            } else {
                f = Self.layout(verses, width: width, metrics: metrics, marks: marks, perLine: next.perLine,
                                body: bodyFont, number: numberFont)
                layoutMillis = (CACurrentMediaTime() - start) * 1000
                offMain = false
            }
            flow = f
            // 마지막 절이 절 메뉴 위로 올라오고, 장 끝 단추와 저작권 줄이 막대 위에 놓일 만큼 아래를 비운다(시안 자유 장 끝: 874-490)
            let room: CGFloat = Theme.scale >= 1.3 ? 460 : 384
            frame = CGRect(x: 0, y: 0, width: width, height: (baseline(f.lineCount - 1) + room).rounded(.up))
        }
        prepared = nil
        // 있는 띠는 버리지 않고 다시 그린다. 새로 만들면 빈 화면에서 옅게 떠올라 깜빡인다.
        tile(visible)
        strips.values.forEach { $0.setNeedsDisplay() }
        updateAccessibility()
    }

    /// 보이는 곳(이 뷰의 좌표)에 걸친 띠와 위아래 하나씩만 둔다
    func tile(_ rect: CGRect) {
        visible = rect
        guard flow != nil, rect.height > 0 else { return }
        let h = StripView.height, last = max(0, Int((bounds.height - 1) / h))
        let from = max(0, min(last, Int((rect.minY / h).rounded(.down)) - 1))
        let to = max(from, min(last, Int(((rect.maxY - 1) / h).rounded(.down)) + 1))
        for (i, strip) in strips where i < from || i > to {
            strip.removeFromSuperview()
            strips[i] = nil
        }
        for i in from...to {
            let y = CGFloat(i) * h, frame = CGRect(x: 0, y: y, width: bounds.width, height: min(h, bounds.height - y))
            if let strip = strips[i] {
                if strip.frame != frame { strip.frame = frame }
            } else {
                let strip = StripView(page: self, frame: frame)
                addSubview(strip)
                strips[i] = strip
            }
        }
        maxStrips = max(maxStrips, strips.count)
    }

    /// 고른 절이 바뀌면 띠마다 같은 시간으로 옅게 바꿔 그린다
    func redraw(fading duration: TimeInterval) {
        for strip in strips.values {
            UIView.transition(with: strip, duration: duration,
                              options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState],
                              animations: {
                strip.setNeedsDisplay()
                strip.layer.displayIfNeeded()
            })
        }
    }

    private var firstBaseline: CGFloat { 226 + (zoom - 1) * 22 + top + titleHeight }
    func baseline(_ line: Int) -> CGFloat {
        guard let flow, !flow.ys.isEmpty else { return firstBaseline }
        return firstBaseline + CGFloat(flow.ys[min(max(0, line), flow.ys.count - 1)])
    }
    var lastBaseline: CGFloat { baseline((flow?.lineCount ?? 1) - 1) }

    /// 보이는 곳(이 뷰의 y)에서 읽던 자리와 그 줄의 밑줄선
    func anchor(top: CGFloat, bottom: CGFloat) -> (anchor: ReadAnchor, y: CGFloat)? {
        guard let a = flow?.anchor(top: Double(top - firstBaseline), bottom: Double(bottom - firstBaseline), metrics: metrics),
              let y = y(of: a) else { return nil }
        return (a, y)
    }

    func y(of a: ReadAnchor) -> CGFloat? { flow?.y(of: a).map { firstBaseline + CGFloat($0) } }

    func hit(_ p: CGPoint) -> Flow.Hit? {
        flow?.hit(x: Double(p.x - Self.side), y: Double(p.y - baseline(0)), metrics: metrics)
    }

    /// 절의 첫 낱말 안쪽 한 점
    func point(ofVerse n: Int) -> CGPoint? {
        guard let w = flow?.words.first(where: { $0.verse == n }) else { return nil }
        return CGPoint(x: Self.side + CGFloat(w.x) + 6, y: baseline(w.line) - 7)
    }

    func point(ofMark kind: MarkKind, verse n: Int) -> CGPoint? {
        guard let t = flow?.tails[n], let i = t.marks.firstIndex(of: kind) else { return nil }
        return CGPoint(x: Self.side + CGFloat(t.x) + (9 + 30 * CGFloat(i)) * zoom, y: baseline(t.line) - 6)
    }

    /// rect(이 뷰의 좌표)에 걸친 것만 그린다. 띠 경계에 걸린 것은 양쪽 띠가 다 그린다.
    fileprivate func drawContent(_ rect: CGRect) {
        guard let flow else { return }
        let x0 = Self.side
        func near(_ line: Int) -> Bool { baseline(line) > rect.minY - 40 * zoom && baseline(line) < rect.maxY + 40 * zoom }

        let chapterFont = TextStyle.chapter.font()
        (String(chapter.chapter) as NSString).draw(at: CGPoint(x: x0 - 2, y: 180 + top - chapterFont.ascender),
            withAttributes: [.font: chapterFont, .foregroundColor: Theme.ink])
        if let title { (title as NSString).draw(in: titleRect, withAttributes: titleAttributes) }

        // 칠: 밑줄선 위 19.5, 아래 7.5, 둥글기 3
        Theme.mark.setFill()
        for n in highlighted {
            for s in flow.joined(n, in: highlighted) where near(s.line) {
                UIBezierPath(roundedRect: CGRect(x: x0 + CGFloat(s.x0) - 2, y: baseline(s.line) - 19.5 * zoom,
                                                 width: CGFloat(s.x1 - s.x0) + 4, height: 27 * zoom), cornerRadius: 3).fill()
            }
        }

        let body = bodyFont, number = numberFont
        let gray = Set(verses.filter { $0.kind != .normal }.map(\.number))     // "(없음)", "상동"
        for w in flow.words where near(w.line) {
            let color = !gray.contains(w.verse) && (selected.isEmpty || selected.contains(w.verse)) ? Theme.ink : Theme.sub
            (w.text as NSString).draw(at: CGPoint(x: x0 + CGFloat(w.x), y: baseline(w.line) - body.ascender),
                                      withAttributes: [.font: body, .foregroundColor: color])
        }
        for n in flow.numbers where near(n.line) {
            let color = highlighted.contains(n.verse) ? Theme.markInk : selected.contains(n.verse) ? Theme.accent : Theme.sub
            (String(n.verse) as NSString).draw(at: CGPoint(x: x0 + CGFloat(n.x), y: baseline(n.line) - 6 * zoom - number.ascender),
                                               withAttributes: [.font: number, .foregroundColor: color])
        }
        for t in flow.tails.values where near(t.line) {
            for (i, kind) in t.marks.enumerated() {
                let color = (kind == .line ? Theme.markInk : Theme.accent).resolvedColor(with: traitCollection)
                let image = (kind == .line ? Icon.line : Icon.note).image(size: 17 * zoom, color: color)
                let center = CGPoint(x: x0 + CGFloat(t.x) + (9 + 30 * CGFloat(i)) * zoom, y: baseline(t.line) - 6.5 * zoom)
                image.draw(at: CGPoint(x: center.x - image.size.width / 2, y: center.y - image.size.height / 2))
            }
        }
    }

    /// 표제와 절마다 읽어 주는 요소 하나
    private func updateAccessibility() {
        guard let flow else { return }
        var elements: [UIAccessibilityElement] = []
        if let title {
            let element = UIAccessibilityElement(accessibilityContainer: self)
            element.accessibilityLabel = title
            element.accessibilityTraits = .staticText
            element.accessibilityFrameInContainerSpace = titleRect
            elements.append(element)
        }
        elements += verses.compactMap { verse -> UIAccessibilityElement? in
            let n = verse.number
            guard let spans = flow.spans[n], !spans.isEmpty else { return nil }
            let element = VerseElement(accessibilityContainer: self)
            element.accessibilityLabel = "\(n)절 \(verse.text)"
            element.accessibilityTraits = selected.contains(n) ? [.button, .selected] : .button
            element.accessibilityFrameInContainerSpace = spans.map {
                CGRect(x: Self.side + CGFloat($0.x0), y: baseline($0.line) - 24 * zoom, width: CGFloat($0.x1 - $0.x0), height: 34 * zoom)
            }.reduce(.null) { $0.union($1) }
            element.activate = { [weak self] in self?.onActivate?(n) }
            element.state = { [weak self] in
                guard let self else { return nil }
                var parts: [String] = []
                if highlighted.contains(n) { parts.append("칠함") }
                if let line = lineText?(n) { parts.append("한 줄: \(line)") }
                if marks[n]?.contains(.memo) == true { parts.append("메모 있음") }
                return parts.isEmpty ? nil : parts.joined(separator: ", ")
            }
            element.actions = { [weak self] in
                [(MarkKind.line, "한 줄 보기"), (MarkKind.memo, "메모 열기")].compactMap { kind, name in
                    guard self?.marks[n]?.contains(kind) == true else { return nil }
                    return UIAccessibilityCustomAction(name: name) { _ in self?.onMark?(n, kind); return true }
                }
            }
            return element
        }
        accessibilityElements = elements
    }
}

/// 고른 절의 파란 밑줄(밑줄선 아래 7.5, 두께 1.4). 새로 고른 절은 왼쪽부터 그어진다.
final class UnderlineView: UIView {
    private var lines: [Int: CAShapeLayer] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(_ page: PageView) {
        frame = page.frame
        guard let flow = page.flow else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (n, layer) in lines where !page.selected.contains(n) {
            layer.removeFromSuperlayer()
            lines[n] = nil
        }
        for n in page.selected {
            let path = UIBezierPath()
            for s in flow.joined(n, in: page.selected) {
                let y = page.baseline(s.line) + 7.5 * CGFloat(page.metrics.zoom)
                path.move(to: CGPoint(x: PageView.side + CGFloat(s.x0), y: y))
                path.addLine(to: CGPoint(x: PageView.side + CGFloat(s.x1), y: y))
            }
            let isNew = lines[n] == nil
            let shape = lines[n] ?? CAShapeLayer()
            shape.path = path.cgPath
            shape.lineWidth = 1.4
            shape.fillColor = nil
            shape.strokeColor = Theme.accent.resolvedColor(with: traitCollection).cgColor
            if isNew {
                layer.addSublayer(shape)
                lines[n] = shape
                if !Theme.reduceMotion {
                    let draw = CASpringAnimation(perceptualDuration: Motion.calm.duration, bounce: Motion.calm.bounce)
                    draw.keyPath = "strokeEnd"
                    draw.fromValue = 0
                    draw.toValue = 1
                    draw.duration = draw.settlingDuration
                    shape.add(draw, forKey: "draw")
                }
            }
        }
        CATransaction.commit()
    }
}
