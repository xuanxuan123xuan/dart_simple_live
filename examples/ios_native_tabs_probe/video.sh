#!/bin/bash
set -euo pipefail
out=$1
bundle=$2
app=$3
source_kind=${PROBE_SOURCE:-stable-http}
rounds=${PROBE_ROUNDS:-3}
python3 -m venv "$RUNNER_TEMP/ff"
"$RUNNER_TEMP/ff/bin/pip" install imageio-ffmpeg==0.6.0
cd ui
command -v xcodegen || brew install xcodegen
xcodegen generate
project="$PWD/ProbeUI.xcodeproj"
conditions=(HAS_HINGE)
if [[ "${PROBE_MODE:-C}" == B ]]; then conditions+=(PROBE_MODE_B); fi
if [[ "${PROBE_SOURCE:-stable-http}" == file ]]; then conditions+=(PROBE_SOURCE_FILE); fi
args=(-project "$project" -scheme ProbeUI -destination "platform=iOS Simulator,id=$DUO" -parallel-testing-enabled NO)
args+=("SWIFT_ACTIVE_COMPILATION_CONDITIONS=${conditions[*]}")
xcodebuild build-for-testing "${args[@]}" > "$out/testbuild.log" 2>&1 || { tail -50 "$out/testbuild.log"; exit 1; }
cd ..
python="$RUNNER_TEMP/ff/bin/python"
"$python" live.py --output "$out/stream.ts" > "$out/encode.jsonl" 2>"$out/stream.log"
cp "$out/stream.ts" "$app/stream.ts"
codesign --force --deep --sign - "$app" > "$out/codesign.log" 2>&1
xcrun simctl install "$DUO" "$app"

server=
if [[ "$source_kind" == stable-http ]]; then
  SOURCE_FILE="$out/stream.ts" STABLE_HTTP=YES "$python" live.py > "$out/server.jsonl" 2>>"$out/stream.log" &
  server=$!
  trap 'if [[ -n ${server:-} ]]; then kill "$server" 2>/dev/null || true; fi' EXIT
  for i in {1..150}; do
    grep -q encoded "$out/server.jsonl" && break
    sleep 1
  done
  grep -q encoded "$out/server.jsonl"
else
  printf '%s\n' '{"kind":"file","path":"stream.ts"}' > "$out/server.jsonl"
fi

overall_rc=0
screen=${RECORD_DISPLAY:-no-recording}
for round in $(seq 1 "$rounds"); do
  round_dir="$out/round-$round"
  mkdir -p "$round_dir"
  xcrun simctl terminate "$DUO" "$bundle" 2>/dev/null || true
  data=$(xcrun simctl get_app_container "$DUO" "$bundle" data)
  rm -f "$data/Documents/playback.jsonl"
  result="$RUNNER_TEMP/fold-${PROBE_MODE:-C}-${source_kind}-$round.xcresult"
  recorder=
  if [[ "$screen" != no-recording ]]; then
    xcrun simctl io "$DUO" recordVideo --display="$screen" --codec=h264 "$round_dir/$screen.mp4" >"$round_dir/$screen.log" 2>&1 &
    recorder=$!
  fi
  if ! xcodebuild test-without-building "${args[@]}" \
      -only-testing:ProbeUITests/ProbeUITests/testHandoff \
      -resultBundlePath "$result" > "$round_dir/fold.log" 2>&1; then
    overall_rc=1
  fi
  if [[ -n "$recorder" ]]; then
    kill -INT "$recorder" || true
    wait "$recorder" || true
  fi
  cp "$data/Documents/playback.jsonl" "$round_dir/" 2>/dev/null || true
  xcrun xcresulttool export attachments --path "$result" --output-path "$round_dir/fold" || true
  grep -E 'HINGE|error:|Test Case|TEST ' "$round_dir/fold.log" || true
done

if [[ -n "$server" ]]; then
  kill -TERM "$server" 2>/dev/null || true
  sleep 1
  kill -KILL "$server" 2>/dev/null || true
  wait "$server" || true
fi
tail -20 "$out/server.jsonl" || true
tail -20 "$out/stream.log" || true

python3 - "$out" <<'PY'
import json
import os
import pathlib
import re
import sys

folder = pathlib.Path(sys.argv[1])
source = os.environ.get('PROBE_SOURCE', 'stable-http')
rounds = int(os.environ.get('PROBE_ROUNDS', '3'))
failures = []
for number in range(1, rounds + 1):
    round_dir = folder / f'round-{number}'
    path = round_dir / 'playback.jsonl'
    if not path.exists():
        failures.append(f'round {number} missing playback log')
        continue
    samples = [json.loads(line) for line in path.read_text().splitlines()]
    print('round', number, 'samples', len(samples), 'pids', sorted({x['pid'] for x in samples}),
          'textures', sorted({x['tex'] for x in samples if x.get('tex') is not None}),
          'opens', sum(x['kind'] == 'open' for x in samples),
          'completed', [(x.get('value'), x['position']) for x in samples if x['kind'] == 'completed'])
    if len({x['pid'] for x in samples}) != 1:
        failures.append(f'round {number} process changed')
    if sum(x['kind'] == 'open' for x in samples) != 1:
        failures.append(f'round {number} player reopened')
    times = re.findall(r'HINGE (start|end) (\d+) ([\d.]+)', (round_dir / 'fold.log').read_text())
    if len(times) != 12:
        failures.append(f'round {number} hinge events {len(times)}')
        continue
    for (_, index, start), (_, _, end) in zip(times[::2], times[1::2]):
        start_ms, end_ms = float(start) * 1000, float(end) * 1000
        part = [x for x in samples if start_ms <= x['at'] <= end_ms]
        if not part:
            failures.append(f'round {number} switch {index} no samples')
            continue
        advance = part[-1]['position'] - part[0]['position']
        gap = max((b['ms'] - a['ms'] for a, b in zip(part, part[1:])), default=0)
        print('round', number, 'switch', index, 'elapsed_ms', round(end_ms-start_ms),
              'advance_ms', advance, 'sample_gap_ms', gap)
        if advance <= 1000:
            failures.append(f'round {number} switch {index} playback advance {advance}ms')
        if not all(x['attached'] and not (x['kind'] == 'completed' and x['value']) for x in part):
            failures.append(f'round {number} switch {index} detached or completed')

server = [json.loads(line) for line in (folder / 'server.jsonl').read_text().splitlines()]
connects = [x for x in server if x['kind'] == 'connect']
if source == 'stable-http':
    print('http connects', len(connects), 'expected', rounds)
    if len(connects) != rounds:
        failures.append(f'HTTP connections {len(connects)} != {rounds}')
    bytes_by_port = {}
    for row in server:
        if row['kind'] == 'bytes':
            bytes_by_port.setdefault(row['port'], []).append(row)
    gaps = [b['at'] - a['at'] for rows in bytes_by_port.values() for a, b in zip(rows, rows[1:])]
    max_gap = max(gaps, default=0)
    print('http byte events', sum(map(len, bytes_by_port.values())), 'max_gap_ms', max_gap,
          'connections', {port: len(rows) for port, rows in bytes_by_port.items()})
    if max_gap > 5000:
        failures.append(f'stable HTTP send gap {max_gap}ms')
else:
    print('local file source', folder / 'stream.ts', 'http connects', len(connects))

if failures:
    raise AssertionError('; '.join(failures))
PY
exit "$overall_rc"
