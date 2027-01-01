import UIKit

/// 색, 글꼴, 움직임 값. 출처: 시안-2차 원본의 값.json, 움직임.json
enum Theme {
    static let tracking: CGFloat = -0.1
    private static func rgb(_ v: Int) -> UIColor {
        UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    private static func color(_ light: Int, _ dark: Int) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) }
    }
    static let bg = color(0xFFFFFF, 0x0C0C0E)
    static let float = color(0xFFFFFF, 0x29292E)
    static let pale = color(0xEBEBED, 0x303036)
    static let panel = color(0xF5F5F7, 0x1C1C20)
    static let button = color(0xF5F5F7, 0x303036)          // 떠 있는 창 안의 단추(밝게 panel, 어둡게 pale)
    static let line = color(0xE6E6E9, 0x2C2C31)
    static let ink = color(0x17171A, 0xE6E6EA)
    static let sub = color(0x6A6970, 0xA2A1A9)
    static let quiet = color(0xA9A8B0, 0x75747C)
    static let accent = color(0x3F6FB5, 0x86ADE8)
    static let fill = color(0x3F6FB5, 0x4373BC)
    static let onFill = color(0xFFFFFF, 0xFFFFFF)
    static let mark = color(0xFFE999, 0x5B4A12)
    static let markInk = color(0x8A6100, 0xF0CB62)
    static let shadow = color(0x1B1D2A, 0x000000)
    static let bar = color(0xD2D2D6, 0x4A4A50)
    static let ochre = color(0xE2A019, 0xE5A62B)
    static let teal = color(0x3B8781, 0x4C9D96)
    static let clay = color(0xE5877A, 0xE8917F)
    static let navy = color(0x3A4F7E, 0x6F88C4)
    static let sage = color(0x77AD6B, 0x7FB573)
    static let plum = color(0x984A74, 0xBC6C98)
    static let umber = color(0xA0673A, 0xBC8355)
    static let keys = color(0xD3D5DB, 0x232327)
    static let key = color(0xFFFFFF, 0x5C5C63)
    static let keyDim = color(0xADB2BD, 0x3C3C43)
    static let segmentOn = color(0xFFFFFF, 0x5A5A62)

    static func tone(_ t: Tone) -> UIColor {
        switch t {
        case .ochre: return ochre
        case .teal: return teal
        case .clay: return clay
        case .navy: return navy
        case .sage: return sage
        case .plum: return plum
        case .umber: return umber
        }
    }

    /// 시안 blend(a, b, p). 밝게와 어둡게의 섞는 정도를 따로 줄 수 있다.
    static func blend(_ a: UIColor, _ b: UIColor, _ light: CGFloat, dark: CGFloat? = nil) -> UIColor {
        UIColor { traits in
            let p = traits.userInterfaceStyle == .dark ? dark ?? light : light
            var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, bl2: CGFloat = 0
            a.resolvedColor(with: traits).getRed(&r, green: &g, blue: &bl, alpha: nil)
            b.resolvedColor(with: traits).getRed(&r2, green: &g2, blue: &bl2, alpha: nil)
            return UIColor(red: r + (r2 - r) * p, green: g + (g2 - g) * p, blue: bl + (bl2 - bl) * p, alpha: 1)
        }
    }

    /// 묶음 색을 글자나 체크에 쓸 때: 어둡게는 그대로, 밝게는 글자색을 p만큼 섞는다
    static func toneInk(_ t: Tone, _ p: CGFloat = 0.25) -> UIColor { blend(tone(t), ink, p, dark: 0) }

    /// 본문 19pt 기준 배율. 아이폰 글자 크기를 따르고(15~27pt), 시험에서는 "-scale"로 정한다.
    @MainActor static var scale: CGFloat {
        if let s = Launch.value("-scale"), let v = Double(s) { return CGFloat(v) }
        return min(27.0 / 19, max(15.0 / 19, UIFontMetrics(forTextStyle: .body).scaledValue(for: 19) / 19))
    }

    static func maru(_ size: CGFloat, bold: Bool = false) -> UIFont {
        UIFont(name: bold ? "MaruBuri-Bold" : "MaruBuri-Regular", size: size) ?? .systemFont(ofSize: size)
    }
    static var fontsLoaded: Bool {
        UIFont(name: "MaruBuri-Regular", size: 19) != nil && UIFont(name: "MaruBuri-Bold", size: 56) != nil
    }

    @MainActor static var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled || Launch.value("-reduceMotion") == "1" }
}

/// 값.json의 글자 값: 크기, 굵기, 줄 높이. 화면 글자는 아이폰 기본 글꼴(명세 허용)이라 자간은 기본을 따른다.
struct TextStyle {
    let serif: Bool, size: CGFloat, weight: UIFont.Weight, line: CGFloat

    private static func b(_ size: CGFloat, _ weight: UIFont.Weight, _ line: CGFloat) -> TextStyle { TextStyle(serif: true, size: size, weight: weight, line: line) }
    private static func u(_ size: CGFloat, _ weight: UIFont.Weight, _ line: CGFloat) -> TextStyle { TextStyle(serif: false, size: size, weight: weight, line: line) }

    static let body = b(19, .regular, 34), quote = b(17, .regular, 29), verse1 = b(15, .regular, 24)
    static let chapter = b(56, .bold, 64), quoteOn = b(17, .bold, 29), quoteIcon = b(16, .semibold, 20)
    static let num = u(12, .semibold, 34), big = u(28, .heavy, 34), now = u(30, .bold, 36), title = u(18, .semibold, 24)
    static let row = u(18, .medium, 24), rowOn = u(18, .bold, 24), write = u(17, .regular, 28), button = u(17, .semibold, 22)
    static let tile = u(17, .medium, 22), tileOn = u(17, .bold, 22), text = u(15, .medium, 21), strong = u(15, .semibold, 20)
    static let small = u(13, .medium, 18), smallStrong = u(13, .semibold, 18), tab = u(11, .semibold, 14)
    static let abbr = u(15, .bold, 18), abbr2 = u(12, .bold, 16), strong16 = u(16, .semibold, 22), text16 = u(16, .medium, 23)
    static let text17 = u(17, .medium, 25), credit = u(12, .regular, 17), key = u(22, .regular, 26), keySmall = u(16, .regular, 20)

    /// 마루 부리는 보통과 굵게만 들어 있다
    func font(_ zoom: CGFloat = 1) -> UIFont {
        serif ? Theme.maru(size * zoom, bold: weight.rawValue >= UIFont.Weight.semibold.rawValue)
              : .systemFont(ofSize: size * zoom, weight: weight)
    }

    @MainActor func label(_ text: String = "", color: UIColor, zoom: CGFloat = 1) -> UILabel {
        let label = UILabel()
        label.font = font(zoom)
        label.textColor = color
        label.text = text
        return label
    }
}

extension UILabel {
    /// 여러 줄 글: 시안의 줄 높이, 낱말 단위 줄 바꿈
    func setLines(_ text: String, _ style: TextStyle, color: UIColor, zoom: CGFloat) {
        let font = style.font(zoom), line = style.line * zoom
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = line
        p.maximumLineHeight = line
        p.lineBreakStrategy = .hangulWordPriority
        numberOfLines = 0
        attributedText = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p,
            .baselineOffset: (line - font.lineHeight) / 2, .kern: Theme.tracking])
    }

    /// 시안 글 모양의 자간. 긴 글에서 3pt 넘게 벌어지는 자리에만 건다(읽는 화면은 그대로 둔다).
    /// font, textColor, text를 넣은 뒤에 부른다. 정렬은 그 뒤에.
    func tighten() {
        guard let text else { return }
        attributedText = NSAttributedString(string: text, attributes: [.font: font!, .foregroundColor: textColor!, .kern: Theme.tracking])
    }
}

/// SwiftUI spring(duration:bounce:)과 같은 값
struct Motion {
    let duration: TimeInterval, bounce: CGFloat
    static let press = Motion(duration: 0.12, bounce: 0)      // 누름
    static let brisk = Motion(duration: 0.26, bounce: 0.08)   // 산뜻
    static let calm = Motion(duration: 0.34, bounce: 0)       // 차분
    static let sheet = Motion(duration: 0.5, bounce: 0)       // 기본 창

    /// 옅게 바꾸는 시간. 동작 줄이기면 0.15초.
    @MainActor var fade: TimeInterval { Theme.reduceMotion ? 0.15 : duration }

    /// 움직이는 중에 다시 부르면 지금 자리에서 새 목표로 이어 간다. 동작 줄이기면 0.15초 옅게.
    /// 방금 바꿔 놓은 값에서 시작해야 하면 fromCurrent를 끈다(켜 두면 화면의 옛 값에서 시작한다).
    @MainActor
    func run(delay: TimeInterval = 0, velocity: CGFloat = 0, fromCurrent: Bool = true,
             _ changes: @escaping () -> Void, done: ((Bool) -> Void)? = nil) {
        let options: UIView.AnimationOptions = fromCurrent ? [.beginFromCurrentState, .allowUserInteraction] : .allowUserInteraction
        if Theme.reduceMotion {
            UIView.animate(withDuration: 0.15, delay: 0, options: options, animations: changes, completion: done)
        } else {
            UIView.animate(springDuration: duration, bounce: bounce, initialSpringVelocity: velocity, delay: delay,
                           options: options, animations: changes, completion: done)
        }
    }
}

/// 시안 도구.py의 shadow: 겹 하나. 어두운 화면에서는 2.6배 진하다.
final class ShadowView: UIView {
    private let dy: CGFloat, blur: CGFloat, strength: Float, radius: CGFloat

    /// view의 뒤에 두 겹(넓은 것, 가는 것)과 바탕을 깐다. view는 잘라내기(clipsToBounds)를 켜지 않는다.
    /// 돌려주는 것이 바탕 뷰다. 나중에 더하는 것은 모두 그 위에 놓인다.
    @discardableResult
    static func lift(_ view: UIView, radius: CGFloat, color: UIColor, dy: CGFloat = 6, blur: CGFloat = 22,
                     strength: Float = 0.13, near: Float = 0.08) -> UIView {
        let surface = UIView()
        surface.backgroundColor = color
        surface.layer.cornerRadius = radius
        surface.isUserInteractionEnabled = false
        let layers = [ShadowView(radius: radius, dy: dy, blur: blur, strength: strength),
                      ShadowView(radius: radius, dy: 1, blur: 2, strength: near), surface]
        for (i, v) in layers.enumerated() {
            v.frame = view.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.insertSubview(v, at: i)
        }
        return surface
    }

    init(radius: CGFloat, dy: CGFloat, blur: CGFloat, strength: Float) {
        self.radius = radius; self.dy = dy; self.blur = blur; self.strength = strength
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: ShadowView, _: UITraitCollection) in self.setNeedsLayout() }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowColor = Theme.shadow.resolvedColor(with: traitCollection).cgColor
        layer.shadowOpacity = min(1, strength * (traitCollection.userInterfaceStyle == .dark ? 2.6 : 1))
        layer.shadowRadius = blur / 2
        layer.shadowOffset = CGSize(width: 0, height: dy)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
    }
}
