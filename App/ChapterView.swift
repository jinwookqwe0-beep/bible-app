import UIKit

/// 한 장: 스크롤, 본문, 고른 절 밑줄, 장 끝. 읽는 화면은 앞·지금·뒤 셋을 둔다.
final class ChapterView: UIView, UIScrollViewDelegate {
    let scroll = UIScrollView()
    let page = PageView(frame: .zero)
    let underline = UnderlineView(frame: .zero)
    let end = EndView(frame: .zero)
    private(set) var chapter: ChapterRef?        // 지금 담은 장
    /// 손가락(과 그 관성)이 옮긴 스크롤
    var onFingerScroll: ((ChapterView, CGFloat, CGFloat) -> Void)?
    var onStopped: ((ChapterView) -> Void)?
    private var lastY: CGFloat = 0
    var awaiting: Int?                           // 화면 스레드 밖의 배치를 기다리는 번호
    /// 본문 보기와 한 줄 칸에서 끝의 절도 올릴 수 있게 아래를 잠시 늘린 만큼
    var spare: CGFloat = 0 { didSet { scroll.contentInset.bottom = spare } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.bg
        scroll.contentInsetAdjustmentBehavior = .never     // 자판·메뉴가 본문을 밀지 않는다
        scroll.alwaysBounceVertical = true
        scroll.delegate = self
        scroll.addSubview(page)
        scroll.addSubview(underline)
        scroll.addSubview(end)
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
    }

    var bottomOffset: CGFloat { scroll.contentSize.height - scroll.bounds.height + spare }

    /// 늘린 곳까지 내려가 있지 않을 때만 거둔다(도로 튀지 않게)
    func trim() {
        if scroll.contentOffset.y <= scroll.contentSize.height - scroll.bounds.height { spare = 0 }
    }

    /// 장을 담아 그린다. 다른 장이면 맨 위에서 연다. 같은 장은 스크롤 자리를 그대로 둔다.
    func show(_ next: ChapterRef, _ content: Chapter, records: Records, highlighted: Set<Int>,
              ending: ChapterEnd, credit: String, size: CGSize, safeTop: CGFloat, typeset: Typeset) {
        let fresh = chapter != next
        if fresh {
            end.hold = false
            spare = 0
        }
        chapter = next
        awaiting = nil
        frame.size = size
        scroll.frame = bounds
        page.show(next, content)
        page.marks = verseMarks(book: next.book, chapter: next.chapter, records: records, present: Set(content.verses.map(\.number)))
        page.highlighted = highlighted
        if fresh { page.selected = [] }
        page.rebuild(width: size.width, safeTop: safeTop, typeset: typeset)
        end.show(ending, chapter: next, credit: credit)
        layoutContent()
        if fresh { toTop() }
        tile()
        underline.update(page)
    }

    /// 장 끝은 마지막 줄의 밑줄선에서 48 아래
    func layoutContent() {
        end.frame = CGRect(x: 0, y: page.lastBaseline + 48, width: page.bounds.width, height: end.height(width: page.bounds.width))
        scroll.contentSize = CGSize(width: page.bounds.width, height: max(page.frame.height, end.frame.maxY + 100))
    }

    func toTop() { setOffset(0) }

    /// 코드가 옮기는 스크롤. 막대 숨기기에 세지 않는다.
    func setOffset(_ y: CGFloat) {
        lastY = y
        scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        tile()
    }

    func tile() { page.tile(CGRect(origin: scroll.contentOffset, size: scroll.bounds.size)) }

    func forget() {
        chapter = nil
        awaiting = nil
        end.hold = false
        spare = 0
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        tile()
        let y = scrollView.contentOffset.y, from = lastY
        lastY = y
        if scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating { onFingerScroll?(self, from, y) }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { onStopped?(self) }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { onStopped?(self) }

    // 상태 막대를 눌러 맨 위로 온 것
    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        onFingerScroll?(self, 0, 0)
        onStopped?(self)
    }
}
