import UIKit

/// "가" 한 글자(시안 quoteIcon: 마루 부리 SemiBold)의 외곽선. 글꼴 파일을 더 넣지 않으려고 좌표로 넣었다.
enum Ga {
    /// 1000 단위, 글자 밑줄선이 0, 왼쪽이 0. 폭 970.
    private static let advance: CGFloat = 970
    private static let outline = """
    M 955,-403 Q 959,-400 961,-392 Q 963,-384 963,-374 Q 963,-364 961,-354 Q 959,-344 955,-338 L 769,-338 L 768,15 Q 768,41 764.5,67.5 \
    Q 761,94 756,117 Q 751,140 745,157.5 Q 739,175 733,183 L 696,183 Q 692,176 688.5,161.5 Q 685,147 682.5,128.5 Q 680,110 678.5,89 \
    Q 677,68 677,47 L 677,-679 Q 677,-689 672.5,-694.5 Q 668,-700 663,-705 L 608,-749 Q 610,-762 617,-773.5 Q 624,-785 631,-785 \
    Q 640,-785 657.5,-781.5 Q 675,-778 694.5,-773.5 Q 714,-769 731.5,-763.5 Q 749,-758 759,-754 Q 767,-750 770,-745.5 Q 773,-741 773,-733 \
    Q 773,-725 771.5,-707.5 Q 770,-690 770,-678 L 769,-396 L 782,-396 Q 797,-396 811.5,-399.5 Q 826,-403 839.5,-406.5 Q 853,-410 863.5,-413.5 \
    Q 874,-417 882,-417 Q 901,-417 924,-413 Q 947,-409 955,-403 Z M 524,-632 Q 534,-630 540.5,-624.5 Q 547,-619 547,-611 Q 547,-606 544,-597.5 \
    Q 541,-589 539,-581 Q 512,-494 462,-410 Q 412,-326 348,-255 Q 284,-184 211,-133 Q 138,-82 66,-61 Q 59,-63 50,-68 Q 41,-73 35,-79 \
    Q 29,-85 27.5,-91 Q 26,-97 34,-100 Q 92,-125 151,-172.5 Q 210,-220 263,-282.5 Q 316,-345 359,-418 Q 402,-491 429,-567 L 240,-567 \
    Q 233,-567 223,-565.5 Q 213,-564 203,-561.5 Q 193,-559 185,-557.5 Q 177,-556 174,-556 Q 167,-556 152,-561 Q 137,-566 121,-572 \
    Q 105,-578 91,-584.5 Q 77,-591 72,-594 Q 72,-608 76,-621.5 Q 80,-635 85,-635 Q 87,-635 102.5,-634 Q 118,-633 138.5,-632 Q 159,-631 181.5,-630 \
    Q 204,-629 219,-629 L 412,-629 Q 427,-629 445.5,-634 Q 464,-639 472,-639 Q 483,-639 500,-636.5 Q 517,-634 524,-632 Z
    """

    private static let path: CGPath = {
        let path = CGMutablePath()
        var parts = outline.split(separator: " ").makeIterator()
        func point() -> CGPoint {
            let p = (parts.next() ?? "0,0").split(separator: ",").map { CGFloat(Double($0) ?? 0) }
            return CGPoint(x: p[0], y: p[1])
        }
        while let verb = parts.next() {
            switch verb {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "Q": let c = point(); path.addQuadCurve(to: point(), control: c)
            default: path.closeSubpath()
            }
        }
        return path
    }()

    /// center는 시안 text(..., 'c')의 자리(글자의 눈 가운데)
    static func draw(in c: CGContext, center: CGPoint, size: CGFloat = 16, color: UIColor) {
        let k = size / 1000
        c.saveGState()
        c.translateBy(x: center.x - advance * k / 2, y: center.y + 0.33 * size)
        c.scaleBy(x: k, y: k)
        c.addPath(path)
        c.setFillColor(color.cgColor)
        c.fillPath()
        c.restoreGState()
    }
}
