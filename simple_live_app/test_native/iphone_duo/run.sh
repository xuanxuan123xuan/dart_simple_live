#!/usr/bin/env bash
set -euo pipefail
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
xcrun simctl bootstatus "$DUO_UDID" -b
recorder=""
collect() {
  set +e
  if [[ -n "$recorder" ]]; then
    kill -INT "$recorder" 2>/dev/null
    wait "$recorder"
  fi
  container=$(xcrun simctl get_app_container "$DUO_UDID" com.simplelive.app data)
  if [[ -n "$container" && -d "$container/Documents/Duo" ]]; then
    cp -R "$container/Documents/Duo/." "$REPORT/"
  fi
  if [[ ! -s "$REPORT/17-cover-return.png" ]]; then
    xcrun simctl io "$DUO_UDID" screenshot "$REPORT/last-screen.png"
  fi
  grep -E '^Duo |error:|Test Case .*DuoUITests.*(passed|failed)|TEST (FAILED|SUCCEEDED)' \
    "$RUNNER_TEMP/duo-xctest.log" | grep -vE 'https?://|[Cc]ookie|[Tt]oken' > "$REPORT/xctest.log"
  xcrun simctl shutdown "$DUO_UDID"
}
trap collect EXIT
if [[ "$RECORD_VIDEO" == true ]]; then
  xcrun simctl io "$DUO_UDID" recordVideo --codec=h264 "$REPORT/rotation.mp4" &
  recorder=$!
fi
# Keep verbose application and provider logs in the temporary runner only.
if ! xcodebuild test-without-building -workspace Runner.xcworkspace \
  -scheme DuoUITests -configuration Debug -destination "id=$DUO_UDID" \
  -derivedDataPath "$RUNNER_TEMP/duo-build" -parallel-testing-enabled NO \
  -only-testing:DuoUITests/DuoUITests/testBookMode \
  > "$RUNNER_TEMP/duo-xctest.log" 2>&1; then
  grep -E 'error:|Test Case .*DuoUITests|TEST FAILED' "$RUNNER_TEMP/duo-xctest.log" \
    | grep -vE 'https?://|[Cc]ookie|[Tt]oken' | tail -40 || true
  exit 1
fi
