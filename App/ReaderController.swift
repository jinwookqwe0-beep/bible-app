import UIKit
import UniformTypeIdentifiers

/// 장을 옆으로 넘기는 칸. 화면 읽어 주기의 세 손가락 옆 쓸기도 여기서 받는다.
final class PagingView: UIView {
    var onScroll: ((Int) -> Bool)?
    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        switch direction {
        case .left: return onScroll?(1) ?? false
        case .right: return onScroll?(-1) ?? false
        default: return false
        }
    }
}

/// 읽는 화면(성경 탭). 진짜 손짓과 시연의 손짓이 같은 함수(tapText, beginDrag·drag·endDrag, fingerScroll)를 지난다.
final class ReaderController: UIViewController, UIGestureRecognizerDelegate {
    private let pager = PagingView()
    private let strip = UIView()
    private var pages = [ChapterView(), ChapterView(), ChapterView()]     // 앞, 지금, 뒤
    private var current: ChapterView { pages[1] }
    var scroll: UIScrollView { current.scroll }
    var page: PageView { current.page }
    var end: EndView { current.end }
    let head = HeadView(frame: .zero)
    private let bottomFade = CAGradientLayer()
    private var trayBottom: NSLayoutConstraint!
    let tray = TrayView(frame: .zero)
    let painted = PaintedBar(frame: .zero)
    let lineEditor = LineEditor(frame: .zero)
    let bubble = BubbleView(frame: .zero)
    private(set) lazy var memos = MemoHost(model: model, host: view)
    var memo: MemoOverlay { memos.overlay }
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    let missing = MissingTextView(frame: .zero)
    let model: AppModel
    private var store: Store? { model.store }
    private(set) var selection = VerseSelection()
    private var builtFor = CGRect.zero    // 크기와 안전 영역 위
    var onBarHidden: ((Bool) -> Void)?    // 읽어 내려가거나, 뜬 것이 있으면 막대를 감춘다
    var onText: (() -> Void)?             // "가"
    var onSearch: (() -> Void)?           // 권·장 알약
    var onPlan: (() -> Void)?             // "오늘 통독"
    var onFinished: (() -> Void)?         // "통독으로"
    var barHidden = false { didSet { layoutBottomFade() } }
    /// "-memo plain"이면 카드 없이 창이 올라온다
    private let lift = Launch.value("-memo") != "plain"

    // 넘기기
    let pan = UIPanGestureRecognizer()
    private var offset: CGFloat = 0       // 지금 장이 밀린 거리
    private var dragBase: CGFloat = 0
    private(set) var animating = false
    private var generation = 0
    private var link: CADisplayLink?
    private var track: (from: HeadInfo, to: HeadInfo, shift: CGFloat)?
    private var pending: DispatchWorkItem?      // 읽음을 누른 뒤 넘어가기까지
    // 막대와 머리
    private var hide = ScrollHide()
    private var lineBubble = false        // bubble에 한 줄이 떠 있는지(안내는 아니다)
    private var bubbleRef: Ref?
    // 칠한 바로 뒤
    private(set) var paintedOpen = false
    private var paintedChosen: [Ref] = []
    private var paintedNew: [Ref] = []
    private var paintedScroll = ScrollHide()
    private var paintedWork: DispatchWorkItem?
    // 한 줄과 본문 보기
    private var lineRef: Ref?
    private var ticket = 0                // 옆 장 배치 요청 번호
    private(set) var turnMain = 0.0       // 넘기며 화면 스레드에서 장을 바꾼 가장 긴 ms(시연에서 적는다)
    private(set) var aheadMain = 0.0      // 밖에서 만든 옆 장을 담는 데 화면 스레드가 쓴 가장 긴 ms(시연에서 적는다)
    private var halfReturn: CGFloat?      // 본문 보기 전의 스크롤 자리
    private weak var lineToast: ToastView?      // "한 줄을 지웠어요" 띠와 그 절
    private var lineToastRef: Ref?
    private var wasFloating = false
    // 읽던 자리
    private var held: (anchor: ReadAnchor, screenY: CGFloat)?
    private var needsRestore = true       // 다시 켰을 때 한 번
    private var wanted: Int?              // 열면서 보일 절

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        pager.clipsToBounds = true      // 통독 화면이 밀고 들어올 때 앞 장이 덮지 않게
        pager.addSubview(strip)
        for chapterView in pages {
            strip.addSubview(chapterView)
            chapterView.page.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
            chapterView.page.onActivate = { [weak self, weak chapterView] n in
                if chapterView === self?.current { self?.activate(n) }
            }
            chapterView.page.onMark = { [weak self, weak chapterView] n, kind in
                if chapterView === self?.current { self?.openMark(n, kind) }
            }
            chapterView.page.lineText = { [weak self, weak chapterView] n in
                chapterView?.chapter.flatMap { self?.store?.line(Ref($0.book, $0.chapter, n)) }
            }
            chapterView.onFingerScroll = { [weak self] view, from, to in self?.fingerScrolled(view, from, to) }
            chapterView.onStopped = { [weak self] view in
                guard view === self?.current else { return }
                if self?.lineEditor.isOpen == false && self?.memos.isOpen == false { view.trim() }
                self?.saveVerse()
            }
            chapterView.end.onRead = { [weak self] in self?.read() }
            chapterView.end.onUndo = { [weak self] in self?.undoRead() }
            chapterView.end.onGo = { [weak self] in self?.press(go: $0) }
            chapterView.scroll.panGestureRecognizer.require(toFail: pan)     // 옆으로 끌기 시작하면 세로는 안 움직인다
        }
        pan.addTarget(self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        pager.addGestureRecognizer(pan)
        pager.onScroll = { [weak self] step in self?.step(step) ?? false }

        head.onChapter = { [weak self] in self?.onSearch?() }
        head.onPlan = { [weak self] in self?.onPlan?() }
        head.textButton.addAction(UIAction { [weak self] _ in self?.onText?() }, for: .touchUpInside)

        tray.isHidden = true

        view.addSubview(pager)
        view.layer.addSublayer(bottomFade)      // 절 메뉴·말풍선·메모 창보다 뒤
        view.addSubview(head)
        missing.isHidden = true
        missing.pickButton.addAction(UIAction { [weak self] _ in self?.pickText() }, for: .touchUpInside)
        view.addSubview(missing)
        view.addSubview(bubble)     // 안내를 띄울 때 showNote가 맨 앞으로 올린다
        view.addSubview(tray)
        painted.isHidden = true
        view.addSubview(painted)
        view.addSubview(lineEditor)
        view.addSubview(memo)
        tray.translatesAutoresizingMaskIntoConstraints = false     // 높이는 안의 단추가 정한다
        trayBottom = tray.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -28)
        NSLayoutConstraint.activate([
            trayBottom,
            tray.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            tray.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
        ])

        tray.closeButton.addAction(UIAction { [weak self] _ in self?.clearSelection() }, for: .touchUpInside)
        tray.paintButton.addAction(UIAction { [weak self] _ in self?.paint() }, for: .touchUpInside)
        tray.memoButton.addAction(UIAction { [weak self] _ in self?.newMemo() }, for: .touchUpInside)
        tray.copyButton.addAction(UIAction { [weak self] _ in self?.copyVerses() }, for: .touchUpInside)
        tray.lineButton.addAction(UIAction { [weak self] _ in self?.lineFromTray() }, for: .touchUpInside)
        painted.undoButton.addAction(UIAction { [weak self] _ in self?.undoPaint() }, for: .touchUpInside)
        painted.lineButton.addAction(UIAction { [weak self] _ in self?.lineFromPainted() }, for: .touchUpInside)
        bubble.editButton.addAction(UIAction { [weak self] _ in self?.editBubble() }, for: .touchUpInside)
        bubble.deleteButton.addAction(UIAction { [weak self] _ in self?.deleteBubble() }, for: .touchUpInside)
        lineEditor.onEnd = { [weak self] text in self?.saveLine(text) ?? true }
        lineEditor.onClosed = { [weak self] in
            self?.lineRef = nil
            self?.updateChrome()
        }
        memos.onChange = { [weak self] in self?.updateChrome() }
        memos.onClosed = { [weak self] in self?.clearSelection() }
        memos.onOpenBody = { [weak self] ref in self?.open(ChapterRef(ref.book, ref.chapter), verse: ref.verse) }
        memos.onFail = { [weak self] in self?.showNote($0) }
        memo.onHalf = { [weak self] in self?.half($0) }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(resigning), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(changed), name: .modelChanged, object: model)
        center.addObserver(self, selector: #selector(voiceOverChanged), name: UIAccessibility.voiceOverStatusDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardMoved(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)

        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) {
            (self: ReaderController, _: UITraitCollection) in
            self.builtFor = .zero
            self.view.setNeedsLayout()
        }
    }

    static let noStore = "기록을 열지 못해 저장할 수 없어요. 기존 기록 파일은 건드리지 않았어요."

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        placeToasts()       // 띠가 새로 떠도 여기로 온다
        let safe = view.safeAreaInsets, size = view.bounds.size
        pager.frame = view.bounds
        memo.frame = view.bounds
        lineEditor.frame = view.bounds
        if paintedOpen { placePainted() }
        missing.frame = view.bounds
        head.layout(width: size.width, safeTop: safe.top)
        layoutBottomFade()
        let key = CGRect(x: 0, y: safe.top, width: size.width, height: size.height)
        if key != builtFor && size.width > 0 {
            builtFor = key
            finishTurn()
            strip.frame = view.bounds
            arrange()
            rebuild()
        }
    }

    /// 앞·지금·뒤를 옆으로 나란히. 읽어 주기와 상태 막대 누르기는 지금 장만.
    private func arrange() {
        let size = view.bounds.size
        for (i, chapterView) in pages.enumerated() {
            chapterView.frame = CGRect(x: CGFloat(i - 1) * size.width, y: 0, width: size.width, height: size.height)
            chapterView.scroll.frame = chapterView.bounds
            chapterView.accessibilityElementsHidden = i != 1
            chapterView.scroll.scrollsToTop = i == 1
        }
    }

    /// 막대가 있으면 744~792에서 옅어지고 그 아래는 바탕색, 없으면 800~846(시안 read()의 두 모양)
    private func layoutBottomFade() {
        guard isViewLoaded else { return }
        let size = view.bounds.size, height: CGFloat = barHidden ? 74 : 130
        bottomFade.frame = CGRect(x: 0, y: size.height - height, width: size.width, height: height)
        bottomFade.locations = [0, NSNumber(value: Double((barHidden ? 46 : 48) / height)), 1]
        bottomFade.colors = [Theme.bg.withAlphaComponent(0), Theme.bg, Theme.bg].map { $0.resolvedColor(with: traitCollection).cgColor }
    }

    @objc private func changed() {
        if isViewLoaded && builtFor.width > 0 { rebuild() }
    }

    private var chapter: ChapterRef { model.lastPlace }
    private var bookName: String { Canon.books[chapter.book - 1].name }

    // MARK: 장 담기

    /// 본문을 여는 함수 하나. 다른 장은 맨 위에서, 지금 장이면 읽던 자리를 두고 방식만 바꾼다.
    /// verse가 있으면 그 절이 보이게 연다(본문을 아직 못 읽었으면 읽은 뒤에).
    /// fromTop: "처음부터" — 지금 열린 장이어도 맨 위로
    /// false면 쓰던 메모를 저장하지 못해 움직이지 않았다
    @discardableResult
    func open(_ chapter: ChapterRef, verse: Int? = nil, fromTop: Bool = false, mode: AppModel.ReadMode? = nil) -> Bool {
        // 다른 장으로 갈 때는 쓰던 메모 창을 먼저 저장하고 닫는다
        guard chapter == model.lastPlace || !isViewLoaded || leaveMemo() else { return false }
        putAway()
        let same = chapter == model.lastPlace, switched = mode != nil && mode != model.readMode
        if let mode { model.readMode = mode }
        if let verse {
            wanted = verse
            needsRestore = false
            held = nil
        } else if !same {
            wanted = nil
        }
        if same {
            guard isViewLoaded else { return true }
            if switched {           // 머리와 장 끝 단추가 달라진다
                finishTurn()
                rebuild()
            }
            if fromTop {
                current.setOffset(0)
                model.lastVerse = nil
            }
            showWanted()
            return true
        }
        model.lastPlace = chapter
        model.lastVerse = nil
        needsRestore = false
        held = nil
        guard isViewLoaded else { return true }
        finishTurn()
        pages.forEach { $0.forget() }
        hide.reset()
        closeLine()
        clearSelection()
        updateChrome()
        rebuild()
        return true
    }

    /// 기다리는 절이 있고 그 장이 놓여 있으면 그 자리로
    private func showWanted() {
        guard let verse = wanted, current.chapter == chapter, !page.verses.isEmpty else { return }
        // 본문에 없는 절이면 버린다. 남겨 두면 나중에 엉뚱한 절로 뛴다.
        guard page.verses.contains(where: { $0.number == verse }) else { wanted = nil; return }
        guard let p = page.point(ofVerse: verse) else { return }
        wanted = nil
        current.setOffset(clamped(p.y - view.safeAreaInsets.top - 100))
        saveVerse()
    }

    private var typeset: Typeset {
        Typeset(zoom: ReadSettings.zoom(size: model.fontSize, scale: Double(Theme.scale)),
                line: Double(model.lineHeight), perLine: model.versePerLine)
    }

    private func ending(_ c: ChapterRef) -> ChapterEnd {
        let none = Store.Today(chapters: [], unread: [], next: nil)
        return ChapterEnd(c, plan: model.readMode == .plan, today: store?.today() ?? none,
                          isRead: { store?.isRead($0) ?? false })
    }

    private func info(_ c: ChapterRef) -> HeadInfo {
        HeadInfo(title: Canon.title(c), header: ending(c).header, tone: Canon.group(of: c.book).tone)
    }

    private func load(_ chapterView: ChapterView, _ c: ChapterRef) {
        guard let content = model.scripture?.chapter(c) else {
            chapterView.forget()
            chapterView.isHidden = true
            return
        }
        chapterView.isHidden = false
        chapterView.show(c, content, records: store?.records ?? Records(),
                         highlighted: Set((store?.highlighted ?? []).filter { $0.book == c.book && $0.chapter == c.chapter }.map(\.verse)),
                         ending: ending(c), credit: model.scripture?.credit ?? "",
                         size: view.bounds.size, safeTop: view.safeAreaInsets.top, typeset: typeset)
    }

    /// 앞·뒤 장을 미리 담는다. again이면 이미 담은 것도 다시(기록·글자가 바뀜).
    /// 배치가 새로 필요하면 화면 스레드 밖에서 만든 뒤 담는다. now면(손가락이 먼저 옴) 그 자리에서.
    private func loadNeighbors(again: Bool = false, now: Bool = false) {
        guard model.scripture != nil else { return }
        for (i, step) in [(0, -1), (2, 1)] {
            if let c = Canon.neighbor(chapter, step) {
                if again || pages[i].chapter != c || (now && pages[i].awaiting != nil) {
                    if now { load(pages[i], c) } else { ahead(pages[i], c) }
                }
            } else {
                pages[i].forget()
                pages[i].isHidden = true
            }
        }
    }

    private func ahead(_ chapterView: ChapterView, _ c: ChapterRef) {
        guard let content = model.scripture?.chapter(c),
              let job = chapterView.page.layoutJob(c, content, marks: verseMarks(book: c.book, chapter: c.chapter, records: store?.records ?? Records()),
                                                   width: view.bounds.width, safeTop: view.safeAreaInsets.top, typeset: typeset)
        else { return load(chapterView, c) }
        ticket += 1
        let mine = ticket
        chapterView.awaiting = mine           // 담기 전까지 chapter는 그대로라 손가락이 먼저 오면 그 자리에서 만든다
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak chapterView] in
            let made = job()
            DispatchQueue.main.async {
                guard let self, let chapterView, chapterView.awaiting == mine else { return }
                let start = CACurrentMediaTime()
                chapterView.page.prepared = made
                self.load(chapterView, c)
                self.aheadMain = max(self.aheadMain, (CACurrentMediaTime() - start) * 1000)
            }
        }
    }

    /// 다음 장을 담아 둔 칸(시연에서 본다)
    var following: ChapterView { pages[2] }

    /// 본문이 있으면 장을, 없거나 잘못됐으면 그 화면을. 기록에서 칠과 표시를 읽어 다시 배치하고 그린다.
    func rebuild() {
        let content = model.scripture?.chapter(chapter)
        pages.forEach { $0.scroll.isHidden = content == nil }
        head.isHidden = content == nil
        switch model.textState {
        case .missing: missing.show(invalid: missingWhy != nil, why: missingWhy)    // 고른 파일이 잘못됐으면 그렇게 말한다
        case .invalid(let why): missing.show(invalid: true, why: missingWhy ?? why)
        case .loading, .ready: break
        }
        if case .missing = model.textState { missing.isHidden = false }
        else if case .invalid = model.textState { missing.isHidden = false }
        else { missing.isHidden = true }
        guard content != nil else { return }

        // 글자나 폭이 바뀌면 읽던 절을 그 자리에 둔다
        let reshaped = current.chapter == chapter && (page.typeset != typeset || page.bounds.width != view.bounds.width)
        let place = reshaped ? held ?? capture() : nil
        load(current, chapter)
        if let place { restore(place) } else if reshaped { current.setOffset(0) }
        if needsRestore {
            needsRestore = false
            if let verse = model.lastVerse?.verse(in: chapter), let y = page.y(of: ReadAnchor(verse: verse)) {
                // 그 줄이 큰 머리 바로 아래 첫 줄이 되게
                current.setOffset(clamped(y - (view.safeAreaInsets.top + 48 + CGFloat(page.metrics.lineHeight) * 0.7)))
            }
        }
        if track == nil { head.show(info(chapter)) }
        showWanted()
        // 지금 장을 먼저 보이고 옆 장은 다음 차례에
        DispatchQueue.main.async { [weak self] in self?.loadNeighbors(again: true) }
    }

    // MARK: 읽던 자리

    private func clamped(_ y: CGFloat) -> CGFloat { min(max(0, y), max(0, current.bottomOffset)) }

    /// 머리와 막대 사이에서 처음으로 온전히 보이는 절과 그 화면 y. 장의 맨 위면 없다.
    func capture() -> (anchor: ReadAnchor, screenY: CGFloat)? {
        let offset = scroll.contentOffset.y
        guard offset > 0, let found = page.anchor(top: offset + view.safeAreaInsets.top + (head.compact ? 24 : 44),
                                                   bottom: offset + view.bounds.height - (barHidden ? 46 : 130)) else { return nil }
        return (found.anchor, found.y - offset)
    }

    private func restore(_ place: (anchor: ReadAnchor, screenY: CGFloat)) {
        if let y = page.y(of: place.anchor) { current.setOffset(clamped(y - place.screenY)) }
    }

    /// 글자 설정 창을 연 동안에는 처음 잡은 절을 계속 쓴다(여러 번 바꿔도 밀리지 않게)
    func holdPlace() { held = capture() }
    func releasePlace() {
        held = nil
        saveVerse()
    }

    /// 글자 설정이 바뀜
    func retype() {
        rebuild()
    }

    func saveVerse() {
        guard isViewLoaded, !memos.isWriting, halfReturn == nil, current.chapter == chapter, page.flow != nil else { return }
        model.lastVerse = capture().map { LastVerse(Ref(chapter.book, chapter.chapter, $0.anchor.verse)) }
    }

    // MARK: 넘기기

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture === pan else { return true }
        let v = pan.velocity(in: view)
        return abs(v.x) > abs(v.y) && !memos.isOpen && !lineEditor.isOpen && current.chapter != nil && model.scripture != nil
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            beginDrag()
            drag(by: g.translation(in: view).x)
        case .changed: drag(by: g.translation(in: view).x)
        case .ended: endDrag(velocity: g.velocity(in: view).x)
        case .cancelled, .failed: endDrag(velocity: 0)
        default: break
        }
    }

    private func has(_ step: Int) -> Bool { Canon.neighbor(chapter, step) != nil }

    /// 넘어가던 중에 다시 잡으면 그 자리에서 이어 간다
    func beginDrag() {
        cancelPending()
        if animating {
            offset = strip.layer.presentation()?.frame.minX ?? 0
            generation += 1
            strip.layer.removeAllAnimations()
            strip.frame.origin.x = offset
            animating = false
            stopTracking()
        }
        dragBase = offset
        loadNeighbors(now: true)
        closeLine()
    }

    func drag(by translation: CGFloat) {
        offset = Turn.follow(dragBase + translation, width: view.bounds.width, hasPrevious: has(-1), hasNext: has(1))
        strip.frame.origin.x = offset
        let side = offset < 0 ? 1 : -1
        if offset != 0, let next = Canon.neighbor(chapter, side) {
            head.show(info(chapter), neighbor: info(next), progress: Turn.titleProgress(offset, width: view.bounds.width))
        } else {
            head.show(info(chapter))
        }
    }

    func endDrag(velocity: CGFloat) {
        let step = Turn.settle(offset: offset, velocity: velocity, width: view.bounds.width, hasPrevious: has(-1), hasNext: has(1))
        if step != 0 { return turn(step, velocity: velocity) }
        if Theme.reduceMotion {
            fade { self.offset = 0; UIView.performWithoutAnimation { self.strip.frame.origin.x = 0 } }
            return settled()
        }
        let side = offset < 0 ? 1 : -1
        let other = Canon.neighbor(chapter, side).map { info($0) }
        slide(velocity: velocity, tracking: other.map { (info(chapter), $0, 0) })
    }

    /// 지금 장을 step 쪽 장으로 바꾸고 남은 거리를 움직인다. 그 쪽 칸에는 갈 장이 담겨 있어야 한다.
    private func turn(_ step: Int, velocity: CGFloat = 0) {
        let width = view.bounds.width, old = current, from = info(chapter)
        guard let target = pages[step > 0 ? 2 : 0].chapter else { return }
        let change = {
            UIView.performWithoutAnimation {            // 옅게 바꾸는 중에도 칸 자리는 밀려 보이지 않게
                self.pages = step > 0 ? [self.pages[1], self.pages[2], self.pages[0]] : [self.pages[2], self.pages[0], self.pages[1]]
                let spare = self.pages[step > 0 ? 2 : 0]
                spare.forget()
                spare.isHidden = true
                self.offset += CGFloat(step) * width
                self.arrange()
                self.strip.frame.origin.x = self.offset
            }
            self.arrived(target, from: old)
        }
        if Theme.reduceMotion {
            fade {
                change()
                self.offset = 0
                UIView.performWithoutAnimation { self.strip.frame.origin.x = 0 }
            }
            return settled()
        }
        let start = CACurrentMediaTime()
        change()
        turnMain = max(turnMain, (CACurrentMediaTime() - start) * 1000)
        slide(velocity: velocity, tracking: (from, info(target), CGFloat(step) * width))
    }

    private func fade(_ changes: @escaping () -> Void) {
        UIView.transition(with: pager, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction],
                          animations: changes)
    }

    private func slide(velocity: CGFloat, tracking: (HeadInfo, HeadInfo, CGFloat)?) {
        generation += 1
        let turnNumber = generation, distance = -offset
        animating = true
        if let tracking { startTracking(tracking) }
        offset = 0
        Motion.calm.run(velocity: distance == 0 ? 0 : velocity / distance, fromCurrent: false,     // 칸을 바꿔 놓은 자리에서
                        { self.strip.frame.origin.x = 0 }, done: { _ in
            guard turnNumber == self.generation else { return }
            self.animating = false
            self.stopTracking()
            self.settled()
        })
    }

    /// 넘어가는 움직임이 남아 있으면 끝낸 것으로 친다
    private func finishTurn() {
        generation += 1
        strip.layer.removeAllAnimations()
        offset = 0
        strip.frame.origin.x = 0
        animating = false
        stopTracking()
    }

    /// 새 장이 지금 장이 됨
    private func arrived(_ target: ChapterRef, from old: ChapterView) {
        model.lastPlace = target
        model.lastVerse = nil
        held = nil
        wanted = nil
        // 고른 절이 없으면 띠를 다시 그리지 않는다(손을 놓는 순간 멈칫한다)
        if !old.page.selected.isEmpty {
            old.page.selected = []
            old.page.redraw(fading: 0)
            old.underline.update(old.page)
        }
        old.spare = 0
        closePainted()
        closeLine()
        hide.reset()
        if selection.isEmpty { hideTray() } else { clearSelection() }
        UIAccessibility.post(notification: .pageScrolled, argument: Canon.title(target))
    }

    /// 움직임이 끝남: 옆 장은 맨 위로, 읽음을 눌렀던 장 끝은 제 모양으로
    private func settled() {
        for chapterView in [pages[0], pages[2]] where chapterView.chapter != nil { chapterView.toTop() }
        releaseEnd()
        loadNeighbors()
        head.show(info(chapter))
    }

    private func startTracking(_ next: (HeadInfo, HeadInfo, CGFloat)) {
        stopTracking()
        track = next
        let link = CADisplayLink(target: self, selector: #selector(followTitle))
        link.add(to: .main, forMode: .common)
        self.link = link
        head.show(next.0, neighbor: next.1, progress: Turn.titleProgress(strip.frame.minX - next.2, width: view.bounds.width))
    }

    private func stopTracking() {
        link?.invalidate()
        link = nil
        track = nil
    }

    /// 제목은 지난 장이 0.4~0.6 넘어간 사이에 바뀐다
    @objc private func followTitle() {
        guard let track else { return }
        let x = strip.layer.presentation()?.frame.minX ?? strip.frame.minX
        head.show(track.from, neighbor: track.to, progress: Turn.titleProgress(x - track.shift, width: view.bounds.width))
    }

    /// 화면 읽어 주기의 옆 쓸기
    private func step(_ step: Int) -> Bool {
        guard !memos.isOpen, !lineEditor.isOpen, let target = Canon.neighbor(chapter, step) else { return false }
        press(go: target)
        return true
    }

    /// 단추로 다른 장에. 성경 순서로 뒤의 장이면 오른쪽에서 들어온다.
    func press(go target: ChapterRef) {
        guard pending == nil, !animating, target != chapter, lineEditor.finish(), leaveMemo() else { return }
        go(to: target)
    }

    private func go(to target: ChapterRef) {
        finishTurn()
        let step = target > chapter ? 1 : -1
        let slot = pages[step > 0 ? 2 : 0]
        if slot.chapter != target || slot.awaiting != nil { load(slot, target) }
        turn(step)
    }

    // MARK: 읽음

    private func read() {
        guard pending == nil, !animating, lineEditor.finish() else { return }
        guard store != nil else { return showNote(Self.noStore) }
        let c = chapter, state = ending(c)
        guard case .mark(let target) = state.kind, leaveMemo() else { return }
        let old = state.header?.fraction
        let shown = current
        shown.end.hold = true                // 체크된 큰 단추가 화면에서 나갈 때까지
        if let old { head.hold(old) }        // 알약은 다음 장이 들어오면서 찬다
        do {
            try model.write { _ = try $0.setRead(c, true) }
        } catch {
            shown.end.hold = false
            head.release()
            return showNote("저장하지 못했어요")
        }
        shown.end.readButton?.drawCheck()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            guard let target else {
                self.head.release()
                self.onFinished?()
                return
            }
            self.go(to: target)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.head.release() }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (target == nil ? 0.4 : 0.45), execute: work)
    }

    /// 넘기거나 탭을 바꾸면 넘어가지 않는다(읽음은 남는다)
    func cancelPending() {
        pending?.cancel()
        pending = nil
        head.release()
    }

    func releaseEnd() {
        for chapterView in pages where chapterView.end.hold {
            chapterView.end.hold = false
            if let c = chapterView.chapter { load(chapterView, c) }
        }
    }

    private func undoRead() {
        guard pending == nil, !animating, store != nil, leaveMemo() else { return }
        let c = chapter
        releaseEnd()
        do {
            try model.write { _ = try $0.setRead(c, false) }
        } catch {
            return showNote("저장하지 못했어요")
        }
        end.alpha = 0
        Motion.brisk.run(fromCurrent: false) { self.end.alpha = 1 }
    }

    /// 본문 보기 중에 장 끝 단추로 움직이기 전에 쓰는 메모 창을 저장하고 닫는다. false면 움직이지 않는다(글은 창에 남는다).
    func leaveMemo() -> Bool {
        guard memos.isWriting else { return true }
        guard memos.save() else { return false }
        if halfReturn != nil {          // 읽던 자리로 돌아가는 움직임 없이 치운다
            page.selected = selection.verses
            page.redraw(fading: 0)
            current.underline.update(page)
            halfReturn = nil
            current.trim()
        }
        memo.close()
        return !memos.isWriting
    }

    // MARK: 막대와 머리

    /// 절 메뉴, "칠했어요" 띠, 한 줄 칸, 한 줄 말풍선, 메모 창. 토스트는 여기 들지 않는다.
    private var floating: Bool {
        !selection.isEmpty || paintedOpen || lineEditor.isOpen || memos.isOpen || (lineBubble && !bubble.isHidden)
    }

    /// 읽는 동안과 뜬 것이 있는 동안에는 작은 머리, 막대 숨김
    func updateChrome() {
        let float = floating
        if wasFloating && !float { hide.reset() }     // 닫히면 큰 머리로, 다시 12pt부터
        wasFloating = float
        let quiet = float || (hide.hidden && !UIAccessibility.isVoiceOverRunning)
        head.setCompact(quiet)
        onBarHidden?(quiet)
    }

    @objc private func voiceOverChanged() { updateChrome() }

    /// 다른 탭에서 돌아오면 큰 머리와 막대부터
    func showChrome() {
        hide.reset()
        updateChrome()
    }

    private func fingerScrolled(_ chapterView: ChapterView, _ from: CGFloat, _ to: CGFloat) {
        guard chapterView === current else { return }
        held = nil
        closeLine()
        hide.scrolled(from: Double(from), to: Double(to), max: Double(chapterView.bottomOffset))
        if paintedOpen {      // 위로 12pt 올려 막대가 돌아올 때 띠도 사라진다
            paintedScroll.scrolled(from: Double(from), to: Double(to), max: Double(chapterView.bottomOffset))
            if !paintedScroll.hidden { closePainted() }
        }
        updateChrome()
    }

    /// 손가락으로 distance만큼 읽어 내려간 것과 같은 길(시연)
    func fingerScroll(by distance: CGFloat) {
        let from = scroll.contentOffset.y, to = clamped(from + distance)
        current.setOffset(to)
        fingerScrolled(current, from, to)
        saveVerse()
    }

    private func closeLine() {
        guard lineBubble else { return }
        lineBubble = false
        bubble.isHidden = true
        updateChrome()
    }

    // MARK: 본문 파일

    private var missingWhy: String?      // 방금 고른 파일이 잘못된 까닭
    private let files = FilePicker()

    private func pickText() {
        files.open([.json], from: self) { [weak self] in self?.install(from: $0) }
    }

    func install(from url: URL) {
        model.install(from: url) { [weak self] why in
            guard let self else { return }
            self.missingWhy = why
            self.rebuild()
            guard let why else { return }
            // 본문이 있으면 없음 화면이 안 뜨므로 알림 말풍선으로 까닭을 보인다
            if case .ready = self.model.textState { self.showNote("본문 파일을 읽지 못했어요. \(why)") }
            else { UIAccessibility.post(notification: .announcement, argument: why) }
        }
    }

    // 본문 보기 중에는 초점이 본문에 있어 나가기 동작이 여기로 온다
    override func accessibilityPerformEscape() -> Bool {
        guard memos.isWriting else { return false }
        memo.close()
        return true
    }

    // MARK: 누르기

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        if g.view === page && !animating { tapText(atScreen: g.location(in: nil)) }
    }

    func tapText(atScreen point: CGPoint) {
        if lineEditor.isOpen {      // 본문을 누르면 저장하고 닫기만
            lineEditor.finish()
            return
        }
        if memo.isHalf { return }
        bubble.isHidden = true
        lineBubble = false
        switch page.hit(page.convert(point, from: nil)) {
        case .verse(let n): toggle(n)
        case .mark(let n, .line):
            showLine(n)
            closePainted()
        case .mark(let n, .memo):
            openMemo(at: n)
            closePainted()
        case nil: break
        }
        updateChrome()
    }

    /// VoiceOver로 절을 켤 때도 누름과 같은 검사를 한다(쓰는 창이 있으면 받지 않는다)
    private func activate(_ n: Int) {
        if lineEditor.isOpen {
            lineEditor.finish()
            return
        }
        if !memos.isWriting { toggle(n) }
    }

    private func openMark(_ n: Int, _ kind: MarkKind) {
        guard !lineEditor.isOpen, !memos.isWriting else { return }
        if kind == .line { showLine(n) } else { openMemo(at: n) }
        closePainted()
        updateChrome()
    }

    private func toggle(_ n: Int) {
        selection.toggle(n)
        closePainted()          // 새것을 먼저 켜고 옛것을 끈다(막대가 번쩍이지 않게)
        haptic.impactOccurred()
        applySelection()
    }

    func clearSelection() {
        selection.clear()
        applySelection()
    }

    private func refs(_ verses: [Int]) -> [Ref] { verses.map { Ref(chapter.book, chapter.chapter, $0) } }

    /// 한 줄이 걸리는 절
    private func lineTarget(_ verses: [Int]) -> Ref? {
        VerseActions.lineTarget(verses) { store?.line(refs([$0])[0]) != nil }.map { refs([$0])[0] }
    }

    private func applySelection() {
        page.selected = selection.verses
        page.redraw(fading: Theme.reduceMotion ? 0.15 : Motion.brisk.duration)
        current.underline.update(page)
        if selection.isEmpty { return hideTray() }

        let allPainted = selection.verses.isSubset(of: page.highlighted)
        trayBottom.constant = Theme.scale >= 1.3 ? -32 : -28
        tray.show(title: "\(bookName) \(selection.label(chapter: chapter.chapter))", painted: allPainted,
                  line: lineTarget(selection.sorted).flatMap { store?.line($0) })
        updateChrome()
        tray.isUserInteractionEnabled = true
        let wasHidden = tray.isHidden
        tray.isHidden = false
        view.layoutIfNeeded()
        if wasHidden {
            UIView.performWithoutAnimation {
                if Theme.reduceMotion { tray.alpha = 0 } else { tray.transform = CGAffineTransform(translationX: 0, y: 260) }
            }
        }
        Motion.calm.run(fromCurrent: !wasHidden) { self.tray.transform = .identity; self.tray.alpha = 1 }
        placeToasts()
    }

    /// 절 메뉴나 "칠했어요" 띠가 떠 있으면 되돌리기 띠를 그 위 12pt로 올린다. 창 위(root)의 띠도 성경 탭이 보이는 동안은 같다.
    func placeToasts() {
        var y = view.bounds.height - 127        // ToastView의 제자리(가운데)
        if !tray.isHidden && tray.isUserInteractionEnabled { y = min(y, tray.center.y - tray.bounds.height / 2 - 12 - 25) }
        if paintedOpen { y = min(y, painted.center.y - painted.bounds.height / 2 - 12 - 25) }
        for host in [view, view.isHidden ? nil : parent?.view] {
            for case let toast as ToastView in host?.subviews ?? [] { toast.center.y = y }
        }
    }

    private func hideTray() {
        defer { placeToasts() }
        updateChrome()
        guard !tray.isHidden else { return }
        tray.isUserInteractionEnabled = false
        Motion.brisk.run({
            if Theme.reduceMotion { self.tray.alpha = 0 } else { self.tray.transform = CGAffineTransform(translationX: 0, y: 320) }
        }, done: { finished in
            if finished && !self.tray.isUserInteractionEnabled { self.tray.isHidden = true }
        })
    }

    private func copyVerses() {
        UIPasteboard.general.string = VerseActions.copyText(chapter, selection) { verseText[$0] }
        clearSelection()
        ToastView.show("복사했어요", in: view)
    }

    // MARK: 칠

    private func paint() {
        guard store != nil else { return showNote(Self.noStore) }
        let chosen = refs(selection.sorted), erase = selection.verses.isSubset(of: page.highlighted)
        var new: [Ref] = [], lines: [Ref] = []
        do {
            // 저장하면 알림이 와서 다시 배치한다
            try model.write { if erase { lines = try $0.erase(chosen) } else { new = try $0.paintNew(chosen) } }
        } catch {
            return showNote("저장하지 못했어요")
        }
        if erase {
            clearSelection()
            ToastView.show(lines.isEmpty ? "칠을 지웠어요" : "칠과 한 줄을 지웠어요", in: view) { [weak self, lines] in
                self?.change { try $0.unerase(chosen, lines: lines) } ?? false
            }
        } else {
            showPainted(chosen, new)
            clearSelection()
        }
    }

    @discardableResult
    private func change(_ body: (Store) throws -> Void) -> Bool {
        do { try model.write(body) } catch { showNote("저장하지 못했어요"); return false }
        return true
    }

    private func placePainted() {
        let size = view.bounds.size, height = PaintedBar.height
        painted.bounds = CGRect(x: 0, y: 0, width: size.width - 20, height: height)
        painted.center = CGPoint(x: size.width / 2, y: size.height - 32 - height / 2)
    }

    private func showPainted(_ chosen: [Ref], _ new: [Ref]) {
        paintedChosen = chosen
        paintedNew = new
        paintedOpen = true
        paintedScroll.holdHidden()
        painted.prepare()
        placePainted()
        painted.layoutIfNeeded()
        painted.isHidden = false
        painted.isUserInteractionEnabled = true
        updateChrome()
        placeToasts()
        if Theme.reduceMotion { painted.alpha = 0 } else {
            painted.alpha = 1
            painted.transform = CGAffineTransform(translationX: 0, y: 200)
        }
        Motion.calm.run(fromCurrent: false) { self.painted.transform = .identity; self.painted.alpha = 1 }
        UIAccessibility.post(notification: .announcement, argument: "칠했어요")
        paintedWork?.cancel()
        if UIAccessibility.isVoiceOverRunning { return }
        let work = DispatchWorkItem { [weak self] in self?.closePainted() }
        paintedWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    func closePainted() {
        guard paintedOpen else { return }
        paintedOpen = false
        paintedWork?.cancel()
        painted.isUserInteractionEnabled = false
        Motion.brisk.run({
            if Theme.reduceMotion { self.painted.alpha = 0 } else { self.painted.transform = CGAffineTransform(translationX: 0, y: 200) }
        }, done: { _ in if !self.paintedOpen { self.painted.isHidden = true } })
        updateChrome()
        placeToasts()
    }

    /// 이번에 새로 칠한 절만 지운다
    private func undoPaint() {
        let new = paintedNew
        if change({ try $0.erase(new) }) { closePainted() }      // 실패하면 띠를 남겨 다시 누를 수 있게
    }

    // MARK: 한 줄

    private func lineFromTray() {
        guard let ref = lineTarget(selection.sorted) else { return }
        openLine(ref)
        clearSelection()
    }

    private func lineFromPainted() {
        guard let ref = lineTarget(paintedChosen.map(\.verse)) else { return }
        openLine(ref)
        closePainted()
    }

    private func openLine(_ ref: Ref) {
        guard let store else { return showNote(Self.noStore) }
        guard lineEditor.finish() else { return }
        lineRef = ref
        lineEditor.open(store.line(ref) ?? "")
        updateChrome()
    }

    /// false면 칸을 닫지 않는다
    private func saveLine(_ raw: String) -> Bool {
        guard let ref = lineRef, let store else { return true }
        let text = VerseActions.cleanLine(raw), old = store.line(ref) ?? ""
        if text == old { return true }
        do { try model.write { try $0.setLine(ref, text) } }
        catch {
            showNote("저장하지 못했어요")
            return false
        }
        if text.isEmpty { lineGone(ref, old) }
        else if ref == lineToastRef { lineToast?.removeFromSuperview() }     // 눌러도 아무 일 없는 되돌리기를 남기지 않는다
        return true
    }

    private func lineGone(_ ref: Ref, _ old: String) {
        lineToastRef = ref
        lineToast = ToastView.show("한 줄을 지웠어요", in: view) { [weak self] in self?.change { try $0.restoreLine(ref, old) } ?? false }
    }

    /// 자판이 올라오면 쓰는 절의 마지막 줄이 칸에 가리지 않을 만큼만 올린다. 다 쓴 뒤 도로 내리지 않는다.
    @objc private func keyboardMoved(_ note: Notification) {
        guard lineEditor.isOpen, let ref = lineRef, ref.book == chapter.book, ref.chapter == chapter.chapter,
              let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let last = page.flow?.spans[ref.verse]?.last else { return }
        let top = view.convert(frame, from: nil).minY - 12 - LineEditor.height
        let offset = scroll.contentOffset.y
        let over = page.baseline(last.line) + 14 - offset - (top - 8)
        guard over > 0, top > 0 else { return }
        current.spare = max(current.spare, view.bounds.height - top)
        Motion.calm.run { self.current.setOffset(offset + over) }
    }

    private func editBubble() {
        guard let ref = bubbleRef else { return }
        openLine(ref)
        closeLine()
    }

    private func deleteBubble() {
        guard let ref = bubbleRef, let old = store?.line(ref) else { return }
        closeLine()
        do { try model.write { try $0.setLine(ref, "") } }
        catch { return showNote("저장하지 못했어요") }
        lineGone(ref, old)
    }

    private func showNote(_ text: String) {
        lineBubble = false
        bubble.show(text, at: CGPoint(x: 26, y: view.safeAreaInsets.top + 60), width: view.bounds.width - 52)
        view.bringSubviewToFront(bubble)        // 메모 창 위에도 보이게
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    /// 말풍선: 폭 300, x는 꼬리-160, 표시 줄의 밑줄선 16 아래. 아래로 넘치면 뒤집는다.
    private func showLine(_ n: Int) {
        let ref = refs([n])[0]
        guard let text = store?.line(ref), let p = page.point(ofMark: .line, verse: n) else { return }
        let tip = page.convert(p, to: view), line = tip.y + 6
        let width = min(300, view.bounds.width - 32)
        let x = min(max(16, tip.x - 160), view.bounds.width - 16 - width)
        bubble.show(text, at: CGPoint(x: x, y: line + 16), width: width, tipX: tip.x, buttons: true,
                    flipAt: view.bounds.height - 40, above: line - 19.5 * CGFloat(page.metrics.zoom))
        bubbleRef = ref
        lineBubble = true
        view.bringSubviewToFront(bubble)
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    // MARK: 메모

    private var verseText: [Int: String] { Dictionary(page.verses.map { ($0.number, $0.text) }) { a, _ in a } }

    private func newMemo() {
        let chosen = selection.sorted
        guard let first = chosen.first else { return }
        bubble.isHidden = true
        let startY = page.point(ofVerse: first).map { page.convert($0, to: view).y - 18 }
        memos.write(refs(chosen), startY: lift ? startY : nil)
        if memos.isWriting { hideTray() }
    }

    /// 쪽지를 누름
    private func openMemo(at n: Int) { memos.open(on: refs([n])[0]) }

    /// 본문 보기: 고른 첫 줄이 y134에 오게. 돌아오면 읽던 자리로.
    private func half(_ on: Bool) {
        if on {
            let refs = memos.refs.filter { $0.book == chapter.book && $0.chapter == chapter.chapter }
            if halfReturn == nil { halfReturn = scroll.contentOffset.y }      // 돌아가는 중에 다시 눌러도 처음 자리를 지킨다
            page.selected = Set(refs.map(\.verse))
            page.redraw(fading: Motion.brisk.duration)
            current.underline.update(page)
            guard let first = refs.first, let p = page.point(ofVerse: first.verse) else { return }
            // point(ofVerse:)는 밑줄선 7pt 위
            current.spare = view.bounds.height
            let y = max(0, p.y + 7 - 134)
            Motion.calm.run { self.current.setOffset(y) }
        } else if let back = halfReturn {
            page.selected = selection.verses
            page.redraw(fading: Motion.brisk.duration)
            current.underline.update(page)
            Motion.calm.run({ self.current.setOffset(back) }, done: { _ in
                guard !self.memo.isHalf else { return }      // 그사이 다시 본문 보기가 되었다
                self.current.trim()
                self.halfReturn = nil
                self.saveVerse()
            })
        }
    }

    /// 앱이 뒤로 가거나, 다른 탭·다른 장으로 갈 때 떠 있는 것을 치우고 저장한다
    func putAway() {
        cancelPending()
        lineEditor.finish()
        closePainted()
    }

    @objc private func resigning() {
        memos.save()
        // 다 비운 채로 뒤로 가면 저장도 닫기도 하지 않는다(그대로 앱이 죽어도 옛 한 줄이 남게)
        if !VerseActions.cleanLine(lineEditor.field.text ?? "").isEmpty { lineEditor.finish() }
        saveVerse()
    }
}
