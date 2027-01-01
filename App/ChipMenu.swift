import UIKit

/// 장 칸을 길게 누르면 읽음을 바꾼다. 고르기와 통독의 오늘 칸이 같이 쓴다.
@MainActor
final class ChipMenu: NSObject, UIContextMenuInteractionDelegate {
    private let model: AppModel
    private let host: () -> UIView?        // 띠를 붙일 곳(창이 떠 있으면 창 안)

    init(model: AppModel, host: @escaping () -> UIView?) {
        self.model = model
        self.host = host
    }

    func attach(_ tile: ChapterTile, _ chapter: ChapterRef) {
        tile.chapter = chapter
        tile.menu = self
        tile.addInteraction(UIContextMenuInteraction(delegate: self))
    }

    func actions(_ chapter: ChapterRef) -> [ChipAction] {
        ChipAction.list(chapter, isRead: model.store?.isRead(chapter) ?? false)
    }

    func perform(_ action: ChipAction, on chapter: ChapterRef) {
        guard let host = host() else { return }
        host.endEditing(true)          // 자판이 띠를 가리지 않게
        var before: Store.ReadUndo?
        do {
            try model.write { store in
                switch action.kind {
                case .only: before = try store.setRead(chapter, true)
                case .through: before = try store.readThrough(chapter)
                case .unread: before = try store.setRead(chapter, false)
                }
            }
        } catch {
            ToastView.show("저장하지 못했어요", in: host)
            return
        }
        guard let before else { return }
        offerUndo(action.done, before, in: host)
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let chapter = (interaction.view as? ChapterTile)?.chapter else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: (self?.actions(chapter) ?? []).map { action in
                UIAction(title: action.title) { _ in self?.perform(action, on: chapter) }
            })
        }
    }

    /// 되돌리기가 저장에 실패하면 같은 되돌리기를 붙인 띠를 다시 띄운다(안내도 단추도 남게)
    private func offerUndo(_ text: String, _ before: Store.ReadUndo, in host: UIView) {
        ToastView.show(text, in: host) { [weak self, weak host] in
            guard let self, let host else { return false }
            do { try self.model.write { try $0.undo(before) } }
            catch {
                self.offerUndo("저장하지 못했어요", before, in: host)
                return false
            }
            return true
        }
    }
}
