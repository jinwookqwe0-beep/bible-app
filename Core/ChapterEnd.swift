import Foundation

extension Canon {
    /// 성경 순서로 step만큼 옆 장. 창세기 1장 앞과 요한계시록 22장 뒤는 nil.
    static func neighbor(_ c: ChapterRef, _ step: Int) -> ChapterRef? {
        guard let i = indexOfChapter[c], chapters.indices.contains(i + step) else { return nil }
        return chapters[i + step]
    }
}

/// 장 끝에 보일 것과 위의 "오늘 통독". 화면은 이것을 그리기만 한다.
struct ChapterEnd: Equatable {
    enum Kind: Equatable {
        case free(previous: ChapterRef?, next: ChapterRef?)
        case done(next: ChapterRef?)        // 읽은 장: 되돌리기 + 다음 장
        case mark(target: ChapterRef?)      // 읽음 큰 단추. target이 nil이면 "통독으로"
    }
    struct Header: Equatable { let title: String; let fraction: Double }

    let kind: Kind
    let header: Header?

    /// plan: 통독으로 읽는 중인지. today와 isRead는 Store의 것.
    init(_ c: ChapterRef, plan: Bool, today: Store.Today, isRead: (ChapterRef) -> Bool) {
        let free = Kind.free(previous: Canon.neighbor(c, -1), next: Canon.neighbor(c, 1))
        let share = today.chapters
        // 통독의 장: 읽은 장, 오늘 몫의 장, 오늘 몫을 다 읽은 뒤의 다음 장
        let inPlan = plan && (isRead(c) || share.contains(c) || (today.unread.isEmpty && today.next == c))
        guard inPlan else { kind = free; header = nil; return }

        if isRead(c) {
            kind = .done(next: Canon.neighbor(c, 1))
        } else {
            // 오늘 몫에서 이 장 뒤의 안 읽은 장, 없으면 몫의 첫 안 읽은 장
            let rest = today.unread.filter { $0 != c }
            let after = share.firstIndex(of: c).flatMap { i in share[(i + 1)...].first { rest.contains($0) } }
            kind = .mark(target: share.contains(c) ? after ?? rest.first : nil)
        }

        if share.count > 1, let i = share.firstIndex(of: c) {
            let done = share.filter(isRead).count
            header = Header(title: "오늘 통독 \(i + 1)/\(share.count)", fraction: Double(done) / Double(share.count))
        } else {
            let book = Canon.books[c.book - 1]
            let done = (1...book.chapters).filter { isRead(ChapterRef(c.book, $0)) }.count
            header = Header(title: "오늘 통독", fraction: Double(done) / Double(book.chapters))
        }
    }

    /// "1장 읽음", "1편 읽음"
    static func readLabel(_ c: ChapterRef) -> String { "\(c.chapter)\(Canon.books[c.book - 1].unit) 읽음" }

    /// "2장으로". 다른 권이면 "출애굽기 1장으로", 좁은 단추는 "출 1장으로"
    static func goLabel(_ target: ChapterRef, from c: ChapterRef, short: Bool = false) -> String {
        let b = Canon.books[target.book - 1]
        let name = target.book == c.book ? "" : (short ? b.short : b.name) + " "
        return "\(name)\(target.chapter)\(b.unit)으로"
    }
}
