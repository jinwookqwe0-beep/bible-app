import UIKit
import UniformTypeIdentifiers

/// 파일 고르기 창 하나: 본문 고르기, 백업 고르기, 내보내기. 고른 뒤와 취소한 뒤의 함수는 시연이 직접 부를 수 있다.
final class FilePicker: NSObject, UIDocumentPickerDelegate {
    private(set) var picked: ((URL) -> Void)?
    private(set) var cancelled: (() -> Void)?

    func open(_ types: [UTType], from host: UIViewController, picked: @escaping (URL) -> Void) {
        show(UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true), from: host, picked: picked)
    }

    /// 파일 앱의 고른 자리에 file의 사본을 만든다. picked는 저장에 성공했을 때만 불린다.
    func export(_ file: URL, from host: UIViewController, picked: @escaping (URL) -> Void, cancelled: @escaping () -> Void) {
        show(UIDocumentPickerViewController(forExporting: [file], asCopy: true), from: host, picked: picked, cancelled: cancelled)
    }

    private func show(_ picker: UIDocumentPickerViewController, from host: UIViewController,
                      picked: @escaping (URL) -> Void, cancelled: (() -> Void)? = nil) {
        self.picked = picked
        self.cancelled = cancelled
        picker.delegate = self
        host.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        picked?(url)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { cancelled?() }
}
