#!/usr/bin/env bash
set -euo pipefail
log="$RUNNER_TEMP/duo-xctest.log"
if [[ ${1:-} == collect ]]; then
  # Collect even when the Actions runner has timed out the test process.
  grep -E '^Duo |error:|Test Case .*DuoUITests|TEST (FAILED|SUCCEEDED)|Testing failed|failed to launch|Early unexpected exit|Test runner exited' \
    "$log" | grep -viE 'https?://|cookie|token' > "$REPORT/xctest.log" || true
  tail -40 "$REPORT/xctest.log"
  container=$(xcrun simctl get_app_container "$DUO_UDID" com.simplelive.app data || true)
  if [[ -n "$container" && -d "$container/Documents/Duo" ]]; then
    cp -R "$container/Documents/Duo/." "$REPORT/"
  fi
  if [[ ! -s "$REPORT/17-cover-return.png" ]]; then
    for display in 1 3; do
      xcrun simctl io "$DUO_UDID" screenshot --display="$display" "$REPORT/last-screen-$display.png" || true
    done
  fi
  # Keep a real room preview if XCTest cannot drive the hinge. These files
  # are separate from the numbered assertions and cannot make the run pass.
  if [[ ! -s "$REPORT/03-open-room.png" ]]; then
    SIMCTL_CHILD_DUO_UI_TEST=1 xcrun simctl launch --terminate-running-process \
      "$DUO_UDID" com.simplelive.app -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN || true
    for _ in {1..45}; do
      if curl -fs --max-time 3 -X POST http://127.0.0.1:19347/state > "$REPORT/preview-home.json"; then
        curl -fsS --max-time 75 -X POST http://127.0.0.1:19347/room > /dev/null || true
        sleep 8
        curl -fsS --max-time 5 -X POST http://127.0.0.1:19347/state > "$REPORT/preview-room.json" || true
        for display in 1 3; do
          xcrun simctl io "$DUO_UDID" screenshot --display="$display" "$REPORT/preview-room-$display.png" || true
        done
        break
      fi
      sleep 1
    done
  fi
  xcrun simctl shutdown "$DUO_UDID" || true
  exit 0
fi
stop_recorder() {
  kill -INT "$recorder" 2>/dev/null || return 0
  for _ in {1..15}; do
    kill -0 "$recorder" 2>/dev/null || return 0
    sleep 1
  done
  echo "::warning::录屏未能正常结束，请检查视频是否完整"
  kill -KILL "$recorder" 2>/dev/null || true
}
if [[ "$RECORD_VIDEO" == true ]]; then
  # Duo exposes the cover as LCD (1) and the folding display as LCD-1 (3).
  xcrun simctl io "$DUO_UDID" recordVideo --display=3 --codec=h264 "$REPORT/rotation.mp4" &
  recorder=$!
  trap stop_recorder EXIT
fi
# Keep verbose application and provider logs in the temporary runner only.
xcodebuild test-without-building -workspace Runner.xcworkspace \
  -scheme DuoUITests -configuration Debug -destination "id=$DUO_UDID" \
  -derivedDataPath "$RUNNER_TEMP/duo-build" -parallel-testing-enabled NO \
  -only-testing:DuoUITests/DuoUITests/testBookMode \
  > "$log" 2>&1
