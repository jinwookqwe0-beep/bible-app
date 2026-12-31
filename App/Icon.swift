import UIKit

/// 시안 도구.py의 icon(): 24 격자에 직접 그린 그림. SF 기호를 쓰지 않는다.
enum Icon: CaseIterable {
    case plan, book, note, line, find, down, right, left, close, copy, check, gear, trash, minus, plus, alert, clear

    /// canvas는 그림 둘레에 빈자리를 둘 때만. width는 선 그림의 24 격자 굵기.
    func image(size: CGFloat, color: UIColor, width: CGFloat = 2.1, canvas: CGFloat? = nil) -> UIImage {
        let side = canvas ?? size
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let c = context.cgContext
            c.translateBy(x: (side - size) / 2, y: (side - size) / 2)
            c.scaleBy(x: size / 24, y: size / 24)
            draw(c, color, width)
        }.withRenderingMode(.alwaysOriginal)
    }

    private func draw(_ c: CGContext, _ color: UIColor, _ width: CGFloat) {
        color.setFill()
        color.setStroke()
        c.setLineCap(.round)
        c.setLineJoin(.round)
        func stroke(_ w: CGFloat, _ points: [(CGFloat, CGFloat)]) {
            c.setLineWidth(w)
            c.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
            c.strokePath()
        }
        func line(_ points: (CGFloat, CGFloat)...) { stroke(width, points) }
        func cut(_ w: CGFloat, _ points: (CGFloat, CGFloat)...) {     // 바탕이 비치게 뚫는다
            c.setBlendMode(.clear)
            stroke(w, points)
            c.setBlendMode(.normal)
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> UIBezierPath {
            UIBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> UIBezierPath {
            UIBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
        }
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

        switch self {
        case .plan:
            stroke(2, [(6, 4), (6, 20)])
            for (y, r) in [(4.6, 2.5), (12, 3.9), (19.4, 2.5)] as [(CGFloat, CGFloat)] { circle(6, y, r).fill() }
            for (y, end, w) in [(4.6, 18, 2), (12, 21, 3.2), (19.4, 16.4, 2)] as [(CGFloat, CGFloat, CGFloat)] { stroke(w, [(12.6, y), (end, y)]) }
        case .book:
            for d in [-1, 1] as [CGFloat] {
                let q = UIBezierPath()
                q.move(to: point(12 + d * 0.9, 6.4))
                q.addCurve(to: point(12 + d * 10.4, 4.8), controlPoint1: point(12 + d * 3.5, 3.9), controlPoint2: point(12 + d * 7, 3.8))
                q.addLine(to: point(12 + d * 10.4, 18.8))
                q.addCurve(to: point(12 + d * 0.9, 20.6), controlPoint1: point(12 + d * 7, 17.8), controlPoint2: point(12 + d * 3.5, 18))
                q.close()
                q.fill()
            }
        case .note:
            box(3, 3.4, 18, 17.2, 4).fill()
            for (y, end) in [(8.4, 16.8), (12, 16.8), (15.6, 12.4)] as [(CGFloat, CGFloat)] { cut(1.7, (7.2, y), (end, y)) }
        case .line:
            box(2.4, 3.2, 19.2, 14, 5).fill()
            let tail = UIBezierPath()
            tail.move(to: point(6.4, 16))
            tail.addLine(to: point(6.4, 21.6))
            tail.addLine(to: point(12.4, 16.4))
            tail.close()
            tail.fill()
            cut(1.7, (7, 8.4), (17, 8.4))
            cut(1.7, (7, 12), (13.4, 12))
        case .find:
            let ring = circle(10.4, 10.4, 6.9)
            ring.lineWidth = width
            ring.stroke()
            line((15.6, 15.6), (21, 21))
        case .check: line((4.4, 12.6), (9.8, 18), (19.8, 6.6))
        case .down: line((5, 9), (12, 16), (19, 9))
        case .right: line((9, 5), (16, 12), (9, 19))
        case .left: line((15, 5), (8, 12), (15, 19))
        case .minus: line((5, 12), (19, 12))
        case .plus:
            line((5, 12), (19, 12))
            line((12, 5), (12, 19))
        case .alert:
            circle(12, 12, 10).fill()
            cut(2.3, (12, 6.8), (12, 12.8))
            cut(2.7, (12, 16.8), (12, 16.9))
        case .close:
            line((5.5, 5.5), (18.5, 18.5))
            line((18.5, 5.5), (5.5, 18.5))
        case .clear:
            circle(12, 12, 9.6).fill()
            cut(1.9, (8.6, 8.6), (15.4, 15.4))
            cut(1.9, (15.4, 8.6), (8.6, 15.4))
        case .copy:
            let front = box(8.4, 7.6, 12.6, 13.6, 3)
            front.lineWidth = width
            front.stroke()
            let back = UIBezierPath()
            back.move(to: point(4.6, 16))
            back.addCurve(to: point(3, 13.4), controlPoint1: point(3.4, 15.6), controlPoint2: point(3, 14.8))
            back.addLine(to: point(3, 6))
            back.addCurve(to: point(6.2, 2.8), controlPoint1: point(3, 3.8), controlPoint2: point(4, 2.8))
            back.addLine(to: point(12.4, 2.8))
            back.addCurve(to: point(15.4, 4.2), controlPoint1: point(13.8, 2.8), controlPoint2: point(14.8, 3.2))
            back.lineWidth = width
            back.lineCapStyle = .round
            back.stroke()
        case .trash:
            line((4, 6.4), (20, 6.4))
            line((9.4, 6), (9.8, 3.4), (14.2, 3.4), (14.6, 6))
            line((6, 6.8), (7, 20.6), (17, 20.6), (18, 6.8))
            line((10, 10.4), (10.3, 16.8))
            line((14, 10.4), (13.7, 16.8))
        case .gear:
            c.saveGState()
            c.translateBy(x: 12, y: 12)
            for _ in 0..<8 {
                box(-2.3, -10.8, 4.6, 6, 1.5).fill()
                c.rotate(by: .pi / 4)
            }
            circle(0, 0, 7.9).fill()
            c.setBlendMode(.clear)
            circle(0, 0, 3.2).fill(with: .clear, alpha: 1)
            c.restoreGState()
        }
    }
}
