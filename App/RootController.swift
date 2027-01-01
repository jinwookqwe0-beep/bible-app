import UIKit

/// 껍데기: 탭 셋과 아래 막대. 탭 화면은 없애지 않고 숨겨서 읽던 자리가 남는다.
final class RootController: UIViewController {
    let model: AppModel
    let reader: ReaderController
    let bar = TabBarView(frame: .zero)
    let plan: PlanController
    private let screens: [UIViewController]
    private let note = BubbleView(frame: .zero)
    private(set) var currentTab = Tab.plan
    private(set) var barHidden = false
    private(set) var sheet: SheetView?
    private var toldStoreProblem = false

    init(model: AppModel) {
        self.model = model
        reader = ReaderController(model: model)
        plan = PlanController(model: model)
        screens = [plan, reader, TitleController("메모")]
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        for (i, screen) in screens.enumerated() {
            addChild(screen)
            screen.view.frame = view.bounds
            screen.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            screen.view.isHidden = i != currentTab.rawValue
            view.addSubview(screen.view)
            screen.didMove(toParent: self)
        }
        view.addSubview(bar)
        view.addSubview(note)
        bar.onSelect = { [weak self] in self?.select($0) }
        bar.onSearch = { [weak self] in self?.openSearch() }
        reader.onBarHidden = { [weak self] in
            if self?.currentTab == .bible { self?.setBarHidden($0) }
        }
        reader.onSearch = { [weak self] in self?.openSearch() }
        reader.onText = { [weak self] in self?.openSettings() }
        reader.onPlan = { [weak self] in self?.select(.plan) }
        reader.onFinished = { [weak self] in self?.showPlanFromLeft() }
        plan.onRead = { [weak self] in self?.openText($0, plan: true) }
        plan.onBook = { [weak self] _ in self?.openSearch() }
        plan.onSettings = { [weak self] in self?.openSettings() }
    }

    /// 본문을 여는 길은 이것 하나: 통독 단추와 오늘 장 칸(plan), 고르기·찾기·메모의 "본문 열기"(자유).
    func openText(_ chapter: ChapterRef, verse: Int? = nil, plan: Bool = false) {
        reader.open(chapter, verse: verse, mode: plan ? .plan : .free)
        if !plan { model.remember(chapter) }
        select(.bible)
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        applyAppearance()
    }

    /// "화면: 밝게/어둡게/아이폰대로". 시연의 -theme이 있으면 그것이 먼저다.
    func applyAppearance() {
        guard Launch.value("-theme") == nil else { return }
        let style: UIUserInterfaceStyle
        switch model.appearance {
        case .light: style = .light
        case .dark: style = .dark
        case .system: style = .unspecified
        }
        view.window?.overrideUserInterfaceStyle = style
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let shift = bar.transform
        bar.transform = .identity
        bar.frame = CGRect(x: 0, y: view.bounds.height - TabBarView.height, width: view.bounds.width, height: TabBarView.height)
        bar.transform = shift
    }

    /// 기록에 문제가 있으면 첫 화면에서 한 번 알린다
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !toldStoreProblem else { return }
        toldStoreProblem = true
        let text: String
        switch model.store?.status {
        case nil: text = ReaderController.noStore
        case .restoredBroken?: text = "기록 파일이 깨져 있어 사본에서 되살렸어요. 최근에 한 것이 빠졌을 수 있어요. 깨진 파일은 따로 남겼어요."
        case .lost(let kept)?: text = "기록을 되살리지 못해 빈 상태로 시작해요." + (kept == nil ? "" : " 깨진 파일은 따로 남겼어요.")
        default: return
        }
        note.show(text, at: CGPoint(x: 26, y: view.safeAreaInsets.top + 60), width: view.bounds.width - 52)
        UIAccessibility.post(notification: .announcement, argument: text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.note.isHidden = true }
    }

    func select(_ next: Tab) {
        note.isHidden = true
        guard next != currentTab else {
            if next == .plan { plan.goToday() }
            return
        }
        if currentTab == .bible { leaveReader() }
        if currentTab == .plan { plan.didHide() }
        if next == .plan { plan.willShow(.tab) }
        for screen in screens {      // 밀고 들어오는 중에 눌러도 화면이 밀린 채 남지 않게
            screen.view.layer.removeAllAnimations()
            screen.view.transform = .identity
        }
        screens[currentTab.rawValue].view.isHidden = true
        screens[next.rawValue].view.isHidden = false
        currentTab = next
        bar.select(next, animated: true)
        if next == .bible { reader.showChrome() } else { setBarHidden(false) }
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    private func leaveReader() {
        reader.putAway()
        reader.releaseEnd()
        reader.saveVerse()
    }

    /// 오늘 몫을 다 읽음: 통독 화면이 왼쪽에서 밀고 들어온다
    private func showPlanFromLeft() {
        guard currentTab == .bible else { return }
        if Theme.reduceMotion { return select(.plan) }
        let incoming: UIView = plan.view, reading: UIView = screens[Tab.bible.rawValue].view
        let width = view.bounds.width
        currentTab = .plan
        // 시안 shove: 숨어 있던 막대는 아래에서 올라오지 않고 통독 화면과 함께 옆에서 들어온다
        let carried = barHidden
        bar.select(.plan, animated: !carried)
        UIView.performWithoutAnimation { setBarHidden(false) }
        if carried { bar.transform = CGAffineTransform(translationX: -width, y: 0) }
        incoming.transform = CGAffineTransform(translationX: -width, y: 0)
        incoming.isHidden = false
        plan.willShow(.slide)
        Motion.calm.run(fromCurrent: false, {
            incoming.transform = .identity
            self.bar.transform = .identity
            reading.transform = CGAffineTransform(translationX: width, y: 0)
        }, done: { _ in
            incoming.transform = .identity
            reading.transform = .identity
            reading.isHidden = self.currentTab != .bible
            self.reader.releaseEnd()
            self.reader.saveVerse()
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        })
    }

    /// 글자와 화면. 874 화면에서 506부터.
    func openSettings() {
        reader.holdPlace()
        let content = SettingsView(model: model, credit: model.scripture?.credit ?? "")
        content.onChange = { [weak self] in
            self?.applyAppearance()
            self?.reader.retype()
        }
        let sheet = SheetView.present(content, in: view, height: min(SettingsView.height, view.bounds.height - view.safeAreaInsets.top), dim: 0.12)
        sheet.onClose = { [weak self] in self?.reader.releasePlace() }
        self.sheet = sheet
    }

    /// 막대 숨기기와 보이기("산뜻"). 읽는 화면 아래의 옅어짐도 함께 바뀐다.
    func setBarHidden(_ hidden: Bool) {
        guard hidden != barHidden else { return }
        barHidden = hidden
        reader.barHidden = hidden
        bar.isUserInteractionEnabled = !hidden
        bar.accessibilityElementsHidden = hidden
        Motion.brisk.run {
            self.bar.alpha = hidden ? 0 : 1
            if !Theme.reduceMotion { self.bar.transform = hidden ? CGAffineTransform(translationX: 0, y: TabBarView.height) : .identity }
        }
    }

    /// 찾기: 이번 묶음에서는 빈 창
    func openSearch() {
        let content = UIView()
        let close = RoundButton(.close, label: "닫기", radius: 22, iconSize: 17)
        content.addSubview(close)
        close.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            close.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            close.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            close.widthAnchor.constraint(equalToConstant: 44), close.heightAnchor.constraint(equalToConstant: 44),
        ])
        let sheet = SheetView.present(content, in: view)
        close.addAction(UIAction { [weak sheet] _ in sheet?.close() }, for: .touchUpInside)
        self.sheet = sheet
    }
}

/// 메모 탭: 아직은 제목만
final class TitleController: UIViewController {
    private let label: UILabel

    init(_ title: String) {
        label = TextStyle.big.label(title, color: Theme.ink, zoom: Theme.scale)
        label.accessibilityTraits = .header
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        view.addSubview(label)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        label.sizeToFit()
        // 시안: 안전 영역 62 화면에서 가운데 y 84
        label.center = CGPoint(x: 20 + label.bounds.width / 2, y: view.safeAreaInsets.top + 22)
    }
}
