#!/bin/bash
# 402x874 화면(시안 크기) 시뮬레이터를 켠다. UDID를 GITHUB_ENV에 남기고 상태 막대를 9:41로 맞춘다.
set -eo pipefail
# 화면 자판이 뜨게 부팅 전에 설정(안 먹으면 앱의 자판 검사가 실패로 알려 준다)
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false || true
LIST=$(xcrun simctl list devices available || xcrun simctl list devices)
UDID=
for name in 'iPhone 16 Pro (' 'iPhone 17 Pro (' 'iPhone 17 (' 'iPhone '; do
  UDID=$(printf '%s\n' "$LIST" | grep -F "    $name" | grep -v unavailable | tail -1 \
    | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}' || true)
  if [ -n "$UDID" ]; then break; fi
done
test -n "$UDID"
mkdir -p out
printf '%s\n' "$LIST" | grep -F "$UDID" | tee out/device.txt
echo "UDID=$UDID" >> "$GITHUB_ENV"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b || sleep 90
# 첫 자판 안내가 사진을 가리지 않게
xcrun simctl spawn "$UDID" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true || true
xcrun simctl spawn "$UDID" defaults write com.apple.Preferences DidShowContinuousPathIntroduction -bool true || true
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
