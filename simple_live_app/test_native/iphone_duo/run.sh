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
    xcrun simctl io "$DUO_UDID" screenshot "$REPORT/last-screen.png" || true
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
  xcrun simctl io "$DUO_UDID" recordVideo --codec=h264 "$REPORT/rotation.mp4" &
  recorder=$!
  trap stop_recorder EXIT
fi
# Keep verbose application and provider logs in the temporary runner only.
xcodebuild test-without-building -workspace Runner.xcworkspace \
  -scheme DuoUITests -configuration Debug -destination "id=$DUO_UDID" \
  -derivedDataPath "$RUNNER_TEMP/duo-build" -parallel-testing-enabled NO \
  -only-testing:DuoUITests/DuoUITests/testBookMode \
  > "$log" 2>&1
