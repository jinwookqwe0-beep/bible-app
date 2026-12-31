import Foundation

/// 읽는 화면의 상태 셈: 막대 숨기기, 읽던 절, 본문 배율.

/// 손가락으로 끈 스크롤과 그 관성만 센다. 아래로 12pt 넘게 읽어 내려가면 숨기고, 위로 12pt 올리거나 맨 위면 다시.
struct ScrollHide {
    static let step = 12.0
    private(set) var hidden = false
    private var travel = 0.0      // 같은 방향으로 온 거리

    /// last에서 y로 옮겨 감. 맨 위와 맨 아래에서 튕기는 것은 세지 않는다.
    mutating func scrolled(from last: Double, to y: Double, max bottom: Double) {
        if y <= 0 { return reset() }
        let clamp = { min(max($0, 0), max(0, bottom)) }
        let delta = clamp(y) - clamp(last)
        if delta == 0 { return }
        if delta * travel < 0 { travel = 0 }
        travel += delta
        if travel > Self.step { hidden = true }
        if travel <= -Self.step { hidden = false }
    }

    /// 숨은 것으로 놓고 시작: "칠했어요" 띠는 위로 12pt 올려 false가 되는 때 닫는다
    mutating func holdHidden() {
        hidden = true
        travel = 0
    }

    mutating func reset() {
        hidden = false
        travel = 0
    }
}

/// 읽던 자리: 절과 그 절의 몇 번째 낱말
struct ReadAnchor: Equatable {
    let verse: Int
    var word = 0
}

/// 마지막 읽던 절("8.1.16"). 장이 다르면 쓰지 않는다.
struct LastVerse: Equatable {
    let ref: Ref
    var text: String { ref.key }
    init(_ ref: Ref) { self.ref = ref }
    init?(_ text: String) {
        guard let r = Ref(key: text) else { return nil }
        ref = r
    }
    func verse(in c: ChapterRef) -> Int? { ref.book == c.book && ref.chapter == c.chapter ? ref.verse : nil }
}

enum ReadSettings {
    static let sizes = 15...25
    static let lineHeights = [30, 34, 38]      // 좁게, 보통, 넓게 (19pt 기준)

    /// 본문 배율 = 고른 크기 ÷ 19 × 아이폰 글자 배율. 본문은 27pt를 넘지 않는다.
    static func zoom(size: Int, scale: Double) -> Double { min(27.0 / 19, Double(size) / 19 * scale) }
}
