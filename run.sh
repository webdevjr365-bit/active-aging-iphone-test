#!/bin/bash
# Starts a pretend iPhone, opens the site on it, then runs the test that taps
# through it. A busy Mac is slow, so it waits for the iPhone to settle first.
set -u
out="$PWD/out"; shots="$out/pictures"; mkdir -p "$shots"
site=https://active-aging-app.pages.dev
say() { echo "$(date -u +%H:%M:%S) $*" | tee -a "$out/log.txt"; }
snap() { xcrun simctl io "$id" screenshot "$shots/$1.png" > /dev/null 2>&1 && say "picture $1"; }
settle() { # waits until the Mac isn't busy, at most $1 minutes
  for _ in $(seq 1 $(($1 * 6))); do
    busy=$(sysctl -n vm.loadavg | awk '{print int($2)}')
    [ "$busy" -lt "$(sysctl -n hw.ncpu)" ] && break
    sleep 10
  done
  say "settled, load $(sysctl -n vm.loadavg)"
}
xcodebuild -version | tee "$out/phone.txt"; uname -m >> "$out/phone.txt"
id=$(xcrun simctl list devices available -j | python3 pick.py 2>>"$out/phone.txt") || { cat "$out/phone.txt"; exit 1; }
cat "$out/phone.txt"
# a phone in Singapore, as the app greets people by their own time
sudo systemsetup -settimezone Asia/Singapore > /dev/null 2>&1 || sudo ln -sf /var/db/timezone/zoneinfo/Asia/Singapore /etc/localtime
export TZ=Asia/Singapore
xcrun simctl boot "$id"; say "starting the iPhone"
python3 make_project.py
xcodebuild build-for-testing -project IPhone.xcodeproj -scheme IPhone -destination "id=$id" -derivedDataPath build > "$out/build.txt" 2>&1 || { tail -40 "$out/build.txt"; exit 1; }
say "the test is built"
xcrun simctl bootstatus "$id" -b | tail -2
xcrun simctl status_bar "$id" override --time 9:00 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
settle 5
snap 00-started

# the site in Safari, with nothing but Apple's own openurl
xcrun simctl openurl "$id" "$site/" && say "asked Safari for the site"
for s in 10 20 40 60; do sleep $((s / 2)); snap "00-safari-$s"; done
settle 3

# what the iPhone's own browser says about its pages and its drawing
xcrun simctl spawn "$id" log stream --style compact --predicate 'subsystem == "com.apple.WebKit" AND (eventMessage CONTAINS[c] "GPUProcess" OR eventMessage CONTAINS[c] "GraphicsContextGL" OR eventMessage CONTAINS[c] "WebGL" OR eventMessage CONTAINS[c] "context lost" OR eventMessage CONTAINS[c] "terminat" OR eventMessage CONTAINS[c] "crash" OR eventMessage CONTAINS[c] "responsive")' > "$out/webkit.txt" 2>&1 & notes=$!
# the film starts when the site has changed, as the wait can be hours
( until [ -f "$shots/changed.txt" ]; do sleep 2; done; exec xcrun simctl io "$id" recordVideo --codec h264 --force "$out/film.mov" ) & film=$!
only=UITests/IPhoneTest/testNewVersion
for try in 1 2 3; do
  say "test, try $try"
  TEST_RUNNER_OUT="$shots" xcodebuild test-without-building -project IPhone.xcodeproj -scheme IPhone -destination "id=$id" -derivedDataPath build -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 15000 -maximum-test-execution-time-allowance 15000 -only-testing:"$only" > "$out/test$try.txt" 2>&1
  passed=$?
  say "xcodebuild ended with $passed"
  # tried again only when the test never got going
  [ -f "$shots/steps.txt" ] && break
  settle 3
done
kill -INT $film; wait $film
kill $notes; [ "$(wc -c < "$out/webkit.txt")" -gt 8000000 ] && tail -c 8000000 "$out/webkit.txt" > "$out/w" && mv "$out/w" "$out/webkit.txt"
mkdir -p "$out/crashes"; cp ~/Library/Logs/DiagnosticReports/*.ips "$out/crashes/" 2>/dev/null
cat "$shots/steps.txt"
exit $passed
