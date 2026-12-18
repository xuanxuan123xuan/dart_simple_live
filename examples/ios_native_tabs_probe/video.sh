#!/bin/bash
set -euo pipefail
out=$1
bundle=$2
python3 -m venv "$RUNNER_TEMP/ff"
"$RUNNER_TEMP/ff/bin/pip" install imageio-ffmpeg==0.6.0
cd ui
command -v xcodegen || brew install xcodegen
xcodegen generate
result="$RUNNER_TEMP/fold.xcresult"
args=(-project ProbeUI.xcodeproj -scheme ProbeUI -destination "platform=iOS Simulator,id=$DUO" -parallel-testing-enabled NO)
headers="$DEVELOPER_DIR/Platforms/iPhoneSimulator.platform/Developer/Library/Frameworks/XCUIAutomation.framework/Headers"
if grep -riq XCUIHinge "$headers"; then
  args+=("SWIFT_ACTIVE_COMPILATION_CONDITIONS=HAS_HINGE")
else
  echo "No XCUIHinge in current SDK, rotation control only"
fi
xcodebuild build-for-testing "${args[@]}" > "$out/testbuild.log" 2>&1 || { tail -50 "$out/testbuild.log"; exit 1; }
"$RUNNER_TEMP/ff/bin/python" ../live.py > "$out/server.jsonl" 2>"$out/stream.log" &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
pids=()
for screen in primary primary-1; do
  xcrun simctl io "$DUO" recordVideo --display="$screen" --codec=h264 "$out/$screen.mp4" >"$out/$screen.log" 2>&1 &
  pids+=($!)
done
rc=0
xcodebuild test-without-building "${args[@]}" -only-testing:ProbeUITests/ProbeUITests/testHandoff \
  -resultBundlePath "$result" > "$out/fold.log" 2>&1 || rc=$?
for pid in "${pids[@]}"; do kill -INT "$pid" || true; done
for pid in "${pids[@]}"; do wait "$pid" || true; done
folder=$(xcrun simctl get_app_container "$DUO" "$bundle" data)
cp "$folder/Documents/playback.jsonl" "$out/" || true
tail -10 "$out/server.jsonl"
tail -10 "$out/stream.log"
grep -E 'HINGE|error:|Test Case|TEST ' "$out/fold.log" || true
xcrun xcresulttool export attachments --path "$result" --output-path "$out/fold" || true
test -s "$out/playback.jsonl"
grep -E '"(ready|metrics|error|lifecycle|texture)"' "$out/playback.jsonl" | tail -20 || true
grep -q '"ready"' "$out/playback.jsonl"
python3 - "$out/playback.jsonl" <<'PY'
import sys, json
samples = [json.loads(line) for line in open(sys.argv[1])]
assert len({row['pid'] for row in samples}) == 1, 'App process changed'
assert sum(row['kind'] == 'open' for row in samples) == 1, 'Player reopened'
PY
exit "$rc"
