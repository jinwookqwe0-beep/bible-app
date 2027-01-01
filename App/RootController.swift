import UIKit

/// 껍데기: 탭 셋과 아래 막대. 탭 화면은 없애지 않고 숨겨서 읽던 자리가 남는다.
final class RootController: UIViewController {
    let model: AppModel
    let reader: ReaderController
    let bar = TabBarView(frame: .zero)
    let plan: PlanController
    let memoTab: MemoController
    private let screens: [UIViewController]
    private let note = BubbleView(frame: .zero)
    private(set) var currentTab = Tab.plan
    private(set) var barHidden = false
    var sheet: SheetView?
    weak var backupPage: BackupPage?
    weak var restorePage: SheetPage?
    weak var restoreToast: ToastView?
    private(set) var find: FindView?
    private(set) var panel: SettingsPanel?      // 설정 창의 첫 화면
    private(set) var textSheet: SheetView?      // 설정 위에 하나 더 올린 글자와 화면
    private(set) var position: PositionView?    // 읽은 곳을 고르는 화면
    let files = FilePicker()
    private(set) var findSeconds = 0.0      // 고르기 창을 만드는 데 걸린 시간(시연)
    private(set) var findParts = ""
    /// 장 칸 길게 누르기: 고르기 창 안의 띠와 통독 화면의 띠
    private(set) lazy var pickerMenu = ChipMenu(model: model) { [weak self] in self?.find }
    private lazy var planMenu = ChipMenu(model: model) { [weak self] in self?.view }
    private var toldStoreProblem = false

    init(model: AppModel) {
        self.model = model
        reader = ReaderController(model: model)
        plan = PlanController(model: model)
        memoTab = MemoController(model: model)
        screens = [plan, reader, memoTab]
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        plan.menu = planMenu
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
        memoTab.attach(to: view)          // 메모 창은 막대 위에 뜬다
        memoTab.onRead = { [weak self] in self?.openText(ChapterRef($0.book, $0.chapter), verse: $0.verse) }
        memoTab.onBible = { [weak self] in self?.select(.bible) }
        memoTab.host.onOpenBody = memoTab.onRead
        memoTab.host.onFail = { [weak self] in self?.showNote($0) }
        memoTab.host.overlay.onBody = { [weak self] in self?.continueInBody() }
        bar.onSelect = { [weak self] in self?.select($0) }
        bar.onSearch = { [weak self] in self?.openSearch() }
        reader.onBarHidden = { [weak self] in
            if self?.currentTab == .bible { self?.setBarHidden($0) }
        }
        reader.onSearch = { [weak self] in self?.openSearch() }
        reader.onText = { [weak self] in self?.openTextSettings() }
        reader.onPlan = { [weak self] in self?.select(.plan) }
        reader.onFinished = { [weak self] in self?.showPlanFromLeft() }
        plan.onRead = { [weak self] in self?.openText($0, plan: true) }
        plan.onBook = { [weak self] in self?.openSearch(book: $0) }
        plan.onSettings = { [weak self] in self?.openSettings() }
        NotificationCenter.default.addObserver(self, selector: #selector(dropStaleUndo), name: .modelChanged, object: model)
        model.onReopen = { [weak self] in
            self?.note.isHidden = true      // "열지 못해" 안내는 치우고, 새로 알릴 것이 있으면 다시 띄운다
            self?.tellStoreProblem()
        }
        // 기록이 하나도 없는 첫 실행에만. 그 밖에는 지난 때를 적어 두어 나중에도 안 나온다.
        if model.startedAt == nil {
            if model.store?.status == .firstRun {
                openPosition(fix: false)
            } else {
                model.startedAt = model.store?.now ?? Int(Date().timeIntervalSince1970 * 1000)
            }
        }
    }

    /// 본문을 여는 길은 이것 하나: 통독 단추와 오늘 장 칸(plan), 고르기·찾기·메모의 "본문 열기"(자유).
    func openText(_ chapter: ChapterRef, verse: Int? = nil, fromTop: Bool = false, plan: Bool = false) {
        guard reader.open(chapter, verse: verse, fromTop: fromTop, mode: plan ? .plan : .free) else { return }
        if !plan { model.remember(chapter) }
        select(.bible)
    }

    /// 메모 탭에서 "이어 쓰기" 뒤의 "본문 보기": 저장하고, 성경 탭을 그 절로 열고, 읽는 화면이 이어 쓴다.
    func continueInBody() {
        // 읽는 화면에서 쓰던 메모를 먼저 닫는다. 넘겨받은 뒤에 멈추면 글을 잃는다.
        Trace.log("continueInBody 시작 tab=\(currentTab) writing=\(memoTab.host.isWriting)")
        defer { Trace.log("continueInBody 끝 tab=\(currentTab) reader쓰는중=\(reader.memos.isWriting)") }
        guard reader.leaveMemo() else { Trace.log("continueInBody: leaveMemo 거절"); return }
        guard let handed = memoTab.host.handOff() else { Trace.log("continueInBody: handOff 없음"); return }
        guard let first = handed.draft.refs.first else { Trace.log("continueInBody: 절 없음"); return }
        openText(ChapterRef(first.book, first.chapter), verse: first.verse)
        reader.view.layoutIfNeeded()
        reader.memos.adopt(handed.draft, text: handed.text, range: handed.range)
        memoTab.host.overlay.dismissNow()     // 이어받은 뒤에 치워야 자판이 안 내려간다
    }

    /// 창 위에도 보이는 안내
    func showNote(_ text: String) {
        view.bringSubviewToFront(note)
        note.show(text, at: CGPoint(x: 26, y: view.safeAreaInsets.top + 60), width: view.bounds.width - 52)
        UIAccessibility.post(notification: .announcement, argument: text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.note.isHidden = true }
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
        tellStoreProblem()
    }

    private func tellStoreProblem() {
        let text: String
        switch model.store?.status {
        case nil: text = ReaderController.noStore
        case .restoredBroken?: text = "기록 파일이 깨져 있어 사본에서 되살렸어요. 최근에 한 것이 빠졌을 수 있어요. 깨진 파일은 따로 남겼어요."
        case .restoredMissing?: text = "기록 파일이 없어 사본에서 되살렸어요. 최근에 한 것이 빠졌을 수 있어요."
        case .lost(let kept)?: text = "기록을 되살리지 못해 빈 상태로 시작해요." + (kept == nil ? "" : " 깨진 파일은 따로 남겼어요.")
        default: return
        }
        note.show(text, at: CGPoint(x: 26, y: view.safeAreaInsets.top + 60), width: view.bounds.width - 52)
        UIAccessibility.post(notification: .announcement, argument: text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.note.isHidden = true }
    }

    func select(_ next: Tab) {
        Trace.log("select \(currentTab) -> \(next)\(next == currentTab ? " (같은 탭)" : "")")
        if next == .memo { Trace.log("  부른 곳 " + Trace.callers) }
        note.isHidden = true
        guard next != currentTab else {
            if next == .plan { plan.goToday() }
            return
        }
        if currentTab == .bible { leaveReader(); settleToasts() }
        if currentTab == .plan { plan.didHide() }
        if currentTab == .memo { memoTab.leave() }
        if next == .plan { plan.willShow(.tab) }
        if next == .memo { memoTab.willShow() }
        for screen in screens {      // 밀고 들어오는 중에 눌러도 화면이 밀린 채 남지 않게
            screen.view.layer.removeAllAnimations()
            screen.view.transform = .identity
        }
        screens[currentTab.rawValue].view.isHidden = true
        screens[next.rawValue].view.isHidden = false
        currentTab = next
        bar.select(next, animated: true)
        if next == .bible { reader.showChrome(); reader.placeToasts() } else { setBarHidden(false) }
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    /// 창 위의 띠를 제자리로(성경 탭에서는 절 메뉴를 피해 올라가 있다)
    private func settleToasts() {
        for case let toast as ToastView in view.subviews { toast.center.y = view.bounds.height - 127 }
    }

    private func leaveReader() {
        reader.putAway()
        reader.releaseEnd()
        reader.saveVerse()
    }

    /// 오늘 몫을 다 읽음: 통독 화면이 왼쪽에서 밀고 들어온다
    private func showPlanFromLeft() {
        Trace.log("showPlanFromLeft tab=\(currentTab)")
        guard currentTab == .bible else { return }
        // 읽는 화면에 뜬 띠(비운 메모, 한 줄)는 숨는 화면에 두지 않는다
        for case let toast as ToastView in reader.view.subviews { toast.move(to: view) }
        settleToasts()
        if Theme.reduceMotion {
            UIView.transition(with: view, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                UIView.performWithoutAnimation { self.select(.plan) }
            }
            return
        }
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

    /// 설정. 874 화면에서 318부터.
    func openSettings() {
        guard sheet?.isOpen != true else { return }
        let content = SettingsPanel(model: model)
        let sheet = SheetView.present(content, in: view, height: SettingsPanel.height)
        content.onClose = { [weak sheet] in sheet?.close() }
        content.onFail = { [weak self] in self?.showNote($0) }
        content.position.addAction(UIAction { [weak self] _ in self?.openPosition(fix: true) }, for: .touchUpInside)
        content.text.addAction(UIAction { [weak self] _ in self?.openTextSettings() }, for: .touchUpInside)
        content.info.addAction(UIAction { [weak self] _ in self?.openInfo() }, for: .touchUpInside)
        content.backup.addAction(UIAction { [weak self] _ in self?.openBackup() }, for: .touchUpInside)
        sheet.onClose = { [weak self] in self?.panel = nil }
        self.sheet = sheet
        panel = content
    }

    /// 본문과 글꼴 정보: 설정 창 안의 다음 화면
    func openInfo() {
        guard let sheet, panel != nil else { return }
        let page = InfoPage(model: model)
        page.onBack = { [weak sheet] in sheet?.pop() }
        page.onClose = { [weak sheet] in sheet?.close() }
        page.onResize = { [weak self, weak sheet, weak page] in
            guard let self, let page, sheet?.current === page else { return }
            sheet?.resize(page.fitHeight(self.view.bounds.width))
        }
        page.onFile = { [weak self] in
            guard let self else { return }
            self.files.open([.json], from: self) { [weak self] in self?.changeText($0) }
        }
        page.onLicense = { [weak self, weak sheet, weak page] in
            guard let self, let page else { return }
            let next = LicensePage()
            next.onBack = { [weak sheet] in sheet?.pop() }
            next.onClose = { [weak sheet] in sheet?.close() }
            sheet?.push(next, height: page.fitHeight(self.view.bounds.width))
        }
        sheet.push(page, height: page.fitHeight(view.bounds.width))
    }

    /// 정보 화면에서 고른 파일을 본문으로. 실패하면 쓰던 본문은 그대로다.
    func changeText(_ url: URL) {
        model.install(from: url) { [weak self] why in
            guard let self else { return }
            if let why { self.showNote("본문 파일을 읽지 못했어요. \(why)") }
            else { ToastView.show("본문을 바꿨어요", in: self.view) }
        }
    }

    /// 읽은 곳 고르기. fix면 설정 창 위에 아래에서 올라오고, 처음 켰을 때는 바로 덮는다.
    func openPosition(fix: Bool) {
        guard position == nil else { return }
        let content = PositionView(model: model, fix: fix)
        content.frame = view.bounds
        content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        content.onClose = { [weak self] in self?.closePosition() }
        content.onDone = { [weak self] in self?.start(through: $0, fix: fix) }
        content.onRestore = { [weak self] in self?.pickBackup() }
        view.addSubview(content)
        position = content
        sheet?.accessibilityElementsHidden = true       // 덮인 설정 창은 읽지 않는다
        guard fix else { return }
        content.layoutIfNeeded()
        if Theme.reduceMotion { content.alpha = 0 } else { content.transform = CGAffineTransform(translationX: 0, y: view.bounds.height) }
        Motion.sheet.run { content.alpha = 1; content.transform = .identity }
        UIAccessibility.post(notification: .screenChanged, argument: content)
    }

    private func closePosition() {
        guard let content = position else { return }
        position = nil
        sheet?.accessibilityElementsHidden = false
        content.isUserInteractionEnabled = false
        Motion.sheet.run({
            if Theme.reduceMotion { content.alpha = 0 } else { content.transform = CGAffineTransform(translationX: 0, y: self.view.bounds.height) }
        }, done: { _ in
            content.removeFromSuperview()
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        })
    }

    /// 고른 곳을 저장하고 통독이 오른쪽에서 들어온다
    private func start(through: ChapterRef?, fix: Bool) {
        guard position != nil else { return }
        plan.didHide()          // 덮인 채로는 다시 그리지 않고, 들어올 때 새 모양으로
        var undo: Store.ReadUndo?
        do { try model.write { undo = try $0.correctPosition(through: through) } }
        catch {
            plan.willShow(.tab)
            return showNote("저장하지 못했어요")
        }
        if fix && undo?.reads.isEmpty != false {
            plan.willShow(.tab)
            return closePosition()
        }
        if !fix {
            if let first = Position.next(after: through) { reader.open(first) }     // 성경 탭도 같은 자리
            model.startedAt = model.store?.now
        }
        sheet?.remove()         // 덮여 있어 안 보인다
        enterPlan { [weak self] in
            guard let self, fix, let undo else { return }
            ToastView.show("읽은 곳을 바꿨어요", in: self.view) { [weak self] in
                do { try self?.model.write { try $0.undo(undo) } }
                catch { self?.showNote("저장하지 못했어요"); return false }
                return true
            }
        }
    }

    /// 덮은 화면이 왼쪽으로 나가고 통독이 오른쪽에서 "차분"하게 들어온다
    func enterPlan(done: @escaping () -> Void) {
        guard let content = position else { return }
        position = nil
        content.isUserInteractionEnabled = false
        plan.redraw()
        plan.willShow(.slide)
        let width = view.bounds.width
        let incoming: [UIView] = [plan.view, bar]
        if !Theme.reduceMotion { incoming.forEach { $0.transform = CGAffineTransform(translationX: width, y: 0) } }
        Motion.calm.run(fromCurrent: false, {
            incoming.forEach { $0.transform = .identity }
            if Theme.reduceMotion { content.alpha = 0 } else { content.transform = CGAffineTransform(translationX: -width, y: 0) }
        }, done: { _ in
            content.removeFromSuperview()
            UIAccessibility.post(notification: .screenChanged, argument: nil)
            done()
        })
    }

    /// 글자와 화면. 874 화면에서 506부터. 설정에서 열면 설정 창 위에 하나 더 올린다.
    func openTextSettings() {
        reader.holdPlace()
        let content = SettingsView(model: model, credit: model.scripture?.credit ?? "")
        content.onChange = { [weak self] in
            self?.applyAppearance()
            self?.reader.retype()
            self?.panel?.refresh()
        }
        let sheet = SheetView.present(content, in: view, height: min(SettingsView.height, view.bounds.height - view.safeAreaInsets.top), dim: 0.12)
        let under = panel == nil ? nil : self.sheet
        under?.accessibilityElementsHidden = true
        sheet.onClose = { [weak self, weak under] in
            under?.accessibilityElementsHidden = false
            self?.reader.releasePlace()
        }
        if under == nil { self.sheet = sheet } else { textSheet = sheet }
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

    /// 권·장 고르기와 찾기. book은 통독의 권 줄로 열 때.
    func openSearch(book: Int? = nil) {
        guard find == nil || sheet?.isOpen != true else { return }     // 두 번 눌러도 창 하나
        let start = CFAbsoluteTimeGetCurrent()
        reader.holdPlace()
        let held = CFAbsoluteTimeGetCurrent()
        let content = FindView(model: model, menu: pickerMenu, book: book)
        let made = CFAbsoluteTimeGetCurrent()
        let sheet = SheetView.present(content, in: view)
        findParts = String(format: "붙잡기 %.0f, 만들기 %.0f, 올리기 %.0f", (held - start) * 1000, (made - held) * 1000,
                           (CFAbsoluteTimeGetCurrent() - made) * 1000)
        content.onPick = { [weak self] chapter, verse, fromTop in
            guard let self else { return }
            // 지금 열린 바로 그 장을 다시 고르면 창만 닫는다(통독/자유와 스크롤 자리 그대로)
            if chapter == self.model.lastPlace && verse == nil && !fromTop {
                self.select(.bible)
            } else {
                self.openText(chapter, verse: verse, fromTop: fromTop)
            }
        }
        // 장을 골라 닫을 때는 "차분"(움직임 6), 닫기 단추는 기본 창
        content.onClose = { [weak sheet, weak content] in sheet?.close(motion: content?.chosen == true ? .calm : .sheet) }
        sheet.onClose = { [weak self] in
            self?.find = nil
            self?.reader.releasePlace()
        }
        self.sheet = sheet
        find = content
        findSeconds = CFAbsoluteTimeGetCurrent() - start
    }
}
