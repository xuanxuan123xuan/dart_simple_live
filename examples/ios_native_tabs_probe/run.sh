#!/bin/bash
set -euo pipefail
out="$GITHUB_WORKSPACE/evidence"
src="$PWD"
flutter config --no-enable-swift-package-manager
flutter create --platforms=ios --project-name tabs_probe --org dev.simplelive --no-pub "$src/../tabs_probe"
cd "$src/../tabs_probe"
cp "$src"/lib/*.dart lib/
cp "$src/pubspec.yaml" .
cp "$src/SceneDelegate.swift" ios/Runner/
plist=ios/Runner/Info.plist
/usr/libexec/PlistBuddy -c 'Delete :UIMainStoryboardFile' "$plist"
/usr/libexec/PlistBuddy -c 'Delete :UIApplicationSceneManifest:UISceneConfigurations:UIWindowSceneSessionRoleApplication:0:UISceneStoryboardFile' "$plist"
flutter pub get
export PWD_FALLBACK="$PWD"
cp pubspec.lock "$out/"
flutter build ios --simulator --debug --no-pub -v > "$out/build.log" 2>&1 || {
  grep -iE 'error:|exception|failed|status code|crash|fatal' "$out/build.log" | cut -c1-440 | tail -45
  exit 1
}
echo "Built simulator app"
app="$PWD/build/ios/iphonesimulator/Runner.app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
xcrun simctl bootstatus "$DUO" -b
xcrun simctl io "$DUO" enumerate | tee "$out/screens.txt"
xcrun simctl help ui 2>&1 | tee "$out/ui.txt"
xcrun simctl install "$DUO" "$app"
if [[ ${1:-} == video ]]; then
  cd "$src"
  rc=0
  for mode in B C; do
    for source in file stable-http; do
      folder="$out/$mode-$source"
      mkdir -p "$folder"
      if ! PROBE_MODE="$mode" PROBE_SOURCE="$source" PROBE_LAYOUT=dynamic \
          bash video.sh "$folder" "$bundle" "$app"; then
        rc=1
      fi
    done
  done
  exit "$rc"
fi
for mode in A B C; do
  folder=$(xcrun simctl get_app_container "$DUO" "$bundle" data)
  recorder=
  if [[ "$mode" == C ]]; then
    xcrun simctl io "$DUO" recordVideo --display=primary --codec=h264 "$out/C.mp4" &
    recorder=$!
  fi
  xcrun simctl launch --terminate-running-process --stdout="$out/$mode.log" --stderr="$out/$mode.err" "$DUO" "$bundle" -ProbeMode "$mode" -ProbeAuto YES
  for i in {1..55}; do
    if [[ -f "$folder/Documents/$mode.json" ]]; then break; fi
    sleep 1
  done
  sleep 1
  if [[ -n "$recorder" ]]; then
    kill -INT "$recorder" || true
    wait "$recorder" || true
  fi
  for screen in primary primary-1; do
    xcrun simctl io "$DUO" screenshot --display=$screen "$out/$mode-$screen.png" || true
  done
  tail -30 "$out/$mode.err" || true
  tail -10 "$out/$mode.log" || true
  if [[ -f "$folder/Documents/$mode.json" ]]; then
    cp "$folder/Documents/$mode.json" "$out/"
    cat "$out/$mode.json"
    echo
  else
    tail -30 "$out/$mode.log"
  fi
done
cd "$out"
python3 - <<'PY'
import json
a,b,c = [json.load(open(m+'.json')) for m in 'ABC']
assert all(r['count']==100 and r['violations']==0 for r in (a,b,c))
assert a['bar']==c['bar'] and a['bar'][2]>0 and a['bar'][3]>0
PY

cd "$src/ui"
command -v xcodegen || brew install xcodegen
xcodegen generate
result="$RUNNER_TEMP/tabs.xcresult"
rc=0
xcodebuild test -project ProbeUI.xcodeproj -scheme ProbeUI \
  -destination "platform=iOS Simulator,id=$DUO" -parallel-testing-enabled NO \
  -resultBundlePath "$result" > "$out/taps.log" 2>&1 || rc=$?
tail -60 "$out/taps.log"
xcrun xcresulttool export attachments --path "$result" --output-path "$out/taps" || true
exit "$rc"
