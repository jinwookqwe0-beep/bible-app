import Foundation

enum StoreError: Error {
    case readFailed(String)   // 읽지 못함: Store를 만들지 않으므로 빈 상태를 덮어쓸 길이 없다
    case newerVersion         // 모르는 새 판: 그대로 둔다
    case invalid              // 가져온 파일이 기록 파일이 아님
}

/// 기록 폴더 하나. 열기에 성공해야만 만들어지고, 그래야만 저장할 수 있다.
final class Store {
    static let version = 1
    static let keepDays = 14, keepImports = 5

    enum Status: Equatable {
        case firstRun, loaded
        case restoredMissing          // 본 파일이 없어 사본으로 살림
        case restoredBroken(URL)      // 깨진 파일은 따로 두고 사본으로 살림
        case lost(URL?)               // 살릴 사본이 없어 빈 상태로 시작
    }

    private struct Head: Decodable { let version: Int; let savedAt: Int? }
    private struct File: Codable { let version: Int; let savedAt: Int; let records: Records }

    let folder: URL
    private let clock: () -> Date
    let calendar: Calendar
    private(set) var records = Records()
    private(set) var status = Status.firstRun
    private(set) var copyFailed = false     // 본 파일은 저장됐지만 사본을 못 만듦
    private var checkedCopies: Set<String> = []
    // 아직 밖으로 안 나간 메모 판. 고쳐 쓸 때 계보에 안 남겨 글자마다 늘지 않게 한다.
    private var freshRevs: [String: String] = [:]
    private var freshDay = ""

    private var main: URL { folder.appendingPathComponent("records.json") }
    private var copies: URL { folder.appendingPathComponent("copies") }
    private var broken: URL { folder.appendingPathComponent("broken") }
    var now: Int { Int((clock().timeIntervalSince1970 * 1000).rounded()) }

    /// 하루가 바뀌는 시각(시). Planner와 같은 새벽 4시.
    static let dayStartHour = 4
    var todayKey: String {
        let d = calendar.date(byAdding: .hour, value: -Self.dayStartHour, to: clock()) ?? clock()
        var g = Calendar(identifier: .gregorian); g.timeZone = calendar.timeZone
        let c = g.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// 다음 하루가 시작하는 때(새벽 4시)까지 남은 초
    var secondsToNextDay: TimeInterval {
        let now = clock()
        let next = calendar.nextDate(after: now, matching: DateComponents(hour: Self.dayStartHour), matchingPolicy: .nextTime)
        return next?.timeIntervalSince(now) ?? 86400
    }

    init(folder: URL, clock: @escaping () -> Date = Date.init, calendar: Calendar = .autoupdatingCurrent) throws {
        self.folder = folder; self.clock = clock; self.calendar = calendar
        do {
            for d in [folder, copies] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        } catch { throw StoreError.readFailed("\(error)") }
        try? FileManager.default.removeItem(at: undoAside)      // 저장하다 꺼져 남은 것
        try load()
    }

    /// 가져온 파일의 꼴: 새 판 안내는 기록 파일일 때만. 아니면 백업 파일이 아니다.
    private struct Shape: Decodable {
        let savedAt: Int, records: Object
        struct Object: Decodable {
            private enum Key: String, CodingKey { case any }
            init(from decoder: Decoder) throws { _ = try decoder.container(keyedBy: Key.self) }
        }
    }

    // MARK: 읽기

    /// 없으면 nil. 그 밖의 오류는 읽기 오류다(fileExists는 권한 오류에도 false라 쓰지 않는다).
    private static func read(_ url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch let e as CocoaError where e.code == .fileReadNoSuchFile || e.code == .fileNoSuchFile { return nil }
        catch { throw StoreError.readFailed("\(error)") }
    }

    private static func head(_ data: Data) -> Head? { try? JSONDecoder().decode(Head.self, from: data) }

    /// 판 번호부터 본다. 깨졌으면 nil.
    private static func parse(_ data: Data) throws -> File? {
        guard let h = head(data) else { return nil }
        if h.version > version { throw StoreError.newerVersion }
        guard h.version == version, let f = try? JSONDecoder().decode(File.self, from: data), f.records.isValid else { return nil }
        return f
    }

    private func load() throws {
        let data = try Self.read(main)
        if let data, let f = try Self.parse(data) {
            records = f.records; status = .loaded
            writeDailyCopy(data)
            return
        }
        // 본 파일이 없거나 깨짐: 사본에서 가장 늦게 저장한 것
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: copies.path).filter { $0.hasSuffix(".json") } }
        catch { throw StoreError.readFailed("\(error)") }
        var found: [(savedAt: Int, data: Data)] = []
        for n in names {
            if let d = try Self.read(copies.appendingPathComponent(n)) { found.append((Self.head(d)?.savedAt ?? 0, d)) }
        }
        var good: (data: Data, file: File)?
        for c in found.sorted(by: { $0.savedAt > $1.savedAt }) {
            // 가장 새 사본이 새 판이면 조용히 옛 사본으로 내려가지 않고 여기서 멈춘다
            if let f = try Self.parse(c.data) { good = (c.data, f); break }
        }
        var kept: URL?
        if let data {
            // 따로 남기기에 실패하면 아무것도 쓰지 않는다
            do {
                try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
                let url = broken.appendingPathComponent("records-\(now)-\(UUID().uuidString.prefix(8)).json")
                try data.write(to: url, options: .withoutOverwriting)
                kept = url
            } catch { throw StoreError.readFailed("깨진 파일을 따로 남기지 못함: \(error)") }
        }
        if let good {
            try good.data.write(to: main, options: .atomic)
            records = good.file.records
            status = kept.map(Status.restoredBroken) ?? .restoredMissing
            writeDailyCopy(good.data)
        } else {
            status = data == nil && names.isEmpty ? .firstRun : .lost(kept)
        }
    }

    // MARK: 쓰기

    private func encode(_ r: Records) throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        return try e.encode(File(version: Self.version, savedAt: now, records: r))
    }

    private func save(_ new: Records) throws {
        if new == records { return }
        guard new.isValid else { throw StoreError.invalid }
        let data = try encode(new)
        // 되살린 뒤에 쓴 것을 되돌리기가 지우지 않게 먼저 치운다. 쓰기에 실패하면 제자리에 돌려놓는다.
        do { try FileManager.default.moveItem(at: undoFile, to: undoAside) }
        catch let e as CocoaError where e.code == .fileNoSuchFile || e.code == .fileReadNoSuchFile {}
        do { try data.write(to: main, options: .atomic) }
        catch {
            try? FileManager.default.moveItem(at: undoAside, to: undoFile)
            throw error
        }
        try? FileManager.default.removeItem(at: undoAside)
        records = new                      // 저장에 성공한 뒤에만 바꾼다
        writeDailyCopy(data)
    }

    /// 검사를 통과한 것만 온다. 오늘 사본은 저장할 때마다 새것으로 바꿔 둔다.
    private func writeDailyCopy(_ data: Data) {
        let name = "day-\(todayKey).json"
        do {
            try writeCopy(data, name)
            prune("day-", keep: Self.keepDays, except: name)
            copyFailed = false
        } catch { copyFailed = true }
    }

    private func writeCopy(_ data: Data, _ name: String) throws {
        let url = copies.appendingPathComponent(name)
        if !checkedCopies.contains(name) {
            if let old = try Self.read(url), let h = Self.head(old), h.version > Self.version { throw StoreError.newerVersion }
            checkedCopies.insert(name)
        }
        try data.write(to: url, options: .atomic)
    }

    // 방금 쓴 좋은 사본은 늘 남으므로 마지막 좋은 사본은 지워지지 않는다. 새 판 사본도 지우지 않는다.
    private func prune(_ prefix: String, keep: Int, except: String) {
        guard let all = try? FileManager.default.contentsOfDirectory(atPath: copies.path) else { return }
        let old = all.filter { $0.hasPrefix(prefix) && $0.hasSuffix(".json") && $0 != except }.sorted(by: >)
        for n in old.dropFirst(keep - 1) {
            let url = copies.appendingPathComponent(n)
            if let d = try? Data(contentsOf: url), let h = Self.head(d), h.version > Self.version { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: 백업 (파일로 내보내기)

    struct ExportInfo: Codable, Equatable {
        let at: Int
        let counts: Records.Counts
        // 아래 둘은 옛 파일에는 없다(없어도 읽힌다)
        var last: String? = nil         // 이어 읽은 자리 "권.장"
        var read: Int? = nil            // 그 권에서 읽은 장 수
        var position: Position? { last.flatMap { ChapterRef(key: $0) }.map { Position(last: $0, read: read ?? 0) } }
    }
    private var exportInfo: URL { folder.appendingPathComponent("last-export.json") }
    private var undoFile: URL { folder.appendingPathComponent("before-restore.json") }
    private var undoAside: URL { folder.appendingPathComponent("before-restore.aside") }    // 저장하는 동안만

    func export() throws -> Data {
        let data = try encode(records)
        freshRevs = [:]
        return data
    }

    /// 화면의 내보내기 창이 성공한 뒤에 부른다
    func didExport() throws {
        let p = records.position
        let info = ExportInfo(at: now, counts: records.counts, last: p.last?.key, read: p.last == nil ? nil : p.read)
        try JSONEncoder().encode(info).write(to: exportInfo, options: .atomic)
    }

    var lastExport: ExportInfo? {
        (try? Data(contentsOf: exportInfo)).flatMap { try? JSONDecoder().decode(ExportInfo.self, from: $0) }
    }

    func export(to url: URL) throws {
        try export().write(to: url, options: .atomic)
        try didExport()
    }

    struct Preview: Equatable {
        let mine, backup, merged: Records.Counts
        let droppedKeepingMine, droppedKeepingBackup: Records.Counts
        let droppedLinesKeepingMine, droppedLinesKeepingBackup: Int
        let minePosition, backupPosition, mergedPosition: Position
        let mineChanged, backupChanged: Int?     // 기록에서 가장 늦게 바뀐 때
        let savedAt: Int                         // 백업한 때
        let kind: RestoreCase
        let guide: String
    }

    private static func incomingFile(_ data: Data) throws -> File {
        if let h = head(data), h.version > version, (try? JSONDecoder().decode(Shape.self, from: data)) == nil {
            throw StoreError.invalid
        }
        guard let f = try parse(data) else { throw StoreError.invalid }
        return f
    }

    private func incoming(_ data: Data) throws -> Records { try Self.incomingFile(data).records }

    /// 아무것도 바꾸지 않고 수만 센다
    func preview(_ data: Data) throws -> Preview {
        let file = try Self.incomingFile(data)
        let other = file.records, m = records.merged(with: other)
        return Preview(mine: records.counts, backup: other.counts, merged: m.counts,
                       droppedKeepingMine: other.dropped(keeping: records), droppedKeepingBackup: records.dropped(keeping: other),
                       droppedLinesKeepingMine: other.droppedLines(keeping: records), droppedLinesKeepingBackup: records.droppedLines(keeping: other),
                       minePosition: records.position, backupPosition: other.position, mergedPosition: m.position,
                       mineChanged: records.lastChange, backupChanged: other.lastChange, savedAt: file.savedAt,
                       kind: .of(mine: records, backup: other), guide: Records.guideText(mine: records, backup: other))
    }

    /// 기본은 합치기. backupOnly는 백업 쪽만 남긴다. 되살리기 전 사본을 못 만들면 멈춘다.
    func importBackup(_ data: Data, backupOnly: Bool = false) throws {
        let other = try incoming(data)
        let before = try encode(records)
        let name = "import-\(now)-\(UUID().uuidString.prefix(8)).json"
        try writeCopy(before, name)
        prune("import-", keep: Self.keepImports, except: name)
        let new = backupOnly ? other : records.merged(with: other)
        freshRevs = [:]
        if new == records { return }     // 바뀐 것이 없으면 앞의 되돌리기를 그대로 둔다
        // 되돌리기 파일은 적용 전에 만들어 둔다. 못 만들면 여기서 멈춘다.
        let pending = folder.appendingPathComponent("before-restore.pending")
        try before.write(to: pending, options: .atomic)
        try save(new)
        // 저장은 됐다. 이름 바꾸기만 실패하면 되돌리기가 없을 뿐이다(canUndoRestore).
        try? FileManager.default.moveItem(at: pending, to: undoFile)
    }

    var canUndoRestore: Bool { FileManager.default.fileExists(atPath: undoFile.path) }

    /// 되살리기 직전 기록으로 한 번에 되돌린다
    func undoRestore() throws {
        guard let data = try Self.read(undoFile) else { return }
        let previous = try incoming(data)
        // 지금 기록도 남기고 나서 되돌린다
        let name = "import-\(now)-\(UUID().uuidString.prefix(8)).json"
        try writeCopy(encode(records), name)
        prune("import-", keep: Self.keepImports, except: name)
        try save(previous)     // 저장하면서 되돌리기 파일이 지워진다
        freshRevs = [:]
    }

    // MARK: 칠, 한 줄, 메모

    /// 새 시각은 그 항목의 이전 시각보다 항상 뒤
    private func stamp(_ previous: Int?...) -> Int {
        min(Records.maxAt, max(now, (previous.compactMap { $0 }.max() ?? -1) + 1))
    }

    private func change(_ body: (inout Records) -> Void) throws {
        var r = records
        body(&r)
        try save(r)
    }

    func paint(_ refs: [Ref]) throws {
        try change { r in
            for k in refs.map(\.key) where r.highlights[k]?.off != false {
                r.highlights[k] = Flag(at: stamp(r.highlights[k]?.at), off: false)
            }
        }
    }

    /// 칠 지우기(한 줄도 지워진다)
    /// 이번에 칠과 함께 지운 한 줄의 절을 돌려준다(되돌리기가 이것을 살린다)
    @discardableResult
    func erase(_ refs: [Ref]) throws -> [Ref] {
        var gone: [Ref] = []
        try change { r in
            for ref in refs {
                let k = ref.key
                guard let h = r.highlights[k], !h.off else { continue }
                let at = stamp(h.at, r.lines[k]?.at)
                r.highlights[k] = Flag(at: at, off: true)
                if let l = r.lines[k], !l.off {
                    r.lines[k] = Line(at: at, off: true, text: l.text)
                    gone.append(ref)
                }
            }
        }
        return gone
    }

    /// 지우기 되돌리기: 꺼진 칠을 켜고, 함께 지워진 한 줄도 살린다. 함께 지워진 한 줄은 lines(erase가 돌려준 것)이거나
    /// 칠과 시각이 같은 것이다. 그 뒤에 다시 칠했어도 살리고, 새로 쓴 한 줄은 켜져 있으므로 건드리지 않는다.
    func unerase(_ refs: [Ref], lines: [Ref] = []) throws {
        try change { r in
            for ref in refs {
                let k = ref.key
                guard let h = r.highlights[k] else { continue }
                let back = r.lines[k].flatMap { $0.off && (lines.contains(ref) || (h.off && $0.at == h.at)) ? $0 : nil }
                guard h.off || back != nil else { continue }
                let at = stamp(h.at, r.lines[k]?.at)
                r.highlights[k] = Flag(at: at, off: false)
                if let back { r.lines[k] = Line(at: at, off: false, text: back.text) }
            }
        }
    }

    /// 빈 글이면 한 줄만 지운다. 글이 있으면 칠도 켠다.
    func setLine(_ ref: Ref, _ text: String) throws {
        let k = ref.key
        try change { r in
            let old = r.lines[k]
            if text.isEmpty {
                if let old, !old.off { r.lines[k] = Line(at: stamp(old.at), off: true, text: old.text) }
                return
            }
            if r.highlights[k]?.off != false { r.highlights[k] = Flag(at: stamp(r.highlights[k]?.at), off: false) }
            if old?.off != false || old?.text != text {
                // 칠도 같은 때로 올린다. 다른 쪽의 더 이른 "칠 지우기"가 한 줄만 남기지 않게.
                let at = stamp(old?.at, r.highlights[k]?.at)
                r.highlights[k] = Flag(at: at, off: false)
                r.lines[k] = Line(at: at, off: false, text: text)
            }
        }
    }

    /// 지운 한 줄 되살리기. 그 절에 그사이 새로 쓴 한 줄이 있으면 덮지 않는다.
    func restoreLine(_ ref: Ref, _ text: String) throws {
        if line(ref) == nil { try setLine(ref, text) }
    }

    var highlighted: [Ref] { records.highlights.filter { !$0.value.off }.keys.compactMap { Ref(key: $0) }.sorted() }

    func line(_ ref: Ref) -> String? { records.lines[ref.key].flatMap { $0.off ? nil : $0.text } }

    private func forgetFreshOnNewDay() {
        if freshDay != todayKey { freshRevs = [:]; freshDay = todayKey }
    }

    /// 아무것도 안 쓴 메모는 만들지 않는다
    @discardableResult
    func addMemo(_ verses: [Ref], _ text: String) throws -> String? {
        if verses.isEmpty || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        let id = UUID().uuidString, at = stamp(), v = Set(verses).sorted()
        let rev = Memo.revision(id, text, v)
        try change { $0.memos[id] = Memo(at: at, off: false, created: at, text: text, verses: v, rev: rev, history: []) }
        forgetFreshOnNewDay()
        freshRevs[id] = rev
        return id
    }

    func editMemo(_ id: String, text: String, verses: [Ref]? = nil) throws {
        guard var m = records.memos[id] else { return }
        forgetFreshOnNewDay()   // 지난 날 사본에 든 판은 밖에 나갈 수 있다
        let v = verses.map { Set($0).sorted() } ?? m.verses
        if m.text == text && m.verses == v { return }
        if freshRevs[id] != m.rev { m.history = Set(m.history + [m.rev]).sorted() }
        m.rev = Memo.revision(m.rev, text, v)
        m.text = text; m.verses = v; m.at = stamp(m.at)
        try change { $0.memos[id] = m }
        freshRevs[id] = m.rev
    }

    /// deleted: false가 되돌리기
    func setMemo(_ id: String, deleted: Bool) throws {
        try change { r in
            guard var m = r.memos[id], m.off != deleted else { return }
            m.off = deleted; m.at = stamp(m.at)
            r.memos[id] = m
        }
    }

    // MARK: 통독 ("오늘"은 앞에서부터 안 읽은 첫 장)

    struct Today: Equatable {
        var chapters: [ChapterRef]      // 오늘 몫 (읽은 것 포함)
        var unread: [ChapterRef]        // 그중 안 읽은 것
        var next: ChapterRef?           // 몫 밖의 다음 안 읽은 장 ("이어서 읽기")
        var doneToday: Bool { unread.isEmpty }
        var allRead: Bool { unread.isEmpty && next == nil }
    }

    /// 되돌리기에 쓰는 바꾸기 전 값
    struct ReadUndo: Equatable {
        var reads: [ChapterRef: Bool]
        var today: DayPlan?
    }

    var perDay: Int { records.plan?.perDay ?? 1 }

    func isRead(_ c: ChapterRef) -> Bool { records.reads[c.key]?.off == false }

    var readCount: Int { records.counts.chapters }

    private func firstUnread(_ limit: Int, excluding: Set<ChapterRef> = []) -> [ChapterRef] {
        Array(Canon.chapters.lazy.filter { !self.isRead($0) && !excluding.contains($0) }.prefix(limit))
    }

    private func todayList() -> [ChapterRef] {
        if let t = records.today, !t.off, t.day == todayKey { return t.chapters.compactMap { ChapterRef(key: $0) } }
        return firstUnread(perDay)
    }

    func today() -> Today {
        let list = todayList()
        return Today(chapters: list, unread: list.filter { !isRead($0) }, next: firstUnread(1, excluding: Set(list)).first)
    }

    private func dayPlan(_ chapters: [ChapterRef], in r: Records, off: Bool = false) -> DayPlan {
        DayPlan(at: stamp(r.today?.at), off: off, day: todayKey, chapters: chapters.map(\.key))
    }

    private func mark(_ changes: [ChapterRef: Bool], in r: inout Records) {
        for (c, read) in changes { r.reads[c.key] = Flag(at: stamp(r.reads[c.key]?.at), off: !read) }
    }

    /// 읽음은 단추로만 바뀐다. 여러 장을 한 번에 바꾸고 되돌릴 값을 돌려준다.
    @discardableResult
    func setReads(_ wanted: [ChapterRef: Bool]) throws -> ReadUndo {
        let changes = wanted.filter { $0.key.isValid && isRead($0.key) != $0.value }
        let undo = ReadUndo(reads: changes.mapValues { !$0 }, today: records.today)
        if changes.isEmpty { return undo }
        let list = todayList()
        try change { r in
            // 읽기 전의 오늘 몫을 붙들어 둔다. 그래야 끝낸 뒤 다음 몫이 바로 오늘로 오지 않는다.
            if r.today?.day != todayKey || r.today?.off != false { r.today = dayPlan(list, in: r) }
            mark(changes, in: &r)
        }
        return undo
    }

    /// "14장만 읽음으로" / "안 읽음으로"
    @discardableResult
    func setRead(_ c: ChapterRef, _ read: Bool) throws -> ReadUndo { try setReads([c: read]) }

    /// "14장까지 모두 읽음으로": 그 권의 1장부터. 지난 것을 몰아 적는 길이라 오늘 몫은 다시 셈한다
    /// (누르기 전에 읽은 오늘 몫은 남기고, 모자란 만큼 누른 뒤의 안 읽은 장으로 채운다).
    @discardableResult
    func readThrough(_ c: ChapterRef) throws -> ReadUndo {
        guard c.isValid else { return ReadUndo(reads: [:], today: records.today) }
        let unread = (1...c.chapter).map { ChapterRef(c.book, $0) }.filter { !isRead($0) }
        let undo = ReadUndo(reads: Dictionary(uniqueKeysWithValues: unread.map { ($0, false) }), today: records.today)
        if unread.isEmpty { return undo }
        let done = todayList().filter { isRead($0) }
        let list = done + firstUnread(max(0, perDay - done.count), excluding: Set(done).union(unread))
        try change { r in
            mark(Dictionary(uniqueKeysWithValues: unread.map { ($0, true) }), in: &r)
            r.today = dayPlan(list, in: r)
        }
        return undo
    }

    /// 읽은 곳 고치기(처음 켰을 때도): 고른 장까지 읽음, 뒤는 안 읽음. nil이면 모두 안 읽음. 오늘 몫은 다시 셈한다.
    @discardableResult
    func correctPosition(through last: ChapterRef?) throws -> ReadUndo {
        let end = last.flatMap { Canon.indexOfChapter[$0] } ?? -1
        var changes: [ChapterRef: Bool] = [:]
        for (i, c) in Canon.chapters.enumerated() where isRead(c) != (i <= end) { changes[c] = i <= end }
        let undo = ReadUndo(reads: changes.mapValues { !$0 }, today: records.today)
        if changes.isEmpty { return undo }
        try change { r in
            mark(changes, in: &r)
            r.today = dayPlan([], in: r, off: true)
        }
        return undo
    }

    func undo(_ u: ReadUndo) throws {
        try change { r in
            mark(u.reads.filter { isRead($0.key) != $0.value }, in: &r)
            if var day = u.today {
                day.at = stamp(r.today?.at); r.today = day
            } else if r.today != nil {
                r.today = dayPlan([], in: r, off: true)
            }
        }
    }

    /// 하루 분량 1~10장. 오늘 이미 읽은 장은 몫에 남기고 나머지를 다시 채운다.
    func setPerDay(_ wanted: Int) throws {
        let n = min(Records.perDayRange.upperBound, max(Records.perDayRange.lowerBound, wanted))
        if n == perDay { return }
        let done = todayList().filter { isRead($0) }
        let list = done + firstUnread(max(0, n - done.count), excluding: Set(done))
        try change { r in
            r.plan = PlanSetting(at: stamp(r.plan?.at), off: false, perDay: n)
            r.today = dayPlan(list, in: r)
        }
    }
}

/// 열어 둔 메모 창 하나의 저장 규칙. 빈 글은 덮어쓰지 않고, 비운 채 닫으면 열 때의 글을 남긴 채 지운다.
struct MemoDraft {
    private(set) var id: String?
    let refs: [Ref]
    let original: String          // 새 메모는 빈 글

    init(refs: [Ref], id: String? = nil, original: String = "") {
        self.refs = refs; self.id = id; self.original = original
    }

    private static func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// 쓰는 중의 저장. 다 비우면 열 때의 글로 되돌려 둔다(지우는 동안 저장된 토막이 원문을 대신하지 않게).
    mutating func save(_ text: String, to store: Store) throws {
        let keep = Self.isBlank(text) ? original : text
        if let id {
            if !Self.isBlank(keep) { try store.editMemo(id, text: keep) }
        } else {
            id = try store.addMemo(refs, keep)       // 빈 글이면 만들지 않고 nil
        }
    }

    mutating func close(_ text: String, to store: Store) throws {
        try save(text, to: store)
        if Self.isBlank(text), let id { try store.setMemo(id, deleted: true) }
    }
}
