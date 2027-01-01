import UIKit
import UniformTypeIdentifiers

/// 백업(파일로 내보내기)과 되살리기. 파일 고르기 창에서 고른 뒤의 함수(exported, pickedBackup)는 시연이 직접 부른다.
extension RootController {
    /// 설정 창 안의 다음 화면
    func openBackup() {
        guard let sheet, panel != nil else { return }
        let page = BackupPage(model: model)
        page.onBack = { [weak sheet] in sheet?.pop() }
        page.onClose = { [weak sheet] in sheet?.close() }
        page.onResize = { [weak self, weak sheet, weak page] in
            guard let self, let page, sheet?.current === page else { return }
            sheet?.resize(page.fitHeight(self.view.bounds.width))
        }
        for button in [page.export, page.first] {
            button.addAction(UIAction { [weak self] _ in self?.exportBackup() }, for: .touchUpInside)
        }
        page.restore.addAction(UIAction { [weak self] _ in self?.pickBackup() }, for: .touchUpInside)
        backupPage = page
        sheet.push(page, height: page.fitHeight(view.bounds.width))
    }

    private var exportFolder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("backup-out") }

    /// 내보낼 임시 파일. 지난번에 남은 것은 먼저 치운다.
    func makeExportFile() -> URL? {
        try? FileManager.default.removeItem(at: exportFolder)
        guard let store = model.store, let data = try? store.export() else { return nil }
        let now = Date(timeIntervalSince1970: Double(store.now) / 1000)
        let url = exportFolder.appendingPathComponent(BackupTime.fileName(now: now, calendar: store.calendar))
        do {
            try FileManager.default.createDirectory(at: exportFolder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch { return nil }
        return url
    }

    /// 저장에 성공했을 때만 "마지막 백업"을 남긴다. 취소하거나 실패하면 그대로다.
    func exportBackup() {
        guard let file = makeExportFile() else { return showNote("백업 파일을 만들지 못했어요.") }
        files.export(file, from: self, picked: { [weak self] _ in self?.exported() },
                     cancelled: { [weak self] in self?.dropExportFile() })
    }

    func dropExportFile() { try? FileManager.default.removeItem(at: exportFolder) }

    func exported() {
        do { try model.store?.didExport() }
        catch { showNote("마지막 백업 때를 남기지 못했어요.") }
        dropExportFile()
        // 기록은 안 바뀌어 알림이 없다: 직접 새로 고친다
        backupPage?.refresh()
        backupPage?.onResize?()
        panel?.refresh()
        plan.refreshDue()
    }

    func pickBackup() {
        files.open([.json], from: self) { [weak self] in self?.pickedBackup($0) }
    }

    /// 고른 파일을 읽어 갈림대로 보인다. 여기서는 아무것도 저장하지 않는다.
    func pickedBackup(_ url: URL) {
        guard let store = model.store else { return showNote(ReaderController.noStore) }
        guard let data = try? Data(contentsOf: url) else { return showNote("파일을 읽지 못했어요.") }
        let preview: Store.Preview
        do { preview = try store.preview(data) }
        catch StoreError.newerVersion { return showNote("더 새로운 앱에서 만든 백업이에요. 앱을 먼저 새 판으로 바꿔 주세요.") }
        catch { return showNote("백업 파일이 아니에요. 다른 파일을 골라 주세요.") }
        let now = Date(timeIntervalSince1970: Double(store.now) / 1000)
        func time(_ at: Int?, short: Bool) -> String {
            at.map { BackupTime.text($0, now: now, calendar: store.calendar, short: short) } ?? ""
        }
        switch preview.kind {
        case .same:
            showNote("이 폰과 백업이 같아요")
        case .empty:
            let page = RestorePage(preview: preview, saved: time(preview.savedAt, short: false), fromFirst: position != nil)
            page.restore.addAction(UIAction { [weak self] _ in self?.restore(data, backupOnly: true) }, for: .touchUpInside)
            page.again.addAction(UIAction { [weak self] _ in self?.pickBackup() }, for: .touchUpInside)
            page.cancel.addAction(UIAction { [weak self] _ in self?.dropRestorePage() }, for: .touchUpInside)
            showRestorePage(page, height: page.fitHeight(view.bounds.width))
        case .differ:
            let page = DifferPage(preview: preview, mine: time(preview.mineChanged, short: true), backup: time(preview.backupChanged, short: true))
            page.merge.addAction(UIAction { [weak self] _ in self?.restore(data, backupOnly: false) }, for: .touchUpInside)
            page.keepBackup.addAction(UIAction { [weak self] _ in self?.restore(data, backupOnly: true) }, for: .touchUpInside)
            page.keepMine.addAction(UIAction { [weak self] _ in self?.dropRestorePage() }, for: .touchUpInside)
            showRestorePage(page, height: view.bounds.height - 62)
        }
    }

    /// 설정에서는 설정 창 안으로, 처음 화면에서는 그 위에 창을 올린다
    private func showRestorePage(_ page: SheetPage, height: CGFloat) {
        if panel != nil, let sheet {
            if restorePage != nil && sheet.current === restorePage { sheet.pop() }
            sheet.push(page, height: height)
        } else {
            if restorePage != nil { sheet?.remove() }
            let next = SheetView.present(page, in: view, height: height)
            position?.accessibilityElementsHidden = true
            next.onClose = { [weak self] in self?.position?.accessibilityElementsHidden = false }
            sheet = next
        }
        restorePage = page
    }

    func dropRestorePage() {
        if panel != nil { sheet?.pop() } else { sheet?.close() }
        restorePage = nil
    }

    /// 백업을 들인다. 기록이 실제로 바뀌었을 때만 되돌리기를 붙인다.
    func restore(_ data: Data, backupOnly: Bool) {
        let fromFirst = position != nil
        if fromFirst { plan.didHide() }
        let before = model.store?.records.content
        do { try model.write { try $0.importBackup(data, backupOnly: backupOnly) } }
        catch {
            if fromFirst { plan.willShow(.tab) }
            return showNote("저장하지 못했어요")
        }
        // 지운 때만 바뀐 것은 바뀐 것이 아니다
        let changed = model.store?.records.content != before
        let undoable = changed && model.store?.canUndoRestore == true
        restorePage = nil
        let toast = { [weak self] in
            guard let self else { return }
            let undo: (() -> Bool)? = undoable ? { [weak self] in
                do { try self?.model.write { try $0.undoRestore() } }
                catch { self?.showNote("저장하지 못했어요"); return false }
                return true
            } : nil
            let shown = ToastView.show(changed ? "백업에서 되살렸어요" : "바뀐 것이 없어요", in: self.view, undo: undo)
            self.restoreToast = undoable ? shown : nil
        }
        guard fromFirst else {
            sheet?.close()
            return toast()
        }
        if let first = Position.next(after: model.store?.records.position.last) { reader.open(first) }
        model.startedAt = model.store?.now
        sheet?.remove()         // 덮은 화면과 함께 나가지 않게 먼저 치운다
        enterPlan(done: toast)
    }

    /// 되살린 뒤 다른 저장이 있으면 되돌릴 수 없으므로 띠를 치운다
    @objc func dropStaleUndo() {
        guard let toast = restoreToast, model.store?.canUndoRestore != true else { return }
        toast.dismiss()
        restoreToast = nil
    }
}
