import UIKit

/// 읽는 화면 위(시안 head, smallhead, topfade). 머리 글자는 시안처럼 큰 글자에서도 안 커진다.
struct HeadInfo: Equatable {
    let title: String               // "룻기 1장"
    let header: ChapterEnd.Header?
    let tone: Tone
}

/// 큰 머리의 한 벌: 권·장 알약, 오늘 통독, 작은 머리의 글자. 넘기는 동안 두 벌이 겹쳐 바뀐다.
@MainActor
private final class HeadContent {
    let chapter = PressButton(type: .custom)
    let plan = PressButton(type: .custom)
    let small = TextStyle.smallStrong.label(color: Theme.sub)
    private let name = TextStyle.button.label(color: Theme.ink)
    private let down = UIImageView()
    private let planName = TextStyle.smallStrong.label(color: Theme.ink)
    private var capsule: CapsuleView?
    private(set) var info: HeadInfo?
    private var laid: [CGFloat] = []     // 넘기는 동안 화면마다 불리므로 같으면 건너뛴다
    private var waiting: Double?

    init() {
        chapter.backgroundColor = Theme.pale
        chapter.layer.cornerRadius = 18
        chapter.addSubview(name)
        chapter.addSubview(down)
        plan.addSubview(planName)
        small.textAlignment = .center
        for view in [chapter, plan] as [UIButton] {
            view.showsLargeContentViewer = true
            view.addInteraction(UILargeContentViewerInteraction())
        }
    }

    func set(_ next: HeadInfo, width: CGFloat, safeTop: CGFloat, traits: UITraitCollection) {
        let old = info, key = [width, safeTop, CGFloat(traits.userInterfaceStyle.rawValue), Theme.scale]
        if next == info && key == laid { return }
        laid = key
        info = next
        let y = safeTop + 22
        name.text = next.title
        small.text = next.title
        chapter.accessibilityLabel = "\(next.title), 권과 장 고르기"
        chapter.largeContentTitle = next.title
        let n = name.intrinsicContentSize.width
        chapter.bounds = CGRect(x: 0, y: 0, width: n + 46, height: 36)
        chapter.center = CGPoint(x: 20 + (n + 46) / 2, y: y)
        name.frame = CGRect(x: 15, y: 0, width: n, height: 36)
        down.image = Icon.down.image(size: 13, color: Theme.sub.resolvedColor(with: traits), width: 3)
        down.frame = CGRect(x: 15 + n + 12 - 6.5, y: 19 - 6.5, width: 13, height: 13)
        small.frame = CGRect(x: 0, y: safeTop + 3, width: width, height: 18)

        plan.isHidden = next.header == nil
        guard let header = next.header else { return }
        planName.text = header.title
        plan.accessibilityLabel = header.title
        plan.largeContentTitle = header.title
        let p = planName.intrinsicContentSize.width, side = max(44, p + 24)
        // 글 오른쪽 끝은 W-66, 알약은 글 왼쪽 17 앞의 11×24
        plan.bounds = CGRect(x: 0, y: 0, width: side, height: 36)
        plan.center = CGPoint(x: width - 66 - side / 2 + 6, y: y)
        planName.frame = CGRect(x: side - 6 - p, y: 0, width: p, height: 36)
        if capsule == nil || old?.tone != next.tone {
            capsule?.removeFromSuperview()
            let view = CapsuleView(tone: next.tone, fraction: CGFloat(header.fraction))
            capsule = view
            plan.addSubview(view)
        }
        capsule?.setFraction(CGFloat(waiting ?? header.fraction), animated: false)
        capsule?.frame = CGRect(x: planName.frame.minX - 17, y: 18 - 12, width: 11, height: 24)
    }

    /// 읽음을 누른 뒤: 옛 값으로 붙들었다가
    func hold(_ fraction: Double) {
        waiting = fraction
        capsule?.setFraction(CGFloat(fraction), animated: false)
    }

    /// 차오른다("차분")
    func release() {
        guard waiting != nil else { return }
        waiting = nil
        guard let header = info?.header, let capsule else { return }
        capsule.layoutIfNeeded()
        capsule.setFraction(CGFloat(header.fraction), animated: true)
    }
}

final class HeadView: UIView {
    let textButton = PressButton(type: .custom)        // "가"
    var onChapter: (() -> Void)?
    var onPlan: (() -> Void)?
    private let bigBack = UIView(), smallBack = UIView()
    private let bigFade = CAGradientLayer(), smallFade = CAGradientLayer()
    private let big = UIView(), small = UIView()
    private let now = HeadContent(), other = HeadContent()
    private var blend: CGFloat = 0
    private(set) var compact = false
    private var safeTop: CGFloat = 62

    override init(frame: CGRect) {
        super.init(frame: frame)
        for (back, fade, content) in [(bigBack, bigFade, big), (smallBack, smallFade, small)] {
            back.backgroundColor = Theme.bg
            back.isUserInteractionEnabled = false
            addSubview(back)
            layer.addSublayer(fade)
            addSubview(content)
        }
        for content in [now, other] {
            big.addSubview(content.chapter)
            big.addSubview(content.plan)
            small.addSubview(content.small)
            content.chapter.addAction(UIAction { [weak self] _ in self?.onChapter?() }, for: .touchUpInside)
            content.plan.addAction(UIAction { [weak self] _ in self?.onPlan?() }, for: .touchUpInside)
        }
        textButton.backgroundColor = Theme.pale
        textButton.layer.cornerRadius = 18
        textButton.setTitle("가", for: .normal)
        textButton.setTitleColor(Theme.ink, for: .normal)
        textButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        textButton.accessibilityLabel = "글자와 화면"
        textButton.showsLargeContentViewer = true
        textButton.largeContentTitle = "글자와 화면"
        textButton.addInteraction(UILargeContentViewerInteraction())
        big.addSubview(textButton)
        apply()
    }
    required init?(coder: NSCoder) { fatalError() }

    func layout(width: CGFloat, safeTop top: CGFloat) {
        safeTop = top
        frame = CGRect(x: 0, y: 0, width: width, height: top + 66)
        for content in [big, small] { content.frame = bounds }
        // 큰 머리: 106까지 바탕, 128까지 옅어짐. 작은 머리: 86, 108 (안전 영역 62 화면)
        bigBack.frame = CGRect(x: 0, y: 0, width: width, height: top + 44)
        smallBack.frame = CGRect(x: 0, y: 0, width: width, height: top + 24)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bigFade.frame = CGRect(x: 0, y: top + 44, width: width, height: 22)
        smallFade.frame = CGRect(x: 0, y: top + 24, width: width, height: 22)
        for fade in [bigFade, smallFade] {
            fade.colors = [Theme.bg, Theme.bg.withAlphaComponent(0)].map { $0.resolvedColor(with: traitCollection).cgColor }
        }
        CATransaction.commit()
        textButton.bounds = CGRect(x: 0, y: 0, width: 36, height: 36)
        textButton.center = CGPoint(x: width - 38, y: top + 22)
    }

    /// 지금 장의 머리. 넘기는 중이면 옆 장의 것(neighbor)이 progress만큼 나타난다.
    func show(_ info: HeadInfo, neighbor: HeadInfo? = nil, progress: CGFloat = 0) {
        now.set(info, width: bounds.width, safeTop: safeTop, traits: traitCollection)
        other.set(neighbor ?? info, width: bounds.width, safeTop: safeTop, traits: traitCollection)
        blend = neighbor == nil ? 0 : progress
        applyBlend()
    }

    func hold(_ fraction: Double) { [now, other].forEach { $0.hold(fraction) } }
    func release() { [now, other].forEach { $0.release() } }

    var title: String? { now.info?.title }
    var planTitle: String? { now.info?.header?.title }

    private func applyBlend() {
        // 앞 제목이 먼저 옅어지고 새 제목이 뒤따라 나타난다(겹쳐 비치지 않게)
        let out = max(0, 1 - blend * 2), into = max(0, blend * 2 - 1)
        for (content, alpha) in [(now, out), (other, into)] {
            content.chapter.alpha = alpha
            content.plan.alpha = alpha
            content.small.alpha = alpha
            let readable = alpha > 0.5
            content.chapter.accessibilityElementsHidden = !readable
            content.plan.accessibilityElementsHidden = !readable
            content.small.accessibilityElementsHidden = !readable
        }
    }

    /// 읽는 동안에는 작은 한 줄만("산뜻")
    func setCompact(_ value: Bool) {
        guard value != compact else { return }
        compact = value
        Motion.brisk.run { self.apply() }
    }

    private func apply() {
        for view in [bigBack, big] { view.alpha = compact ? 0 : 1 }
        for view in [smallBack, small] { view.alpha = compact ? 1 : 0 }
        bigFade.opacity = compact ? 0 : 1
        smallFade.opacity = compact ? 1 : 0
        big.accessibilityElementsHidden = compact
        small.accessibilityElementsHidden = !compact
    }

    /// 단추가 아닌 곳은 뒤의 본문이 받는다
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if compact { return false }
        return [now.chapter, now.plan, textButton].contains { !$0.isHidden && $0.alpha > 0.5 && $0.point(inside: convert(point, to: $0), with: event) }
    }
}
