import UIKit

extension Notification.Name {
    /// 기록이나 본문이 바뀌면 AppModel이 알린다
    static let modelChanged = Notification.Name("bible.modelChanged")
}

/// 앱 전체가 쓰는 것 하나: 기록, 본문, 설정. 화면 스레드에서만 쓴다.
@MainActor
final class AppModel {
    enum TextState {
        case loading, ready(Scripture), missing
        case invalid(String)          // 까닭
    }
    enum ReadMode: String { case plan, free }
    enum MemoOrder: String { case recent, bible }
    enum Appearance: String { case light, dark, system }

    private(set) var textState = TextState.loading
    private(set) var store: Store?
    private(set) var storeProblem: String?      // store가 nil일 때의 까닭
    private(set) var loadSeconds = 0.0          // 본문을 읽는 데 걸린 시간
    let library: TextLibrary
    private let defaults: UserDefaults
    private let openStore: () throws -> Store
    var onReopen: (() -> Void)?

    init(records: URL, text: URL, defaults: UserDefaults = .standard,
         clock: @escaping () -> Date = Date.init, calendar: Calendar = .autoupdatingCurrent) {
        library = TextLibrary(folder: text)
        self.defaults = defaults
        openStore = { try Store(folder: records, clock: clock, calendar: calendar) }
        do { store = try openStore() }     // 못 열면 저장하지 않는다(빈 상태로 덮어쓰지 않게)
        catch { storeProblem = "\(error)" }
        day = store?.todayKey ?? ""
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reopen(); self?.checkDay() }
        }
        waitForNextDay()
    }

    /// 켤 때 기록을 못 열었으면(잠긴 채 켜짐 등) 앞으로 올 때 다시 열어 본다
    private func reopen() {
        guard store == nil else { return }
        do { store = try openStore() }
        catch { storeProblem = "\(error)"; return }
        storeProblem = nil
        day = store?.todayKey ?? ""
        changed()
        onReopen?()
    }

    // MARK: 하루 넘김(새벽 4시)

    private var day = ""
    private var dayTimer: Timer?

    /// 날짜가 바뀌었으면 화면들에 알린다. 앞으로 올 때와, 켜 둔 채 4시를 넘길 때.
    func checkDay() {
        guard let store else { return }
        if store.todayKey != day {
            day = store.todayKey
            changed()
        }
        waitForNextDay()
    }

    private func waitForNextDay() {
        dayTimer?.invalidate()
        guard let store else { return }
        dayTimer = Timer.scheduledTimer(withTimeInterval: store.secondsToNextDay + 1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDay() }
        }
    }

    /// 자유롭게 연 장을 최근 본 곳 맨 앞에(10개까지)
    func remember(_ c: ChapterRef) { recent = Array(([c] + recent.filter { $0 != c }).prefix(10)) }

    /// 보통으로 켠 앱. 기록 자리는 앞 판과 같다.
    static func standard() -> AppModel {
        let fm = FileManager.default
        return AppModel(records: fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("records"),
                        text: fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("text"))
    }

    var scripture: Scripture? {
        if case .ready(let s) = textState { return s }
        return nil
    }

    private func changed() { NotificationCenter.default.post(name: .modelChanged, object: self) }

    // MARK: 본문

    private nonisolated static func read(_ library: TextLibrary) -> TextState {
        do { return .ready(try library.current()) }
        catch let e as CocoaError where e.code == .fileReadNoSuchFile || e.code == .fileNoSuchFile { return .missing }
        catch { return .invalid((error as? TextError)?.description ?? error.localizedDescription) }
    }

    /// 화면 스레드 밖에서 읽는다. prepare는 읽기 전에 밖에서 할 일(시연).
    func loadText(prepare: (@Sendable () -> Void)? = nil) {
        textState = .loading
        let library = library
        DispatchQueue.global(qos: .userInitiated).async {
            prepare?()
            let start = Date()
            let state = Self.read(library)
            let seconds = Date().timeIntervalSince(start)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.loadSeconds = seconds
                self.textState = state
                self.changed()
            }
        }
    }

    /// 고른 파일을 본문으로. 검사에 떨어지면 쓰던 본문을 건드리지 않고 까닭을 돌려준다.
    func install(from url: URL, done: @escaping @MainActor (String?) -> Void) {
        let library = library
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try library.install(from: url) }
            DispatchQueue.main.async { [weak self] in
                switch result {
                case .success(let text):
                    self?.textState = .ready(text)
                    self?.changed()
                    done(nil)
                case .failure(let error):
                    done((error as? TextError)?.description ?? "파일을 읽지 못했어요")
                }
            }
        }
    }

    // MARK: 기록

    /// 기록을 바꾸는 길은 이것 하나. 저장에 성공하면 화면들에 알린다.
    func write(_ body: (Store) throws -> Void) throws {
        guard let store else { throw StoreError.readFailed(storeProblem ?? "") }
        let before = store.records
        try body(store)
        if store.records != before { changed() }
    }

    // MARK: 설정 (기록이 아니라 UserDefaults)

    /// 처음 화면을 지난 때(밀리초). 창세기 1장부터 시작하면 기록 파일이 안 생겨, 이것이 없으면 켤 때마다 다시 나온다.
    var startedAt: Int? {
        get { defaults.object(forKey: "bible.startedAt") as? Int }
        set { defaults.set(newValue, forKey: "bible.startedAt") }
    }

    var lastPlace: ChapterRef {
        get { defaults.string(forKey: "bible.lastPlace").flatMap { ChapterRef(key: $0) } ?? ChapterRef(1, 1) }
        set { defaults.set(newValue.key, forKey: "bible.lastPlace") }
    }
    /// 마지막으로 읽던 절. 장의 맨 위에 있으면 없다.
    var lastVerse: LastVerse? {
        get { defaults.string(forKey: "bible.lastVerse").flatMap { LastVerse($0) } }
        set { defaults.set(newValue?.text, forKey: "bible.lastVerse") }
    }
    var readMode: ReadMode {
        get { defaults.string(forKey: "bible.readMode").flatMap(ReadMode.init) ?? .free }
        set { defaults.set(newValue.rawValue, forKey: "bible.readMode") }
    }
    /// 최근 본 곳(앞이 가장 최근)
    var recent: [ChapterRef] {
        get { (defaults.stringArray(forKey: "bible.recent") ?? []).compactMap { ChapterRef(key: $0) } }
        set { defaults.set(newValue.map(\.key), forKey: "bible.recent") }
    }
    var memoOrder: MemoOrder {
        get { defaults.string(forKey: "bible.memoOrder").flatMap(MemoOrder.init) ?? .recent }
        set { defaults.set(newValue.rawValue, forKey: "bible.memoOrder") }
    }
    /// 글자 설정: 크기 15~25, 줄 높이 30/34/38(19pt 기준), 절마다 새 줄, 화면
    var fontSize: Int {
        get { min(25, max(15, defaults.object(forKey: "bible.fontSize") as? Int ?? 19)) }
        set { defaults.set(newValue, forKey: "bible.fontSize") }
    }
    var lineHeight: Int {
        get { defaults.object(forKey: "bible.lineHeight") as? Int ?? 34 }
        set { defaults.set(newValue, forKey: "bible.lineHeight") }
    }
    var versePerLine: Bool {
        get { defaults.bool(forKey: "bible.versePerLine") }
        set { defaults.set(newValue, forKey: "bible.versePerLine") }
    }
    var appearance: Appearance {
        get { defaults.string(forKey: "bible.appearance").flatMap(Appearance.init) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: "bible.appearance") }
    }
}
