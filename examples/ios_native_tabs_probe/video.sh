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
if [[ "$screen" != no-recording ]]; then
  xcrun simctl io "$DUO" recordVideo --display="$screen" --codec=h264 "$out/$screen.mp4" >"$out/$screen.log" 2>&1 &
  recorder=$!
fi
rc=0
xcodebuild test-without-building "${args[@]}" -only-testing:ProbeUITests/ProbeUITests/testHandoff \
  -resultBundlePath "$result" > "$out/fold.log" 2>&1 || rc=$?
if [[ -n ${recorder:-} ]]; then
  kill -INT "$recorder" || true
  wait "$recorder" || true
fi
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
mode = __import__('os').environ.get('PROBE_MODE', 'C')
print('probe mode', mode)
assert len({row['pid'] for row in samples}) == 1, 'App process changed'
assert sum(row['kind'] == 'open' for row in samples) == 1, 'Player reopened'
import re, pathlib
folder = pathlib.Path(sys.argv[1]).parent
times = re.findall(r'HINGE (start|end) (\d+) ([\d.]+)', (folder/'fold.log').read_text())
assert len(times)==12, times
failures = []
for (_,i,a),(_,_,b) in zip(times[::2], times[1::2]):
    part=[x for x in samples if float(a)*1000<=x['at']<=float(b)*1000]
    print('switch',i,part[0]['position'],part[-1]['position'])
    if part[-1]['position'] <= part[0]['position']+1000:
        failures.append(f'switch {i} playback advance {part[-1]["position"]-part[0]["position"]}ms')
    if not all(x['attached'] and not (x['kind']=='completed' and x['value']) for x in part):
        failures.append(f'switch {i} detached or completed')
assert sum(json.loads(l)['kind']=='connect' for l in open(folder/'server.jsonl'))==1
import os
screen=os.environ['RECORD_DISPLAY']
if screen != 'no-recording':
    assert (folder/(screen+'.mp4')).stat().st_size>0
for window in ['before','folding','after']:
    a,b=float(times[0][2])*1000,float(times[-1][2])*1000
    left,right={'before':(a-12000,a),'folding':(a,b),'after':(b,b+12000)}[window]
    part=[x for x in samples if left<=x['at']<=right]
    if len(part)>1:
        print('timing',window,part[-1]['ms']-part[0]['ms'],part[-1]['position']-part[0]['position'],max(y['ms']-x['ms'] for x,y in zip(part,part[1:])))
print('samples', len(samples), 'textures', sorted({x['tex'] for x in samples if x['tex'] is not None}))
if failures:
    raise AssertionError('; '.join(failures))
PY
exit "$rc"
