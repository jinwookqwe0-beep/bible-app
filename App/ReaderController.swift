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
final class ReaderController: UIViewController, UITextViewDelegate, UIDocumentPickerDelegate, UIGestureRecognizerDelegate {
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
    let memo = MemoOverlay(frame: .zero)
    let bubble = BubbleView(frame: .zero)
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    let missing = MissingTextView(frame: .zero)
    let model: AppModel
    private var store: Store? { model.store }
    private(set) var selection = VerseSelection()
    private var draft: MemoDraft?        // 메모 창이 열려 있을 때만
    private var saveWork: DispatchWorkItem?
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
    private var wasFloating = false
    // 읽던 자리
    private var held: (anchor: ReadAnchor, screenY: CGFloat)?
    private var needsRestore = true       // 다시 켰을 때 한 번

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
                if chapterView === self?.current { self?.toggle(n) }
            }
            chapterView.onFingerScroll = { [weak self] view, from, to in self?.fingerScrolled(view, from, to) }
            chapterView.onStopped = { [weak self] view in if view === self?.current { self?.saveVerse() } }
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
        memo.textView.delegate = self
        memo.onClose = { [weak self] in self?.memoClosed() ?? true }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(resigning), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(changed), name: .modelChanged, object: model)
        center.addObserver(self, selector: #selector(voiceOverChanged), name: UIAccessibility.voiceOverStatusDidChangeNotification, object: nil)

        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) {
            (self: ReaderController, _: UITraitCollection) in
            self.builtFor = .zero
            self.view.setNeedsLayout()
        }
    }

    static let noStore = "기록을 열지 못해 저장할 수 없어요. 기존 기록 파일은 건드리지 않았어요."

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaInsets, size = view.bounds.size
        pager.frame = view.bounds
        memo.frame = view.bounds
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

    /// 다른 장을 연다. 맨 위에서.
    func open(_ chapter: ChapterRef, mode: AppModel.ReadMode? = nil) {
        cancelPending()
        if let mode { model.readMode = mode }
        model.lastPlace = chapter
        model.lastVerse = nil
        needsRestore = false
        held = nil
        guard isViewLoaded else { return }
        finishTurn()
        pages.forEach { $0.forget() }
        hide.reset()
        clearSelection()
        rebuild()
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
    private func loadNeighbors(again: Bool = false) {
        guard model.scripture != nil else { return }
        for (i, step) in [(0, -1), (2, 1)] {
            if let c = Canon.neighbor(chapter, step) {
                if again || pages[i].chapter != c { load(pages[i], c) }
            } else {
                pages[i].forget()
                pages[i].isHidden = true
            }
        }
    }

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
        guard isViewLoaded, draft == nil, current.chapter == chapter, page.flow != nil else { return }
        model.lastVerse = capture().map { LastVerse(Ref(chapter.book, chapter.chapter, $0.anchor.verse)) }
    }

    // MARK: 넘기기

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture === pan else { return true }
        let v = pan.velocity(in: view)
        return abs(v.x) > abs(v.y) && draft == nil && current.chapter != nil && model.scripture != nil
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
        loadNeighbors()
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
            fade { self.offset = 0; self.strip.frame.origin.x = 0 }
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
            self.pages = step > 0 ? [self.pages[1], self.pages[2], self.pages[0]] : [self.pages[2], self.pages[0], self.pages[1]]
            let spare = self.pages[step > 0 ? 2 : 0]
            spare.forget()
            spare.isHidden = true
            self.offset += CGFloat(step) * width
            self.arrange()
            self.strip.frame.origin.x = self.offset
            self.arrived(target, from: old)
        }
        if Theme.reduceMotion {
            fade {
                change()
                self.offset = 0
                self.strip.frame.origin.x = 0
            }
            return settled()
        }
        change()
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
        old.page.selected = []
        old.page.redraw(fading: 0)
        old.underline.update(old.page)
        closeLine()
        hide.reset()
        clearSelection()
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
        guard draft == nil, let target = Canon.neighbor(chapter, step) else { return false }
        press(go: target)
        return true
    }

    /// 단추로 다른 장에. 성경 순서로 뒤의 장이면 오른쪽에서 들어온다.
    func press(go target: ChapterRef) {
        guard pending == nil, !animating, target != chapter else { return }
        go(to: target)
    }

    private func go(to target: ChapterRef) {
        finishTurn()
        let step = target > chapter ? 1 : -1
        let slot = pages[step > 0 ? 2 : 0]
        if slot.chapter != target { load(slot, target) }
        turn(step)
    }

    // MARK: 읽음

    private func read() {
        guard pending == nil, !animating else { return }
        guard store != nil else { return showNote(Self.noStore) }
        let c = chapter, state = ending(c)
        guard case .mark(let target) = state.kind else { return }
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
        guard pending == nil, !animating, store != nil else { return }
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

    // MARK: 막대와 머리

    /// 절 메뉴, 메모 창, 한 줄 말풍선. 토스트는 여기 들지 않는다.
    private var floating: Bool { !selection.isEmpty || draft != nil || (lineBubble && !bubble.isHidden) }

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

    private func pickText() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        install(from: url)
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

    // MARK: 누르기

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        if g.view === page && !animating { tapText(atScreen: g.location(in: nil)) }
    }

    func tapText(atScreen point: CGPoint) {
        bubble.isHidden = true
        lineBubble = false
        switch page.hit(page.convert(point, from: nil)) {
        case .verse(let n): toggle(n)
        case .mark(let n, .line): showLine(n)
        case .mark(let n, .memo): openMemo(at: n)
        case nil: break
        }
        updateChrome()
    }

    private func toggle(_ n: Int) {
        selection.toggle(n)
        haptic.impactOccurred()
        applySelection()
    }

    func clearSelection() {
        selection.clear()
        applySelection()
    }

    private func refs(_ verses: [Int]) -> [Ref] { verses.map { Ref(chapter.book, chapter.chapter, $0) } }

    private func applySelection() {
        page.selected = selection.verses
        page.redraw(fading: Theme.reduceMotion ? 0.15 : Motion.brisk.duration)
        current.underline.update(page)
        if selection.isEmpty { return hideTray() }

        let allPainted = selection.verses.isSubset(of: page.highlighted)
        let hasLine = refs(selection.sorted).contains { store?.line($0) != nil }
        trayBottom.constant = Theme.scale >= 1.3 ? -32 : -28
        tray.show(title: "\(bookName) \(selection.label(chapter: chapter.chapter))", painted: allPainted, hasLine: hasLine)
        updateChrome()
        tray.isUserInteractionEnabled = true
        let wasHidden = tray.isHidden
        tray.isHidden = false
        view.layoutIfNeeded()
        if wasHidden {
            UIView.performWithoutAnimation {
                if Theme.reduceMotion { tray.alpha = 0 } else { tray.transform = CGAffineTransform(translationX: 0, y: 220) }
            }
        }
        Motion.calm.run { self.tray.transform = .identity; self.tray.alpha = 1 }
    }

    private func hideTray() {
        updateChrome()
        guard !tray.isHidden else { return }
        tray.isUserInteractionEnabled = false
        Motion.brisk.run({
            if Theme.reduceMotion { self.tray.alpha = 0 } else { self.tray.transform = CGAffineTransform(translationX: 0, y: 260) }
        }, done: { finished in
            if finished && !self.tray.isUserInteractionEnabled { self.tray.isHidden = true }
        })
    }

    private func paint() {
        guard store != nil else { return showNote(Self.noStore) }
        let chosen = refs(selection.sorted), erase = selection.verses.isSubset(of: page.highlighted)
        selection.clear()
        do {
            // 저장하면 알림이 와서 다시 배치한다(칠을 지우면 한 줄 말풍선도 사라진다)
            try model.write { try erase ? $0.erase(chosen) : $0.paint(chosen) }
        } catch {
            chosen.forEach { selection.toggle($0.verse) }
            return showNote("저장하지 못했어요")
        }
        applySelection()
    }

    private func showNote(_ text: String) {
        lineBubble = false
        bubble.show(text, at: CGPoint(x: 26, y: view.safeAreaInsets.top + 60), width: view.bounds.width - 52)
        view.bringSubviewToFront(bubble)        // 메모 창 위에도 보이게
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    private func showLine(_ n: Int) {
        guard let text = store?.line(refs([n])[0]), let p = page.point(ofMark: .line, verse: n) else { return }
        let tip = page.convert(p, to: view)
        let width = min(300, view.bounds.width - 32)
        let x = min(max(16, tip.x - width / 2), view.bounds.width - 16 - width)
        bubble.show(text, at: CGPoint(x: x, y: tip.y + 23), width: width, tipX: tip.x)
        lineBubble = true
        view.bringSubviewToFront(bubble)
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    // MARK: 메모

    private var verseText: [Int: String] { Dictionary(page.verses.map { ($0.number, $0.text) }) { a, _ in a } }

    private func newMemo() {
        let chosen = selection.sorted
        guard let first = chosen.first else { return }
        guard store != nil else { return showNote(Self.noStore) }
        bubble.isHidden = true
        draft = MemoDraft(refs: refs(chosen))
        updateChrome()
        let startY = page.point(ofVerse: first).map { page.convert($0, to: view).y - 18 }
        memo.open(title: "\(bookName) \(selection.label(chapter: chapter.chapter))",
                  verseText: chosen.compactMap { verseText[$0] }.joined(separator: " "),
                  memo: "", startY: lift ? startY : nil, keyboard: true)
        hideTray()
    }

    /// 쪽지를 누름: 그 절에 걸린 가장 최근 메모. 자판 없이 연다.
    private func openMemo(at n: Int) {
        let found = store?.records.memos.filter { !$0.value.off && $0.value.verses.contains(refs([n])[0]) }
            .max { $0.value.at < $1.value.at }
        guard let (id, m) = found.map({ ($0.key, $0.value) }) else { return }
        draft = MemoDraft(refs: m.verses, id: id, original: m.text)
        updateChrome()
        var picked = VerseSelection()
        m.verses.forEach { picked.toggle($0.verse) }
        memo.open(title: "\(bookName) \(picked.label(chapter: chapter.chapter))",
                  verseText: m.verses.compactMap { verseText[$0.verse] }.joined(separator: " "),
                  memo: m.text, startY: nil, keyboard: false)
    }

    /// 쓰는 대로 저장하되 잠깐 모아서
    func textViewDidChange(_ textView: UITextView) {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveMemo() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    @objc private func resigning() {
        saveMemo()
        saveVerse()
    }

    /// 실패하면 안내를 띄우고 false. 창이 닫힌 뒤(draft == nil)에는 아무것도 안 한다.
    @discardableResult
    private func saveMemo(closing: Bool = false) -> Bool {
        saveWork?.cancel()
        guard draft != nil, store != nil else { return true }
        do {
            try model.write { store in
                if closing { try draft?.close(memo.textView.text, to: store) }
                else { try draft?.save(memo.textView.text, to: store) }
            }
            bubble.isHidden = true
            return true
        } catch {
            showNote("메모를 저장하지 못했어요")
            return false
        }
    }

    /// false면 창을 닫지 않는다
    private func memoClosed() -> Bool {
        guard saveMemo(closing: true) else { return false }
        draft = nil
        selection.clear()
        applySelection()
        return true
    }
}
