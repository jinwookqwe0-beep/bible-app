import UIKit

private final class VerseElement: UIAccessibilityElement {
    var activate: (() -> Void)?
    override func accessibilityActivate() -> Bool { activate?(); return activate != nil }
}

/// 한 장의 본문. 낱말, 칠, 절 번호, 말풍선·쪽지를 배치(Flow) 좌표에 직접 그린다.
/// shortcut: 한 장을 뷰 하나에 그린다. 시편 119편처럼 긴 장은 3단계에서 나눠 그린다.
final class PageView: UIView {
    let verses = Sample.verses
    private(set) var flow: Flow?
    private(set) var metrics = ReadMetrics()
    private var top: CGFloat = 0            // 시안(안전 영역 62)보다 더 내려야 하는 만큼
    var marks: [Int: Set<MarkKind>] = [:]
    var highlighted: Set<Int> = []
    var selected: Set<Int> = [] { didSet { updateAccessibility() } }
    var onActivate: ((Int) -> Void)?

    static let side: CGFloat = 26
    private var zoom: CGFloat { CGFloat(metrics.zoom) }
    private var bodyFont: UIFont { Theme.maru(19 * zoom) }
    private var numberFont: UIFont { .systemFont(ofSize: 12 * zoom, weight: .semibold) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 배치를 다시 만든다(폭, 글자 크기, 표시가 바뀔 때). 고른 절은 쓰지 않는다.
    func makeFlow(width: CGFloat) -> Flow {
        let body = bodyFont, number = numberFont
        return Flow(verses: verses, width: Double(width - 2 * Self.side), metrics: metrics, marks: marks) { s, kind in
            Double((s as NSString).size(withAttributes: [.font: kind == .body ? body : number]).width)
        }
    }

    func rebuild(width: CGFloat, safeTop: CGFloat) {
        top = safeTop - 62
        let z = Double(Theme.scale)
        metrics = ReadMetrics(lineHeight: 34 * z, gap: 8, numGap: 3.5, zoom: z)
        let f = makeFlow(width: width)
        flow = f
        // 마지막 절도 절 메뉴 위로 올라올 수 있게 아래를 비워 둔다
        frame = CGRect(x: 0, y: 0, width: width, height: baseline(f.lineCount - 1) + 360)
        updateAccessibility()
        setNeedsDisplay()
    }

    func baseline(_ line: Int) -> CGFloat { 226 + (zoom - 1) * 22 + top + CGFloat(line) * CGFloat(metrics.lineHeight) }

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

    override func draw(_ rect: CGRect) {
        guard let flow else { return }
        let x0 = Self.side

        let chapterFont = Theme.maru(56, bold: true)
        (String(Sample.chapter) as NSString).draw(at: CGPoint(x: x0 - 2, y: 180 + top - chapterFont.ascender),
            withAttributes: [.font: chapterFont, .foregroundColor: Theme.ink])

        // 칠: 밑줄선 위 19.5, 아래 7.5, 둥글기 3
        Theme.mark.setFill()
        for n in highlighted {
            for s in flow.joined(n, in: highlighted) {
                UIBezierPath(roundedRect: CGRect(x: x0 + CGFloat(s.x0) - 2, y: baseline(s.line) - 19.5 * zoom,
                                                 width: CGFloat(s.x1 - s.x0) + 4, height: 27 * zoom), cornerRadius: 3).fill()
            }
        }

        let body = bodyFont, number = numberFont
        for w in flow.words where baseline(w.line) > rect.minY - 40 && baseline(w.line) < rect.maxY + 40 {
            let color = selected.isEmpty || selected.contains(w.verse) ? Theme.ink : Theme.sub
            (w.text as NSString).draw(at: CGPoint(x: x0 + CGFloat(w.x), y: baseline(w.line) - body.ascender),
                                      withAttributes: [.font: body, .foregroundColor: color])
        }
        for n in flow.numbers {
            let color = highlighted.contains(n.verse) ? Theme.markInk : selected.contains(n.verse) ? Theme.accent : Theme.sub
            (String(n.verse) as NSString).draw(at: CGPoint(x: x0 + CGFloat(n.x), y: baseline(n.line) - 6 * zoom - number.ascender),
                                               withAttributes: [.font: number, .foregroundColor: color])
        }
        let config = UIImage.SymbolConfiguration(pointSize: 12.7 * zoom, weight: .semibold)
        for t in flow.tails.values {
            for (i, kind) in t.marks.enumerated() {
                let color = (kind == .line ? Theme.markInk : Theme.accent).resolvedColor(with: traitCollection)
                let bubble = UIImage(systemName: "text.bubble.fill", withConfiguration: config)?
                    .withTintColor(color, renderingMode: .alwaysOriginal)
                guard let image = kind == .line ? bubble : NoteIcon.image(size: 17 * zoom, canvas: 17 * zoom, color: color) else { continue }
                let center = CGPoint(x: x0 + CGFloat(t.x) + (9 + 30 * CGFloat(i)) * zoom, y: baseline(t.line) - 6.5 * zoom)
                image.draw(at: CGPoint(x: center.x - image.size.width / 2, y: center.y - image.size.height / 2))
            }
        }
    }

    /// 절마다 읽어 주는 요소 하나
    private func updateAccessibility() {
        guard let flow else { return }
        accessibilityElements = verses.compactMap { verse -> UIAccessibilityElement? in
            let n = verse.number, text = verse.text
            guard let spans = flow.spans[n], !spans.isEmpty else { return nil }
            let element = VerseElement(accessibilityContainer: self)
            element.accessibilityLabel = "\(n)절 \(text)"
            element.accessibilityTraits = selected.contains(n) ? [.button, .selected] : .button
            element.accessibilityFrameInContainerSpace = spans.map {
                CGRect(x: Self.side + CGFloat($0.x0), y: baseline($0.line) - 24, width: CGFloat($0.x1 - $0.x0), height: 34)
            }.reduce(.null) { $0.union($1) }
            element.activate = { [weak self] in self?.onActivate?(n) }
            return element
        }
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
