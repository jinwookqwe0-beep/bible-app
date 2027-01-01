import Foundation

enum VerseKind: Equatable {
    case normal
    case none                 // "(없음)", "[없음]"
    case grouped(with: Int?)  // "상동", "[1절과 같음]": 글이 실려 있는 뿌리 절
}

struct Verse {
    let number: Int, text: String, kind: VerseKind
}

struct Chapter {
    let title: String?        // 시편 표제
    let verses: [Verse]
}

struct TextError: Error, CustomStringConvertible {
    let problems: [String]
    var description: String { problems.prefix(10).joined(separator: "; ") }
}

/// 검사를 통과한 본문 하나
struct Scripture {
    let name: String, credit: String
    let books: [[Chapter]]          // [권-1][장-1]
    private(set) var verseCount = 0, noneCount = 0, groupedCount = 0
    private(set) var missing: [Ref] = []      // 번호가 건너뛴 절. 통과시키고 보고만 한다
    private(set) var warnings: [String] = []

    func chapter(_ c: ChapterRef) -> Chapter? { c.isValid ? books[c.book - 1][c.chapter - 1] : nil }
    func verse(_ r: Ref) -> Verse? { chapter(ChapterRef(r.book, r.chapter))?.verses.first { $0.number == r.verse } }

    private struct File: Decodable {
        struct V: Decodable { let 절: Int, 글: String }
        struct C: Decodable { let 장: Int, 표제: String?, 절: [V] }
        struct B: Decodable { let 번호: Int, 이름: String, 장: [C] }
        let 이름: String?, 저작자표시: String?, 책: [B]
    }

    init(data: Data) throws {
        let file: File
        do { file = try JSONDecoder().decode(File.self, from: data) }
        catch { throw TextError(problems: ["본문 파일 모양이 아니에요"]) }
        var problems: [String] = []
        name = file.이름 ?? ""
        credit = file.저작자표시 ?? ""
        if file.책.count != 66 { problems.append("권 수 \(file.책.count) (66이어야 함)") }
        var out: [[Chapter]] = []
        for (b, book) in zip(Canon.books, file.책) {
            if book.번호 != b.number || Query.bookName(book.이름) != b.name {
                problems.append("\(b.number)번째 권이 \(b.name)이 아님: \(book.번호) \(book.이름)")
            }
            if book.장.map(\.장) != Array(1...b.chapters) { problems.append("\(b.name) 장 번호가 1~\(b.chapters)이 아님") }
            var chapters: [Chapter] = []
            for c in book.장 {
                var verses: [Verse] = []
                var last = 0
                if c.절.isEmpty { problems.append("\(b.name) \(c.장)장에 절이 없음") }
                for v in c.절 {
                    let at = "\(b.name) \(c.장):\(v.절)"
                    let text = v.글.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
                    if v.절 <= last || v.절 > 999 { problems.append("\(at) 절 번호 중복·역순·범위 밖"); continue }
                    for n in (last + 1)..<v.절 { missing.append(Ref(b.number, c.장, n)) }
                    if text.isEmpty { problems.append("\(at) 빈 절") }
                    if Self.broken(text) { problems.append("\(at) 깨진 글자") }
                    if text.unicodeScalars.contains(where: { $0.isASCII && $0.properties.isAlphabetic }) {
                        warnings.append("\(at) 로마자 섞임")
                    }
                    let kind = Self.kind(of: text, number: v.절, previous: last, earlier: verses)
                    switch kind {
                    case .none: noneCount += 1
                    case .grouped: groupedCount += 1
                    case .normal: break
                    }
                    verses.append(Verse(number: v.절, text: text, kind: kind))
                    last = v.절
                }
                verseCount += verses.count
                let title = c.표제?.precomposedStringWithCanonicalMapping
                if let title, Self.broken(title) { problems.append("\(b.name) \(c.장)장 표제에 깨진 글자") }
                chapters.append(Chapter(title: title, verses: verses))
            }
            out.append(chapters)
        }
        if !problems.isEmpty { throw TextError(problems: problems) }
        books = out
    }

    private static func broken(_ s: String) -> Bool {
        s.unicodeScalars.contains {
            $0.value == 0xFFFD || $0.properties.generalCategory == .control || $0.properties.generalCategory == .privateUse
        }
    }

    // 글 전체가 표시일 때만 인정한다("동일"·"없음"이 든 진짜 절이 걸리지 않게).
    private static let nonePattern = try! NSRegularExpression(pattern: #"^[(\[]\s*없음\s*[)\]]$"#)
    private static let groupPattern = try! NSRegularExpression(
        pattern: #"^[(\[]?\s*(?:상동|(?:(\d+)\s*절|앞\s*절)\s*(?:과|와)\s*(?:상동|같음|동일))\s*[)\]]?$"#)

    private static func kind(of text: String, number: Int, previous: Int, earlier: [Verse]) -> VerseKind {
        let all = NSRange(location: 0, length: text.utf16.count)
        if nonePattern.firstMatch(in: text, range: all) != nil { return .none }
        guard let m = groupPattern.firstMatch(in: text, range: all) else { return .normal }
        var root = previous
        if let r = Range(m.range(at: 1), in: text), let n = Int(text[r]) { root = n }
        guard root > 0, root < number, let v = earlier.first(where: { $0.number == root }) else { return .grouped(with: nil) }
        if v.kind == .none { return .grouped(with: nil) }
        if case .grouped(let further) = v.kind { return .grouped(with: further) }
        return .grouped(with: root)
    }
}

/// 앱이 쓰는 본문 자리. 검사에 떨어지면 쓰던 파일을 건드리지 않는다.
struct TextLibrary {
    let folder: URL
    var file: URL { folder.appendingPathComponent("bible.json") }

    func current() throws -> Scripture { try Scripture(data: Data(contentsOf: file)) }

    @discardableResult
    func install(from source: URL) throws -> Scripture {
        let data = try Data(contentsOf: source)
        let text = try Scripture(data: data)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        return text
    }
}
