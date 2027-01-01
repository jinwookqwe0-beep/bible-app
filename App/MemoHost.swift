import UIKit

/// 메모 쓰기·보기·여럿 목록과 저장. 읽는 화면에 묶지 않아 메모 탭에서도 만들어 쓴다.
@MainActor
final class MemoHost: NSObject, UITextViewDelegate {
    private let model: AppModel
    let overlay = MemoOverlay(frame: .zero)
    private unowned let host: UIView          // 창과 띠를 올리는 곳
    private var draft: MemoDraft?             // 쓰는 창이 열려 있을 때만
    private var saveWork: DispatchWorkItem?
    private var dirtySince: CFTimeInterval?   // 저장 안 한 첫 글자를 친 때
    private(set) var sheet: SheetView?        // 쓴 메모 보기, 여럿 목록

    var onChange: (() -> Void)?               // 떠 있는 것이 생기거나 없어짐
    var onClosed: (() -> Void)?               // 쓰는 창이 닫힘
    var onOpenBody: ((Ref) -> Void)?          // "본문 열기"
    var onFail: ((String) -> Void)?

    var isOpen: Bool { draft != nil || sheet?.isOpen == true }
    var isWriting: Bool { draft != nil }
    var refs: [Ref] { draft?.refs ?? [] }

    init(model: AppModel, host: UIView) {
        self.model = model
        self.host = host
        super.init()
        overlay.textView.delegate = self
        overlay.onClose = { [weak self] in self?.closed() ?? true }
    }

    private var store: Store? { model.store }

    // MARK: 글

    private func title(_ refs: [Ref]) -> String { MemoList.title(refs) }

    private func quote(_ refs: [Ref]) -> String {
        refs.compactMap { ref in
            model.scripture?.chapter(ChapterRef(ref.book, ref.chapter))?.verses.first { $0.number == ref.verse }?.text
        }.joined(separator: " ")
    }

    // MARK: 쓰기

    /// 새 메모. startY는 카드가 떠오를 화면 y.
    func write(_ refs: [Ref], startY: CGFloat?) {
        guard !refs.isEmpty else { return }
        guard store != nil else { onFail?(ReaderController.noStore); return }
        draft = MemoDraft(refs: refs)
        onChange?()
        overlay.open(title: title(refs), verseText: quote(refs), memo: "", startY: startY, keyboard: true)
    }

    /// "이어 쓰기": 보던 창 그대로 쓰는 모양으로
    private func resume(_ id: String, _ memo: Memo) {
        draft = MemoDraft(refs: memo.verses, id: id, original: memo.text)
        overlay.open(title: title(memo.verses), verseText: quote(memo.verses), memo: memo.text,
                     startY: nil, keyboard: true, animated: false)
        sheet?.removeFromSuperview()
        sheet = nil
        onChange?()
    }

    /// 0.5초 쉬면 저장한다. 쉬지 않고 쳐도 첫 글자에서 2초가 지나면 저장한다.
    func textViewDidChange(_ textView: UITextView) {
        saveWork?.cancel()
        let now = CACurrentMediaTime(), since = dirtySince ?? now
        dirtySince = since
        let work = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, min(0.5, since + 2 - now)), execute: work)
    }

    /// 실패하면 안내를 띄우고 false. 창이 닫힌 뒤(draft == nil)에는 아무것도 안 한다.
    @discardableResult
    func save(closing: Bool = false) -> Bool {
        saveWork?.cancel()
        dirtySince = nil
        guard draft != nil, store != nil else { return true }
        do {
            try model.write { store in
                if closing { try draft?.close(overlay.textView.text, to: store) }
                else { try draft?.save(overlay.textView.text, to: store) }
            }
            return true
        } catch {
            onFail?("메모를 저장하지 못했어요")
            return false
        }
    }

    /// false면 창을 닫지 않는다
    private func closed() -> Bool {
        guard save(closing: true) else { return false }
        let written = draft.flatMap { $0.original.isEmpty ? nil : $0.id }      // 전에 써 둔 메모면
        draft = nil
        onClosed?()
        onChange?()
        if let written, store?.records.memos[written]?.off == true { offerUndo(written) }     // 비워서 지운 것
        return true
    }

    // MARK: 메모 탭에서 읽는 화면으로 넘기기

    /// 저장한 뒤 쓰던 것을 내놓고 손을 뗀다. 저장에 실패하면 nil(창과 글은 그대로).
    func handOff() -> (draft: MemoDraft, text: String, range: NSRange)? {
        guard draft != nil, save(), let draft else { return nil }
        saveWork?.cancel()
        dirtySince = nil
        self.draft = nil        // 두 곳이 같은 메모를 쓰지 않게
        return (draft, overlay.textView.text ?? "", overlay.textView.selectedRange)
    }

    /// 넘겨받아 반으로 내려간 모양으로 이어 쓴다. 글, 커서, 자판, 열 때의 글이 그대로다.
    func adopt(_ next: MemoDraft, text: String, range: NSRange) {
        draft = next
        overlay.open(title: title(next.refs), verseText: quote(next.refs), memo: text, startY: nil, keyboard: false, animated: false)
        overlay.textView.selectedRange = range
        overlay.textView.becomeFirstResponder()      // 지금 바로: 자판이 내려갔다 올라오지 않게
        overlay.layoutIfNeeded()
        overlay.setHalf(true)
        onChange?()
    }

    // MARK: 보기

    /// 메모 탭의 한 항목
    func show(_ id: String) {
        if let memo = store?.records.memos[id], !memo.off { view(id, memo) }
    }

    /// 쪽지를 누름: 하나면 그 메모, 여럿이면 목록. 자판 없이 연다.
    func open(on ref: Ref) {
        let found = store?.memos(on: ref) ?? []
        if found.count > 1 { list(ref, found) } else if let one = found.first { view(one.id, one.memo) }
    }

    private func present(_ content: UIView, top: CGFloat? = nil, dim: CGFloat) {
        let old = sheet
        let next = SheetView.present(content, in: host, top: top, dim: dim)
        next.onClose = { [weak self] in self?.onChange?() }
        sheet = next
        old?.onClose = nil
        old?.close()          // 새것을 먼저 켜고 옛것을 끈다
        onChange?()
    }

    private func view(_ id: String, _ memo: Memo) {
        guard let store else { return }
        let content = MemoReadView(title: title(memo.verses), quote: quote(memo.verses), memo: memo.text,
                                   date: MemoDate.long(memo.at, calendar: store.calendar))
        content.closeButton.addAction(UIAction { [weak self] _ in self?.sheet?.close() }, for: .touchUpInside)
        content.openButton.addAction(UIAction { [weak self] _ in
            self?.sheet?.close()
            if let first = memo.verses.first { self?.onOpenBody?(first) }
        }, for: .touchUpInside)
        content.editButton.addAction(UIAction { [weak self] _ in self?.resume(id, memo) }, for: .touchUpInside)
        content.trashButton.addAction(UIAction { [weak self] _ in self?.trash(id) }, for: .touchUpInside)
        present(content, dim: 0.28)
    }

    private func list(_ ref: Ref, _ found: [(id: String, memo: Memo)]) {
        guard let store else { return }
        let now = Date(timeIntervalSince1970: Double(store.now) / 1000)
        let items = found.map {
            (memo: VerseActions.cleanLine($0.memo.text), place: title($0.memo.verses),
             date: MemoDate.short($0.memo.at, now: now, calendar: store.calendar))
        }
        let content = MemoListView(title: title([ref]), items: items)
        content.closeButton.addAction(UIAction { [weak self] _ in self?.sheet?.close() }, for: .touchUpInside)
        content.onPick = { [weak self] i in self?.view(found[i].id, found[i].memo) }
        content.newButton.addAction(UIAction { [weak self] _ in
            let old = self?.sheet
            self?.write([ref], startY: nil)
            old?.onClose = nil
            old?.close()
            self?.sheet = nil
        }, for: .touchUpInside)
        present(content, top: Theme.scale >= 1.2 ? nil : 386, dim: 0.16)
    }

    private func trash(_ id: String) {
        saveWork?.cancel()
        dirtySince = nil
        draft = nil
        sheet?.close()
        setDeleted(id, true)
    }

    @discardableResult
    private func setDeleted(_ id: String, _ deleted: Bool) -> Bool {
        do { try model.write { try $0.setMemo(id, deleted: deleted) } }
        catch { onFail?("저장하지 못했어요"); return false }
        if deleted { offerUndo(id) }
        return true
    }

    private func offerUndo(_ id: String) {
        ToastView.show("메모를 지웠어요", in: host) { [weak self] in self?.setDeleted(id, false) ?? false }
    }
}
