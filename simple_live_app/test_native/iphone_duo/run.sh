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
  local combined="$REPORT/app-container.log"
  : > "$combined"
  for attempt in 1 2 3; do
    local output="$REPORT/app-container-$attempt.log"
    : > "$output"
    if run_bounded 20 "$output" xcrun simctl get_app_container \
        "$DUO_UDID" com.simplelive.app data; then
      local candidate
      candidate="$(grep -E '^/' "$output" | tail -1 || true)"
      cat "$output" >> "$combined"
      if [[ -n "$candidate" && -d "$candidate" ]]; then
        printf 'attempt=%s\n%s\n' "$attempt" "$candidate" >> "$combined"
        printf '%s\n' "$candidate"
        return 0
      fi
    else
      cat "$output" >> "$combined"
    fi
    printf 'container lookup attempt %s did not return a usable path\n' \
      "$attempt" >> "$combined"
    sleep 2
  done
  return 1
}

capture_simulator_diagnostics() {
  run_bounded 15 "$REPORT/appinfo.log" xcrun simctl appinfo \
    "$DUO_UDID" com.simplelive.app || true
  run_bounded 15 "$REPORT/simulator-log.log" xcrun simctl spawn \
    "$DUO_UDID" log show --last 5m --style compact \
    --predicate 'processImagePath CONTAINS[c] "Runner" OR processImagePath CONTAINS[c] "com.simplelive" OR eventMessage CONTAINS[c] "Flutter"' || true
}

set_simulator_environment() {
  local auto_room="$1"
  run_bounded 15 "$REPORT/simulator-env.log" xcrun simctl spawn \
    "$DUO_UDID" launchctl setenv DUO_UI_TEST 1
  run_bounded 15 "$REPORT/simulator-auto-room.log" xcrun simctl spawn \
    "$DUO_UDID" launchctl setenv DUO_AUTO_ROOM "$auto_room"
}

wait_for_state() {
  for _ in $(seq 1 60); do
    if [[ -n "${state_file:-}" && -s "$state_file" ]]; then
      return 0
    fi
    if [[ -n "${container:-}" && -s "$container/Documents/Duo/initialization-error.txt" ]]; then
      return 1
    fi
    sleep 1
  done
  return 1
}

wait_for_playback() {
  for _ in $(seq 1 45); do
    if [[ -s "$state_file" ]] && grep -q '"playing":true' "$state_file" \
        && grep -q '"videoWidth":[1-9]' "$state_file"; then
      return 0
    fi
    sleep 1
  done
  return 1
}

copy_state() {
  local scene="$1"
  if [[ -n "${state_file:-}" && -s "$state_file" ]]; then
    cp "$state_file" "$REPORT/preview-$scene.json"
  else
    : > "$REPORT/preview-$scene.json"
    echo "state file not found: ${state_file:-<container unavailable>}" \
      >> "$REPORT/preview-errors.log"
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
set_simulator_environment "$auto_room"
run_bounded 90 "$REPORT/launch.log" env \
  xcrun simctl launch "$DUO_UDID" com.simplelive.app \
  -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN || launch_status=$?
printf 'launchStatus=%s\n' "$launch_status" >> "$REPORT/launch.log"
if [[ "$launch_status" != 0 ]]; then
  exit "$launch_status"
fi

container="$(resolve_container || true)"
state_file=""
if [[ -n "$container" ]]; then
  state_file="$container/Documents/Duo/live-state.json"
fi
capture_simulator_diagnostics
if [[ "$RECORD_VIDEO" == true ]]; then
  xcrun simctl io "$DUO_UDID" recordVideo --display=3 --codec=h264 \
    "$REPORT/rotation.mp4" &
  recorder=$!
fi

# The first capture is the current system pose. The App enters the fixture room
# after its startup frame, so the second capture is a stable room preview.
wait_for_state || true
sleep 5
capture_scene startup
if [[ "$DUO_SOURCE" == fixture ]]; then
  wait_for_playback || true
  capture_scene room
fi

if [[ -n "$container" && -d "$container/Documents/Duo" ]]; then
  cp -R "$container/Documents/Duo/." "$REPORT/"
fi
stop_recorder
capture_simulator_diagnostics
