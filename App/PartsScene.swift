import UIKit

/// 시연 "parts": 함께 쓰는 부품을 한 화면에 늘어놓는다. 자리는 맥시험/parts_ref.py(시안 함수)와 같다.
final class PartsController: UIViewController {
    private var built = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !built, view.bounds.width > 0 else { return }
        built = true
        let z = Theme.scale, width = view.bounds.width, side: CGFloat = 20, inner = width - 2 * side
        func put(_ v: UIView, _ frame: CGRect) { v.frame = frame; view.addSubview(v) }
        func center(_ v: UIView, _ x: CGFloat, _ y: CGFloat) { v.center = CGPoint(x: x, y: y); view.addSubview(v) }

        // 알약
        let capsules: [(CGFloat, Tone, CGFloat, String)] = [
            (20, .ochre, 0, "창"), (70, .ochre, 0.5, "창"), (120, .ochre, 1, "창"), (170, .teal, 0.4, "삼상"), (220, .clay, 1, "요일"),
        ]
        for (x, tone, fraction, abbr) in capsules {
            put(CapsuleView(tone: tone, fraction: fraction, abbr: abbr), CGRect(x: x, y: 70, width: 40, height: 72))
        }
        put(CapsuleView(tone: .navy, fraction: 0.6), CGRect(x: 280, y: 92, width: 11, height: 28))
        put(CapsuleView(tone: .plum, fraction: 1), CGRect(x: 310, y: 92, width: 11, height: 28))
        put(CapsuleView(tone: .sage, fraction: 0.3), CGRect(x: 340, y: 94, width: 11, height: 24))

        // 둥근 단추, 긴 단추
        center(RoundButton(.close, label: "닫기", iconSize: 15), 38, 174)
        center(RoundButton(.copy, label: "복사", iconSize: 17), 90, 174)
        center(RoundButton(.gear, label: "설정", iconSize: 20), 142, 174)
        center(RoundButton(.minus, label: "줄이기", radius: 22, background: Theme.panel, foreground: Theme.quiet), 200, 174)
        center(RoundButton(.plus, label: "늘리기", radius: 22), 256, 174)
        center(RoundButton(.find, label: "찾기", radius: 29, iconSize: 24, background: Theme.float, lift: true), 330, 174)
        put(LongButton("2장 읽기"), CGRect(x: side, y: 216, width: inner, height: 50))
        put(LongButton("이어서 더 읽기", background: Theme.pale, foreground: Theme.ink), CGRect(x: side, y: 274, width: inner, height: 50))

        // 고르는 칸
        put(SegmentsView(items: ["모두", "메모", "칠한 절"]), CGRect(x: side, y: 334, width: inner, height: 36))
        put(SegmentsView(items: ["구약", "신약"], selected: 1), CGRect(x: side, y: 378, width: inner, height: 36))

        // 장 칸
        let tileHeight = 48 * max(1, 0.92 * z), tileWidth = (inner - 32) / 5
        for i in 0..<5 {
            put(ChapterTile(number: i + 1, isRead: i < 2, isHere: i == 2, tone: .teal),
                CGRect(x: side + CGFloat(i) * (tileWidth + 8), y: 426, width: tileWidth, height: tileHeight))
        }

        // 줄
        var y = 426 + tileHeight + 14
        for row in [RowView("읽은 곳 고치기", value: "창세기 11장까지"), RowView("백업", value: "다시 해야 해요", warn: true)] {
            put(row, CGRect(x: side, y: y, width: inner, height: RowView.height))
            y += RowView.height
        }

        // 그림 열일곱과 "가"
        y += 26
        let icons = Icon.allCases
        for (i, icon) in icons.enumerated() {
            let image = UIImageView(image: icon.image(size: 22, color: Theme.ink.resolvedColor(with: traitCollection)))
            center(image, side + 20 + CGFloat(i % 9) * 40, y + CGFloat(i / 9) * 32)
        }
        let swatch = UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { context in
            Theme.mark.resolvedColor(with: traitCollection).setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 26, height: 26), cornerRadius: 5).fill()
            Ga.draw(in: context.cgContext, center: CGPoint(x: 13, y: 13), color: Theme.ink.resolvedColor(with: traitCollection))
        }
        center(UIImageView(image: swatch), side + 20 + CGFloat(icons.count % 9) * 40, y + 32)

        // 되돌리기 띠 두 모양(띠는 host의 아래에서 152 위에 선다)
        y += 64
        for (i, (text, undo)) in [("메모를 지웠어요", true), ("복사했어요", false)].enumerated() {
            let host = UIView()
            put(host, CGRect(x: 0, y: y + CGFloat(i) * 58, width: width, height: 152))
            host.isUserInteractionEnabled = false
            ToastView.show(text, in: host, stays: true, undo: undo ? { true } : nil)
        }
    }
}
