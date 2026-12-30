#!/bin/bash
# Starts a pretend iPhone, films its screen and runs the test on it.
set -u
out="$PWD/out"; mkdir -p "$out"
shots="$out/pictures"; mkdir -p "$shots"
xcodebuild -version | tee "$out/phone.txt"
id=$(xcrun simctl list devices available -j | python3 pick.py 2>>"$out/phone.txt") || { cat "$out/phone.txt"; exit 1; }
cat "$out/phone.txt"
python3 make_project.py
xcodebuild build-for-testing -project IPhone.xcodeproj -scheme IPhone -destination "id=$id" -derivedDataPath build > "$out/build.txt" 2>&1 || { tail -40 "$out/build.txt"; exit 1; }
xcrun simctl boot "$id" 2>/dev/null
xcrun simctl bootstatus "$id" -b
xcrun simctl status_bar "$id" override --time 9:00 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl io "$id" recordVideo --codec h264 --force "$out/film.mov" & film=$!
sleep 3
TEST_RUNNER_OUT="$shots" xcodebuild test-without-building -project IPhone.xcodeproj -scheme IPhone -destination "id=$id" -derivedDataPath build -parallel-testing-enabled NO -test-timeouts-enabled YES -maximum-test-execution-time-allowance 900 > "$out/test.txt" 2>&1
passed=$?
kill -INT $film; wait $film
echo "xcodebuild ended with $passed" | tee "$out/result.txt"
cat "$shots/steps.txt"
exit $passed
