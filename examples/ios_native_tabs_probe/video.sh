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
args+=("SWIFT_ACTIVE_COMPILATION_CONDITIONS=HAS_HINGE")
xcodebuild build-for-testing "${args[@]}" > "$out/testbuild.log" 2>&1 || { tail -50 "$out/testbuild.log"; exit 1; }
"$RUNNER_TEMP/ff/bin/python" ../live.py > "$out/server.jsonl" 2>"$out/stream.log" &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
for i in {1..150}; do
  grep -q encoded "$out/server.jsonl" && break
  sleep 1
done
grep -q encoded "$out/server.jsonl"
screen=${RECORD_DISPLAY:-primary}
xcrun simctl io "$DUO" recordVideo --display="$screen" --codec=h264 "$out/$screen.mp4" >"$out/$screen.log" 2>&1 &
recorder=$!
rc=0
xcodebuild test-without-building "${args[@]}" -only-testing:ProbeUITests/ProbeUITests/testHandoff \
  -resultBundlePath "$result" > "$out/fold.log" 2>&1 || rc=$?
kill -INT "$recorder" || true
wait "$recorder" || true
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
import re, pathlib
folder = pathlib.Path(sys.argv[1]).parent
times = re.findall(r'HINGE (start|end) (\d+) ([\d.]+)', (folder/'fold.log').read_text())
assert len(times)==12, times
for (_,i,a),(_,_,b) in zip(times[::2], times[1::2]):
    part=[x for x in samples if float(a)*1000<=x['at']<=float(b)*1000]
    print('switch',i,part[0]['position'],part[-1]['position'])
    assert part[-1]['position'] > part[0]['position']+1000, 'Playback stalled'
    assert all(x['attached'] and not (x['kind']=='completed' and x['value']) for x in part)
assert sum(json.loads(l)['kind']=='connect' for l in open(folder/'server.jsonl'))==1
assert (folder/(__import__('os').environ['RECORD_DISPLAY']+'.mp4')).stat().st_size>0
PY
exit "$rc"
