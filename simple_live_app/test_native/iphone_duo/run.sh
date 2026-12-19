#!/usr/bin/env bash
set -euo pipefail
log="$RUNNER_TEMP/duo-xctest.log"
capture_display() {
  local display="$1"
  local target="$2"
  local output="$3"
  xcrun simctl io "$DUO_UDID" screenshot --display="$display" "$target" \
    > "$output" 2>&1 &
  local pid=$!
  for _ in {1..15}; do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid"
      return $?
    fi
    sleep 1
  done
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  echo "screenshot timed out after 15 seconds" >> "$output"
  return 124
}
run_bounded() {
  local seconds="$1"
  local output="$2"
  shift 2
  "$@" > "$output" 2>&1 &
  local pid=$!
  for _ in $(seq 1 "$seconds"); do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid"
      return $?
    fi
    sleep 1
  done
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  echo "command timed out after ${seconds} seconds" >> "$output"
  return 124
}
if [[ ${1:-} == preview ]]; then
  # This smoke test is independent of the numbered XCTest assertions.
  mkdir -p "$REPORT"
  install_status=0
  run_bounded 90 "$REPORT/install.log" xcrun simctl install "$DUO_UDID" \
    "$RUNNER_TEMP/duo-build/Build/Products/Debug-iphonesimulator/Runner.app" || \
    install_status=$?
  launch_status=0
  run_bounded 90 "$REPORT/launch.log" env \
    SIMCTL_CHILD_DUO_UI_TEST=1 SIMCTL_CHILD_DUO_AUTO_ROOM=1 \
    xcrun simctl launch "$DUO_UDID" com.simplelive.app \
    -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN || launch_status=$?
  printf 'installStatus=%s\n' "$install_status" >> "$REPORT/install.log"
  printf 'launchStatus=%s\n' "$launch_status" >> "$REPORT/launch.log"
  container_output="$REPORT/app-container.log"
  xcrun simctl get_app_container "$DUO_UDID" com.simplelive.app data \
    > "$container_output" 2>&1 &
  container_pid=$!
  for _ in {1..10}; do
    kill -0 "$container_pid" 2>/dev/null || break
    sleep 1
  done
  if kill -0 "$container_pid" 2>/dev/null; then
    kill "$container_pid" 2>/dev/null || true
    container=""
    echo "get_app_container timed out" >> "$REPORT/preview-errors.log"
  else
    wait "$container_pid" || true
    container=$(tail -1 "$container_output" 2>/dev/null || true)
  fi
  state_file="$container/Documents/Duo/live-state.json"
  sleep 5
  for scene in home room; do
    if [[ "$scene" == room ]]; then
      sleep 35
    fi
    if [[ -s "$state_file" ]]; then
      cp "$state_file" "$REPORT/preview-$scene.json"
    else
      : > "$REPORT/preview-$scene.json"
      echo "state file not found: $state_file" >> "$REPORT/preview-errors.log"
    fi
    for display in 1 3; do
      if ! capture_display "$display" "$REPORT/preview-$scene-$display.png" \
          "$REPORT/screenshot-$scene-$display.log"; then
        printf 'scene=%s display=%s failed\n' "$scene" "$display" \
          >> "$REPORT/preview-errors.log"
      fi
    done
    if [[ ! -s "$REPORT/preview-$scene.json" ]]; then
      echo "preview state unavailable for scene=$scene" \
        >> "$REPORT/preview-errors.log"
    fi
  done
  if [[ -n "$container" && -d "$container/Documents/Duo" ]]; then
    cp -R "$container/Documents/Duo/." "$REPORT/"
  fi
  exit 0
fi
if [[ ${1:-} == collect ]]; then
  # Collect even when the Actions runner has timed out the test process.
  grep -E '^Duo |error:|skip|Test Case .*DuoUITests|TEST (FAILED|SUCCEEDED)|Testing failed|failed to launch|Early unexpected exit|Test runner exited' \
    "$log" | grep -viE 'https?://|cookie|token' > "$REPORT/xctest.log" || true
  tail -40 "$REPORT/xctest.log"
  container=$(xcrun simctl get_app_container "$DUO_UDID" com.simplelive.app data || true)
  if [[ -n "$container" && -d "$container/Documents/Duo" ]]; then
    cp -R "$container/Documents/Duo/." "$REPORT/"
  fi
  if [[ ! -s "$REPORT/17-cover-return.png" ]]; then
    for display in 1 3; do
      capture_display "$display" "$REPORT/last-screen-$display.png" \
        "$REPORT/last-screen-$display.log" || true
    done
  fi
  if [[ -d "$REPORT/duo.xcresult" ]]; then
    xcrun xcresulttool export attachments \
      --path "$REPORT/duo.xcresult" \
      --output-path "$REPORT/xcresult-attachments" || true
    if [[ -s "$REPORT/xcresult-attachments/manifest.json" ]]; then
      python3 - "$REPORT/xcresult-attachments/manifest.json" \
        "$REPORT/xcresult-attachments" "$REPORT" <<'PY'
import json
import re
import shutil
import sys
from pathlib import Path

manifest, source_dir, report_dir = map(Path, sys.argv[1:])
data = json.loads(manifest.read_text(encoding="utf-8"))
for attachment in data.get("attachments", []):
    exported = attachment.get("exportedFileName", "")
    suggested = attachment.get("suggestedHumanReadableName", "")
    if not exported.lower().endswith(".png") or not suggested:
        continue
    name = re.sub(r"_0_[0-9A-F-]+(?=\.png$)", "", suggested)
    source = source_dir / exported
    target = report_dir / name
    if source.is_file():
        shutil.copy2(source, target)
PY
    fi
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
  -resultBundlePath "$REPORT/duo.xcresult" \
  > "$log" 2>&1
