import UIKit
import UniformTypeIdentifiers

/// 읽는 화면(성경 탭). 진짜 누르기와 시연의 누르기가 같은 함수(tapText)를 지난다.
final class ReaderController: UIViewController, UITextViewDelegate, UIDocumentPickerDelegate {
    let scroll = UIScrollView()
    let page = PageView(frame: .zero)
    private let underline = UnderlineView(frame: .zero)
    private let topBar = UIView()
    private let fade = CAGradientLayer()
    private let bottomFade = CAGradientLayer()
    private var trayBottom: NSLayoutConstraint!
    private let headLabel = UILabel()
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
    private var shown: ChapterRef?        // 지금 그려 둔 장
    var onBarHidden: ((Bool) -> Void)?    // 절 메뉴나 메모 창이 떠 있는 동안 막대를 감춘다
    var barHidden = false { didSet { layoutBottomFade() } }
    /// "-memo plain"이면 카드 없이 창이 올라온다
    private let lift = Launch.value("-memo") != "plain"

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        scroll.contentInsetAdjustmentBehavior = .never     // 자판·메뉴가 본문을 밀지 않는다
        scroll.alwaysBounceVertical = true
        scroll.delegate = self
        scroll.addSubview(page)
        scroll.addSubview(underline)
        page.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        page.onActivate = { [weak self] n in self?.toggle(n) }

        topBar.backgroundColor = Theme.bg
        topBar.isUserInteractionEnabled = false
        headLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        headLabel.textColor = Theme.sub
        headLabel.textAlignment = .center

        tray.isHidden = true

        view.addSubview(scroll)
        view.layer.addSublayer(fade)
        view.layer.addSublayer(bottomFade)      // 절 메뉴·말풍선·메모 창보다 뒤
        view.addSubview(topBar)
        view.addSubview(headLabel)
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
        NotificationCenter.default.addObserver(self, selector: #selector(resigning),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .modelChanged, object: model)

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
        scroll.frame = view.bounds
        memo.frame = view.bounds
        topBar.frame = CGRect(x: 0, y: 0, width: size.width, height: safe.top + 24)
        headLabel.frame = CGRect(x: 0, y: safe.top + 3, width: size.width, height: 18)
        fade.frame = CGRect(x: 0, y: safe.top + 24, width: size.width, height: 22)
        fade.colors = [Theme.bg, Theme.bg.withAlphaComponent(0)].map { $0.resolvedColor(with: traitCollection).cgColor }
        missing.frame = view.bounds
        layoutBottomFade()
        let key = CGRect(x: 0, y: safe.top, width: size.width, height: size.height)
        if key != builtFor && size.width > 0 {
            builtFor = key
            rebuild()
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

    /// 다른 장을 연다
    func open(_ chapter: ChapterRef) {
        model.lastPlace = chapter
        guard isViewLoaded else { return }
        clearSelection()
        rebuild()
    }

    private var chapter: ChapterRef { model.lastPlace }
    private var bookName: String { Canon.books[chapter.book - 1].name }

    /// 본문이 있으면 장을, 없거나 잘못됐으면 그 화면을. 기록에서 칠과 표시를 읽어 다시 배치하고 그린다.
    func rebuild() {
        let content = model.scripture?.chapter(chapter)
        scroll.isHidden = content == nil
        headLabel.isHidden = content == nil
        topBar.isHidden = content == nil
        fade.isHidden = content == nil
        switch model.textState {
        case .missing: missing.show(invalid: missingWhy != nil, why: missingWhy)    // 고른 파일이 잘못됐으면 그렇게 말한다
        case .invalid(let why): missing.show(invalid: true, why: missingWhy ?? why)
        case .loading, .ready: break
        }
        if case .missing = model.textState { missing.isHidden = false }
        else if case .invalid = model.textState { missing.isHidden = false }
        else { missing.isHidden = true }
        guard let content else { return }
        let records = store?.records ?? Records()
        page.show(chapter, content)
        page.marks = verseMarks(book: chapter.book, chapter: chapter.chapter, records: records)
        page.highlighted = Set((store?.highlighted ?? []).filter { $0.book == chapter.book && $0.chapter == chapter.chapter }.map(\.verse))
        headLabel.text = Canon.title(chapter)
        page.rebuild(width: view.bounds.width, safeTop: view.safeAreaInsets.top)
        scroll.contentSize = page.frame.size
        if shown != chapter {
            shown = chapter
            scroll.contentOffset = .zero
        }
        tile()
        underline.update(page)
    }

    private func tile() {
        page.tile(CGRect(origin: scroll.contentOffset, size: scroll.bounds.size))
    }

    /// 메모 쓰는 칸도 스크롤 뷰라 본문 것만 본다
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView === scroll { tile() }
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

    @objc private func tapped(_ g: UITapGestureRecognizer) { tapText(atScreen: g.location(in: nil)) }

    func tapText(atScreen point: CGPoint) {
        bubble.isHidden = true
        switch page.hit(page.convert(point, from: nil)) {
        case .verse(let n): toggle(n)
        case .mark(let n, .line): showLine(n)
        case .mark(let n, .memo): openMemo(at: n)
        case nil: break
        }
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
        underline.update(page)
        if selection.isEmpty { return hideTray() }

        let allPainted = selection.verses.isSubset(of: page.highlighted)
        let hasLine = refs(selection.sorted).contains { store?.line($0) != nil }
        trayBottom.constant = Theme.scale >= 1.3 ? -32 : -28
        tray.show(title: "\(bookName) \(selection.label(chapter: chapter.chapter))", painted: allPainted, hasLine: hasLine)
        onBarHidden?(true)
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
        if draft == nil { onBarHidden?(false) }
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
        onBarHidden?(true)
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
        onBarHidden?(true)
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

    @objc private func resigning() { saveMemo() }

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
