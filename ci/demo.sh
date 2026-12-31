#!/bin/bash
# 시뮬레이터에서 시연 한 장면을 돌린다. 사용: demo.sh shot|video|plain 이름 장면 [앱 인자...]
# 환경: UDID, BUNDLE. 결과는 out/ 에. 앱의 판정이 PASS가 아니거나 결과가 없으면 실패.
set -eo pipefail
set -m     # 뒤에서 띄운 녹화가 INT를 받게
mode=$1 name=$2 scene=$3
shift 3
apps="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Containers/Data/Application"
result() { find "$apps" -name "result-$name.txt" 2>/dev/null | head -1; }

xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
# 인자 없이 보통으로 켠 모습. 판정은 UI 시험이 하고 여기서는 사진만 남긴다.
if [ "$mode" = plain ]; then
  xcrun simctl launch "$UDID" "$BUNDLE"
  sleep 6
  exec xcrun simctl io "$UDID" screenshot "out/$name.png"
fi
old=$(result) || true; [ -z "$old" ] || rm -f "$old"

rec=
if [ "$mode" = video ]; then
  # 기본(HEVC) 녹화는 가상 맥에서 긴 것의 뒷부분이 풀리지 않는다(Cannot Decode)
  xcrun simctl io "$UDID" recordVideo --codec=h264 "out/$name.mov" > "out/$name-record.log" 2>&1 &
  rec=$!
  for _ in $(seq 20); do grep -q 'Recording started' "out/$name-record.log" && break; sleep 0.5; done
fi

status=0
xcrun simctl launch "$UDID" "$BUNDLE" -demo "$scene" -out "$name" "$@" || status=1
file=
for _ in $(seq 120); do
  file=$(result) || true
  [ -n "$file" ] && break
  sleep 0.5
done
sleep 2
xcrun simctl io "$UDID" screenshot "out/$name.png" || status=1

if [ -n "$rec" ]; then
  kill -INT "$rec" 2>/dev/null || status=1
  for _ in $(seq 60); do kill -0 "$rec" 2>/dev/null || break; sleep 0.5; done
  if kill -0 "$rec" 2>/dev/null; then kill -KILL "$rec"; status=1; fi
  wait "$rec" || true
  [ -s "out/$name.mov" ] || { echo "$name: 녹화가 비었음"; status=1; }
fi

if [ -z "$file" ]; then
  echo "$name: 결과 파일 없음(앱이 죽었거나 시간 초과)"; status=1
else
  cp "$file" "out/result-$name.txt"
  echo "$name: $(head -1 "$file")"
  sed -n '3p' "$file"
  head -1 "$file" | grep -qx PASS || status=1
fi
exit $status
