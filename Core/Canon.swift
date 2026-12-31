import Foundation

/// 66권 1,189장의 고정 표. 통독과 기록 자리는 본문 파일이 아니라 이 표를 따른다.
struct Book {
    let number: Int, name: String, short: String, chapters: Int
    var unit: String { number == 19 ? "편" : "장" }
}

/// 성경 묶음의 색. 값은 화면(Theme)에 있다.
enum Tone: String, CaseIterable { case ochre, teal, clay, navy, sage, plum, umber }

struct BookGroup { let name: String, count: Int, tone: Tone }

/// 장 자리 (권 1~66, 장)
struct ChapterRef: Hashable, Comparable {
    let book: Int, chapter: Int
    init(_ book: Int, _ chapter: Int) { self.book = book; self.chapter = chapter }
    var key: String { "\(book).\(chapter)" }
    init?(key: String) {
        let p = key.split(separator: ".", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard p.count == 2 else { return nil }
        self.init(p[0], p[1])
        guard isValid, self.key == key else { return nil }
    }
    var isValid: Bool { (1...66).contains(book) && chapter >= 1 && chapter <= Canon.books[book - 1].chapters }
    static func < (a: Self, b: Self) -> Bool { (a.book, a.chapter) < (b.book, b.chapter) }
}

/// 절 자리. 글자가 아니라 숫자라 본문을 바꿔도 안 밀린다.
struct Ref: Hashable, Comparable, Codable {
    let book: Int, chapter: Int, verse: Int
    init(_ book: Int, _ chapter: Int, _ verse: Int) { self.book = book; self.chapter = chapter; self.verse = verse }
    var key: String { "\(book).\(chapter).\(verse)" }
    init?(key: String) {
        let p = key.split(separator: ".", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        self.init(p[0], p[1], p[2])
        guard isValid, self.key == key else { return nil }
    }
    // 지금 본문에 그 절이 있는지는 보지 않는다(새 본문에 없는 절의 기록도 남긴다).
    var isValid: Bool { ChapterRef(book, chapter).isValid && (1...999).contains(verse) }
    static func < (a: Self, b: Self) -> Bool { (a.book, a.chapter, a.verse) < (b.book, b.chapter, b.verse) }
}

enum Canon {
    static let books: [Book] = """
    창세기 창 50,출애굽기 출 40,레위기 레 27,민수기 민 36,신명기 신 34,여호수아 수 24,사사기 삿 21,룻기 룻 4,사무엘상 삼상 31,\
    사무엘하 삼하 24,열왕기상 왕상 22,열왕기하 왕하 25,역대상 대상 29,역대하 대하 36,에스라 스 10,느헤미야 느 13,에스더 에 10,욥기 욥 42,\
    시편 시 150,잠언 잠 31,전도서 전 12,아가 아 8,이사야 사 66,예레미야 렘 52,예레미야애가 애 5,에스겔 겔 48,다니엘 단 12,호세아 호 14,\
    요엘 욜 3,아모스 암 9,오바댜 옵 1,요나 욘 4,미가 미 7,나훔 나 3,하박국 합 3,스바냐 습 3,학개 학 2,스가랴 슥 14,말라기 말 4,\
    마태복음 마 28,마가복음 막 16,누가복음 눅 24,요한복음 요 21,사도행전 행 28,로마서 롬 16,고린도전서 고전 16,고린도후서 고후 13,\
    갈라디아서 갈 6,에베소서 엡 6,빌립보서 빌 4,골로새서 골 4,데살로니가전서 살전 5,데살로니가후서 살후 3,디모데전서 딤전 6,\
    디모데후서 딤후 4,디도서 딛 3,빌레몬서 몬 1,히브리서 히 13,야고보서 약 5,베드로전서 벧전 5,베드로후서 벧후 3,요한1서 요일 5,\
    요한2서 요이 1,요한3서 요삼 1,유다서 유 1,요한계시록 계 22
    """.split(separator: ",").enumerated().map { i, row in
        let f = row.split(separator: " ")
        return Book(number: i + 1, name: String(f[0]), short: String(f[1]), chapters: Int(f[2])!)
    }

    static let groups: [BookGroup] = [
        BookGroup(name: "율법서", count: 5, tone: .ochre), BookGroup(name: "역사서", count: 12, tone: .teal),
        BookGroup(name: "시가서", count: 5, tone: .clay), BookGroup(name: "대선지서", count: 5, tone: .navy),
        BookGroup(name: "소선지서", count: 12, tone: .sage), BookGroup(name: "복음서", count: 4, tone: .plum),
        BookGroup(name: "사도행전", count: 1, tone: .teal), BookGroup(name: "바울 서신", count: 13, tone: .umber),
        BookGroup(name: "공동 서신", count: 8, tone: .clay), BookGroup(name: "예언서", count: 1, tone: .navy),
    ]

    private static let groupOfBook: [BookGroup] = groups.flatMap { g in Array(repeating: g, count: g.count) }

    static func group(of book: Int) -> BookGroup { groupOfBook[book - 1] }

    /// "룻기 1장", "시편 23편"
    static func title(_ c: ChapterRef) -> String {
        let b = books[c.book - 1]
        return "\(b.name) \(c.chapter)\(b.unit)"
    }

    /// 성경 순서의 모든 장
    static let chapters: [ChapterRef] = books.flatMap { b in (1...b.chapters).map { ChapterRef(b.number, $0) } }

    static let indexOfChapter: [ChapterRef: Int] = Dictionary(uniqueKeysWithValues: chapters.enumerated().map { ($1, $0) })
}
