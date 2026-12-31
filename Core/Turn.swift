import Foundation

/// 옆으로 장 넘기기의 셈. offset은 지금 장이 밀린 거리(오른쪽이 +), 빠르기도 같은 부호.
enum Turn {
    static let flick = 400.0      // pt/초

    /// -1 앞 장, 0 제자리, 1 다음 장. 빠르기가 400을 넘으면 그 방향의 다음 경계가 이긴다.
    static func settle(offset: Double, velocity: Double, width: Double, hasPrevious: Bool, hasNext: Bool) -> Int {
        var step = 0
        if velocity < -flick { step = offset <= 0 ? 1 : 0 }
        else if velocity > flick { step = offset >= 0 ? -1 : 0 }
        else if offset < -width / 2 { step = 1 }
        else if offset > width / 2 { step = -1 }
        if (step < 0 && !hasPrevious) || (step > 0 && !hasNext) { return 0 }
        return step
    }

    /// 끝 장에서 버티기: 더 끌수록 덜 따라온다(아이폰 스크롤의 고무줄과 같은 식)
    static func rubber(_ distance: Double, width: Double) -> Double {
        let d = abs(distance)
        let out = (1 - 1 / (d * 0.55 / max(1, width) + 1)) * width
        return distance < 0 ? -out : out
    }

    /// 손가락을 따라갈 거리. 그쪽에 장이 없으면 버틴다.
    static func follow(_ offset: Double, width: Double, hasPrevious: Bool, hasNext: Bool) -> Double {
        if offset > 0 && !hasPrevious { return rubber(offset, width: width) }
        if offset < 0 && !hasNext { return rubber(offset, width: width) }
        return min(width, max(-width, offset))
    }

    /// 새 제목이 나타난 정도: 넘어간 정도 0.4~0.6에서 바뀐다
    static func titleProgress(_ offset: Double, width: Double) -> Double {
        min(1, max(0, (abs(offset) / max(1, width) - 0.4) / 0.2))
    }
}
