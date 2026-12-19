#!/usr/bin/env bash
set -euo pipefail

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

capture_display() {
  local display="$1"
  local target="$2"
  local output="$3"
  run_bounded 15 "$output" xcrun simctl io "$DUO_UDID" screenshot \
    --display="$display" "$target"
}

resolve_container() {
  local output="$REPORT/app-container.log"
  run_bounded 15 "$output" xcrun simctl get_app_container \
    "$DUO_UDID" com.simplelive.app data || true
  tail -1 "$output" 2>/dev/null || true
}

copy_state() {
  local scene="$1"
  if [[ -s "$state_file" ]]; then
    cp "$state_file" "$REPORT/preview-$scene.json"
  else
    : > "$REPORT/preview-$scene.json"
    echo "state file not found: $state_file" >> "$REPORT/preview-errors.log"
  fi
}

capture_scene() {
  local scene="$1"
  copy_state "$scene"
  for display in 1 3; do
    if ! capture_display "$display" "$REPORT/preview-$scene-$display.png" \
        "$REPORT/screenshot-$scene-$display.log"; then
      printf 'scene=%s display=%s failed\n' "$scene" "$display" \
        >> "$REPORT/preview-errors.log"
    fi
  done
}

stop_recorder() {
  if [[ -n "${recorder:-}" ]]; then
    kill -INT "$recorder" 2>/dev/null || true
    for _ in {1..15}; do
      kill -0 "$recorder" 2>/dev/null || return 0
      sleep 1
    done
    kill -KILL "$recorder" 2>/dev/null || true
  fi
}

if [[ ${1:-} != preview ]]; then
  echo "usage: $0 preview" >&2
  exit 2
fi

mkdir -p "$REPORT"
install_status=0
run_bounded 90 "$REPORT/install.log" xcrun simctl install "$DUO_UDID" \
  "$RUNNER_TEMP/duo-build/Build/Products/Debug-iphonesimulator/Runner.app" || \
  install_status=$?
printf 'installStatus=%s\n' "$install_status" >> "$REPORT/install.log"
if [[ "$install_status" != 0 ]]; then
  exit "$install_status"
fi

launch_status=0
auto_room=0
if [[ "$DUO_SOURCE" == fixture ]]; then
  auto_room=1
fi
run_bounded 90 "$REPORT/launch.log" env \
  SIMCTL_CHILD_DUO_UI_TEST=1 SIMCTL_CHILD_DUO_AUTO_ROOM="$auto_room" \
  xcrun simctl launch "$DUO_UDID" com.simplelive.app \
  -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN || launch_status=$?
printf 'launchStatus=%s\n' "$launch_status" >> "$REPORT/launch.log"
if [[ "$launch_status" != 0 ]]; then
  exit "$launch_status"
fi

container=$(resolve_container)
state_file="$container/Documents/Duo/live-state.json"
if [[ "$RECORD_VIDEO" == true ]]; then
  xcrun simctl io "$DUO_UDID" recordVideo --display=3 --codec=h264 \
    "$REPORT/rotation.mp4" &
  recorder=$!
fi

# The first capture is the current system pose. The App enters the fixture room
# after its startup frame, so the second capture is a stable room preview.
sleep 5
capture_scene startup
if [[ "$DUO_SOURCE" == fixture ]]; then
  sleep 35
  capture_scene room
fi

if [[ -n "$container" && -d "$container/Documents/Duo" ]]; then
  cp -R "$container/Documents/Duo/." "$REPORT/"
fi
stop_recorder
