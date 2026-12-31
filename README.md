# 성경 읽기 앱: 화면 없는 핵심 코드

SwiftUI·UIKit 없이 Foundation만 쓴다. 저장 폴더, 시계, 달력은 바깥에서 넣는다.

| 파일 | 하는 일 |
|---|---|
| `Core/Canon.swift` | 66권 1,189장 표, 장·절 자리 |
| `Core/Scripture.swift` | 본문 파일 검사와 바꿔 끼우기 |
| `Core/Search.swift` | 권 이름, 첫소리, 자리, 낱말 찾기 |
| `Core/Records.swift` | 기록 모양과 합치기 |
| `Core/Store.swift` | 안전한 저장, 사본, 백업·되살리기, 통독 |

시험(Windows Git Bash): `bash check.sh [본문.json]`, 시간 재기: `PERF=1 bash check.sh [본문.json]`

성경 본문은 저장소에 넣지 않는다. `Store`는 한 스레드(화면의 main)에서만 쓴다.
