#!/usr/bin/env bash
set -euo pipefail

# xcode-27 的默认 Xcode 可能与发布版本不同。两条 IPA 流程使用同一套实际 SDK。
xcode_version=27.3
xcode_build=27C47
ios_sdk=27.3
export DEVELOPER_DIR="/Applications/Xcode_${xcode_version}.app/Contents/Developer"
if [[ ! -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]]; then
  echo "::error::Runner 缺少 Xcode $xcode_version ($DEVELOPER_DIR)" >&2
  exit 1
fi

version="$(xcodebuild -version)"
sdk="$(xcrun --sdk iphoneos --show-sdk-version)"
echo "$version"
echo "iPhoneOS SDK $sdk"
if [[ "$version" != "Xcode $xcode_version"$'\n'"Build version $xcode_build" || "$sdk" != "$ios_sdk" ]]; then
  echo "::error::IPA 构建要求 Xcode $xcode_version ($xcode_build) 和 iPhoneOS SDK $ios_sdk" >&2
  exit 1
fi
echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
