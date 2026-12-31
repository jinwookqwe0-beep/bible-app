import Foundation

enum Place: Equatable {
    case chapter(ChapterRef)
    case verse(Ref)
    case outOfRange(book: Int)     // 권은 알아들었지만 그 장·절이 없다
}

struct SearchResult {
    var books: [Int] = []
    var place: Place?
    var verses: [Ref] = []
}

enum Query {
    private static let initials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    private static let compound: [Character: String] = [
        "ㄳ": "ㄱㅅ", "ㄵ": "ㄴㅈ", "ㄶ": "ㄴㅎ", "ㄺ": "ㄹㄱ", "ㄻ": "ㄹㅁ", "ㄼ": "ㄹㅂ",
        "ㄽ": "ㄹㅅ", "ㄾ": "ㄹㅌ", "ㄿ": "ㄹㅍ", "ㅀ": "ㄹㅎ", "ㅄ": "ㅂㅅ",
    ]

    /// NFC로 맞추고 붙은 자음을 푼다
    static func normalize(_ s: String) -> String {
        s.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
            .map { compound[$0] ?? String($0) }.joined()
    }

    /// 빈칸을 없애고 요한일서 → 요한1서
    static func bookName(_ s: String) -> String {
        var t = normalize(s).filter { !$0.isWhitespace }
        for (a, b) in [("요한일서", "요한1서"), ("요한이서", "요한2서"), ("요한삼서", "요한3서")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }

    /// 권 이름의 적는 법. 요한1서는 요한일서로도 친다.
    static func spellings(_ b: Book) -> [String] {
        guard (62...64).contains(b.number) else { return [b.name] }
        return [b.name, ["요한일서", "요한이서", "요한삼서"][b.number - 62]]
    }

    static func initialsOf(_ s: String) -> String {
        String(s.map { c -> Character in
            guard let u = c.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(u) else { return c }
            return initials[Int(u - 0xAC00) / 588]
        })
    }

    // 긴 이름부터 맞춰 봐야 "요한1서"가 요한복음 1장이 되지 않는다.
    private static let aliases: [(alias: String, book: Int)] = {
        var list: [(String, Int)] = []
        for b in Canon.books { list += [(b.name, b.number), (b.short, b.number), (initialsOf(b.name), b.number)] }
        list += [("마태", 40), ("마가", 41), ("누가", 42), ("요한", 43), ("계시록", 66),
                 ("요한일서", 62), ("요한이서", 63), ("요한삼서", 64),
                 (initialsOf("요한일서"), 62), (initialsOf("요한이서"), 63), (initialsOf("요한삼서"), 64)]
        return list.sorted { $0.0.count > $1.0.count }
    }()

    private static let numbers = try! NSRegularExpression(
        pattern: #"^(\d+)\s*(?:(?:장|편|:|\s)\s*(?:(\d+)\s*절?)?)?$"#)

    /// "룻 1:16", "룻1장16절", "시 23편". 권 이름 뒤에 숫자가 있어야 자리다.
    static func place(_ q: String, in text: Scripture) -> Place? {
        for (alias, book) in aliases {
            var i = q.startIndex, matched = 0
            for c in alias {
                while i < q.endIndex, q[i].isWhitespace { i = q.index(after: i) }
                guard i < q.endIndex, q[i] == c else { break }
                i = q.index(after: i); matched += 1
            }
            guard matched == alias.count else { continue }
            let rest = String(q[i...]).trimmingCharacters(in: .whitespaces)
            guard let m = numbers.firstMatch(in: rest, range: NSRange(location: 0, length: rest.utf16.count)) else { continue }
            func number(_ n: Int) -> Int? {
                Range(m.range(at: n), in: rest).map { Int(rest[$0]) ?? Int.max }   // 너무 긴 숫자는 범위 밖
            }
            var chapter = number(1)!, verse = number(2)
            // 한 장짜리 권의 "유 5"는 5절이다. "유 1"은 1장.
            if Canon.books[book - 1].chapters == 1, verse == nil, chapter > 1 { verse = chapter; chapter = 1 }
            let c = ChapterRef(book, chapter)
            guard let found = text.chapter(c) else { return .outOfRange(book: book) }
            guard let verse else { return .chapter(c) }
            guard found.verses.contains(where: { $0.number == verse }) else { return .outOfRange(book: book) }
            return .verse(Ref(book, chapter, verse))
        }
        return nil
    }
}

extension Scripture {
    func search(_ raw: String) -> SearchResult {
        var result = SearchResult()
        let q = Query.normalize(raw)
        let name = Query.bookName(q)
        if name.isEmpty { return result }

        // 숫자가 있으면 자리("ㄹㄱ 2"도), 첫소리만 쳤으면 권, 나머지는 낱말
        if q.contains(where: \.isNumber), let place = Query.place(q, in: self) {
            result.place = place
            return result
        }
        if name.contains(where: { "ㄱ"..."ㅎ" ~= $0 }), name.allSatisfy({ ("ㄱ"..."ㅎ" ~= $0) || $0.isNumber }) {
            let all = Canon.books.map { b in (number: b.number, initials: Query.spellings(b).map(Query.initialsOf)) }
            let first = all.filter { $0.initials.contains { $0.hasPrefix(name) } }.map(\.number)
            result.books = first + all.filter { !first.contains($0.number) && $0.initials.contains { $0.contains(name) } }.map(\.number)
            return result
        }
        let typed = q.filter { !$0.isWhitespace }     // 치는 중인 "요한일"도 잡는다
        result.books = Canon.books.filter { b in
            b.short == name || Query.spellings(b).contains { $0.contains(name) || $0.contains(typed) }
        }.map(\.number)
        for (b, chapters) in books.enumerated() {
            for (c, chapter) in chapters.enumerated() {
                for v in chapter.verses where v.kind == .normal && v.text.range(of: q, options: .literal) != nil {
                    result.verses.append(Ref(b + 1, c + 1, v.number))
                }
            }
        }
        return result
    }
}
