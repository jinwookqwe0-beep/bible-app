import UIKit

/// 색, 글꼴, 움직임 값. 출처: 시안-2차 원본의 값.json, 움직임.json
enum Theme {
    private static func color(_ light: Int, _ dark: Int) -> UIColor {
        UIColor { traits in
            let v = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255,
                           blue: CGFloat(v & 255) / 255, alpha: 1)
        }
    }
    static let bg = color(0xFFFFFF, 0x0C0C0E)
    static let float = color(0xFFFFFF, 0x29292E)
    static let pale = color(0xEBEBED, 0x303036)
    static let panel = color(0xF5F5F7, 0x1C1C20)
    static let button = color(0xF5F5F7, 0x303036)
    static let ink = color(0x17171A, 0xE6E6EA)
    static let sub = color(0x6A6970, 0xA2A1A9)
    static let accent = color(0x3F6FB5, 0x86ADE8)
    static let mark = color(0xFFE999, 0x5B4A12)
    static let markInk = color(0x8A6100, 0xF0CB62)
    static let bar = color(0xD2D2D6, 0x4A4A50)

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

/// SwiftUI spring(duration:bounce:)과 같은 값
struct Motion {
    let duration: TimeInterval, bounce: CGFloat
    static let brisk = Motion(duration: 0.26, bounce: 0.08)   // 산뜻
    static let calm = Motion(duration: 0.34, bounce: 0)       // 차분

    /// 움직이는 중에 다시 부르면 지금 자리에서 새 목표로 이어 간다. 동작 줄이기면 0.15초 옅게.
    @MainActor
    func run(delay: TimeInterval = 0, _ changes: @escaping () -> Void, done: ((Bool) -> Void)? = nil) {
        let options: UIView.AnimationOptions = [.beginFromCurrentState, .allowUserInteraction]
        if Theme.reduceMotion {
            UIView.animate(withDuration: 0.15, delay: 0, options: options, animations: changes, completion: done)
        } else {
            UIView.animate(springDuration: duration, bounce: bounce, initialSpringVelocity: 0, delay: delay,
                           options: options, animations: changes, completion: done)
        }
    }
}

/// 시안 도구.py의 'note' 그림. 24 격자에 꽉 찬 둥근 네모, 글줄 셋은 바탕이 비치게 뚫는다.
enum NoteIcon {
    static func image(size: CGFloat, canvas: CGFloat, color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: canvas, height: canvas)).image { context in
            let c = context.cgContext
            c.translateBy(x: (canvas - size) / 2, y: (canvas - size) / 2)
            c.scaleBy(x: size / 24, y: size / 24)
            color.setFill()
            UIBezierPath(roundedRect: CGRect(x: 3, y: 3.4, width: 18, height: 17.2), cornerRadius: 4).fill()
            c.setBlendMode(.clear)
            c.setLineWidth(1.7)
            c.setLineCap(.round)
            for (y, end) in [(8.4, 16.8), (12.0, 16.8), (15.6, 12.4)] {
                c.move(to: CGPoint(x: 7.2, y: y))
                c.addLine(to: CGPoint(x: end, y: y))
            }
            c.strokePath()
        }.withRenderingMode(.alwaysOriginal)
    }
}
